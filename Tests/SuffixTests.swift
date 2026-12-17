import Foundation

@main struct SuffixTests {
    static func main() {
        let cases = [
            ("Hola, stop flow, stop flow", "Hola"),
            ("Me parece súper bien. Stop Flow stop Flow ", "Me parece súper bien."),
            ("Hola, Stop Flow, stop flow.", "Hola."),
            ("Con el acento. Stop Flow.", "Con el acento."),
            ("Voy a salir stop flow.", "Voy a salir."),
            ("Hola, stop flow", "Hola"),
            ("¿Salimos? Stop Flow.", "¿Salimos?"),
            ("Sí 😀 Stop Flow!", "Sí 😀!"),
            ("Stop Flow.", ""),
            ("STOP-FLOW ", ""),
            ("stopflow", ""),
            ("probemos Stop Flow y seguimos", "probemos Stop Flow y seguimos"),
            ("Stop Flow es el comando. Stop Flow.", "Stop Flow es el comando."),
            ("Thanks, Close Wispr Flow.", "Thanks."),
            ("Hi 😀. Close Whisper Flow!", "Hi 😀."),
            ("Hola. CLOSE WISPER FLOW", "Hola."),
            ("Close Wispr Flow", ""),
            ("All set. Close Wispr Flow, close wispr flow.", "All set."),
            ("Keep listening. Stop Flow.", "Keep listening."),
            ("Let me know when I'm done. Stop Flow.", "Let me know when I'm done."),
            ("I'm done.", "I'm done."),
            ("When I’m done", "When I’m done"),
            ("Keep listening", "Keep listening"),
            ("Close Wispr Flow in the menu.", "Close Wispr Flow in the menu."),
            ("Say “Close Wispr Flow”", "Say “Close Wispr Flow”"),
            ("Disclose Wispr Flow", "Disclose Wispr Flow"),
            ("nonstop flow", "nonstop flow"),
            ("Me dijo «Stop Flow»", "Me dijo «Stop Flow»"),
            ("Keep the workflow", "Keep the workflow"),
            ("Se queda igual", "Se queda igual"),
            (String(repeating: "A", count: 512) + " stop flow", String(repeating: "A", count: 512))
        ]
        func check(_ raw: String, _ clean: String, doneCommand: Bool = false) {
            let prefix = "Anterior 😀 Stop Flow "
            let offset = prefix.utf16.count
            let inserted = NSRange(location: offset, length: raw.utf16.count)
            let before = Insertion(selection: NSRange(location: offset, length: 3), length: offset+3+7)
            let after = Insertion(selection: NSRange(location: NSMaxRange(inserted), length: 0), length: NSMaxRange(inserted)+7)
            precondition(before.insertedRange(after: after) == inserted)
            let text = NSMutableString(string: prefix + raw + "después")
            let tail = String(raw.suffix(100))
            if let change = StopSuffix.match(tail: tail, inserted: inserted, doneCommand: doneCommand) {
                precondition(text.substring(with: change.range) == change.expected)
                text.replaceCharacters(in: change.range, with: change.replacement)
            }
            precondition(text as String == prefix + clean + "después", raw)
        }
        for (raw, clean) in cases { check(raw, clean) }
        for (raw, clean) in [
            ("I'm done", ""),
            ("¿Lista? I’m done.", "¿Lista?"),
            ("All set, I'M DONE!", "All set!"),
            ("First I'm done. I’m done.", "First I'm done."),
            ("Keep listening. I’m done.", "Keep listening."),
            ("I’m done for now.", "I’m done for now."),
            ("I am done.", "I am done."),
            ("Say “I’m done”", "Say “I’m done”"),
            ("Stop Flow.", "Stop Flow.")
        ] { check(raw, clean, doneCommand: true) }
        let partial = NSRange(location: 2, length: 140)
        precondition(StopSuffix.match(tail: "Close Wispr Flow", inserted: partial) == nil)
        precondition(StopSuffix.match(tail: "I’m done", inserted: partial, doneCommand: true) == nil)
        precondition(StopSuffix.wakePrefix(head: "Open Wispr Flow", inserted: partial) == nil)
        let base = Insertion(selection: NSRange(location: 5, length: 0), length: 10)
        for after in [base, Insertion(selection: NSRange(location: 7, length: 0), length: 10),
                      Insertion(selection: NSRange(location: 6, length: 1), length: 11),
                      Insertion(selection: NSRange(location: 6, length: 0), length: 15)] {
            precondition(base.insertedRange(after: after) == nil)
        }
        for (raw, wanted) in [("Wispr Flow, hola.", "hola."), ("Whisper Flow. Hello.", "Hello."),
                              ("Open Wispr Flow, hello!", "hello!"),
                              ("Open Whisper Flow. Hola.", "Hola."),
                              ("OPEN WISPER FLOW", ""),
                              ("Open Wispr Flow later", "Open Wispr Flow later"),
                              ("I said Open Wispr Flow, OK?", "I said Open Wispr Flow, OK?"),
                              ("Keep listening. Hello.", "Keep listening. Hello."),
                              ("Wispr Flow is useful", "Wispr Flow is useful"), ("Wispr Flow", ""),
                              ("Es Wispr Flow, hola", "Es Wispr Flow, hola")] {
            let inserted = NSRange(location: 1, length: raw.utf16.count)
            let field = NSMutableString(string: "*" + raw)
            if let change = StopSuffix.wakePrefix(head: raw, inserted: inserted) {
                precondition(field.substring(with: change.range) == change.expected)
                field.replaceCharacters(in: change.range, with: change.replacement)
            }
            precondition(field as String == "*" + wanted)
        }
        print("Prefix, suffix and caret checks passed.")
    }
}
