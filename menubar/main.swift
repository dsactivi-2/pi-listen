// pi-listen Menüleisten-Schalter
//
// Schaltet den pi-listen-Listener (LaunchAgent `de.activi.pilisten`) per Klick an und aus.
// Klick links = umschalten, Klick rechts = Menü.
//
// **Der Schalter zeigt nie "an", was nicht läuft.** "an" heißt: Listener-Prozess läuft,
// die Mikrofon-Aufnahme läuft und (wenn aktiviert) der Weckwort-Wecker läuft.
// Bleibt der Start aus, meldet das Tool einen Fehler und der Schalter bleibt aus.
//
// Zusätzlich zeigt das Menü, wann das Weckwort zuletzt erkannt wurde — daran erkennt man
// den bekannten Fehlerfall "Prozess lebt, Wecker ist aber taub" (dann: Neu starten).
//
// CLI (Skripte/Tests, gleiche Codepfade wie die GUI):
//   pi-listen-switch --status     # "an"/"aus", Exit 0 nur wenn wirklich an
//   pi-listen-switch --on|--off|--toggle|--restart
// Ohne Argument startet die GUI (Menüleisten-Symbol).

import AppKit

// MARK: - Konfiguration

/// Repo-Pfad: ENV `PI_LISTEN_REPO`, sonst `~/pi-listen`.
let repoPath: String = {
    if let p = ProcessInfo.processInfo.environment["PI_LISTEN_REPO"], !p.isEmpty { return p }
    return "\(NSHomeDirectory())/pi-listen"
}()

let launchLabel = "de.activi.pilisten"
let plistPath = "\(NSHomeDirectory())/Library/LaunchAgents/\(launchLabel).plist"

/// Wird der Weckwort-Wecker überhaupt erwartet? (PI_WAKE_OWW aus der .env, Default true)
let wakeExpected: Bool = {
    guard let text = try? String(contentsOfFile: "\(repoPath)/.env", encoding: .utf8) else { return true }
    for line in text.split(separator: "\n") {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("PI_WAKE_OWW=") else { continue }
        let v = t.dropFirst("PI_WAKE_OWW=".count).trimmingCharacters(in: .whitespaces).lowercased()
        return !(v == "false" || v == "0" || v == "no")
    }
    return true
}()

/// Ab wann gilt "kein Weckwort mehr erkannt" als Warnung.
let wakeStaleSeconds: TimeInterval = 24 * 3600

/// Sichtbarkeit der schwebenden Fenster. Der Schalter schreibt, das Panel liest.
let panelsStatePath = "\(repoPath)/runtime/panels.json"

/// Laufzeit-Schalter (Sprechen) — der Listener liest sie bei jeder Antwort neu.
let togglesPath = "\(repoPath)/runtime/toggles.json"

/// CUA-Daemon für "Computer Use" (Maus/Tastatur/Bildschirm).
let cuaLabel = "de.activi.cuadaemon"
let cuaBin = FileManager.default.isExecutableFile(atPath: "/Applications/CuaDriver.app/Contents/MacOS/cua-driver")
    ? "/Applications/CuaDriver.app/Contents/MacOS/cua-driver"
    : "cua-driver"

// MARK: - Shell

struct ShellResult {
    let status: Int32
    let out: String
}

/// Führt ein Kommando über eine Login-Shell aus (PATH wie im Terminal).
@discardableResult
func shell(_ command: String) -> ShellResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = ["-lc", command]
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do {
        try p.run()
    } catch {
        return ShellResult(status: -1, out: "Aufruf fehlgeschlagen: \(error.localizedDescription)")
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return ShellResult(status: p.terminationStatus, out: String(decoding: data, as: UTF8.self))
}

private func oneLine(_ s: String) -> String {
    s.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "\n", with: " ")
}

// MARK: - Zustand ("an" nur, wenn wirklich an)

