import AppKit
import Foundation
import Network
import Observation

nonisolated enum Screen: String, Codable, CaseIterable {
    case phone, sharp, tablet
    /// Sempre in verticale: l'orizzontale è una rotazione di Android.
    var size: (width: Int, height: Int, density: Int) {
        switch self {
        case .phone: (720, 1480, 320)
        case .sharp: (1080, 2220, 480)
        case .tablet: (1200, 1920, 240)
        }
    }
}

/// Le app di Google che si possono spegnere una per una.
nonisolated enum GoogleApp: String, CaseIterable {
    case services = "Play Services", store = "Play Store", search = "Search and Assistant", chrome = "Chrome", youtube = "YouTube"
    case maps = "Maps", gmail = "Gmail", photos = "Photos", drive = "Drive", calendar = "Calendar"

    var name: String {
        switch self {
        case .search: tr(rawValue, "Ricerca e Assistente")
        case .photos: tr(rawValue, "Foto")
        default: rawValue
        }
    }
    var packages: [String] {
        switch self {
        case .services: ["com.google.android.gms", "com.google.android.gsf"]
        case .store: ["com.android.vending"]
        case .search: ["com.google.android.googlequicksearchbox"]
        case .chrome: ["com.android.chrome"]
        case .youtube: ["com.google.android.youtube", "com.google.android.apps.youtube.music"]
        case .maps: ["com.google.android.apps.maps"]
        case .gmail: ["com.google.android.gm"]
        case .photos: ["com.google.android.apps.photos"]
        case .drive: ["com.google.android.apps.docs"]
        case .calendar: ["com.google.android.calendar"]
        }
    }
}

/// Le impostazioni che valgono dal prossimo avvio.
nonisolated struct Config: Codable, Equatable {
    static let hostGB = Int(ProcessInfo.processInfo.physicalMemory >> 30), hostCores = ProcessInfo.processInfo.activeProcessorCount
    var system = "36", ram = hostGB >= 24 ? 4 : hostGB >= 16 ? 3 : 2, cores = min(4, hostCores), screen = Screen.phone

    @MainActor var android: Android { Store.current.first { $0.id == system } ?? Store.current[0] }

    static func load() -> Config {
        UserDefaults.standard.data(forKey: "config").flatMap { try? JSONDecoder().decode(Config.self, from: $0) } ?? Config()
    }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "config") }
}

nonisolated enum Port {
    // Fuori dall'intervallo 5555-5585 che ogni altro adb scansiona da solo.
    static let console: UInt16 = 5600, adb: UInt16 = 5601, server: UInt16 = 5637, proxy: UInt16 = 5638, dns: UInt16 = 53, modem: UInt16 = 5639
}

struct CageError: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}

/// Scelta dei file utili dentro un xapk/apks/apkm.
nonisolated enum Bundled {
    static func pick(_ entries: [String]) -> (apks: [String], obbs: [String], only32bit: Bool) {
        var apks = entries.filter { $0.lowercased().hasSuffix(".apk") }
        // bundletool mette sia splits/ sia standalones/: sono alternativi.
        if apks.contains(where: { $0.hasPrefix("splits/") }) { apks = apks.filter { $0.hasPrefix("splits/") } }
        func cpu(_ e: String) -> String? {
            let name = ("/" + e.lowercased()).components(separatedBy: "/").last!.dropLast(4).replacing("-", with: "_")
            return ["arm64_v8a", "armeabi_v7a", "armeabi", "x86_64", "x86", "mips64", "mips"].first { name.hasSuffix("." + $0) || name.hasSuffix("_" + $0) || name == $0 }
        }
        let parts = apks.compactMap(cpu)
        let only32 = !parts.isEmpty && !parts.contains("arm64_v8a")
        return (apks.filter { cpu($0) == nil || cpu($0) == "arm64_v8a" }, entries.filter { obbPackage($0) != nil }, only32)
    }

    /// `main.12.com.esempio.gioco.obb` → `com.esempio.gioco`. Il nome finisce in un comando di shell: solo caratteri innocui.
    static func obbPackage(_ entry: String) -> String? {
        entry.components(separatedBy: "/").last!.wholeMatch(of: /(?:main|patch)\.\d+\.([A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)+)\.obb/).map { String($0.1) }
    }

    /// unzip interpreta i nomi come modelli: si annullano i caratteri speciali.
    static func literal(_ e: String) -> String { e.replacing(/[\\*?\[\]]/) { "\\" + $0.0 } }

    static func selfCheck() {
        let a = pick(["manifest.json", "icon.png", "com.a.b.apk", "config.arm64_v8a.apk", "config.armeabi_v7a.apk", "config.it.apk", "Android/obb/com.a.b/main.3.com.a.b.obb"])
        precondition(a.apks == ["com.a.b.apk", "config.arm64_v8a.apk", "config.it.apk"] && a.obbs.count == 1 && !a.only32bit)
        precondition(pick(["base.apk", "config.armeabi_v7a.apk"]).only32bit)
        precondition(pick(["splits/base-master.apk", "splits/base-arm64_v8a.apk", "splits/base-x86.apk", "standalones/standalone-x86.apk"]).apks == ["splits/base-master.apk", "splits/base-arm64_v8a.apk"])
        precondition(obbPackage("x/main.3.com.a.b.obb") == "com.a.b" && obbPackage("main.3.com.a;reboot.obb") == nil && obbPackage("main.3.../..obb") == nil)
        precondition(literal("a[1]*.apk") == "a\\[1\\]\\*.apk")
    }
}

