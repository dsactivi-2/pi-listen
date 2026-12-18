import Cocoa

// pi-voice Panel
// Schwebendes Fenster (immer vorne, auf allen Spaces), das die laufende
// pi-Session (JSONL) live mitliest und den Gespraechsverlauf anzeigt.

func log(_ s: String) {
    FileHandle.standardError.write(("[pi-voice-panel] " + s + "\n").data(using: .utf8)!)
}

var sessionPath = CommandLine.arguments.dropFirst().first
    ?? ProcessInfo.processInfo.environment["PI_SESSION_FILE"]
    ?? ""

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

final class App: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var textView: NSTextView!
    var scroll: NSScrollView!
    var timer: Timer?
    var stamp: String = ""
    var loggedWindow = false

    let bodyFont = NSFont.systemFont(ofSize: 14)
    let headFont = NSFont.boldSystemFont(ofSize: 11)
    let userColor = NSColor(calibratedRed: 0.40, green: 0.85, blue: 1.00, alpha: 1)
    let piColor   = NSColor(calibratedRed: 0.55, green: 0.95, blue: 0.60, alpha: 1)
    let textColor = NSColor(calibratedWhite: 0.92, alpha: 1)
    let bgColor   = NSColor(calibratedWhite: 0.07, alpha: 1)

    func applicationDidFinishLaunching(_ note: Notification) {
        log("didFinishLaunching, session=\(sessionPath)")
        NSApp.setActivationPolicy(.accessory)

        let w: CGFloat = 460, h: CGFloat = 620
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "pi voice"
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
        window.backgroundColor = bgColor

        textView = NSTextView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = true
        textView.backgroundColor = bgColor
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = bgColor
        scroll.documentView = textView
        scroll.autoresizingMask = [.width, .height]
        window.contentView = scroll

        window.center()
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            window.setFrameOrigin(NSPoint(x: f.maxX - w - 20, y: f.maxY - h - 20))
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        render(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    func tick() {
        if !loggedWindow {
            loggedWindow = true
            log("screens=\(NSScreen.screens.count) windows=\(NSApp.windows.count) visible=\(window.isVisible) frame=\(window.frame)")
        }
        render(force: false)
    }

    func render(force: Bool) {
        if sessionPath.isEmpty || !FileManager.default.fileExists(atPath: sessionPath) {
            if let n = newestSession().nilIfEmpty { sessionPath = n }
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: sessionPath),
              let size = attrs[.size] as? UInt64,
              let date = attrs[.modificationDate] as? Date else {
            show("pi voice", "Keine Session-Datei gefunden.\nStarte das Panel mit:\n  ./run.sh /pfad/zur/session.jsonl", NSColor.systemRed)
            return
        }
        let s = "\(size)-\(date.timeIntervalSince1970)"
        if !force && s == stamp { return }
        stamp = s

        guard let data = FileManager.default.contents(atPath: sessionPath),
              let text = String(data: data, encoding: .utf8) else { return }

        var blocks: [(String, String, NSColor)] = []
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, let d = line.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  (obj["type"] as? String) == "message",
                  let msg = obj["message"] as? [String: Any],
                  let role = msg["role"] as? String else { continue }

            var parts: [String] = []
            if let t = msg["content"] as? String, !t.isEmpty { parts.append(t) }
            if let arr = msg["content"] as? [[String: Any]] {
                for p in arr {
                    let t = p["type"] as? String ?? ""
                    if t == "text", let v = p["text"] as? String { parts.append(v) }
                    else if t == "toolCall", let v = p["name"] as? String { parts.append("\u{2699} " + v) }
                }
            }
            let txt = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !txt.isEmpty else { continue }

            if role == "user" { blocks.append(("DU", txt, userColor)) }
            else if role == "assistant" { blocks.append(("PI", txt, piColor)) }
        }

        let out = NSMutableAttributedString()
        for (who, txt, color) in blocks.suffix(40) {
            out.append(NSAttributedString(string: who + "\n", attributes: [.font: headFont, .foregroundColor: color]))
            out.append(NSAttributedString(string: txt + "\n\n", attributes: [.font: bodyFont, .foregroundColor: textColor]))
        }
        textView.textStorage?.setAttributedString(out)
        textView.scrollToEndOfDocument(nil)
    }

    func show(_ head: String, _ body: String, _ color: NSColor) {
        let out = NSMutableAttributedString()
        out.append(NSAttributedString(string: head + "\n", attributes: [.font: headFont, .foregroundColor: color]))
        out.append(NSAttributedString(string: body, attributes: [.font: bodyFont, .foregroundColor: textColor]))
        textView.textStorage?.setAttributedString(out)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

log("start, args=\(CommandLine.arguments)")
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