struct Health {
    var pid: Int32?
    /// Listener-Prozess lebt (und ist wirklich unser Prozess).
    var processAlive = false
    /// Anzahl laufender Mikrofon-Aufnahmen (ffmpeg auf avfoundation).
    var captures = 0
    /// Anzahl laufender Weckwort-Wecker (wake_oww.py).
    var wakeWord = 0
    /// Zeitpunkt der letzten Weckwort-Erkennung (runtime/wake.ts).
    var lastWake: Date?
    /// Was genau fehlt — für Tooltip/Diagnose.
    var note: String?

    /// "an" = Listener läuft, Mikrofon wird aufgenommen und der Wecker läuft (falls aktiviert).
    var isOn: Bool {
        processAlive && captures > 0 && (!wakeExpected || wakeWord > 0)
    }
    var text: String { isOn ? "an" : "aus" }

    /// Wecker lebt, hat aber seit > 24 h nichts erkannt → typischer "taub" Fall.
    var wakeStale: Bool {
        guard isOn, wakeExpected else { return false }
        guard let last = lastWake else { return true }
        return Date().timeIntervalSince(last) > wakeStaleSeconds
    }
}

/// Ein einziger Shell-Aufruf liefert alle Messwerte.
func health() -> Health {
    let cmd = "R='\(repoPath)'; p=$(cat \"$R/listen.pid\" 2>/dev/null); "
        + "a=0; if [ -n \"$p\" ] && ps -p \"$p\" -o command= 2>/dev/null | grep -qE 'pi_listen\\.py|op run'; then a=1; fi; "
        + "printf 'pid=%s alive=%s captures=%s wake=%s last=%s\\n' \"${p:-}\" \"$a\" "
        + "\"$(pgrep -f 'ff[m]peg.*avfoundation' | wc -l | tr -d ' ')\" "
        + "\"$(pgrep -f 'wake_[o]ww\\.py' | wc -l | tr -d ' ')\" "
        + "\"$(stat -f %m \"$R/runtime/wake.ts\" 2>/dev/null || echo 0)\""

    var h = Health()
    let out = oneLine(shell(cmd).out)
    let parts = out.split(separator: " ")
    for part in parts {
        let kv = part.split(separator: "=", maxSplits: 1)
        guard kv.count == 2 else { continue }
        let key = String(kv[0]), value = String(kv[1])
        switch key {
        case "pid":      h.pid = Int32(value)
        case "alive":    h.processAlive = (value == "1")
        case "captures": h.captures = Int(value) ?? 0
        case "wake":     h.wakeWord = Int(value) ?? 0
        case "last":
            if let epoch = Double(value), epoch > 0 { h.lastWake = Date(timeIntervalSince1970: epoch) }
        default: break
        }
    }

    switch (h.processAlive, h.captures > 0) {
    case (false, _):      h.note = h.pid.map { "Prozess \($0) läuft nicht" } ?? "kein listen.pid"
    case (true, false):   h.note = "Mikrofon-Aufnahme läuft nicht"
    case (true, true) where wakeExpected && h.wakeWord == 0:
                          h.note = "Weckwort-Wecker (wake_oww) läuft nicht"
    default:              h.note = nil
    }
    return h
}

/// Letzte Zeile aus dem Daemon-Log, damit ein Fehlstart eine Ursache hat.
private func lastLogLine() -> String? {
    for candidate in ["logs/launchd-pilisten.err", "logs/daemon.out"] {
        let path = "\(repoPath)/\(candidate)"
        guard let content = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
        if let line = content.split(separator: "\n").last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            return "[\(candidate)] \(oneLine(String(String(line).suffix(160))))"
        }
    }
    return nil
}

/// Wartet, bis der Zustand erreicht ist (oder die Zeit abläuft).
private func waitFor(_ expected: Bool, seconds: Double = 20) -> Bool {
    for _ in 0..<Int(seconds / 0.3) {
        if health().isOn == expected { return true }
        usleep(300_000)
    }
    return health().isOn == expected
}

