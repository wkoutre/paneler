import Foundation
import PanelerCore

/// The socket the `paneler` command talks to: one JSON request per connection,
/// `{"command": "snap", "input": {...}}` and a newline, answered with the
/// envelope and a newline. Only the running app holds the Accessibility grant,
/// so every command runs here, in the app, on its one agent queue.
///
/// The socket file is readable and writable only by you, and each connection's
/// peer must be your own user (getpeereid).
final class AgentServer: @unchecked Sendable {
    let path: String
    private let handle: @Sendable (String, Input) -> Data
    private var fd: Int32 = -1

    init(path: String, handle: @escaping @Sendable (String, Input) -> Data) {
        self.path = path
        self.handle = handle
    }

    /// True when another Paneler already answers on this socket.
    static func isServed(at path: String) -> Bool {
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return false }
        defer { close(s) }
        guard var addr = address(path) else { return false }
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0 }
        }
    }

    static func address(_ path: String) -> sockaddr_un? {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        // macOS caps a socket path at 104 bytes, the terminating zero included.
        guard bytes.count < capacity else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return addr
    }

    func start() throws {
        guard var addr = AgentServer.address(path) else {
            throw PanelerError(.ioFailed, "The socket path is too long: \(path)", hint: "Use a shorter PANELER_HOME.")
        }
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(path)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw PanelerError(.ioFailed, "Couldn't open the agent socket (errno \(errno)).") }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0 else { throw PanelerError(.ioFailed, "Couldn't create \(path) (errno \(errno)).") }
        chmod(path, 0o600)
        guard listen(fd, 16) == 0 else { throw PanelerError(.ioFailed, "Couldn't listen on \(path) (errno \(errno)).") }
        let thread = Thread { [self] in acceptLoop() }
        thread.name = "paneler.agent-socket"
        thread.start()
    }

    func stop() {
        if fd >= 0 { close(fd) }
        fd = -1
        unlink(path)
    }

    private func acceptLoop() {
        while fd >= 0 {
            let client = accept(fd, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return
            }
            DispatchQueue.global(qos: .userInitiated).async { [self] in serve(client) }
        }
    }

    private func serve(_ client: Int32) {
        defer { close(client) }
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else { return }
        // A command that was interrupted or gave up has closed its end. Writing
        // the answer must then fail with EPIPE, not end Paneler with SIGPIPE.
        // macOS refuses the option once the other end is gone: nobody to answer.
        var on: Int32 = 1
        guard setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0 else { return }
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        // Room for `import.btt`, which carries all of BetterTouchTool's
        // triggers (often several MB with their icons). Only this user can
        // connect, so the cap is against mistakes, not attackers.
        while data.count < 64 << 20 {
            let n = read(client, &buffer, buffer.count)
            if n <= 0 { break }
            data.append(contentsOf: buffer[0..<n])
            if buffer[0..<n].contains(UInt8(ascii: "\n")) { break }
        }
        var reply: Data
        do {
            let request = try JSONDecoder().decode(Request.self, from: data)
            reply = handle(request.command, Input(request.input ?? [:]))
        } catch {
            reply = Envelope.failure(PanelerError(.badInput, "The request must be {\"command\": …, \"input\": {…}}."))
        }
        reply.append(UInt8(ascii: "\n"))
        reply.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = write(client, raw.baseAddress! + sent, raw.count - sent)
                if n <= 0 { return }
                sent += n
            }
        }
    }

    struct Request: Decodable {
        var command: String
        var input: [String: JSONValue]?
    }
}
