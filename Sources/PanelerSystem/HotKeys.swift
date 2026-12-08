import Carbon.HIToolbox
import Foundation
import PanelerCore

/// Every position's shortcut, registered with Carbon's RegisterEventHotKey.
///
/// A registered hot key needs no permission and no event tap. Event taps are
/// what macOS switches off when an app is slow to answer
/// (kCGEventTapDisabledByTimeout), the usual reason another tool's shortcuts
/// stop until it's restarted; Paneler has none.
@MainActor
public final class HotKeys {
    public init() {}

    /// Called with the position id when its shortcut is pressed.
    public var onPress: ((String) -> Void)?

    /// Position id → why its shortcut isn't working.
    public private(set) var problems: [String: String] = [:]

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var positionByNumber: [UInt32: String] = [:]
    private var handler: EventHandlerRef?
    private var registered: [String: Shortcut] = [:]
    private static let signature = OSType(0x7065_7263) // "perc"

    /// Makes the registered shortcuts exactly the positions' shortcuts. Unchanged
    /// ones stay registered, so a press during a reload isn't lost.
    public func apply(_ positions: [Position]) {
        installHandler()
        var wanted: [String: Shortcut] = [:]
        var newProblems: [String: String] = [:]
        for position in positions {
            guard let text = position.shortcut else { continue }
            do { wanted[position.id] = try Shortcut(text) } catch let e as PanelerError {
                newProblems[position.id] = e.message
            } catch {}
        }
        // Drop what changed or went away.
        for (number, id) in positionByNumber where registered[id] != wanted[id] {
            if let ref = refs.removeValue(forKey: number) { UnregisterEventHotKey(ref) }
            positionByNumber[number] = nil
            registered[id] = nil
        }
        // Register what's new.
        var number = (positionByNumber.keys.max() ?? 0) + 1
        for (id, shortcut) in wanted.sorted(by: { $0.key < $1.key }) where registered[id] == nil {
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(shortcut.keyCode, shortcut.carbonFlags, EventHotKeyID(signature: Self.signature, id: number),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs[number] = ref
                positionByNumber[number] = id
                registered[id] = shortcut
                number += 1
            } else if status == eventHotKeyExistsErr {
                newProblems[id] = "Another app already uses \(shortcut.symbols)."
            } else {
                newProblems[id] = "macOS refused \(shortcut.symbols) (error \(status))."
            }
        }
        problems = newProblems
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, refcon in
            guard let refcon else { return OSStatus(eventNotHandledErr) }
            var pressed = EventHotKeyID()
            let read = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                         nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard read == noErr, pressed.signature == HotKeys.signature else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<HotKeys>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated {
                if let id = keys.positionByNumber[pressed.id] { keys.onPress?(id) }
            }
            return noErr
        }, 1, &spec, me, &handler)
    }
}