/// "vor 3 Tagen", "vor 2 Std.", "vor 5 Min."
func relative(_ date: Date) -> String {
    let s = Int(Date().timeIntervalSince(date))
    if s < 90 { return "gerade eben" }
    if s < 3600 { return "vor \(s / 60) Min." }
    if s < 86400 { return "vor \(s / 3600) Std." }
    return "vor \(s / 86400) Tag\(s / 86400 == 1 ? "" : "en")"
}

// MARK: - Aktionen

/// Einschalten. Erfolg nur, wenn danach Listener, Mikrofon-Aufnahme und Wecker laufen.
func turnOn() -> String {
    let domain = "gui/$(id -u)"
    let loaded = shell("launchctl print \(domain)/\(launchLabel) >/dev/null 2>&1").status == 0

    if !loaded {
        guard FileManager.default.fileExists(atPath: plistPath) else {
            return "Fehler: LaunchAgent fehlt (\(plistPath)) — `./scripts/install-autostart.sh` ausführen."
        }
        let boot = shell("launchctl bootstrap \(domain) '\(plistPath)' 2>&1")
        if boot.status != 0 {
            return "Fehler beim Laden des LaunchAgents: \(oneLine(boot.out))"
        }
    }

    let kick = shell("launchctl kickstart \(domain)/\(launchLabel) 2>&1")
    if kick.status != 0 {
        return "Fehler beim Start: \(oneLine(kick.out))"
    }

    if waitFor(true) {
        return "eingeschaltet\(health().pid.map { " (PID \($0))" } ?? "")"
    }
    var message = "Fehler: nicht gestartet (\(health().note ?? "Zustand unklar"))"
    if let hint = lastLogLine() { message += " — \(hint)" }
    return message
}

/// Ausschalten. Erfolg nur, wenn danach kein Listener und keine Aufnahme mehr läuft.
func turnOff() -> String {
    _ = shell("launchctl bootout gui/$(id -u)/\(launchLabel) 2>/dev/null")
    let stop = shell("cd '\(repoPath)' && ./stop.sh 2>&1")

    if waitFor(false) {
        return "ausgeschaltet"
    }
    var message = "Fehler: läuft noch (PID \(health().pid.map(String.init) ?? "?"))"
    let rest = oneLine(stop.out)
    if !rest.isEmpty { message += " — \(rest)" }
    return message
}

/// Neu starten — behebt den bekannten Fall "Wecker lebt, ist aber taub".
func restart() -> String {
    _ = turnOff()
    return turnOn()
}

// MARK: - Verlauf-Fenster

/// Läuft das schwebende Verlauf-Panel (pi-voice-panel)?
func voicePanelRunning() -> Bool {
    shell("pgrep -x 'pi-voice-panel' >/dev/null").status == 0
}

/// Ist es gerade sichtbar? (Default: sichtbar)
func voicePanelVisible() -> Bool {
    guard let data = FileManager.default.contents(atPath: panelsStatePath),
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let value = obj["voice"] as? String
    else { return true }
    return value != "hidden"
}

// MARK: - Schalter: Sprechen, Transkription, Computer Use

func readToggles() -> [String: Any] {
    guard let data = FileManager.default.contents(atPath: togglesPath),
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { return [:] }
    return obj
}

