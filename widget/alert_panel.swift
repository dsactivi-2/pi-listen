import Cocoa

// pi Alert-Banner — roter schwebender Balken oben mittig, zeigt Backend-Fehler (runtime/alert.json).
func log(_ s: String) {
    FileHandle.standardError.write(("[pi-alert-panel] " + s + "\n").data(using: .utf8)!)
}

let alertPath = NSHomeDirectory() + "/pi-listen/runtime/alert.json"
let hideAfter = Double(ProcessInfo.processInfo.environment["PI_ALERT_HIDE_S"] ?? "") ?? 25.0

final class App: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var textView: NSTextView!
    var timer: Timer?
    var lastTs: Double = 0
    var shownAt: Date?
    var visibleNow = false

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let w: CGFloat = 920, h: CGFloat = 92
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "⚠ pi-listen Fehler"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.backgroundColor = NSColor(calibratedRed: 0.55, green: 0.08, blue: 0.08, alpha: 0.96)
        window.isOpaque = false
        window.hasShadow = true

        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = true
        tv.backgroundColor = .clear
        tv.textContainerInset = NSSize(width: 20, height: 14)
        tv.isVerticallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.font = NSFont.boldSystemFont(ofSize: 19)
        tv.textColor = NSColor(calibratedWhite: 1.0, alpha: 1)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = tv
        window.contentView = scroll
        if let s = NSScreen.main {
            let f = s.visibleFrame
            window.setFrameOrigin(NSPoint(x: f.midX - w / 2, y: f.maxY - h - 20))
        }
        textView = tv
        window.orderOut(nil)
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.tick() }
        log("start alertPath=\(alertPath) hideAfter=\(hideAfter)")
    }

    func tick() {
        if let data = FileManager.default.contents(atPath: alertPath),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let ts = obj["ts"] as? Double,
           let text = obj["text"] as? String, !text.isEmpty {
            if ts != lastTs {
                lastTs = ts
                shownAt = Date()
                textView.string = "⚠  " + text
                if !visibleNow {
                    window.orderFrontRegardless()
                    visibleNow = true
                }
            }
        }
        if visibleNow, let t = shownAt, Date().timeIntervalSince(t) > hideAfter {
            window.orderOut(nil)
            visibleNow = false
            shownAt = nil
        }
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
