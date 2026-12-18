import Cocoa

// pi Antwort-Panel — separates, schwebendes Textfeld:
// zeigt die letzte pi-Antwort (nur Ergebnis/Text) und loescht sich nach PI_ANSWER_HIDE_S Sekunden.
func log(_ s: String) {
    FileHandle.standardError.write(("[pi-answer-panel] " + s + "\n").data(using: .utf8)!)
}

let argSession = CommandLine.arguments.dropFirst().first ?? ""
var sessionPath = argSession.isEmpty ? (ProcessInfo.processInfo.environment["PI_SESSION_FILE"] ?? "") : argSession
let hideAfter = Double(ProcessInfo.processInfo.environment["PI_ANSWER_HIDE_S"] ?? "") ?? 20.0

final class App: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var textView: NSTextView!
    var timer: Timer?
    var stamp = ""
    var lastAnswer = ""
    var shownAt: Date?
    var visibleNow = false

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let w: CGFloat = 760, h: CGFloat = 200
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                          styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "pi Antwort"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.backgroundColor = NSColor(calibratedWhite: 0.06, alpha: 0.97)
        window.isOpaque = false
        window.hasShadow = true

        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = true
        tv.backgroundColor = .clear
        tv.textContainerInset = NSSize(width: 22, height: 18)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.font = NSFont.systemFont(ofSize: 22, weight: .medium)
        tv.textColor = NSColor(calibratedWhite: 0.96, alpha: 1)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = tv
        window.contentView = scroll
        if let s = NSScreen.main {
            let f = s.visibleFrame
            window.setFrameOrigin(NSPoint(x: f.midX - w / 2, y: f.maxY - h - 40))
        }
        textView = tv
        window.orderOut(nil)
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.tick() }
        log("start session=\(sessionPath) hideAfter=\(hideAfter)")
    }

    func tick() {
        guard !sessionPath.isEmpty,
              let attrs = try? FileManager.default.attributesOfItem(atPath: sessionPath),
              let size = attrs[.size] as? UInt64,
              let date = attrs[.modificationDate] as? Date else { return }
        let s = "\(size)-\(date.timeIntervalSince1970)"
        if s != stamp {
            stamp = s
            if let data = FileManager.default.contents(atPath: sessionPath),
               let text = String(data: data, encoding: .utf8) {
                var last = ""
                for raw in text.split(separator: "\n") {
                    let line = raw.trimmingCharacters(in: .whitespaces)
                    guard let d = line.data(using: .utf8),
                          let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                          (obj["type"] as? String) == "message",
                          let msg = obj["message"] as? [String: Any],
                          (msg["role"] as? String) == "assistant" else { continue }
                    var parts: [String] = []
                    if let t = msg["content"] as? String, !t.isEmpty { parts.append(t) }
                    if let arr = msg["content"] as? [[String: Any]] {
                        for p in arr {
                            if (p["type"] as? String) == "text", let v = p["text"] as? String, !v.isEmpty {
                                parts.append(v)
                            }
                        }
                    }
                    let txt = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !txt.isEmpty { last = txt }
                }
                if !last.isEmpty && last != lastAnswer {
                    lastAnswer = last
                    shownAt = Date()
                    textView.string = last
                    if !visibleNow {
                        window.orderFrontRegardless()
                        visibleNow = true
                    }
                }
            }
        }
        if visibleNow, let t = shownAt, Date().timeIntervalSince(t) > hideAfter {
            textView.string = ""
            window.orderOut(nil)
            visibleNow = false
            shownAt = nil
            lastAnswer = ""
        }
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
