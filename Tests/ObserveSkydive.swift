import AppKit

/// Passive, bounded check. No audio buffers, AX calls, launches or clicks.
@main struct ObserveSkydive {
    static func main() {
        let _ = NSApplication.shared
        let clock = { ProcessInfo.processInfo.systemUptime }
        let start = clock()
        var previous = ""
        var detected: pid_t?
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        repeat {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: Actions.skyID)
            guard running.count <= 1 else { print("Multiple Skydive processes. Check manually."); exit(2) }
            let sky = running.first
            let pid = sky?.processIdentifier ?? -1
            let input = sky == nil ? SkydiveVoice.Input.closed : SkydiveVoice.input(pid)
            let visible = sky == nil ? 0 : VoiceControl.onScreen(pid: pid).count
            let off = NSRunningApplication.runningApplications(withBundleIdentifier: "com.carolmonroe.offkey").first
            let listener = off.map { SkydiveVoice.input($0.processIdentifier) } ?? .closed
            let state = "Offkey=\(listener) SkydivePID=\(pid) front=\(sky?.isActive ?? false) onScreen=\(visible) SkydiveInput=\(input)"
            if previous != state {
                print(formatter.string(from: Date()), state)
                fflush(stdout)
            }
            if previous.isEmpty {
                guard input == .idle || input == .closed, listener == .active else {
                    print("Start with Offkey listening and Skydive idle. No action taken.")
                    exit(2)
                }
                print("Watching for up to 30 seconds. Say “Open Skydive” once, stay silent, then mute Skydive immediately.")
                fflush(stdout)
            }
            previous = state
            if input == .active && detected == nil {
                detected = pid
                print("Skydive input started. Mute it now.")
                fflush(stdout)
            }
            if let detected, input == .closed || (pid == detected && input == .idle) {
                print("Skydive input started and was released.")
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.125))
        } while clock() - start < 30
        print(detected == nil ? "No Skydive input start observed." : "Release unconfirmed. Check that Skydive is muted.")
        exit(1)
    }
}
