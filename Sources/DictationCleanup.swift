import AppKit
import ApplicationServices

/// A short-lived watch on a single editable field. No clipboard, global
/// keyboard monitor, screen recording or persisted dictation.
final class DictationCleanup {
    private let target: AXUIElement
    private let pid: pid_t
    private let original: Insertion
    private var timer: Timer?
    private let deadline = ProcessInfo.processInfo.systemUptime + 10
    private var observed: Insertion?
    private var gate: ReturnGate?
    private var removeWake = false
    private var doneCommand = false
    enum Phase { case settling, ready, processing, unavailable, finished }
    private var onChange: ((Phase) -> Void)?
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var ready: Bool { gate?.isListening(now: uptime) == true }

    static var allowed: Bool { AXIsProcessTrusted() }

    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func capture(startedIn start: DictationCleanup? = nil) -> DictationCleanup? {
        guard allowed, let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Actions.flowID, app.processIdentifier != getpid(),
              let field = focused(in: app.processIdentifier) else { return nil }
        AXUIElementSetMessagingTimeout(field, 0.18)
        guard let role = attribute(field, kAXRoleAttribute) as? String,
              [kAXTextAreaRole, kAXTextFieldRole].contains(role),
              attribute(field, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
              let original = position(field) else { return nil }
        let watch = DictationCleanup(field: field, pid: app.processIdentifier, original: original)
        if let start, start.pid == app.processIdentifier, CFEqual(field, start.target),
           start.original.selection == original.selection, start.original.length == original.length,
           watch.uptime < start.deadline + 1200 {
            watch.removeWake = true
        }
        return watch
    }

    private init(field: AXUIElement, pid: pid_t, original: Insertion) {
        self.target = field
        self.pid = pid
        self.original = original
    }

    private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }

