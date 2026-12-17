import Foundation

@main struct ReturnGateTests {
    static func main() {
        precondition(VoiceControl.isStart("Speak to Skydive"))
        for label in ["Unmute microphone", "Mute", "Cancel voice connection", "Stop Skydive", "Start", "Microphone"] {
            precondition(!VoiceControl.isStart(label))
        }
        let text = "Hola, estoy dictando."
        let insertion = NSRange(location: 7, length: text.utf16.count)
        let end = NSMaxRange(insertion)
        let position = Insertion(selection: NSRange(location: end, length: 0), length: end)
        func armed() -> ReturnGate? {
            ReturnGate(position: position, inserted: insertion, tail: text, now: 100)
        }
        var token: ReturnGate?
        precondition(!ReturnGate.take(&token, field: position, tail: text, now: 101))
        token = armed()
        precondition(ReturnGate.take(&token, field: position, tail: text, now: 100))
        precondition(!ReturnGate.take(&token, field: position, tail: text, now: 102))
        token = armed()
        precondition(ReturnGate.take(&token, field: position, tail: text, now: 102.999))
        token = armed()
        precondition(!ReturnGate.take(&token, field: position, tail: text, now: 103))
        precondition(token == nil)
        token = armed()
        precondition(token?.isListening(now: 103) == false)
        precondition(ReturnGate.take(&token, field: position, tail: text, now: 103.4, spokenAt: 102.9))
        for (now, end) in [(103.4, 103.0), (103.5, 103.1), (103.9, 102.99), (101.0, 101.1)] {
            token = armed()
            precondition(!ReturnGate.take(&token, field: position, tail: text, now: now, spokenAt: end))
        }
        for invalid in [
            Insertion(selection: NSRange(location: end-1, length: 0), length: end),
            Insertion(selection: NSRange(location: end, length: 0), length: end+1),
            Insertion(selection: NSRange(location: end-1, length: 1), length: end)
        ] {
            token = armed()
            precondition(!ReturnGate.take(&token, field: invalid, tail: text, now: 101))
            precondition(token == nil)
        }
        token = armed()
        precondition(!ReturnGate.take(&token, field: position, tail: text, now: 120))
        token = armed()
        precondition(!ReturnGate.take(&token, field: position, tail: "B" + text.dropFirst(), now: 101))
        for unready in ["", "     ", "Stop Flow", "Hola. Stop Flow stop Flow ", "Hola, stop flow.",
                        "Close Wispr Flow", "Hi, close Whisper Flow!"] {
            let range = NSRange(location: 0, length: unready.utf16.count)
            let field = Insertion(selection: NSRange(location: range.length, length: 0), length: range.length)
            precondition(ReturnGate(position: field, inserted: range, tail: unready, now: 101) == nil)
        }
        // A regular dictation can legitimately contain these phrases.
        for text in ["I'm done.", "Just keep listening.", "Say “Close Wispr Flow”"] {
            let range = NSRange(location: 0, length: text.utf16.count)
            let field = Insertion(selection: NSRange(location: range.length, length: 0), length: range.length)
            precondition(ReturnGate(position: field, inserted: range, tail: text, now: 101) != nil)
        }
        print("One-shot Return, timeout, selection, changed text and unfinished dictation checks passed.")
    }
}
