import Cocoa

// pi-voice Panel — schwebender Verlauf im Chat-Look.
//
// Liest die laufende pi-Session (JSONL) und zeigt DU/PI als Sprechblasen:
// DU rechts (blau), PI links (grün), Werkzeug-Aufrufe als kleine Chips.
// Sichtbarkeit steuert der Menüleisten-Schalter über runtime/panels.json
// ("shown"/"hidden") — so lässt sich das Fenster ein- und ausblenden.

/// Log auf stderr UND in eine Datei — bei Start durch pi_listen ist stderr /dev/null.
func log(_ s: String) {
    let line = "[pi-voice-panel] " + s + "\n"
    FileHandle.standardError.write(line.data(using: .utf8)!)
    let path = "/tmp/pi-voice-panel.log"
    if let h = FileHandle(forWritingAtPath: path) {
        h.seekToEndOfFile()
        h.write(line.data(using: .utf8)!)
        try? h.close()
    } else {
        try? line.write(toFile: path, atomically: true, encoding: .utf8)
    }
}

/// Markdown grob aufräumen: führende #-Zeichen entfernen.
func cleanMarkdown(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).map { raw -> String in
        var line = String(raw)
        while line.hasPrefix("#") { line.removeFirst() }
        if line.hasPrefix(" ") { line.removeFirst() }
        return line
    }.joined(separator: "\n")
}

/// **fett** und `code` als echte Auszeichnung, Rest im Grundstil.
func pretty(_ text: String, base: NSFont, color: NSColor) -> NSAttributedString {
    let bold = NSFont.systemFont(ofSize: base.pointSize, weight: .semibold)
    let mono = NSFont.monospacedSystemFont(ofSize: base.pointSize - 1.5, weight: .regular)
    let plain: [NSAttributedString.Key: Any] = [.font: base, .foregroundColor: color]
    let out = NSMutableAttributedString()
    let src = cleanMarkdown(text)
    var i = src.startIndex
    while i < src.endIndex {
        let boldRange = src.range(of: "**", range: i..<src.endIndex)
        let codeRange = src.range(of: "`", range: i..<src.endIndex)
        var marker: Range<String.Index>?
        var attrs = plain
        switch (boldRange, codeRange) {
        case let (b?, c?):
            marker = b.lowerBound <= c.lowerBound ? b : c
            attrs = b.lowerBound <= c.lowerBound ? [.font: bold, .foregroundColor: color]
                                                  : [.font: mono, .foregroundColor: color]
        case let (b?, nil):
            marker = b
            attrs = [.font: bold, .foregroundColor: color]
        case let (nil, c?):
            marker = c
            attrs = [.font: mono, .foregroundColor: color]
        case (nil, nil):
            marker = nil
        }
        guard let m = marker else {
            out.append(NSAttributedString(string: String(src[i...]), attributes: plain))
            break
        }
        out.append(NSAttributedString(string: String(src[i..<m.lowerBound]), attributes: plain))
        let token = String(src[m])
        let after = m.upperBound
        if let end = src.range(of: token, range: after..<src.endIndex) {
            out.append(NSAttributedString(string: String(src[after..<end.lowerBound]), attributes: attrs))
            i = end.upperBound
        } else {
            out.append(NSAttributedString(string: token + String(src[after...]), attributes: plain))
            break
        }
    }
    return out
}

var sessionPath = CommandLine.arguments.dropFirst().first
    ?? ProcessInfo.processInfo.environment["PI_SESSION_FILE"]
    ?? ""

let panelsStatePath = NSHomeDirectory() + "/pi-listen/runtime/panels.json"
let wakeTsPath = NSHomeDirectory() + "/pi-listen/runtime/wake.ts"

// MARK: - Farben / Maße

enum Look {
    static let inset: CGFloat = 14
    static let bubbleRadius: CGFloat = 15
    static let userBG   = NSColor.systemBlue.withAlphaComponent(0.32)
    static let userEdge = NSColor.systemBlue.withAlphaComponent(0.55)
    static let piBG     = NSColor.systemGreen.withAlphaComponent(0.22)
    static let piEdge   = NSColor.systemGreen.withAlphaComponent(0.45)
    static let toolBG   = NSColor(calibratedWhite: 1.0, alpha: 0.07)
    static let toolEdge = NSColor(calibratedWhite: 1.0, alpha: 0.12)
    static let headFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
    static let bodyFont = NSFont.systemFont(ofSize: 13.5)
    static let chipFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
}

