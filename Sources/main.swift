import AppKit

// MARK: - Textzeilen

func describeWindow(_ label: String, _ w: UsageWindow?, now: Date) -> String {
    let name = label.padding(toLength: 12, withPad: " ", startingAt: 0)
    guard let w = w else { return name + "0%    kein aktives Fenster" }
    guard let resets = w.resetsAt else { return name + percentText(w) }
    let pct = percentText(w).padding(toLength: 6, withPad: " ", startingAt: 0)
    let when = formatReset(resets, now: now, timeZone: TimeZone.current)
    let left = formatRemaining(until: resets, now: now)
    return "\(name)\(pct)Reset \(when) (in \(left))"
}

func describeSnapshot(_ snap: UsageSnapshot, now: Date) -> String {
    return describeWindow("5h-Limit", snap.fiveHour, now: now) + "  |  " +
        describeWindow("Wochenlimit", snap.sevenDay, now: now)
}

// MARK: - Kommandozeile: --once

func runOnce() {
    let accounts = loadAccounts()
    let group = DispatchGroup()
    let lock = NSLock()
    var lines = [String](repeating: "", count: accounts.count)
    for (i, account) in accounts.enumerated() {
        group.enter()
        fetchUsage(for: account) { result in
            var text: String
            switch result {
            case .success(let snap):
                text = describeSnapshot(snap, now: Date())
            case .failure(let e):
                text = errorText(e)
                if case .noCredentials(let service) = e {
                    text += "\n    gesucht: \(service)"
                    text += "\n    im Schlüsselbund vorhanden: \(listClaudeKeychainServices())"
                }
            }
            lock.lock()
            lines[i] = "\(account.name): \(text)"
            lock.unlock()
            group.leave()
        }
    }
    group.wait()
    for line in lines {
        print(line)
    }
}

// MARK: - Menüleisten-App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let accounts = loadAccounts()
    private let layout = loadLayout()
    private var statusItem: NSStatusItem!
    private var results: [Result<UsageSnapshot, FetchError>?] = []
    private var lastUpdate: Date?
    private var lastSuccess: [Date?] = []
    private var staleReason: [FetchError?] = []
    private let pollInterval = loadPollInterval()
    private var nextFetchAt = Date.distantPast
    private var backoffUntil = Date.distantPast
    private var inFlight = false
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        results = [Result<UsageSnapshot, FetchError>?](repeating: nil, count: accounts.count)
        lastSuccess = [Date?](repeating: nil, count: accounts.count)
        staleReason = [FetchError?](repeating: nil, count: accounts.count)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.toolTip = "Claude-Code-Limits"
        updateUI()
        refresh()

        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                self?.refresh()
            }
        }
    }

    /// Läuft jede Minute: zeichnet neu (Restzeit) und ruft nur ab, wenn der Takt es verlangt.
    private func tick() {
        if Date() >= nextFetchAt {
            refresh()
        } else {
            updateUI()
        }
    }

    @objc func refresh() {
        if inFlight { return }
        if Date() < backoffUntil {
            updateUI()
            return
        }
        inFlight = true
        nextFetchAt = Date().addingTimeInterval(pollInterval)
        var wait: TimeInterval = 0
        let group = DispatchGroup()
        for (i, account) in accounts.enumerated() {
            group.enter()
            fetchUsage(for: account) { [weak self] result in
                DispatchQueue.main.async {
                    if let self = self {
                        switch result {
                        case .success:
                            self.results[i] = result
                            self.lastSuccess[i] = Date()
                            self.staleReason[i] = nil
                        case .failure(let e):
                            if case .rateLimited(let secs) = e {
                                wait = max(wait, secs)
                            }
                            if case .some(.success) = self.results[i], isTransient(e) {
                                self.staleReason[i] = e
                            } else {
                                self.results[i] = result
                                self.staleReason[i] = nil
                            }
                        }
                    }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.inFlight = false
            self.lastUpdate = Date()
            if wait > 0 {
                self.backoffUntil = Date().addingTimeInterval(wait)
            }
            self.updateUI()
        }
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    private func updateUI() {
        let now = Date()
        var state = BarState.loading
        var five: UsageWindow? = nil
        var seven: UsageWindow? = nil
        if let first = results.first, let res = first {
            switch res {
            case .success(let snap):
                state = .ok
                five = snap.fiveHour
                seven = snap.sevenDay
            case .failure:
                state = .error
            }
        }
        statusItem.button?.image = renderStatusImage(five: five, seven: seven, now: now, state: state, layout: layout)
        statusItem.menu = buildMenu(now: now)
    }

    private func addLine(_ menu: NSMenu, _ text: String, bold: Bool = false) {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        let font = bold ? NSFont.boldSystemFont(ofSize: 13)
                        : NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        item.attributedTitle = NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        item.isEnabled = false
        menu.addItem(item)
    }

    private func clock(_ date: Date?) -> String {
        guard let date = date else { return "–" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    private func buildMenu(now: Date) -> NSMenu {
        let menu = NSMenu()
        for (i, account) in accounts.enumerated() {
            if i > 0 { menu.addItem(NSMenuItem.separator()) }
            addLine(menu, account.name, bold: true)
            switch results[i] {
            case .none:
                addLine(menu, "lädt …")
            case .some(.success(let snap)):
                addLine(menu, describeWindow("5h-Limit", snap.fiveHour, now: now))
                addLine(menu, describeWindow("Wochenlimit", snap.sevenDay, now: now))
                if let reason = staleReason[i] {
                    addLine(menu, "Stand \(clock(lastSuccess[i])): \(errorText(reason))")
                }
            case .some(.failure(let e)):
                addLine(menu, errorText(e))
            }
        }
        menu.addItem(NSMenuItem.separator())

        var stamp = "–"
        if let t = lastUpdate {
            let f = DateFormatter()
            f.locale = Locale(identifier: "de_DE")
            f.dateFormat = "HH:mm"
            stamp = f.string(from: t)
        }
        addLine(menu, "Aktualisiert: \(stamp)")

        let refreshItem = NSMenuItem(title: "Jetzt aktualisieren", action: #selector(refresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)
        let quitItem = NSMenuItem(title: "Beenden", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        return menu
    }
}

// MARK: - Start

if CommandLine.arguments.contains("--once") {
    runOnce()
    exit(0)
}

let application = NSApplication.shared
let appDelegate = AppDelegate()
application.delegate = appDelegate
application.setActivationPolicy(.accessory)
application.run()
