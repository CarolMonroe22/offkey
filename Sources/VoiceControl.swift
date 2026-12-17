import AppKit
import ApplicationServices

/// Match the launcher's AX window to an on-screen window of the same process.
/// Coordinates are used for validation only. The action targets an AX element.
enum VoiceControl {
    static func isStart(_ label: String) -> Bool {
        let value = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["speak to skydive", "hablar con skydive", "habla con skydive"].contains(value)
    }

    static func hasStartName(description: String?, title: String?, help: String?) -> Bool {
        let names = [description, title].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        // Never let stale help override a button that now says Mute or Cancel.
        return names.isEmpty ? isStart(help ?? "") : names.allSatisfy(isStart)
    }

    static func visibleFrames(pid: pid_t, windows: [[String: Any]]) -> [CGRect] {
        windows.compactMap { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
                  info[kCGWindowIsOnscreen as String] as? Bool == true,
                  let alpha = info[kCGWindowAlpha as String] as? Double, alpha > 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  !frame.isEmpty else { return nil }
            return frame
        }
    }

    static func onScreen(pid: pid_t) -> [CGRect] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                 kCGNullWindowID) as? [[String: Any]] ?? []
        return visibleFrames(pid: pid, windows: windows)
    }

    static func isVisible(_ frame: CGRect, in frames: [CGRect]) -> Bool {
        // WindowServer and AX can round logical points differently on Retina displays.
        frames.contains {
            abs($0.minX - frame.minX) <= 1 && abs($0.minY - frame.minY) <= 1 &&
            abs($0.maxX - frame.maxX) <= 1 && abs($0.maxY - frame.maxY) <= 1
        }
    }

    private static func value(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, key as CFString, &raw) == .success else { return nil }
        return raw
    }

    private static func frame(_ node: AXUIElement, pid: pid_t) -> CGRect? {
        var owner: pid_t = 0
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXUIElementGetPid(node, &owner) == .success, owner == pid,
              let p = value(node, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = value(node, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID(),
              AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size),
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func isStartButton(_ node: AXUIElement, role: String) -> Bool {
        guard role == kAXButtonRole || role == kAXGroupRole else { return false }
        let matches = hasStartName(description: value(node, kAXDescriptionAttribute) as? String,
                                   title: value(node, kAXTitleAttribute) as? String,
                                   help: value(node, kAXHelpAttribute) as? String)
        guard matches, value(node, kAXEnabledAttribute) as? Bool == true else { return false }
        var actions: CFArray?
        return AXUIElementCopyActionNames(node, &actions) == .success &&
            (actions as? [String])?.contains(kAXPressAction) == true
    }

    // An incomplete traversal cannot establish uniqueness.
    static func uniqueStart<Node>(windows: [Node],
                                  inspect: (Node) -> (matches: Bool, children: [Node])?) -> (Node, Node)? {
        let limit = 160
        guard windows.count <= limit else { return nil }
        var queue = windows.map { (window: $0, node: $0) }
        var found: (Node, Node)?
        var index = 0
        while index < queue.count {
            let (window, node) = queue[index]
            index += 1
            guard let result = inspect(node), result.children.count <= limit - queue.count else { return nil }
            if result.matches {
                guard found == nil else { return nil }
                found = (window, node)
            }
            queue.append(contentsOf: result.children.map { (window, $0) })
        }
        return found
    }

    static func startAction(pid: pid_t) -> (() -> Void)? {
        let visible = onScreen(pid: pid)
        guard !visible.isEmpty else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        guard let windows = value(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        // AX timeouts apply only to the specified element, not its descendants.
        let scanUntil = ProcessInfo.processInfo.systemUptime + 0.5
        let panels = windows.filter { window in
            guard ProcessInfo.processInfo.systemUptime < scanUntil else { return false }
            AXUIElementSetMessagingTimeout(window, 0.12)
            guard let rect = frame(window, pid: pid),
                  value(window, kAXMinimizedAttribute) as? Bool != true else { return false }
            return isVisible(rect, in: visible)
        }
        let match = uniqueStart(windows: panels) { node -> (Bool, [AXUIElement])? in
            guard ProcessInfo.processInfo.systemUptime < scanUntil else { return nil }
            AXUIElementSetMessagingTimeout(node, 0.12)
            guard let role = value(node, kAXRoleAttribute) as? String else { return nil }
            let matches = isStartButton(node, role: role)
            var raw: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(node, kAXChildrenAttribute as CFString, &raw)
            if result == .noValue || result == .attributeUnsupported { return (matches, []) }
            guard result == .success, let children = raw as? [AXUIElement] else { return nil }
            return (matches, children)
        }
        // Revalidate the actual control and window after walking the tree.
        guard let (window, button) = match,
              let panel = frame(window, pid: pid), let control = frame(button, pid: pid),
              panel.contains(CGPoint(x: control.midX, y: control.midY)),
              let role = value(button, kAXRoleAttribute) as? String, isStartButton(button, role: role),
              isVisible(panel, in: onScreen(pid: pid)) else { return nil }
        return { _ = AXUIElementPerformAction(button, kAXPressAction as CFString) }
    }
}