func newestSession() -> String {
    let root = NSHomeDirectory() + "/.pi/agent/sessions"
    guard let dirs = try? FileManager.default.contentsOfDirectory(atPath: root) else { return "" }
    var best = ""
    var bestDate = Date.distantPast
    for d in dirs {
        let dir = root + "/" + d
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
        for f in files where f.hasSuffix(".jsonl") {
            let p = dir + "/" + f
            if let a = try? FileManager.default.attributesOfItem(atPath: p),
               let m = a[.modificationDate] as? Date, m > bestDate {
                bestDate = m
                best = p
            }
        }
    }
    return best
}

// MARK: - Bausteine

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Eine Sprechblase (oder ein Werkzeug-Chip) mit abgerundetem Hintergrund.
final class Bubble: NSView {
    init(text: String, who: String?, isUser: Bool, isTool: Bool) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = isTool ? 9 : Look.bubbleRadius
        layer?.borderWidth = 1
        if isTool {
            layer?.backgroundColor = Look.toolBG.cgColor
            layer?.borderColor = Look.toolEdge.cgColor
        } else {
            layer?.backgroundColor = (isUser ? Look.userBG : Look.piBG).cgColor
            layer?.borderColor = (isUser ? Look.userEdge : Look.piEdge).cgColor
        }

        let textField = NSTextField(wrappingLabelWithString: text)
        textField.isSelectable = true
        textField.isEditable = false
        textField.drawsBackground = false
        textField.maximumNumberOfLines = 0
        textField.lineBreakMode = .byWordWrapping
        textField.font = isTool ? Look.chipFont : Look.bodyFont
        textField.textColor = isTool ? .secondaryLabelColor : .labelColor
        textField.translatesAutoresizingMaskIntoConstraints = false
        let baseFont = isTool ? Look.chipFont : Look.bodyFont
        let baseColor: NSColor = isTool ? .secondaryLabelColor : .labelColor
        textField.attributedStringValue = pretty(text, base: baseFont, color: baseColor)
        // Blase soll sich am Text orientieren, nicht die Zeile füllen.
        textField.preferredMaxLayoutWidth = isTool ? 320 : 380
        textField.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        textField.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        if let who, !isTool {
            let head = NSTextField(labelWithString: who)
            head.font = Look.headFont
            head.textColor = isUser ? .systemBlue : .systemGreen
            stack.addArrangedSubview(head)
        }
        stack.addArrangedSubview(textField)
        addSubview(stack)

        let padX: CGFloat = isTool ? 9 : 12
        let padY: CGFloat = isTool ? 5 : 9
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: padY),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padY),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padX),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padX),
        ])
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }
}

/// Eine Zeile: Blase links (PI) oder rechts (DU), Werkzeug-Chips mittig-links.
final class Row: NSView {
    init(bubble: Bubble, alignRight: Bool) {
        super.init(frame: .zero)
        bubble.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bubble)
        NSLayoutConstraint.activate([
            bubble.topAnchor.constraint(equalTo: topAnchor),
            bubble.bottomAnchor.constraint(equalTo: bottomAnchor),
            bubble.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.86),
            alignRight
                ? bubble.trailingAnchor.constraint(equalTo: trailingAnchor)
                : bubble.leadingAnchor.constraint(equalTo: leadingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }
}

// MARK: - App

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var scroll: NSScrollView!
    var stack: NSStackView!
    var doc: FlippedView!
    var timer: Timer?
    var statusDot: NSView!
    var statusLabel: NSTextField!

    /// Aus der Session gelesene Blöcke und wie viele davon schon gezeichnet sind.
    struct Block: Equatable { let who: String?; let text: String; let isUser: Bool; let isTool: Bool }
    /// Höchstens so viele Blöcke gleichzeitig anzeigen (das Fenster gleitet mit).
    static let maxBlocks = 60
    var blocks: [Block] = []
    var renderedRows = 0
    /// Steht der „keine Session“-Platzhalter im Fenster?
    var placeholderDrawn = false
    var lastStamp = ""
    var hiddenByUser = false
    var tickCount = 0