private func writeToggle(_ key: String, _ value: Bool) -> Bool {
    var obj = readToggles()
    obj[key] = value
    do {
        try FileManager.default.createDirectory(atPath: "\(repoPath)/runtime", withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
        try data.write(to: URL(fileURLWithPath: togglesPath), options: .atomic)
        return true
    } catch {
        return false
    }
}

/// Sprechen (TTS): pi liest seine Antworten vor. Wirkt sofort, ohne Neustart.
func ttsEnabled() -> Bool { (readToggles()["tts"] as? Bool) ?? false }

func setTTS(_ on: Bool) -> String {
    guard writeToggle("tts", on) else { return "Fehler: \(togglesPath) nicht schreibbar" }
    return on ? "Sprechen an — pi liest Antworten vor" : "Sprechen aus"
}

/// Transkription: dauerhaft (immer mitschreiben) oder nur nach Weckwort.
/// Steht als `PI_STT_ACTIVE` in der .env und wirkt erst nach einem Neustart.
func sttAlways() -> Bool {
    guard let text = try? String(contentsOfFile: "\(repoPath)/.env", encoding: .utf8) else { return false }
    for line in text.split(separator: "\n") where line.hasPrefix("PI_STT_ACTIVE=") {
        return line.dropFirst("PI_STT_ACTIVE=".count).trimmingCharacters(in: .whitespaces) == "always"
    }
    return false
}

func setSTT(always: Bool) -> String {
    let path = "\(repoPath)/.env"
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
        return "Fehler: .env nicht lesbar"
    }
    var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let wanted = "PI_STT_ACTIVE=" + (always ? "always" : "wake")
    var found = false
    for (i, line) in lines.enumerated() where line.hasPrefix("PI_STT_ACTIVE=") {
        lines[i] = wanted
        found = true
    }
    if !found { lines.append(wanted) }
    do {
        try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        _ = shell("chmod 600 '\(path)'")            // Rechte der .env erhalten
    } catch {
        return "Fehler: .env nicht schreibbar"
    }
    _ = restart()                                    // ENV wirkt erst beim Start
    let mode = always ? "dauerhaft" : "nur nach Weckwort"
    return health().isOn ? "Transkription \(mode) (neu gestartet)"
                         : "Transkription \(mode) gesetzt, aber Neustart fehlgeschlagen"
}

/// Computer Use: der CUA-Daemon steuert Maus/Tastatur/Bildschirm.
func computerUseRunning() -> Bool {
    shell("'\(cuaBin)' status 2>/dev/null | grep -q 'daemon is running'").status == 0
}

func setComputerUse(_ on: Bool) -> String {
    let domain = "gui/$(id -u)"
    if on {
        let plist = "\(NSHomeDirectory())/Library/LaunchAgents/\(cuaLabel).plist"
        if shell("launchctl print \(domain)/\(cuaLabel) >/dev/null 2>&1").status == 0 {
            _ = shell("launchctl kickstart \(domain)/\(cuaLabel) 2>&1")
        } else if FileManager.default.fileExists(atPath: plist) {
            let r = shell("launchctl bootstrap \(domain) '\(plist)' 2>&1")
            if r.status != 0 { return "Fehler: \(oneLine(r.out))" }
        } else {
            return "Fehler: LaunchAgent \(cuaLabel) fehlt — ./scripts/install-autostart.sh ausführen"
        }
        for _ in 0..<50 {
            if computerUseRunning() { return "Computer Use an" }
            usleep(300_000)
        }
        return "Fehler: CUA-Daemon antwortet nicht (Log: logs/launchd-cuadaemon.err)"
    }
    _ = shell("launchctl bootout \(domain)/\(cuaLabel) 2>/dev/null")
    _ = shell("'\(cuaBin)' stop 2>&1")
    for _ in 0..<30 {
        if !computerUseRunning() { return "Computer Use aus" }
        usleep(300_000)
    }
    return "Fehler: CUA-Daemon läuft noch"
}

/// Ein-/ausblenden. Das Panel liest runtime/panels.json im Sekundentakt.
func setVoicePanelVisible(_ visible: Bool) -> String {
    guard voicePanelRunning() else {
        return "Fehler: Verlauf-Panel läuft nicht (PI_VOICE_WIDGET=true in .env)"
    }
    do {
        try FileManager.default.createDirectory(atPath: "\(repoPath)/runtime",
                                                withIntermediateDirectories: true)
        let json = "{\"voice\":\"\(visible ? "shown" : "hidden")\"}\n"
        try json.write(toFile: panelsStatePath, atomically: true, encoding: .utf8)
    } catch {
        return "Fehler beim Schreiben: \(error.localizedDescription)"
    }
    return visible ? "Verlauf eingeblendet" : "Verlauf ausgeblendet"
}