    private static func focused(in pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.18)
        guard let item = attribute(app, kAXFocusedUIElementAttribute),
              CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
        return (item as! AXUIElement)
    }

    private static func position(_ field: AXUIElement) -> Insertion? {
        guard let raw = attribute(field, kAXSelectedTextRangeAttribute),
              CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(raw as! AXValue, .cfRange, &range), range.location >= 0, range.length >= 0,
              let count = attribute(field, kAXNumberOfCharactersAttribute) as? Int,
              range.location <= count, range.length <= count - range.location else { return nil }
        return Insertion(selection: NSRange(location: range.location, length: range.length), length: count)
    }

    func hasFocus() -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let active = Self.focused(in: pid) else { return false }
        return CFEqual(active, target)
    }

    private func rangeValue(_ range: NSRange) -> AXValue? {
        var cf = CFRange(location: range.location, length: range.length)
        return AXValueCreate(.cfRange, &cf)
    }

    private func read(_ range: NSRange) -> String? {
        guard let param = rangeValue(range) else { return nil }
        var raw: CFTypeRef?
        for key in [kAXStringForRangeParameterizedAttribute, kAXAttributedStringForRangeParameterizedAttribute] {
            if AXUIElementCopyParameterizedAttributeValue(target, key as CFString, param, &raw) == .success,
               let text = (raw as? String) ?? (raw as? NSAttributedString)?.string,
               text.utf16.count == range.length { return text }
        }
        return nil
    }

    func start(doneCommand: Bool = false, onChange: @escaping (Phase) -> Void) {
        cancel()
        self.doneCommand = doneCommand
        self.onChange = onChange
        timer = Timer.scheduledTimer(withTimeInterval: 0.11, repeats: true) { [weak self] _ in self?.check() }
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        let report = onChange
        onChange = nil
        let wasReady = gate != nil
        gate = nil
        report?(wasReady ? .finished : .unavailable)
    }

    /// This method runs only for a separate spoken "Enter" after the paste.
    /// No queued key events and no global key injection.
    func pressReturn(spokenAt: TimeInterval) -> Bool {
        guard let token = gate else { return false }
        var pending = gate
        defer { cancel() }
        guard Self.allowed, hasFocus(), let field = Self.position(target),
              token.matches(field, now: uptime, spokenAt: spokenAt), let text = read(token.tailRange),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: false),
              hasFocus(), let current = Self.position(target),
              ReturnGate.take(&pending, field: current, tail: text, now: uptime, spokenAt: spokenAt) else { return false }
        down.flags = []
        up.flags = []
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }

    private func prepareReturn(expected: Insertion) {
        guard hasFocus(), let now = Self.position(target), now.length == expected.length,
              now.selection == expected.selection, let inserted = original.insertedRange(after: now) else {
            cancel()
            return
        }
        let length = min(inserted.length, StopSuffix.maxTail)
        let range = NSRange(location: NSMaxRange(inserted) - length, length: length)
        guard let tail = read(range), let token = ReturnGate(position: now, inserted: inserted, tail: tail, now: uptime) else {
            cancel()
            return
        }
        gate = token
        onChange?(.ready)
        var processing = false
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard let token = self.gate, self.hasFocus(), let position = Self.position(self.target),
                  token.canFinish(position, now: self.uptime) else { self.cancel(); return }
            if !processing && !self.ready {
                processing = true
                self.onChange?(.processing)
            }
        }
    }

    private func finish(_ position: Insertion) {
        if removeWake, let inserted = original.insertedRange(after: position) {
            removeWake = false
            let headRange = NSRange(location: inserted.location, length: min(48, inserted.length))
            if let head = read(headRange), let wake = StopSuffix.wakePrefix(head: head, inserted: inserted) {
                replace(wake, at: position, prefix: true)
                return
            }
        }
        prepareReturn(expected: position)
    }

    private func afterReplacement(_ change: StopSuffix, in position: Insertion, prefix: Bool) {
        let difference = change.replacement.utf16.count - change.range.length
        let next = NSRange(location: position.selection.location + difference, length: 0)
        let expected = Insertion(selection: next, length: position.length + difference)
        timer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: false) { [weak self] _ in
            guard let self else { return }
            guard self.hasFocus(), let current = Self.position(self.target),
                  current.length == expected.length, current.selection.length == 0 else { self.cancel(); return }
            if prefix, current.selection.location == change.range.location,
               let caret = self.rangeValue(expected.selection) {
                // Return the caret to the end of the same verified insertion.
                guard AXUIElementSetAttributeValue(self.target, kAXSelectedTextRangeAttribute as CFString, caret) == .success else { self.cancel(); return }
            } else if current.selection != expected.selection { self.cancel(); return }
            self.finish(expected)
        }
    }

    deinit { timer?.invalidate() }

    private func check() {
        guard ProcessInfo.processInfo.systemUptime < deadline, hasFocus(), let now = Self.position(target)
        else { cancel(); return }
        if now.selection == original.selection && now.length == original.length && observed == nil { return }
        guard let inserted = original.insertedRange(after: now) else { cancel(); return }
        // Require a single stable insertion, never chase edits or caret changes.
        guard let previous = observed else {
            observed = now
            onChange?(.settling)
            return
        }
        timer?.invalidate()
        timer = nil
        guard now.length == previous.length, now.selection == previous.selection else { cancel(); return }
        let count = min(inserted.length, StopSuffix.maxTail)
        let tail = NSRange(location: NSMaxRange(inserted) - count, length: count)
        guard let text = read(tail) else { cancel(); return }
        guard let change = StopSuffix.match(tail: text, inserted: inserted, doneCommand: doneCommand) else {
            finish(now)
            return
        }
        replace(change, at: now, prefix: false)
    }

    private func replace(_ change: StopSuffix, at now: Insertion, prefix: Bool) {
        guard read(change.range) == change.expected, hasFocus(),
              let verified = Self.position(target), verified.selection == now.selection, verified.length == now.length,
              let selection = rangeValue(change.range), let caret = rangeValue(now.selection) else { cancel(); return }
        let key = kAXSelectedTextRangeAttribute as CFString
        guard AXUIElementSetAttributeValue(target, key, selection) == .success else { cancel(); return }
        guard hasFocus(), let selected = Self.position(target), selected.selection == change.range,
              selected.length == now.length, Self.attribute(target, kAXSelectedTextAttribute) as? String == change.expected
        else {
            restoreIfSelected(change.range, caret: caret)
            cancel()
            return
        }
        let keyText = kAXSelectedTextAttribute as CFString
        var writable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(target, keyText, &writable) == .success && !writable.boolValue {
            // Some web editors allow selecting but not replacing text over AX.
            // Only act on a verified selection in the same focused process.
            if replaceInEditor(change, length: now.length) {
                afterReplacement(change, in: now, prefix: prefix)
                return
            }
        } else if AXUIElementSetAttributeValue(target, keyText, change.replacement as CFString) == .success {
            afterReplacement(change, in: now, prefix: prefix)
            return
        }
        restoreIfSelected(change.range, caret: caret)
        cancel()
    }

    private func replaceInEditor(_ change: StopSuffix, length: Int) -> Bool {
        let deleting = change.replacement.isEmpty
        let key: CGKeyCode = deleting ? 51 : 0
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false) else { return false }
        for event in [down, up] {
            event.flags = []
            if !deleting {
                let text = Array(change.replacement.utf16)
                event.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text)
            }
        }
        guard hasFocus(), let current = Self.position(target), current.length == length,
              current.selection == change.range, current.selection.length > 0,
              Self.attribute(target, kAXSelectedTextAttribute) as? String == change.expected else { return false }
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }

    private func restoreIfSelected(_ range: NSRange, caret: AXValue) {
        if hasFocus(), Self.position(target)?.selection == range {
            AXUIElementSetAttributeValue(target, kAXSelectedTextRangeAttribute as CFString, caret)
        }
    }
}
