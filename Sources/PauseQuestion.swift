import AppKit

/// A silent check-in for calls. Never activate Offkey or move the insertion point.
@MainActor final class PauseQuestion {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 372, height: 86),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)

    init() {
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let background = NSVisualEffectView(frame: panel.contentRect(forFrameRect: panel.frame))
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 18
        background.layer?.masksToBounds = true
        panel.contentView = background

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Offkey")
        icon.symbolConfiguration = .init(pointSize: 23, weight: .medium)
        icon.contentTintColor = .controlAccentColor
        let heading = NSTextField(labelWithString: "Continue dictating?")
        heading.font = .systemFont(ofSize: 16, weight: .semibold)
        let answers = NSTextField(labelWithString: "Say “Keep listening” or “I’m done”")
        answers.font = .systemFont(ofSize: 14)
        answers.textColor = .labelColor
        let text = NSStackView(views: [heading, answers])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 5
        let row = NSStackView(views: [icon, text])
        row.spacing = 16
        row.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            row.centerYAnchor.constraint(equalTo: background.centerYAnchor)
        ])
    }

    func show() {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        panel.setFrameTopLeftPoint(NSPoint(x: screen.midX - panel.frame.width / 2, y: screen.maxY - 18))
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}