// MARK: - GUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    /// Während eines Umschaltvorgangs keine zweiten Aktionen/Statusupdates.
    private var busy = false
    /// Letzte Fehlermeldung für Tooltip/Menü.
    private var lastError: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Stabile Identität: merkt sich die vom Nutzer gezogene Position (Cmd-Ziehen).
        statusItem.autosaveName = "de.activi.pilisten-switch"
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(buttonPushed(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    // MARK: Darstellung

    private func refresh() {
        guard !busy else { return }
        draw(health())
    }

    /// Icon aus dem Bundle (JobStep-Pet); SF-Symbol nur als Rückfall.
    private func icon() -> NSImage? {
        if let url = Bundle.main.url(forResource: "icon", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            let height: CGFloat = 19
            image.size = NSSize(width: height * image.size.width / image.size.height, height: height)
            return image
        }
        let fallback = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "pi-listen")
        fallback?.size = NSSize(width: 18, height: 18)
        return fallback
    }

    private func draw(_ h: Health) {
        guard let button = statusItem.button else { return }
        button.image = icon()
        // "an" = volle Farbe, "aus" = stark abgeschwächt (gleiches Symbol, ehrlicher Zustand).
        button.alphaValue = h.isOn ? 1.0 : 0.35

        var tip = h.isOn
            ? "pi-listen: AN — Klick schaltet aus"
            : "pi-listen: AUS — Klick schaltet ein"
        if let note = h.note, !h.isOn { tip += "\n(\(note))" }
        if h.wakeStale { tip += "\nWeckwort seit \(h.lastWake.map(relative) ?? "noch nie") nicht erkannt — Neu starten?" }
        if let err = lastError { tip += "\n\(err)" }
        button.toolTip = tip
    }

    private func drawBusy() {
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "hourglass", accessibilityDescription: "arbeitet")
        button.contentTintColor = .tertiaryLabelColor
        button.alphaValue = 1.0
        button.toolTip = "pi-listen: arbeitet …"
    }

    // MARK: Eingaben

    @objc private func buttonPushed(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            toggle()
        }
    }

    /// Aktion im Hintergrund ausführen und danach ehrlich neu zeichnen.
    /// `expectOn` nur setzen, wenn die Aktion den Listener an- oder abschalten soll —
    /// sonst würde ein gewolltes „aus“ als Fehler gemeldet.
    private func perform(expectOn: Bool? = nil, _ work: @escaping () -> String) {
        guard !busy else { return }
        busy = true
        drawBusy()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let message = work()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                let after = health()
                if message.hasPrefix("Fehler") {
                    self.lastError = message
                } else if let expectOn, after.isOn != expectOn {
                    self.lastError = "unerwarteter Zustand (\(after.note ?? "unbekannt"))"
                } else {
                    self.lastError = nil
                }
                self.draw(after)
            }
        }
    }

    private func toggle() {
        let wasOn = health().isOn
        perform(expectOn: !wasOn) { wasOn ? turnOff() : turnOn() }
    }

    @objc private func menuToggle() { toggle() }
    @objc private func menuRestart() { perform(expectOn: true) { restart() } }

    @objc private func menuToggleVerlauf() {
        let target = !voicePanelVisible()
        perform { setVoicePanelVisible(target) }
    }

    /// Beenden. Der LaunchAgent hat `KeepAlive` — ohne Bootout würde launchd die App sofort
    /// wieder starten und „Beenden“ wäre wirkungslos.
    @objc private func menuQuit() {
        _ = shell("launchctl bootout gui/$(id -u)/de.activi.pilistenswitch 2>/dev/null")
        NSApp.terminate(nil)
    }

    @objc private func menuSTT() { perform { setSTT(always: !sttAlways()) } }
    @objc private func menuTTS() { perform { setTTS(!ttsEnabled()) } }
    @objc private func menuCUA() { perform { setComputerUse(!computerUseRunning()) } }

    @objc private func openLog() {
        let daemon = "\(repoPath)/logs/daemon.out"
        if FileManager.default.fileExists(atPath: daemon) {
            _ = shell("open -a Console '\(daemon)'")
        } else {
            _ = shell("open '\(repoPath)/logs'")
        }
    }

    @objc private func openRepo() {
        _ = shell("open '\(repoPath)'")
    }

    private func showMenu() {
        let h = health()
        let menu = NSMenu()

        let head = NSMenuItem(title: h.isOn
            ? "pi-listen läuft\(h.pid.map { " (PID \($0))" } ?? "")"
            : "pi-listen ist aus",
            action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)

        if !h.isOn, let note = h.note {
            let n = NSMenuItem(title: note, action: nil, keyEquivalent: "")
            n.isEnabled = false
            menu.addItem(n)
        }

        if h.isOn {
            let wake = NSMenuItem(title: "Weckwort zuletzt: \(h.lastWake.map(relative) ?? "noch nie")"
                                        + (h.wakeStale ? "  ⚠︎" : ""),
                                  action: nil, keyEquivalent: "")
            wake.isEnabled = false
            menu.addItem(wake)
        }

        if let err = lastError {
            let e = NSMenuItem(title: err, action: nil, keyEquivalent: "")
            e.isEnabled = false
            menu.addItem(e)
        }

        menu.addItem(.separator())
        let switchItem = NSMenuItem(title: h.isOn ? "Ausschalten" : "Einschalten",
                                    action: #selector(menuToggle), keyEquivalent: "")
        switchItem.target = self
        menu.addItem(switchItem)

        let restartItem = NSMenuItem(title: "Neu starten", action: #selector(menuRestart), keyEquivalent: "r")
        restartItem.target = self
        restartItem.isEnabled = h.isOn
        menu.addItem(restartItem)

        menu.addItem(.separator())
        let sttItem = NSMenuItem(title: "Transkription dauerhaft", action: #selector(menuSTT), keyEquivalent: "")
        sttItem.target = self
        sttItem.state = sttAlways() ? .on : .off
        sttItem.toolTip = "An: immer mitschreiben (PI_STT_ACTIVE=always). Aus: nur nach Weckwort. Startet den Listener neu."
        menu.addItem(sttItem)

        let ttsItem = NSMenuItem(title: "Sprechen (Antworten vorlesen)", action: #selector(menuTTS), keyEquivalent: "")
        ttsItem.target = self
        ttsItem.state = ttsEnabled() ? .on : .off
        ttsItem.toolTip = "pi liest seine Antworten über macOS `say` vor. Wirkt sofort."
        menu.addItem(ttsItem)

        let cuaItem = NSMenuItem(title: "Computer Use (Maus/Tastatur)", action: #selector(menuCUA), keyEquivalent: "")
        cuaItem.target = self
        cuaItem.state = computerUseRunning() ? .on : .off
        cuaItem.toolTip = "CUA-Daemon: pi darf klicken und tippen."
        menu.addItem(cuaItem)

        menu.addItem(.separator())
        let running = voicePanelRunning()
        let verlaufItem = NSMenuItem(title: running ? "Verlauf-Fenster" : "Verlauf-Fenster (aus)",
                                     action: #selector(menuToggleVerlauf), keyEquivalent: "v")
        verlaufItem.target = self
        verlaufItem.state = voicePanelVisible() ? .on : .off
        verlaufItem.isEnabled = running
        menu.addItem(verlaufItem)

        menu.addItem(.separator())
        let logItem = NSMenuItem(title: "Log öffnen", action: #selector(openLog), keyEquivalent: "l")
        logItem.target = self
        menu.addItem(logItem)

        let repoItem = NSMenuItem(title: "Repo im Finder", action: #selector(openRepo), keyEquivalent: "")
        repoItem.target = self
        menu.addItem(repoItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Beenden (bis zum nächsten Login)",
                                  action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        quitItem.toolTip = "Entlädt den LaunchAgent, damit launchd die App nicht sofort neu startet."
        menu.addItem(quitItem)

        // Menü nur beim Rechtsklick anzeigen, nicht dauerhaft am StatusItem hängen.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }
}

// MARK: - Start

let usage = """
pi-listen Menüleisten-Schalter

  --status    Zustand ausgeben ("an"/"aus"), Exit 0 nur wenn wirklich an
  --on        einschalten (Erfolg nur bei laufendem Listener + Mikrofon)
  --off       ausschalten
  --toggle    umschalten
  --restart   neu starten (behebt "Wecker taub")
  --tts on|off          Sprechen (Antworten vorlesen)
  --stt wake|always     Transkription nur nach Weckwort / dauerhaft (Neustart)
  --cua on|off          Computer Use (CUA-Daemon)
  --selftest  Zustand + Icon melden (Fehlersuche)
  --help      diese Hilfe

Ohne Argument startet die GUI (Menüleisten-Symbol).
Umgebung: PI_LISTEN_REPO überschreibt den Repo-Pfad (Default ~/pi-listen).
"""

let args = Array(CommandLine.arguments.dropFirst())

if args.contains("--help") || args.contains("-h") {
    print(usage)
    exit(0)
}
if args.contains("--status") {
    let h = health()
    print(h.text)
    if let note = h.note { FileHandle.standardError.write(Data("(\(note))\n".utf8)) }
    exit(h.isOn ? 0 : 1)
}
if args.contains("--on") {
    print(turnOn())
    exit(health().isOn ? 0 : 1)
}
if args.contains("--off") {
    print(turnOff())
    exit(health().isOn ? 1 : 0)
}
if args.contains("--toggle") {
    let wasOn = health().isOn
    print(wasOn ? turnOff() : turnOn())
    exit(health().isOn ? 0 : 1)
}
if args.contains("--restart") {
    print(restart())
    exit(health().isOn ? 0 : 1)
}
if let i = args.firstIndex(of: "--tts") {
    let on = i + 1 < args.count && args[i + 1].lowercased() == "on"
    print(setTTS(on))
    exit(ttsEnabled() == on ? 0 : 1)
}
if let i = args.firstIndex(of: "--stt") {
    let always = i + 1 < args.count && args[i + 1].lowercased() == "always"
    print(setSTT(always: always))
    exit(sttAlways() == always ? 0 : 1)
}
if let i = args.firstIndex(of: "--cua") {
    let on = i + 1 < args.count && args[i + 1].lowercased() == "on"
    print(setComputerUse(on))
    exit(computerUseRunning() == on ? 0 : 1)
}

// Diagnose: Zustand + Icon-Auflösung melden (Fehlersuche "Symbol unsichtbar").
if args.contains("--selftest") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let h = health()
    print("Zustand:        \(h.text)")
    print("Listener:       \(h.processAlive ? "läuft" : "aus")\(h.pid.map { " (PID \($0))" } ?? "")")
    print("Aufnahmen:      \(h.captures)")
    print("Wecker:         \(h.wakeWord)\(wakeExpected ? " (erwartet)" : " (nicht erwartet)")")
    print("Weckwort zuletzt:\(h.lastWake.map { " " + relative($0) } ?? " nie")\(h.wakeStale ? "  ⚠︎" : "")")
    if let note = h.note { print("Hinweis:        \(note)") }
    print("Repo:           \(repoPath)")
    let iconPath = Bundle.main.url(forResource: "icon", withExtension: "png")
    print("Bundle-Icon:    \(iconPath?.lastPathComponent ?? "FEHLT (Rückfall auf SF-Symbol)")")
    if let url = iconPath, let img = NSImage(contentsOf: url) { print("Icon-Größe:     \(img.size)") }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "probe")
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        print("StatusItem:     isVisible=\(item.isVisible) length=\(item.length)")
        exit(h.isOn ? 0 : 1)
    }
    app.run()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