/// Ciclo di vita della VM. Ogni processo figlio passa da `sandbox-exec` con gabbia.sb.
@Observable final class Cage {
    enum Phase { case off, booting, on, stopping }

    /// Percorso reale, senza collegamenti: è quello che la sandbox confronta.
    nonisolated static let root: URL = {
        let base = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        guard let real = realpath(base.path, nil) else { return base.appending(path: "Gabbia") }
        defer { free(real) }
        return URL(filePath: String(cString: real), directoryHint: .isDirectory).appending(path: "Gabbia")
    }()
    nonisolated static let sdk = root.appending(path: "sdk"), run = root.appending(path: "run")

    private(set) var phase = Phase.off
    private(set) var internet = false
    private(set) var busy: String?
    private(set) var traffic: [String] = []
    var message: String?

    @ObservationIgnored private var emulator: Process?
    @ObservationIgnored private var console: NWConnection?
    @ObservationIgnored private var keys: [Key] = []
    @ObservationIgnored private var typing: Task<Void, Never>?
    @ObservationIgnored private var proxy: Proxy?

    var config = Config.load() { didSet { config.save() } }
    /// Con cosa è partita la VM accesa.
    private(set) var running = Config()
    var needsRestart: Bool { (phase == .on || phase == .booting) && running != config }

    /// Indietro, Home e Recenti sotto lo schermo, solo mentre Android usa i gesti: altrimenti ha già i suoi.
    var navButtons = UserDefaults.standard.object(forKey: "navButtons") as? Bool ?? true {
        didSet { UserDefaults.standard.set(navButtons, forKey: "navButtons") }
    }
    private var gestures = false
    var showsNavigation: Bool { phase == .on && navButtons && gestures }

    /// App di Google spente. Vale per tutte le versioni e subito, anche ad Android acceso.
    private(set) var googleOff = Set((UserDefaults.standard.stringArray(forKey: "googleOff") ?? []).compactMap(GoogleApp.init)) {
        didSet { UserDefaults.standard.set(googleOff.map(\.rawValue), forKey: "googleOff") }
    }
    @ObservationIgnored private var applyingGoogle = false

    /// Tetto di banda in byte/s per tutto Android; 0 = nessuno.
    var speed = UserDefaults.standard.object(forKey: "speed") as? Double ?? 400_000 {
        didSet { UserDefaults.standard.set(speed, forKey: "speed"); proxy?.limit(speed) }
    }
    /// Rotazione attuale di Android in quarti di giro, letta da Android stesso.
    private(set) var rotation = 0
    var landscape: Bool { !rotation.isMultiple(of: 2) }
    @ObservationIgnored private var wantsLandscape = false
    /// Vero per un attimo dopo un'installazione riuscita.
    private(set) var done = false

    // MARK: Avvio e spegnimento