    func applicationDidFinishLaunching(_ note: Notification) {
        log("start, session=\(sessionPath)")
        NSApp.setActivationPolicy(.accessory)

        let w: CGFloat = 470, h: CGFloat = 660
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "pi · Verlauf"
        window.titlebarAppearsTransparent = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 340, height: 260)
        window.isReleasedWhenClosed = false   // Fenster überlebt Schließen (Toggle im Menü)
        window.delegate = self
        window.setFrameAutosaveName("pi-voice-panel")
        place()

        // Hintergrund: Milchglas
        let root = NSVisualEffectView()
        root.material = .hudWindow
        root.blendingMode = .behindWindow
        root.state = .active

        // Kopfzeile: Statuspunkt + Text
        statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.translatesAutoresizingMaskIntoConstraints = false

        statusLabel = NSTextField(labelWithString: "…")
        statusLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let header = NSStackView(views: [statusDot, statusLabel])
        header.orientation = .horizontal
        header.spacing = 7
        header.alignment = .centerY
        header.translatesAutoresizingMaskIntoConstraints = false
        statusDot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        // Chatbereich
        doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false

        stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)

        scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        scroll.documentView = doc
        scroll.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(header)
        root.addSubview(divider)
        root.addSubview(scroll)
        window.contentView = root

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 30),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Look.inset),
            header.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -Look.inset),

            divider.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            scroll.topAnchor.constraint(equalTo: divider.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            doc.topAnchor.constraint(equalTo: stack.topAnchor, constant: -Look.inset),
            doc.bottomAnchor.constraint(equalTo: stack.bottomAnchor, constant: Look.inset),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: Look.inset),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -Look.inset),
            stack.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor, constant: -2 * Look.inset),
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            doc.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor),
        ])

        if sessionPath.isEmpty { sessionPath = newestSession() }
        updateStatus()
        render(force: true)
        applyVisibility()

        window.makeKeyAndOrderFront(nil)
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            self?.tick()
        }
        log("Aufbau fertig — \(renderedRows) Zeilen")
    }

    /// Beim Schließen des Fensters NICHT beenden — sonst lässt es sich nicht wieder einblenden.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }

    /// Schließt der Nutzer das Fenster, gilt es als ausgeblendet (ehrlicher Zustand im Menü).
    func windowWillClose(_ notification: Notification) {
        hiddenByUser = true
        try? "{\"voice\":\"hidden\"}\n".write(toFile: panelsStatePath, atomically: true, encoding: .utf8)
        log("Fenster geschlossen — Status hidden")
    }

    /// Fenster oben rechts auf dem Bildschirm platzieren, auf dem die Maus ist.
    /// Eine gespeicherte Position wird nur übernommen, wenn sie auf einem Bildschirm liegt.
    func place() {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        if window.setFrameUsingName("pi-voice-panel"),
           screens.contains(where: { $0.visibleFrame.intersects(window.frame) }) {
            log("Position wiederhergestellt: \(window.frame)")
            return
        }
        let mouse = NSEvent.mouseLocation
        let screen = screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? screens[0]
        let f = screen.visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: f.maxX - size.width - 20,
                                      y: f.maxY - size.height - 20))
        log("platziert auf \(screen.localizedName): \(window.frame)")
    }

    // MARK: Schleife

    func tick() {
        if tickCount == 0 { log("Laufschleife läuft") }
        tickCount += 1
        render(force: false)
        applyVisibility()
        updateStatus()
    }

    /// Sichtbarkeit aus runtime/panels.json — der Menüleisten-Schalter schreibt sie.
    func applyVisibility() {
        var want = true
        if let data = FileManager.default.contents(atPath: panelsStatePath),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let v = obj["voice"] as? String {
            want = (v != "hidden")
        }
        if want == !hiddenByUser { return }
        hiddenByUser = !want
        if want {
            window.orderFrontRegardless()
        } else {
            window.orderOut(nil)
        }
        log("Verlauf \(want ? "eingeblendet" : "ausgeblendet")")
    }

    /// Kopfzeile: hört gerade / wartet auf Weckwort.
    func updateStatus() {
        var listening = false
        if let attrs = try? FileManager.default.attributesOfItem(atPath: wakeTsPath),
           let m = attrs[.modificationDate] as? Date {
            let gateWindow = Double(ProcessInfo.processInfo.environment["PI_GATE_WINDOW"] ?? "") ?? 120
            listening = Date().timeIntervalSince(m) < gateWindow
        }
        statusDot.layer?.backgroundColor = (listening ? NSColor.systemGreen : NSColor.systemGray).cgColor
        statusLabel.stringValue = listening ? "aktiv — hört zu" : "warte auf Weckwort"
    }

    // MARK: Zeichnen

    func render(force: Bool) {
        if sessionPath.isEmpty || !FileManager.default.fileExists(atPath: sessionPath) {
            let n = newestSession()
            if !n.isEmpty { sessionPath = n }
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: sessionPath),
              let size = attrs[.size] as? UInt64,
              let date = attrs[.modificationDate] as? Date else {
            if !placeholderDrawn {
                statusLabel.stringValue = "keine Session gefunden"
                statusDot.layer?.backgroundColor = NSColor.systemOrange.cgColor
                addRow(Bubble(text: "Keine Session-Datei gefunden.\nStarte das Panel mit:\n  ./run.sh /pfad/zur/session.jsonl",
                              who: nil, isUser: false, isTool: false), alignRight: false)
                placeholderDrawn = true
            }
            return
        }
        let stamp = "\(size)-\(date.timeIntervalSince1970)"
        if !force && stamp == lastStamp { return }
        lastStamp = stamp

        guard let data = FileManager.default.contents(atPath: sessionPath),
              let text = String(data: data, encoding: .utf8) else { return }
        let parsed = parse(text)
        let window = Array(parsed.suffix(Self.maxBlocks))
        let atBottom = scroll.documentVisibleRect.maxY >= doc.bounds.maxY - 60

        // Neu zeichnen, wenn erzwungen, der Platzhalter noch steht, das Fenster kürzer
        // wird oder gleitet (dann ist der erste Block ein anderer). Sonst nur anhängen.
        let slid = blocks.count == Self.maxBlocks && window.first != blocks.first
        let needsRedraw = force || placeholderDrawn || window.count < blocks.count || slid
        placeholderDrawn = false
        blocks = window
        if needsRedraw {
            renderedRows = 0
            stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        }
        guard blocks.count > renderedRows else {
            if needsRedraw { scrollToBottom() }
            return
        }
        for b in blocks[renderedRows...] {
            addRow(Bubble(text: b.text, who: b.who, isUser: b.isUser, isTool: b.isTool), alignRight: b.isUser)
        }
        renderedRows = blocks.count
        if needsRedraw || atBottom { scrollToBottom() }
    }

    /// Ans Ende scrollen. Bewusst ohne `scrollToEndOfDocument`: das löst bei einem
    /// Auto-Layout-Dokumentview eine Layout-Rekursion aus und hängt.
    func scrollToBottom() {
        doc.layoutSubtreeIfNeeded()
        let visible = scroll.contentView.bounds.height
        let total = max(doc.bounds.height, doc.fittingSize.height)
        let y = max(0, total - visible)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    func addRow(_ bubble: Bubble, alignRight: Bool) {
        let row = Row(bubble: bubble, alignRight: alignRight)
        row.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(row)
    }

    /// JSONL → Blöcke (DU, PI, Werkzeug-Chips).
    func parse(_ text: String) -> [Block] {
        var out: [Block] = []
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, let d = line.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  (obj["type"] as? String) == "message",
                  let msg = obj["message"] as? [String: Any],
                  let role = msg["role"] as? String else { continue }

            var textParts: [String] = []
            var tools: [String] = []
            if let t = msg["content"] as? String, !t.isEmpty { textParts.append(t) }
            if let arr = msg["content"] as? [[String: Any]] {
                for p in arr {
                    switch p["type"] as? String ?? "" {
                    case "text":
                        if let v = p["text"] as? String, !v.isEmpty { textParts.append(v) }
                    case "toolCall":
                        if let v = p["name"] as? String { tools.append(v) }
                    default: break
                    }
                }
            }
            let body = textParts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if role == "user" {
                if !body.isEmpty { out.append(Block(who: "DU", text: body, isUser: true, isTool: false)) }
            } else if role == "assistant" {
                if !body.isEmpty { out.append(Block(who: "PI", text: body, isUser: false, isTool: false)) }
                for t in tools {
                    out.append(Block(who: nil, text: "⚙︎ \(t)", isUser: false, isTool: true))
                }
            }
        }
        return out
    }
}

log("start, args=\(CommandLine.arguments)")
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
