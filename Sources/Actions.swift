import AppKit

enum Actions {
    static let flowID = "com.electron.wispr-flow"
    static let skyID = "com.openai.sky.dive"

    static func application(for command: Command) -> URL? {
        guard command != .enter, command != .keepListening, command != .done else { return nil }
        let workspace = NSWorkspace.shared
        let id = command == .sky ? skyID : flowID
        var candidates = NSRunningApplication.runningApplications(withBundleIdentifier: id).compactMap { $0.bundleURL }
        if let registered = workspace.urlForApplication(withBundleIdentifier: id) { candidates.append(registered) }
        if command == .sky, let chat = workspace.urlForApplication(withBundleIdentifier: "com.openai.codex") {
            candidates.append(chat.appendingPathComponent("Contents/Resources/Skydive.app"))
        }
        return candidates.first { Bundle(url: $0)?.bundleIdentifier == id }
    }

    static func url(for command: Command) -> URL? {
        switch command {
        case .start, .openFlow: return URL(string: "wispr-flow://start-hands-free")
        case .stop, .closeFlow: return URL(string: "wispr-flow://stop-hands-free")
        case .sky, .enter, .keepListening, .done: return nil
        }
    }

    static func perform(_ command: Command, completion: @escaping (NSRunningApplication?, String?) -> Void) {
        guard command != .enter else { completion(nil, "Enter requires a finished dictation"); return }
        let label = command == .sky ? "Skydive" : "Wispr Flow"
        if (command == .stop || command == .closeFlow) && NSRunningApplication.runningApplications(withBundleIdentifier: flowID).isEmpty {
            completion(nil, "Wispr Flow isn’t running")
            return
        }
        guard let app = application(for: command) else {
            completion(nil, "Couldn’t find \(label)")
            return
        }
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = false
        options.activates = command == .sky
        let result: (NSRunningApplication?, Error?) -> Void = { running, error in
            DispatchQueue.main.async {
                completion(running, running != nil && error == nil ? nil : "Couldn’t open \(label)")
            }
        }
        if let link = url(for: command) {
            // Always address Flow itself. Do not use the default URL handler or a global hotkey.
            NSWorkspace.shared.open([link], withApplicationAt: app, configuration: options, completionHandler: result)
        } else {
            // A normal reopen lets Skydive restore its launcher when already running.
            NSWorkspace.shared.openApplication(at: app, configuration: options, completionHandler: result)
        }
    }
}