    func start() async {
        guard phase == .off, config.android.isInstalled else { return }
        Self.killAll()  // prima di mostrare la finestra, che altrimenti si aggancia allo schermo dell'avvio precedente
        phase = .booting
        running = config
        images = running.android.elsewhere.flatMap { realpath($0.path, nil) }.map { defer { free($0) }; return String(cString: $0) } ?? Self.sdk.path
        rotation = 0; wantsLandscape = false; diskGone = false
        do {
            try await Engine.install()  // di norma già presente
            let token = try prepareDisk()
            // Il filtro parte prima della VM e nasce chiuso: se manca, la VM resta senza rete, mai senza filtro.
            let filter = Proxy { [weak self] e in Task { @MainActor in self?.note(e) } }
            filter.limit(speed)
            do { try filter.start(port: Port.proxy, dnsPort: Port.dns); proxy = filter } catch { message = tr("Internet not available: \(error.localizedDescription)", "Internet non disponibile: \(error.localizedDescription)") }
            // Le versioni con Google Play accettano solo questa chiave, che l'emulatore legge all'avvio: deve esistere già.
            let key = Self.run.appending(path: "home/.android/adbkey").path
            if !FileManager.default.fileExists(atPath: key) { try await adb("keygen", key, device: false) }
            _ = try spawn("adb", Self.sdk.appending(path: "platform-tools/adb"), ["server", "nodaemon"])
            let p = try spawn("emulator", Self.sdk.appending(path: "emulator/emulator"), [
                "-avd", running.android.avd, "-ports", "\(Port.console),\(Port.adb)",
                "-no-window", "-share-vid", "-gpu", "host", "-no-snapshot", "-no-boot-anim", "-no-metrics", "-modem-simulator-port", "\(Port.modem)",
                "-camera-back", "none", "-camera-front", "none", "-crash-report-mode", "never",
                "-http-proxy", "http://127.0.0.1:\(Port.proxy)", "-dns-server", "127.0.0.1",
                "-feature", "-Uwb,-NetsimWebUi,-NetsimCliUi,-WiFiPacketStream",
            ])
            emulator = p
            p.terminationHandler = { [weak self] _ in Task { @MainActor in self?.emulatorDied(p) } }

            let deadline = Date.now.addingTimeInterval(240)
            while true {
                try await Task.sleep(for: .seconds(1))
                guard phase == .booting, p.isRunning else { return }
                guard .now < deadline else { throw CageError(tr("Android did not start in time.", "Android non si è avviato in tempo.")) }
                if console == nil { connectConsole(token) }
                _ = try? await adb("connect", "127.0.0.1:\(Port.adb)", device: false)
                if (try? await adb("shell", "getprop sys.boot_completed")) == "1" { break }
            }
            // Il controllo "captive portal" segnerebbe il Wi-Fi come rotto quando Internet è chiuso.
            // Appena avviato, Android può uccidere questi comandi: si riprova, e senza di essi si parte lo stesso.
            for _ in 0..<3 {
                if (try? await adb("shell", "settings put global captive_portal_mode 0 && settings put global verifier_verify_adb_installs 0")) != nil { break }
                try await Task.sleep(for: .seconds(2))
            }
            _ = try? await adb("shell", "svc power stayon true; svc wifi enable; svc bluetooth disable")
            guard phase == .booting else { return }
            phase = .on
            await applyRotation()
            try followRotation()
            await applyGoogle()  // prima che Internet si apra
            if proxy != nil { await setInternet(true) }
        } catch {
            message = error.localizedDescription
            await stop()
        }
    }

    func stop() async {
        guard phase == .on || phase == .booting else { return }
        let wasOn = phase == .on
        phase = .stopping
        internet = false
        proxy?.stop(); proxy = nil
        if wasOn { _ = try? await adb("shell", "sync") }
        send("kill")
        for _ in 0..<40 where emulator?.isRunning == true { try? await Task.sleep(for: .milliseconds(200)) }
        Self.killAll()
        console?.cancel(); console = nil
        emulator = nil
        phase = .off
    }

    func restart() async { await stop(); await start() }

    /// Butta via il disco del sistema scelto e riparte da zero.
    func reset() async {
        await stop()
        running = config
        guard phase == .off else { return }
        do {
            for dir in ["avd/\(running.android.avd).avd", "inbox", "tmp"] {
                let u = Self.run.appending(path: dir)
                if FileManager.default.fileExists(atPath: u.path) { try FileManager.default.removeItem(at: u) }
            }
        } catch { message = error.localizedDescription; return }
        await start()
    }

    /// La cartella vera dell'immagine in uso: la sola, fuori da quella di Gabbia, che l'emulatore può leggere.
    @ObservationIgnored private var images = Cage.sdk.path
    @ObservationIgnored private var diskGone = false

