import Foundation

/// Single-use authorization for the field and insertion verified after Stop Flow.
/// The owner checks focus and passes the current position and tail on each use.
struct ReturnGate {
    static let lifetime: TimeInterval = 3
    // The detector checks for trailing silence. Let it finish an on-time
    // word without accepting new speech after the visible window closes.
    private static let processingLimit: TimeInterval = 0.8
    static var prompt: String { "Say “Enter” now (\(Int(lifetime)) seconds)" }
    private let position: Insertion
    private let tailHash: Int
    private let expires: TimeInterval
    let tailRange: NSRange

    init?(position: Insertion, inserted: NSRange, tail: String, now: TimeInterval) {
        let size = min(StopSuffix.maxTail, inserted.length)
        guard size > 0, tail.utf16.count == size, position.selection.length == 0,
              position.selection.location == NSMaxRange(inserted),
              position.selection.location <= position.length,
              !tail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              StopSuffix.match(tail: tail, inserted: inserted) == nil else { return nil }
        self.position = position
        tailRange = NSRange(location: NSMaxRange(inserted) - size, length: size)
        tailHash = tail.hashValue
        expires = now + Self.lifetime
    }

    func isListening(now: TimeInterval) -> Bool { now < expires }

    func canFinish(_ field: Insertion, now: TimeInterval) -> Bool {
        now < expires + Self.processingLimit && position.selection == field.selection && position.length == field.length
    }

    func matches(_ field: Insertion, now: TimeInterval, spokenAt: TimeInterval? = nil) -> Bool {
        let end = spokenAt ?? now
        return end <= now && now - end <= Self.processingLimit && isListening(now: end) &&
            canFinish(field, now: now)
    }

    static func take(_ gate: inout ReturnGate?, field: Insertion, tail: String, now: TimeInterval,
                     spokenAt: TimeInterval? = nil) -> Bool {
        defer { gate = nil }
        guard let token = gate, token.matches(field, now: now, spokenAt: spokenAt),
              tail.utf16.count == token.tailRange.length else { return false }
        return tail.hashValue == token.tailHash
    }
}
