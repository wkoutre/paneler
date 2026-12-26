import Foundation
import Testing

/// DESIGN.md's rules that a new view could forget, read from the app's source
/// so they run on Linux too.
struct DesignRulesTests {
    /// Every match of `pattern` in the app's Swift files, as "File.swift:12: line".
    private func lines(matching pattern: String, except: Set<String> = []) throws -> (found: [String], files: Int) {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Paneler")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var found: [String] = [], count = 0
        for case let url as URL in files where url.pathExtension == "swift" && !except.contains(url.lastPathComponent) {
            count += 1
            for (i, line) in try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                if !code.hasPrefix("//"), code.range(of: pattern, options: .regularExpression) != nil {
                    found.append("\(url.lastPathComponent):\(i + 1): \(code)")
                }
            }
        }
        return (found, count)
    }

    /// SwiftUI animations stop under Reduce Motion: `.motion(_:value:)`, or
    /// `DS.Motion.still(reduceMotion, …)` where that can't be used.
    @Test func everyAnimationFollowsReduceMotion() throws {
        let all = try lines(matching: #"\.animation\(|withAnimation[ (]"#)
        #expect(all.files > 20)
        #expect(!all.found.isEmpty)
        let ignoring = all.found.filter { !$0.contains("DS.Motion.still(reduceMotion,") }
        #expect(ignoring.isEmpty, "Use .motion(_:value:) for: \(ignoring.joined(separator: "\n"))")
        // Scaling a pressed control is movement too, animated or not.
        let presses = try lines(matching: #"\.scaleEffect\(.*[pP]ressed"#).found
        #expect(presses.allSatisfy { $0.contains("!reduceMotion") }, "\(presses)")
    }

    /// Font sizes follow the text size setting: a token, or `DS.text(…)`.
    @Test func everyFontSizeFollowsTheTextSize() throws {
        let fixed = try lines(matching: #"\.system\(size: *[0-9]|[fF]ont\(ofSize: *[0-9]|[fF]ont\.systemFont\(ofSize: *[0-9]"#).found
        #expect(fixed.isEmpty, "Use a text style or DS.text(…) for: \(fixed.joined(separator: "\n"))")
        // A token kept in a stored static stays at the size it was first read at.
        let frozen = try lines(matching: #"static let .*= .*DS\.(TextStyle|Size|text|scaled)\b"#).found
        #expect(frozen.isEmpty, "Make these `static var` computed: \(frozen.joined(separator: "\n"))")
    }
}