    /// Il disco con l'immagine in uso se ne va: espulso (Android si spegne bene) o già staccato.
    private func volumeLeaving(_ path: String?, gone: Bool) {
        guard let path, path != "/", images.hasPrefix(path + "/"), phase == .booting || phase == .on else { return }
        if gone { diskGone = true; Self.killAll() } else {  // il resto lo fa emulatorDied
            message = tr("Android was turned off because its disk is being ejected. If macOS says the disk is in use, eject it again.", "Android è stato spento perché stai espellendo il suo disco. Se macOS dice che il disco è in uso, espellilo di nuovo.")
            Task { await stop() }
        }
    }

    func watchVolumes() {
        for (n, gone) in [(NSWorkspace.willUnmountNotification, false), (NSWorkspace.didUnmountNotification, true)] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] e in
                let path = (e.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL)?.path
                MainActor.assumeIsolated { self?.volumeLeaving(path, gone: gone) }
            }
        }
    }

    private func emulatorDied(_ p: Process) {
        guard p === emulator, phase == .booting || phase == .on else { return }
        message = diskGone || !running.android.isInstalled ? tr("The disk with this Android was disconnected. Your apps are safe on the Mac: reconnect it and start again.", "Il disco con questo Android è stato scollegato. Le tue app sono al sicuro sul Mac: ricollegalo e riavvia.") : tr("The virtual machine closed (code \(p.terminationStatus)). Details in \(Self.run.path)/emulator.log", "La macchina virtuale si è chiusa (codice \(p.terminationStatus)). Dettagli in \(Self.run.path)/emulator.log")
        Task { await stop() }
    }

    /// Termina tutto ciò che gira dal nostro SDK, anche se rimasto da un crash precedente.
    nonisolated static func killAll() {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/pkill")
        p.arguments = ["-9", "-U", "\(getuid())", "-f", "Gabbia/sdk/(emulator|platform-tools)/"]
        try? p.run()
        p.waitUntilExit()
        shm_unlink("videmulator\(Port.console)")
    }

    // MARK: APK

    func install(_ files: [URL]) async {
        guard phase == .on, busy == nil else { return }
        var report: [String] = []
        defer {
            busy = nil
            if report.isEmpty { done = true; Task { try? await Task.sleep(for: .seconds(1.5)); done = false } } else { message = report.joined(separator: "\n") }
        }
        for file in files {
            busy = "Installo \(file.lastPathComponent)…"
            do {
                try await installPackage(file)
            } catch {
                report.append("\(file.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    /// APK singolo oppure xapk/apks/apkm: zip con più APK (base + parti) ed eventuali dati OBB dei giochi.
    func installPackage(_ file: URL) async throws {
        let fm = FileManager.default, dir = Self.run.appending(path: "inbox/\(UUID().uuidString)"), unzip = URL(filePath: "/usr/bin/unzip")
        defer { try? fm.removeItem(at: dir) }
        try fm.createDirectory(at: dir.appending(path: "x"), withIntermediateDirectories: true)
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let copy = dir.appending(path: "app.apk")
        try fm.copyItem(at: file, to: copy)

        // Conta il contenuto, non l'estensione. Un APK malformato apposta può far fallire unzip: si lascia giudicare ad Android.
        let entries = ((try? await output(of: "unzip", unzip, ["-Z1", copy.path])) ?? "").components(separatedBy: "\n")
        let pick = Bundled.pick(entries)
        var apks = [copy]
        if !entries.contains("AndroidManifest.xml"), !pick.apks.isEmpty {
            if pick.only32bit { throw CageError(Self.wrongCPU) }
            apks = []
            for (i, e) in (pick.apks + pick.obbs).enumerated() {
                let out = dir.appending(path: "x/\(i)")
                try fm.createDirectory(at: out, withIntermediateDirectories: true)
                _ = try await output(of: "unzip", unzip, ["-joq", copy.path, Bundled.literal(e), "-d", out.path])
                if i < pick.apks.count { apks += try fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil) }
            }
        } else if file.pathExtension.lowercased() != "apk" {
            throw CageError(tr("contains no APK (incomplete or damaged file?).", "non contiene nessun APK (file incompleto o corrotto?)."))
        }
        do {
            let out = try await adb([apks.count > 1 ? "install-multiple" : "install", "-r", "-t", "-d"] + apks.map(\.path))
            // Fino ad Android 6 adb dice "riuscito" anche quando pm risponde Failure.
            if let r = out.range(of: "Failure") { throw CageError(String(out[r.lowerBound...])) }
        } catch {
            let e = error.localizedDescription
            throw e.contains("NO_MATCHING_ABIS") ? CageError(Self.wrongCPU) : e.contains("OLDER_SDK") ? CageError(tr("needs a newer Android: pick another one in the settings.", "richiede un Android più recente: scegline un altro nelle impostazioni.")) : error
        }
        for (i, e) in pick.obbs.enumerated() where apks != [copy] {
            guard let package = Bundled.obbPackage(e) else { continue }
            let local = try fm.contentsOfDirectory(at: dir.appending(path: "x/\(pick.apks.count + i)"), includingPropertiesForKeys: nil)
            try await adb("shell", "mkdir -p /sdcard/Android/obb/\(package)")
            try await adb(["push"] + local.map(\.path) + ["/sdcard/Android/obb/\(package)/"])
        }
    }

    private static var wrongCPU: String { tr("is the 32-bit (or x86) variant, which Apple chips cannot run. Download the “arm64-v8a” one from the same site.", "è la variante a 32 bit (o x86), che i chip Apple non eseguono. Scarica quella «arm64-v8a» dallo stesso sito.") }

    // MARK: App di Google

    /// Il Play Store non funziona senza Play Services: si accendono e si spengono insieme quando serve.
    func setGoogle(_ app: GoogleApp, _ on: Bool) {
        if on { googleOff.remove(app); if app == .store { googleOff.remove(.services) } }
        else { googleOff.insert(app); if app == .services { googleOff.insert(.store) } }
        Task { await applyGoogle() }
    }

    /// Spegne o riaccende solo ciò che è diverso dalla scelta. Le app fanno parte del sistema: si disattivano, non si cancellano.
    private func applyGoogle() async {
        guard phase == .on, running.android.google, !applyingGoogle else { return }
        applyingGoogle = true
        defer { applyingGoogle = false }
        var off: Set<GoogleApp>
        repeat {
            off = googleOff
            func list(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isNewline).map { String($0.replacing("package:", with: "")) }) }
            guard let all = try? await adb("shell", "pm list packages"), let disabled = try? await adb("shell", "pm list packages -d") else { return }
            let present = list(all), nowOff = list(disabled)
            var cmds: [String] = []
            for app in GoogleApp.allCases { for p in app.packages where present.contains(p) && nowOff.contains(p) != off.contains(app) {
                cmds.append(off.contains(app) ? "pm disable-user --user 0 \(p)" : "pm enable \(p)")
            } }
            if !cmds.isEmpty { _ = try? await adb("shell", cmds.joined(separator: "; ")) }
        } while off != googleOff
    }

    // MARK: Rotazione

    /// Ruota Android, non l'immagine; la finestra segue da sola. `fixed-to-user-rotation` obbliga anche le app solo verticali (da Android 11).
    func rotate() async {
        guard phase == .on else { return }
        wantsLandscape = !(landscape || wantsLandscape)
        await applyRotation()
    }

    private func applyRotation() async {
        let fixed = wantsLandscape ? "enabled" : "disabled"
        _ = try? await adb("shell", """
            settings put system accelerometer_rotation 0; settings put system user_rotation \(wantsLandscape ? 1 : 0)
            cmd window fixed-to-user-rotation \(fixed) >/dev/null 2>&1 || cmd window set-fix-to-user-rotation \(fixed) >/dev/null 2>&1; true
            """)
    }

    /// Anche un gioco può girare lo schermo da solo: un unico `adb shell` segnala ogni cambio finché la VM è accesa.
    private func followRotation() throws {
        gestures = false
        let navigation = running.android.hasGestures ? "$(settings get secure navigation_mode)" : ""  // 2 = gesti
        let p = try jailed("adb", Self.sdk.appending(path: "platform-tools/adb"), ["-s", "127.0.0.1:\(Port.adb)", "shell",
            "p=; while sleep 0.7; do r=$(dumpsys display | grep -m 1 mCurrentOrientation= 2>/dev/null); r=\"${r##*=} \(navigation)\"; [ \"$r\" = \"$p\" ] || echo \"$r\"; p=$r; done"])
        let pipe = Pipe()
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        try p.run()
        Task { [weak self] in
            var lines = pipe.fileHandleForReading.bytes.lines.makeAsyncIterator()
            while let line = try? await lines.next() {
                let f = line.split(separator: " ")
                self?.gestures = f.count == 2 && f[1] == "2"
                guard let n = f.first.flatMap({ Int($0) }), (0...3).contains(n) else { continue }  // arriva dalla VM: si controlla
                self?.rotation = n
            }
        }
    }

    // MARK: Internet

    func setInternet(_ on: Bool) async {
        guard on else { proxy?.close(); internet = false; return }  // da qui non passa più nulla, qualunque cosa faccia Android
        guard phase == .on, !internet, let proxy else { return }
        // L'IP pubblico di casa riporta al router: va negato anche lui. Se non lo conosciamo, non si apre.
        // ponytail: letto all'apertura; se l'operatore lo cambia, richiudi e riapri.
        var req = URLRequest(url: URL(string: "https://checkip.amazonaws.com")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("curl", forHTTPHeaderField: "User-Agent")
        guard let (d, _) = try? await URLSession.shared.data(for: req),
              let home = Proxy.ipv4(String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        else { message = tr("Your Mac does not seem to be online, so the internet stays closed in Android. Try again with the globe.", "Il Mac non sembra collegato a Internet: in Android resta chiuso. Riprova con il mappamondo."); return }
        guard phase == .on, proxy === self.proxy else { return }
        proxy.open(forbidden: [home])
        internet = true
    }

    private func note(_ e: String) {
        traffic.append(e)
        if traffic.count > 500 { traffic.removeFirst(100) }
    }

    // MARK: Console dell'emulatore (tocchi e tasti)

    private func send(_ line: String) {
        console?.send(content: Data((line + "\r\n").utf8), completion: .idempotent)
    }

    func pointer(x: Int, y: Int, buttons: Int) { send("event mouse \(x) \(y) 0 \(buttons)") }

    /// Il testo passa dalla console (immediato), i tasti speciali da adb: Android 16 ignora `event send`.
    /// Un'unica coda mantiene l'ordine anche scrivendo veloce.
    enum Key { case text(String), code(Int) }

    func type(_ k: Key) {
        guard phase == .on else { return }
        keys.append(k)
        guard typing == nil else { return }
        typing = Task {
            while !keys.isEmpty {
                var codes: [String] = []
                while case .code(let c)? = keys.first, codes.count < 20 { codes.append("\(c)"); keys.removeFirst() }
                if !codes.isEmpty { _ = try? await adb("shell", "input keyevent " + codes.joined(separator: " ")) }
                else if case .text(let t)? = keys.first { keys.removeFirst(); send("event text " + Self.escape(t)) }
            }
            typing = nil
        }
    }

    /// Codifica per `event text`, che si ferma al primo carattere non ASCII: gli accenti si perdono (à→a), non il testo.
    /// ponytail: per accenti ed emoji c'è la tastiera a schermo; servirebbe un metodo di input nostro dentro Android. Toglie i caratteri di controllo, che diventerebbero altri comandi della console.
    nonisolated static func escape(_ s: String) -> String {
        s.replacing("\r\n", with: "\n").folding(options: .diacriticInsensitive, locale: nil).unicodeScalars.map { c in
            switch c {
            case "\\": "\\\\"
            case "\n", "\r": "\\n"
            case "\t": "\\x09"
            default: (32..<127).contains(c.value) ? String(c) : ""
            }
        }.joined()
    }

    private func connectConsole(_ token: String) {
        let c = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Port.console)!, using: .tcp)
        c.stateUpdateHandler = { [weak self] s in
            Task { @MainActor in
                guard let self, self.console === c else { return }
                switch s {
                case .ready: self.send("auth \(token)")
                case .waiting, .failed: c.cancel(); self.console = nil  // non ancora in ascolto: riprova il ciclo di avvio
                default: break
                }
            }
        }
        Self.drain(c)
        console = c
        c.start(queue: .main)
    }

    private nonisolated static func drain(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, end, err in if !end && err == nil { drain(c) } }
    }

    // MARK: Processi in gabbia

    @discardableResult private func adb(_ args: String..., device: Bool = true) async throws -> String { try await adb(args, device: device) }

    @discardableResult private func adb(_ args: [String], device: Bool = true) async throws -> String {
        try await output(of: "adb", Self.sdk.appending(path: "platform-tools/adb"), (device ? ["-s", "127.0.0.1:\(Port.adb)"] : []) + args)
    }

    private func jailed(_ role: String, _ exe: URL, _ args: [String]) throws -> Process {
        guard let profile = Bundle.main.path(forResource: "gabbia", ofType: "sb") else { throw CageError(tr("The isolation profile is missing.", "Profilo di isolamento mancante.")) }
        let home = Self.run.appending(path: "home").path, p = Process()
        p.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
        p.arguments = ["-D", "ROOT=\(Self.root.path)", "-D", "ROLE=\(role)", "-D", "IMAGES=\(images)", "-f", profile, exe.path] + args
        p.currentDirectoryURL = Self.run
        p.standardInput = FileHandle.nullDevice
        p.environment = [
            "HOME": home, "TMPDIR": Self.run.appending(path: "tmp").path, "PATH": "/usr/bin:/bin", "LANG": "C",
            "ANDROID_SDK_ROOT": Self.sdk.path, "ANDROID_HOME": Self.sdk.path, "ANDROID_USER_HOME": home + "/.android",
            "ANDROID_EMULATOR_HOME": home + "/.android", "ANDROID_AVD_HOME": Self.run.appending(path: "avd").path,
            "ANDROID_ADB_SERVER_PORT": "\(Port.server)", "ADB_MDNS": "0", "ADB_USB": "0",
        ]
        return p
    }

    private func spawn(_ role: String, _ exe: URL, _ args: [String]) throws -> Process {
        let log = Self.run.appending(path: "\(role).log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let h = try FileHandle(forWritingTo: log), p = try jailed(role, exe, args)
        p.standardOutput = h; p.standardError = h
        try p.run()
        return p
    }

    private func output(of role: String, _ exe: URL, _ args: [String]) async throws -> String {
        let p = try jailed(role, exe, args)
        return try await Self.collect(p)
    }

    @concurrent private nonisolated static func collect(_ p: sending Process) async throws -> String {
        let pipe = Pipe()
        p.standardOutput = pipe; p.standardError = pipe
        try p.run()
        let out = String(decoding: try pipe.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CageError(out.components(separatedBy: "\n").last ?? tr("error \(p.terminationStatus)", "errore \(p.terminationStatus)")) }
        return out
    }

    // MARK: Disco

    /// Crea le cartelle e la configurazione del telefono; restituisce il token della console.
    private func prepareDisk() throws -> String {
        let avd = Self.run.appending(path: "avd/\(running.android.avd).avd"), fm = FileManager.default
        for d in [avd, Self.run.appending(path: "home/.android"), Self.run.appending(path: "tmp")] {
            try fm.createDirectory(at: d, withIntermediateDirectories: true)
        }
        try "avd.ini.encoding=UTF-8\npath=\(avd.path)\ntarget=android-\(running.android.level)\n".write(to: Self.run.appending(path: "avd/\(running.android.avd).ini"), atomically: true, encoding: .utf8)
        try """
        avd.ini.encoding=UTF-8
        AvdId=\(running.android.avd)
        abi.type=arm64-v8a
        hw.cpu.arch=arm64
        hw.cpu.ncore=\(running.cores)
        hw.ramSize=\(running.ram * 1024)
        image.sysdir.1=\(running.android.images)
        tag.id=\(running.android.tag)
        target=android-\(running.android.level)
        disk.dataPartition.size=6G
        hw.lcd.width=\(running.screen.size.width)
        hw.lcd.height=\(running.screen.size.height)
        hw.lcd.density=\(running.screen.size.density)
        hw.keyboard=yes
        hw.mainKeys=no
        hw.gpu.enabled=yes
        hw.gpu.mode=host
        hw.audioInput=no
        hw.camera.back=none
        hw.camera.front=none
        hw.gps=no
        hw.sdCard=no
        fastboot.forceColdBoot=yes
        PlayStore.enabled=\(running.android.hasStore ? "yes" : "no")

        """.write(to: avd.appending(path: "config.ini"), atomically: true, encoding: .utf8)
        let token = UUID().uuidString.replacing("-", with: "")
        try token.write(to: Self.run.appending(path: "home/.emulator_console_auth_token"), atomically: true, encoding: .utf8)
        return token
    }
}
