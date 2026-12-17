import Foundation

/// All ranges here use UTF-16 offsets, as required by macOS Accessibility.
struct Insertion {
    let selection: NSRange
    let length: Int

    func insertedRange(after: Insertion) -> NSRange? {
        guard selection.location >= 0, selection.length >= 0,
              selection.location <= length, selection.length <= length - selection.location,
              after.selection.length == 0, after.selection.location <= after.length else { return nil }
        let added = after.selection.location - selection.location
        guard added > 0, after.length - after.selection.location == length - NSMaxRange(selection) else { return nil }
        return NSRange(location: selection.location, length: added)
    }
}

struct StopSuffix: Equatable {
    let range: NSRange
    let expected: String
    let replacement: String
    static let maxTail = 128
    private static let flowName = #"(?:wispr|whisper|wisper)[\p{Zs}\t]+flow"#
    private static let stop = #"(?:stop[\p{Zs}\t-]*flow|close[\p{Zs}\t]+\#(flowName))"#
    private static let terminal = try! NSRegularExpression(
        pattern: #"(?i)(?<![\p{L}\p{N}_])\#(stop)(?:[\p{Zs}\t,;:.!?…-]+\#(stop))*([.!?…]?)[\p{Zs}\t]*\z"#
    )
    // This is also ordinary dictation. Only trim the last occurrence when
    // the detector explicitly identified it as the command ending the session.
    private static let done = try! NSRegularExpression(
        pattern: #"(?i)(?<![\p{L}\p{N}_])i['’]m[\p{Zs}\t]+done([.!?…]?)[\p{Zs}\t]*\z"#
    )

    /// Only the end of an observed new insertion is eligible. Never cross its
    /// left boundary, even when the previous text itself ends in "Stop Flow".
    static func match(tail: String, inserted: NSRange, doneCommand: Bool = false) -> StopSuffix? {
        let s = tail as NSString
        let pattern = doneCommand ? done : terminal
        guard s.length > 0, s.length <= inserted.length, s.length <= maxTail,
              let match = pattern.firstMatch(in: tail, range: NSRange(location: 0, length: s.length)),
              match.range.location > 0 || s.length == inserted.length else { return nil }
        var start = match.range.location
        func trimSpaces() {
            while start > 0 && [9, 32, 160].contains(s.character(at: start - 1)) { start -= 1 }
        }
        trimSpaces()
        if start > 0 && [44, 58, 59].contains(s.character(at: start - 1)) {
            start -= 1
            trimSpaces()
        }
        let final = s.substring(with: match.range(at: 1))
        var replacement = ""
        if start > 0 && ![10, 13, 33, 46, 63, 8230].contains(s.character(at: start-1)) {
            replacement = final
        }
        let length = s.length - start
        return StopSuffix(range: NSRange(location: NSMaxRange(inserted) - length, length: length),
                          expected: s.substring(from: start), replacement: replacement)
    }
}

extension StopSuffix {
    /// Only remove a standalone address at the beginning of a voice-started
    /// session. Keep "Wispr Flow is useful" and all mentions in the body.
    static func wakePrefix(head: String, inserted: NSRange) -> StopSuffix? {
        let s = head as NSString
        let pattern = #"(?i)\A[\p{Zs}\t]*(?:open[\p{Zs}\t]+)?\#(flowName)(?:[\p{Zs}\t]*[,.:;!…-]+[\p{Zs}\t]*|[\p{Zs}\t]*\z)"#
        let matched = s.range(of: pattern, options: .regularExpression)
        guard matched.location == 0, matched.length > 0, s.length <= inserted.length,
              matched.length < s.length || s.length == inserted.length else { return nil }
        return StopSuffix(range: NSRange(location: inserted.location, length: matched.length),
                          expected: s.substring(with: matched), replacement: "")
    }
}
