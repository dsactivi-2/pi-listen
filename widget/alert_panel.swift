import Cocoa

// pi Alert-Karte — schwebende Fehlerkarte oben mittig.
//
// Liest runtime/alert.json (schreibt pi_listen bei echten Backend-Fehlern) und
// zeigt den Text als runde Karte mit Symbol. Blendet ein, verschwindet nach
// PI_ALERT_HIDE_S wieder, Klick schließt sofort.
// Alarme, die älter sind als der Panel-Start, werden ignoriert (kein Nachtrag
// alter Einträge, z. B. eines Test-Banners).

/// Log auf stderr UND in eine Datei — bei Start durch pi_listen ist stderr /dev/null.
func log(_ s: String) {
    let line = "[pi-alert-panel] " + s + "\n"
    FileHandle.standardError.write(line.data(using: .utf8)!)
    let path = "/tmp/pi-alert-panel.log"
    if let h = FileHandle(forWritingAtPath: path) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
    } else {
        try? line.write(toFile: path, atomically: true, encoding: .utf8)
    }
}

let alertPath = NSHomeDirectory() + "/pi-listen/runtime/alert.json"
let hideAfter = Double(ProcessInfo.processInfo.environment["PI_ALERT_HIDE_S"] ?? "") ?? 25.0
let startTime = Date().timeIntervalSince1970

final class Card: NSView {
    /// Klick irgendwo auf die Karte schließt sie.
    var onClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

final class App: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var card: Card!
    var messageLabel: NSTextField!
    var timer: Timer?
    var lastTs: Double = 0
    var hideAt: Date?
    var visibleNow = false

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let width: CGFloat = 560
        let height: CGFloat = 104

        let container = NSVisualEffectView()
        container.material = .hudWindow
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 16
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor.systemRed.withAlphaComponent(0.45).cgColor

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill",
                             accessibilityDescription: "Fehler")
        icon.contentTintColor = .systemOrange
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
        icon.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: "pi-listen meldet ein Problem")
        title.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        title.textColor = .secondaryLabelColor
        title.translatesAutoresizingMaskIntoConstraints = false

        messageLabel = NSTextField(wrappingLabelWithString: "")
        messageLabel.font = NSFont.systemFont(ofSize: 15, weight: .medium)
        messageLabel.textColor = .labelColor
        messageLabel.maximumNumberOfLines = 3
        messageLabel.lineBreakMode = .byTruncatingTail
        messageLabel.isSelectable = true
        messageLabel.translatesAutoresizingMaskIntoConstraints = false

        let hint = NSTextField(labelWithString: "Klick schließt · Details im Log")
        hint.font = NSFont.systemFont(ofSize: 10)
        hint.textColor = .tertiaryLabelColor
        hint.translatesAutoresizingMaskIntoConstraints = false

        card = Card()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.onClick = { [weak self] in self?.dismiss() }
        card.addSubview(icon)
        card.addSubview(title)
        card.addSubview(messageLabel)
        card.addSubview(hint)
        container.addSubview(card)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: container.topAnchor),
            card.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            card.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: container.trailingAnchor),

            icon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            icon.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 30),

            title.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 16),
            title.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -20),

            messageLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 5),
            messageLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 16),
            messageLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),

            hint.topAnchor.constraint(equalTo: messageLabel.bottomAnchor, constant: 6),
            hint.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 16),
            hint.bottomAnchor.constraint(lessThanOrEqualTo: card.bottomAnchor, constant: -14),
        ])

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                          styleMask: [.borderless],
                          backing: .buffered, defer: false)
        window.contentView = container
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.alphaValue = 0
        position()
        window.orderOut(nil)

        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.tick() }
        log("start alertPath=\(alertPath) hideAfter=\(hideAfter) screen=\(NSScreen.main?.localizedName ?? "?") frame=\(window.frame)")
    }

    func position() {
        guard let screen = NSScreen.main else { return }
        let f = screen.visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 12))
    }

    func tick() {
        if let data = FileManager.default.contents(atPath: alertPath),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let ts = obj["ts"] as? Double,
           let text = obj["text"] as? String, !text.isEmpty,
           ts != lastTs, ts >= startTime {          // kein Nachtrag alter Einträge
            lastTs = ts
            show(text)
        }
        if visibleNow, let hideAt, Date() >= hideAt {
            dismiss()
        }
    }

    func show(_ text: String) {
        log("zeige Alarm: \(text.prefix(60))")
        messageLabel.stringValue = text
        position()
        hideAt = Date().addingTimeInterval(hideAfter)   // läuft erst, wenn sichtbar
        window.alphaValue = 0
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            window.animator().alphaValue = 1
        }
        visibleNow = true
    }

    func dismiss() {
        guard visibleNow else { return }
        visibleNow = false
        hideAt = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            // Nur ausblenden, wenn nicht zwischenzeitlich ein neuer Alarm kam.
            if let self, !self.visibleNow { self.window.orderOut(nil) }
        })
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
