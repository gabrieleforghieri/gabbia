import AppKit
import CryptoKit
import Foundation
import Observation

/// Un sistema scaricabile. Ogni variante ha il suo disco: passare da una all'altra non cancella nulla.
nonisolated struct Android: Identifiable, Hashable, Codable {
    let api: String, google: Bool, zip: String, sha1: String, bytes: Int64

    /// Uguale per tutte le revisioni della stessa versione: "36", "36g".
    var id: String { "\(level)\(google ? "g" : "")" }
    var level: Int { Int(api.prefix { $0 != "." }) ?? 0 }
    var name: String {
        switch level {
        case 21: "5"; case 22: "5.1"; case 23: "6"; case 24: "7"; case 25: "7.1"; case 26: "8"; case 27: "8.1"
        case 28...31: "\(level - 19)"; case 32: "12L"; default: "\(level - 20)"
        }
    }
    var avd: String { "gabbia\(id)" }
    /// Prima di Android 9 Google pubblica i suoi servizi ma non il Play Store.
    var hasStore: Bool { google && level >= 28 }
    /// I gesti al posto dei pulsanti esistono da Android 10.
    var hasGestures: Bool { level >= 29 }
    var tag: String { hasStore ? "google_apis_playstore" : google ? "google_apis" : "default" }
    var folder: String { "system-images/android-\(level)/\(tag)/" }
    var images: String { folder + "arm64-v8a/" }
    var url: URL { URL(string: "https://dl.google.com/android/repository/sys-img/\(google ? tag : "android")/\(zip)")! }
    var size: String { bytes < 1_000_000_000 ? "\(bytes / 1_000_000) MB" : (Double(bytes) / 1e9).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: Language.current.rawValue))) + " GB" }

    /// La cartella dell'immagine oppure, se sta altrove, un collegamento: l'emulatore la trova sempre qui.
    var place: URL { Cage.sdk.appending(path: folder + "arm64-v8a", directoryHint: .notDirectory) }
    /// Dove sta davvero l'immagine, se non è sul posto.
    var elsewhere: URL? { (try? FileManager.default.destinationOfSymbolicLink(atPath: place.path)).map { URL(filePath: $0, directoryHint: .notDirectory) } }
    var isInstalled: Bool { FileManager.default.fileExists(atPath: Cage.sdk.appending(path: images + "system.img").path) }
    /// Scaricata su un disco che ora non è collegato.
    var isMissing: Bool { !isInstalled && elsewhere != nil }
    var missingMessage: String {
        let disk = elsewhere.map(Shelf.disk) ?? ""
        return tr("Android \(name) is on “\(disk)”, which is not connected. Connect it, or delete this version and download it again.",
                  "Android \(name) è su “\(disk)”, che non è collegato. Collegalo, oppure elimina questa versione e riscaricala.")
    }
    /// SHA-1 della revisione installata, per accorgersi quando Google ne pubblica una nuova.
    var stamp: URL { Cage.sdk.appending(path: images + "gabbia.sha1") }
    var isCurrent: Bool { (try? String(contentsOf: stamp, encoding: .utf8)) == sha1 }
}

/// Le versioni stabili che Google pubblica per chip Apple, sempre all'ultima revisione.
nonisolated enum Catalog {
    /// Senza rete si parte da qui (28/12/2026).
    static let builtIn = [
        Android(api: "37.2", google: false, zip: "arm64-v8a-37.2_r08.zip", sha1: "77e34139ed10c0ba5e562a71785e1f4b3fecdcac", bytes: 1_079_101_570),
        Android(api: "37.2", google: true, zip: "arm64-v8a-37.2_r08.zip", sha1: "b8a193f175c25f0bd2041380a23999ca66c182b5", bytes: 2_326_003_186),
        Android(api: "36", google: false, zip: "arm64-v8a-36_r02.zip", sha1: "62ad6714df790f89c8a8ad32552ffe20bb16fe87", bytes: 810_736_863),
        Android(api: "36.1", google: true, zip: "arm64-v8a-36.1_r04.zip", sha1: "193d86bad80d9ff79fe4272304f3193e7c097e1e", bytes: 1_958_370_801),
        Android(api: "35", google: false, zip: "arm64-v8a-35_r02.zip", sha1: "2026a06409db630b56711afdbffb457c1dbaed49", bytes: 769_099_654),
        Android(api: "35", google: true, zip: "arm64-v8a-35_r09.zip", sha1: "b01416bc0bca12a85295dad179f9b8a1cae3d1e6", bytes: 1_789_211_399),
        Android(api: "34", google: false, zip: "arm64-v8a-34_r04.zip", sha1: "d9f2011131919abe952814e041f16f317242c3fa", bytes: 705_115_396),
        Android(api: "34", google: true, zip: "arm64-v8a-34_r14.zip", sha1: "c307c3301dc52635ebc78b943c39b3c377856ebc", bytes: 1_548_905_381),
        Android(api: "33", google: false, zip: "arm64-v8a-33_r02.zip", sha1: "69883e92b77f8705af135ee86e1d87589f8f113e", bytes: 672_331_372),
        Android(api: "33", google: true, zip: "arm64-v8a-33_r09.zip", sha1: "97b81c9eb787667e53d5ae9de428284e4f230259", bytes: 1_713_468_508),
        Android(api: "32", google: false, zip: "arm64-v8a-32_r02.zip", sha1: "c57d92a4131590b2a3b62f2a728766aa6bbec57f", bytes: 643_262_633),
        Android(api: "32", google: true, zip: "arm64-v8a-32_r04-darwin.zip", sha1: "0a2cda9c5ee861f924170f07f272652732372f73", bytes: 1_528_883_651),
        Android(api: "31", google: false, zip: "arm64-v8a-31_r03.zip", sha1: "1052df2d0afc8fe57138db19d5ebd82d10c607da", bytes: 635_481_190),
        Android(api: "31", google: true, zip: "arm64-v8a-31_r09-darwin.zip", sha1: "8a1fa9a050a3894fb65c785d6b536e182be30e7f", bytes: 1_468_377_491),
        Android(api: "30", google: false, zip: "arm64-v8a-30_r02.zip", sha1: "e96298145a5e0bfd6da4816f51b06c520d8dba72", bytes: 548_363_615),
        Android(api: "30", google: true, zip: "arm64-v8a-30_r10-darwin.zip", sha1: "7208c0b72b51adb561595e62891763d7322964a0", bytes: 1_308_440_072),
        Android(api: "29", google: false, zip: "arm64-v8a-29_r08.zip", sha1: "fa0d67d7430fcc84b2fe2508ea81e92ac644e264", bytes: 498_049_256),
        Android(api: "29", google: true, zip: "arm64-v8a-29_r09.zip", sha1: "4827a12df810087c899f522abe227f250a101548", bytes: 1_167_440_660),
        Android(api: "28", google: false, zip: "arm64-v8a-28_r02.zip", sha1: "e209114dd0dfc2f4e0d328f5fd7367fec39ee1bd", bytes: 426_760_297),
        Android(api: "28", google: true, zip: "arm64-v8a-28_r02.zip", sha1: "205a4720befd41be99fcdfb2550fa1680e9a2e18", bytes: 836_861_962),
        Android(api: "27", google: false, zip: "arm64-v8a-27_r02.zip", sha1: "e014473ac510cc9d8e9b412826332923277fa827", bytes: 332_173_536),
        Android(api: "27", google: true, zip: "arm64-v8a-27_r03.zip", sha1: "54dd140e1dd2db0fb7879beecf1068bf476ad171", bytes: 730_732_271),
        Android(api: "26", google: false, zip: "arm64-v8a-26_r02.zip", sha1: "12353141d08dd302fbebc03872f0e1ca7357c55f", bytes: 330_014_927),
        Android(api: "26", google: true, zip: "arm64-v8a-26_r03.zip", sha1: "7a9764f1856119c4ceb311f6c76ff975a4c1e65d", bytes: 733_331_565),
        Android(api: "25", google: false, zip: "arm64-v8a-25_r02.zip", sha1: "b39d359623323a1b4906c071dec396040016ea73", bytes: 308_416_103),
        Android(api: "25", google: true, zip: "arm64-v8a-25_r20.zip", sha1: "23162a2123e9e5cd5a7e930f8ca867676e83c0df", bytes: 740_445_031),
        Android(api: "24", google: false, zip: "arm64-v8a-24_r09.zip", sha1: "e88ebdf4533efa0370603ee4ab0e7834e0cc364f", bytes: 305_854_153),
        Android(api: "24", google: true, zip: "arm64-v8a-24_r29.zip", sha1: "d264adca13330b5e50665ab44726e4fecc1ddd1f", bytes: 709_604_485),
        Android(api: "23", google: false, zip: "arm64-v8a-23_r07.zip", sha1: "ac18f3bd717e02804eee585e029f5dbc1a2616bf", bytes: 253_807_785),
        Android(api: "23", google: true, zip: "arm64-v8a-23_r33.zip", sha1: "2d1ae21b1978e202917b7c6a5f49ab8bc87c6417", bytes: 493_891_214),
        Android(api: "22", google: false, zip: "arm64-v8a-22_r02.zip", sha1: "703e27a9a4fb7a6e763cb7d713b89e5249a8fc99", bytes: 219_124_634),
        Android(api: "22", google: true, zip: "arm64-v8a-22_r26.zip", sha1: "fd62e99e278f337fd58cadd37bf4f4c1998c8297", bytes: 382_307_460),
        Android(api: "21", google: false, zip: "arm64-v8a-21_r04.zip", sha1: "c4375f1b4b4cd21a8617660e25f621cedcbd8332", bytes: 211_426_314),
        Android(api: "21", google: true, zip: "arm64-v8a-21_r32.zip", sha1: "bad07917816ba029ddb09ce0836e4aac4a460d4d", bytes: 297_671_829),
    ]
    private static let cache = Cage.root.appending(path: "catalog.json")

    static func saved() -> [Android] {
        (try? JSONDecoder().decode([Android].self, from: Data(contentsOf: cache))).flatMap { $0.isEmpty ? nil : $0 } ?? builtIn
    }

    /// Circa 80 KB in tutto.
    @concurrent static func latest() async throws -> [Android] {
        var all: [Android] = []
        for tag in ["android", "google_apis", "google_apis_playstore"] {
            let r = URLRequest(url: URL(string: "https://dl.google.com/android/repository/sys-img/\(tag)/sys-img2-3.xml")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            let (d, resp) = try await URLSession.shared.data(for: r)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw CageError(tr("Catalogue not available.", "Catalogo non disponibile.")) }
            all += try parse(d)
        }
        let list = newest(all)
        guard list.count >= builtIn.count else { throw CageError(tr("Incomplete catalogue.", "Catalogo incompleto.")) }
        try FileManager.default.createDirectory(at: Cage.root, withIntermediateDirectories: true)
        try JSONEncoder().encode(list).write(to: cache, options: .atomic)
        return list
    }

    /// Nomi e versioni finiscono in percorsi e indirizzi: si accetta solo la forma attesa.
    static func parse(_ xml: Data) throws -> [Android] {
        let doc = try XMLDocument(data: xml, options: .nodeLoadExternalEntitiesNever)
        func text(_ n: XMLNode, _ path: String) -> String { (try? n.nodes(forXPath: path).first?.stringValue) ?? "" }
        return try doc.nodes(forXPath: "//remotePackage[channelRef/@ref='channel-0']").compactMap { p in
            guard let m = text(p, "@path").wholeMatch(of: /system-images;android-(\d+(?:\.\d+)?);(default|google_apis|google_apis_playstore);arm64-v8a/) else { return nil }
            // Un'immagine che pretende un emulatore più nuovo del nostro non partirebbe.
            let min = ["major", "minor", "micro"].map { Int(text(p, "dependencies/dependency[@path='emulator']/min-revision/\($0)")) ?? 0 }
            guard !Engine.release.lexicographicallyPrecedes(min) else { return nil }
            guard let a = try p.nodes(forXPath: "archives/archive[not(host-os) or host-os='macosx']/complete").first else { return nil }
            let zip = text(a, "url"), sha = text(a, "checksum")
            guard zip.wholeMatch(of: /[\w.\-]+\.zip/) != nil, sha.wholeMatch(of: /[0-9a-f]{40}/) != nil, let size = Int64(text(a, "size")) else { return nil }
            let r = Android(api: String(m.1), google: m.2 != "default", zip: zip, sha1: sha, bytes: size)
            return r.tag == m.2 && r.level >= 21 ? r : nil
        }
    }

    /// Una sola voce per versione: la più recente, dalla più nuova alla più vecchia.
    static func newest(_ all: [Android]) -> [Android] {
        func order(_ a: Android) -> (Double, Int) { (Double(a.api) ?? 0, a.zip.firstMatch(of: /_r(\d+)/).flatMap { Int($0.1) } ?? 0) }
        return Dictionary(grouping: all, by: \.id).values.compactMap { $0.max { order($0) < order($1) } }.sorted { ($0.level, $1.id) > ($1.level, $0.id) }
    }

    static func selfCheck() throws {
        func package(_ api: String, _ rev: Int, min: Int = 30, channel: Int = 0) -> String {
            "<remotePackage path='system-images;android-\(api);default;arm64-v8a'><dependencies><dependency path='emulator'><min-revision><major>\(min)</major></min-revision></dependency></dependencies><channelRef ref='channel-\(channel)'/><archives><archive><complete><size>1</size><checksum>\(String(repeating: "a", count: 40))</checksum><url>x-\(api)_r\(rev).zip</url></complete></archive></archives></remotePackage>"
        }
        let xml = "<sdk>" + package("36", 9) + package("36", 10) + package("36.1", 2) + package("38", 1, min: 99) + package("37", 1, channel: 3) + package("../x", 1) + "</sdk>"
        let l = newest(try parse(Data(xml.utf8)))
        precondition(l.map(\.zip) == ["x-36.1_r2.zip"] && l[0].name == "16" && l[0].id == "36")
        precondition(builtIn.count == 34 && Set(builtIn.map(\.id)).count == 34)
    }
}

/// Dove vanno le immagini scaricate: sul Mac o in una cartella scelta, anche di un disco rimovibile.
/// App e dati di Android restano sempre sul Mac: staccare il disco non li tocca.
nonisolated enum Shelf {
    private static let key = "images"
    static var chosen: URL? {
        get { UserDefaults.standard.string(forKey: key).map { URL(filePath: $0, directoryHint: .isDirectory) } }
        set { UserDefaults.standard.set(newValue?.path, forKey: key) }
    }

    /// Il nome del disco se è esterno, altrimenti quello della cartella.
    static func disk(_ u: URL) -> String {
        let c = u.pathComponents
        return c.count > 2 && c[1] == "Volumes" ? c[2] : u.lastPathComponent
    }

    /// Staccato il disco, in /Volumes può restare una cartella vuota: scriverci riempirebbe il Mac.
    static func isConnected(_ u: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: u.path) else { return false }
        return !u.path.hasPrefix("/Volumes/") || (try? u.resourceValues(forKeys: [.volumeURLKey]))?.volume?.path != "/"
    }

    /// `nil`: al suo posto, sul Mac.
    static func folder() throws -> URL? {
        guard let c = chosen else { return nil }
        guard isConnected(c) else {
            throw CageError(tr("“\(disk(c))” is not connected. Connect it, or choose another download folder in the settings.",
                               "“\(disk(c))” non è collegato. Collegalo, oppure scegli un'altra cartella di download nelle impostazioni."))
        }
        return c
    }

    static func check(_ u: URL) throws {
        let v = try u.resourceValues(forKeys: [.volumeIsLocalKey, .volumeMaximumFileSizeKey])
        guard v.volumeIsLocal != false else { throw CageError(tr("Network folders are too slow and unreliable for Android: choose a disk.", "Le cartelle di rete sono troppo lente e instabili per Android: scegli un disco.")) }
        guard v.volumeMaximumFileSize ?? .max > 8_000_000_000 else {
            throw CageError(tr("This disk is FAT32 and cannot hold files over 4 GB. Format it as APFS or exFAT.", "Questo disco è FAT32 e non accetta file oltre 4 GB. Formattalo in APFS o exFAT."))
        }
        guard FileManager.default.isWritableFile(atPath: u.path) else { throw CageError(tr("This folder is read-only.", "Questa cartella è in sola lettura.")) }
    }

    /// Mette l'immagine estratta in `dir` (o sul Mac) e toglie quella di prima, ovunque fosse.
    static func put(_ new: URL, _ a: Android, in dir: URL?) throws {
        let fm = FileManager.default, old = a.elsewhere, out = dir?.appending(path: a.id, directoryHint: .notDirectory) ?? a.place
        try fm.createDirectory(at: a.place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: out)
        try fm.moveItem(at: new, to: out)
        if dir != nil { try link(a, to: out) }
        if let old, old.path != out.path, old.lastPathComponent == a.id { try? fm.removeItem(at: old) }
    }

    static func link(_ a: Android, to u: URL) throws {
        try FileManager.default.createDirectory(at: a.place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: a.place)  // se è un collegamento, toglie solo quello
        try FileManager.default.createSymbolicLink(at: a.place, withDestinationURL: u)
    }
}

/// Sistemi installati e download in corso.
@Observable final class Store {
    /// Quello mostrato e usato ovunque; si aggiorna a ogni apertura.
    static private(set) var current = Catalog.saved()

    private(set) var catalog = Store.current
    private(set) var installed: Set<String> = []
    private(set) var outdated: Set<String> = []
    /// Su un disco che ora non è collegato.
    private(set) var missing: Set<String> = []
    private(set) var folder = Shelf.chosen
    private(set) var folderConnected = true
    private(set) var progress: [String: Double] = [:]
    var error: String?
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]

    init() {
        scan()
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.scan() } }
        }
    }

    /// `nil`: sul Mac. Le versioni già scaricate restano dove sono; quelle trovate nella cartella si usano subito.
    func choose(_ picked: URL?) {
        guard tasks.isEmpty else { return }
        let u = picked.map { $0.lastPathComponent == "Gabbia" ? $0 : $0.appending(path: "Gabbia", directoryHint: .isDirectory) }
        do {
            if let picked, let u { try Shelf.check(picked); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
        } catch { self.error = error.localizedDescription; return }
        try? FileManager.default.removeItem(at: (Shelf.chosen ?? Cage.sdk).appending(path: "dl"))  // download a metà
        Shelf.chosen = u; folder = u
        scan()
    }

    /// Senza rete resta l'ultimo catalogo visto.
    func refresh() async {
        guard let l = try? await Catalog.latest() else { return }
        Store.current = l; catalog = l; scan()
    }

    private func scan() {
        folderConnected = folder.map(Shelf.isConnected) ?? true
        if let folder, folderConnected {
            for a in catalog where !a.isInstalled {
                let u = folder.appending(path: a.id, directoryHint: .notDirectory)
                if FileManager.default.fileExists(atPath: u.appending(path: "system.img").path) { try? Shelf.link(a, to: u) }
            }
        }
        let here = catalog.filter(\.isInstalled)
        missing = Set(catalog.filter(\.isMissing).map(\.id))
        installed = Set(here.map(\.id)); outdated = Set(here.filter { !$0.isCurrent }.map(\.id))
    }

    /// Scarica, oppure aggiorna all'ultima revisione: le app nel disco di Android restano.
    func download(_ a: Android) {
        guard tasks[a.id] == nil, !installed.contains(a.id) || outdated.contains(a.id) else { return }
        progress[a.id] = 0
        tasks[a.id] = Task {
            defer { progress[a.id] = nil; tasks[a.id] = nil }
            do {
                let report: @Sendable (Double) -> Void = { p in Task { @MainActor in if self.progress[a.id] != nil { self.progress[a.id] = p } } }
                try await Engine.install { report($0 * 0.1) }
                try await SystemImage.install(a) { report(0.1 + $0 * 0.9) }
                scan()
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                do { _ = try Shelf.folder(); self.error = error.localizedDescription } catch { self.error = error.localizedDescription }  // disco staccato a metà: si dice quello
            }
        }
    }

    /// Mette in pausa: i byte già scaricati restano e si riprende da lì.
    func pause(_ a: Android) { tasks[a.id]?.cancel() }

    /// Elimina il sistema e il suo disco (app comprese).
    func remove(_ a: Android) {
        do {
            if let u = a.elsewhere {
                if u.lastPathComponent == a.id, FileManager.default.fileExists(atPath: u.path) { try FileManager.default.removeItem(at: u) }
                try FileManager.default.removeItem(at: a.place)
            }
            for u in [a.place, Cage.run.appending(path: "avd/\(a.avd).avd"), Cage.run.appending(path: "avd/\(a.avd).ini")]
            where FileManager.default.fileExists(atPath: u.path) { try FileManager.default.removeItem(at: u) }
        } catch { self.error = error.localizedDescription }
        scan()
    }
}

// MARK: Immagine di Android

nonisolated enum SystemImage {
    @concurrent static func install(_ a: Android, progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default, dir = try Shelf.folder(), dl = (dir ?? Cage.sdk).appending(path: "dl")
        try fm.createDirectory(at: dl, withIntermediateDirectories: true)
        // Pezzi di revisioni che Google ha sostituito: non si riprenderanno più.
        let known = Set(await Store.current.map { "\($0.sha1).zip" })
        for u in (try? fm.contentsOfDirectory(at: dl, includingPropertiesForKeys: nil)) ?? [] where u.pathExtension == "zip" && !known.contains(u.lastPathComponent) { try? fm.removeItem(at: u) }
        let v = try dl.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let free = max(v.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v.volumeAvailableCapacity ?? 0))  // il primo è 0 sui dischi esterni
        // Zip, sistema estratto (fino a 4,5 GB) e, sul Mac, posto perché il disco di Android cresca.
        let need = a.bytes + (dir == nil ? 10_000_000_000 : 5_000_000_000)
        guard free > need else {
            throw CageError(tr("Not enough space: about \(need / 1_000_000_000) GB must be free.", "Spazio insufficiente: servono circa \(need / 1_000_000_000) GB liberi."))
        }
        let zip = dl.appending(path: "\(a.sha1).zip")  // un download interrotto riprende solo se la revisione è la stessa
        try await Download.file(a.url, to: zip, size: a.bytes) { progress($0 * 0.95) }
        guard try sha1(zip) == a.sha1 else { try? fm.removeItem(at: zip); throw CageError(tr("Damaged download: try again.", "Download corrotto: riprova.")) }
        try Task.checkCancellation()

        // Si estrae a parte e si sposta alla fine: mai un sistema a metà.
        let tmp = dl.appending(path: a.id)
        try? fm.removeItem(at: tmp)
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/unzip")
        p.arguments = ["-oq", zip.path, "-d", tmp.path]
        p.standardInput = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { try? fm.removeItem(at: tmp); throw CageError(tr("Could not extract the files (disk full?).", "Estrazione non riuscita (disco pieno?).")) }
        try a.sha1.write(to: tmp.appending(path: "arm64-v8a/gabbia.sha1"), atomically: true, encoding: .utf8)
        try Shelf.put(tmp.appending(path: "arm64-v8a"), a, in: dir)
        try? fm.removeItem(at: tmp); try? fm.removeItem(at: zip)
        progress(1)
    }

    private static func sha1(_ u: URL) throws -> String {
        let f = try FileHandle(forReadingFrom: u)
        defer { try? f.close() }
        var h = Insecure.SHA1()  // l'unico pubblicato da Google; arriva comunque via HTTPS ed è fissato qui
        while try autoreleasepool(invoking: {
            guard let d = try f.read(upToCount: 4 << 20), !d.isEmpty else { return false }
            h.update(data: d); return true
        }) {}
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Download riprendibile su file.
nonisolated final class Download: NSObject, URLSessionDataDelegate, @unchecked Sendable {  // stato toccato solo dalla coda seriale della sessione
    private let out: FileHandle, size: Int64, progress: @Sendable (Double) -> Void
    private var got: Int64, last = Date.distantPast, failure: Error?
    private var done: CheckedContinuation<Void, Error>?

    private init(_ out: FileHandle, got: Int64, size: Int64, progress: @escaping @Sendable (Double) -> Void) {
        (self.out, self.got, self.size, self.progress) = (out, got, size, progress)
    }

    static func file(_ url: URL, to file: URL, size: Int64, progress: @escaping @Sendable (Double) -> Void) async throws {
        var failures = 0
        while true {
            if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
            let h = try FileHandle(forWritingTo: file), have = Int64(try h.seekToEnd())
            defer { try? h.close() }
            if have == size { return }
            if have > size { try h.truncate(atOffset: 0); continue }
            do {
                try await Download(h, got: have, size: size, progress: progress).run(url)
            } catch {
                try Task.checkCancellation()
                failures = Int64((try? h.offset()) ?? 0) > have ? 0 : failures + 1  // se è avanzato, si riparte da zero coi tentativi
                if failures > 5 { throw error }
                try await Task.sleep(for: .seconds(1 << failures))
            }
        }
    }

    private func run(_ url: URL) async throws {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        r.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if got > 0 { r.setValue("bytes=\(got)-", forHTTPHeaderField: "Range") }
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil), task = session.dataTask(with: r)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                session.delegateQueue.addOperation { self.done = c; task.resume() }
            }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive r: URLResponse) async -> URLSession.ResponseDisposition {
        let code = (r as? HTTPURLResponse)?.statusCode ?? 0
        guard code == (got > 0 ? 206 : 200) else { failure = CageError(tr("The server answered \(code).", "Il server ha risposto \(code).")); return .cancel }
        return .allow
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive d: Data) {
        do { try out.write(contentsOf: d) } catch { failure = error; dataTask.cancel(); return }
        got += Int64(d.count)
        if Date.now.timeIntervalSince(last) > 0.25 { last = .now; progress(Double(got) / Double(size)) }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
        let e = failure ?? e
        if let e { done?.resume(throwing: e) } else { done?.resume() }
        done = nil
    }
}

// MARK: Motore (emulatore e adb)

/// Dell'emulatore di Google (401 MB) servono circa 55 MB: si leggono solo quei file dallo zip remoto.
nonisolated enum Engine {
    private static let repo = "https://dl.google.com/android/repository/"
    static let release = [37, 3, 10]
    private static let version = "37.3.10-1"
    private static let marker = Cage.sdk.appending(path: "engine")

    @concurrent static func install(progress: @Sendable (Double) -> Void = { _ in }) async throws {
        let skip = /\/qt\/|\/skins\/|\/macro|Toren1BD|default360|\/cmake\/|\/include\/|\/pkgconfig\/|\/\._|\.a$|armel|qemu-system-aarch64$|netsimd|nimble_bridge|\/qsn$|glslang|swiftshader|libvulkan_lvp|lvp_icd|libLLVM|libz3|libzstd|\/layers\//
        guard (try? String(contentsOf: marker, encoding: .utf8)) != version else { return }
        try await RemoteZip.extract(URL(string: repo + "platform-tools_r37.0.3-darwin.zip")!, where: { $0 == "platform-tools/adb" }) { progress($0 * 0.1) }
        try await RemoteZip.extract(URL(string: repo + "emulator-darwin_aarch64-16970787.zip")!, where: { !("/" + $0).contains(skip) }) { progress(0.1 + $0 * 0.9) }
        try version.write(to: marker, atomically: true, encoding: .utf8)
    }
}

nonisolated enum RemoteZip {
    struct Entry { var name: String, method: Int, crc: UInt32, packed: Int, size: Int, offset: Int, mode: Int }

    static func extract(_ url: URL, where wanted: (String) -> Bool, progress: (Double) -> Void) async throws {
        guard let (count, start, length) = directory(try await fetch(url, "-65557")) else { throw CageError(tr("Invalid archive.", "Archivio non valido.")) }
        let entries = try parse(await bytes(url, start, start + length), count: count).sorted { $0.offset < $1.offset }

        // File vicini in un'unica richiesta.
        var groups: [(from: Int, to: Int, items: [Entry])] = []
        for (i, e) in entries.enumerated() where !e.name.hasSuffix("/") && wanted(e.name) && !isPresent(e) {
            let end = i + 1 < entries.count ? entries[i + 1].offset : start
            if let g = groups.last, g.to == e.offset, end - g.from < 4 << 20 {
                groups[groups.count - 1].to = end; groups[groups.count - 1].items.append(e)
            } else { groups.append((e.offset, end, [e])) }
        }
        let total = groups.reduce(0) { $0 + $1.to - $1.from }
        var done = 0
        for g in groups {
            let d = try await bytes(url, g.from, g.to)
            for e in g.items { try write(e, unpack(e, d, at: e.offset - g.from)) }
            done += g.to - g.from
            progress(Double(done) / Double(total))
        }
    }

    private static func destination(_ e: Entry) -> URL { Cage.sdk.appending(path: e.name) }
    private static func isPresent(_ e: Entry) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: destination(e).path)[.size] as? Int) == e.size
    }

    private static func bytes(_ url: URL, _ from: Int, _ to: Int) async throws -> Data {
        let d = try await fetch(url, "\(from)-\(to - 1)")
        guard d.count == to - from else { throw CageError(tr("Download interrupted: try again.", "Download interrotto: riprova.")) }
        return d
    }

    private static func fetch(_ url: URL, _ range: String) async throws -> Data {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        r.setValue("bytes=" + range, forHTTPHeaderField: "Range")
        r.setValue("identity", forHTTPHeaderField: "Accept-Encoding")  // un pezzo di risposta compressa non è decodificabile
        var attempt = 0
        while true {
            do {
                let (d, resp) = try await URLSession.shared.data(for: r)
                guard (resp as? HTTPURLResponse)?.statusCode == 206 else { throw CageError(tr("Google's server is not responding: try again.", "Il server di Google non risponde: riprova.")) }
                return d
            } catch {
                try Task.checkCancellation()
                attempt += 1
                if attempt == 5 { throw error }
                try await Task.sleep(for: .seconds(1 << attempt))
            }
        }
    }

    private static func int(_ d: Data, _ at: Int, _ n: Int) -> Int {
        (0..<n).reduce(0) { $0 | Int(d[d.startIndex + at + $1]) << (8 * $1) }
    }

    static func directory(_ d: Data) -> (count: Int, start: Int, length: Int)? {
        guard d.count >= 22, let i = stride(from: d.count - 22, through: 0, by: -1).first(where: { int(d, $0, 4) == 0x0605_4b50 }) else { return nil }
        return (int(d, i + 10, 2), int(d, i + 16, 4), int(d, i + 12, 4))
    }

    static func parse(_ d: Data, count: Int) throws -> [Entry] {
        var i = 0, out: [Entry] = []
        for _ in 0..<count {
            guard i + 46 <= d.count, int(d, i, 4) == 0x0201_4b50 else { throw CageError(tr("Invalid archive.", "Archivio non valido.")) }
            let n = int(d, i + 28, 2), next = i + 46 + n + int(d, i + 30, 2) + int(d, i + 32, 2)
            guard next <= d.count else { throw CageError(tr("Invalid archive.", "Archivio non valido.")) }
            let name = String(decoding: d[(d.startIndex + i + 46)..<(d.startIndex + i + 46 + n)], as: UTF8.self)
            guard !name.hasPrefix("/"), !name.split(separator: "/").contains("..") else { throw CageError(tr("Invalid archive.", "Archivio non valido.")) }
            out.append(Entry(name: name, method: int(d, i + 10, 2), crc: UInt32(int(d, i + 16, 4)), packed: int(d, i + 20, 4),
                             size: int(d, i + 24, 4), offset: int(d, i + 42, 4), mode: int(d, i + 40, 2) & 0o777))
            i = next
        }
        return out
    }

    static func unpack(_ e: Entry, _ d: Data, at i: Int) throws -> Data {
        guard i + 30 <= d.count, int(d, i, 4) == 0x0403_4b50 else { throw CageError(tr("Invalid archive.", "Archivio non valido.")) }
        let from = d.startIndex + i + 30 + int(d, i + 26, 2) + int(d, i + 28, 2)
        guard from + e.packed <= d.endIndex else { throw CageError(tr("Invalid archive.", "Archivio non valido.")) }
        let raw = Data(d[from..<(from + e.packed)])
        let out = e.method == 0 || e.packed == 0 ? raw : try (raw as NSData).decompressed(using: .zlib) as Data
        let crc = out.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count)) }
        guard out.count == e.size, UInt32(crc) == e.crc else { throw CageError(tr("Damaged download: try again.", "Download corrotto: riprova.")) }
        return out
    }

    private static func write(_ e: Entry, _ d: Data) throws {
        let u = destination(e)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try d.write(to: u, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: e.mode == 0 ? 0o644 : e.mode], ofItemAtPath: u.path)
    }

    /// Legge uno zip vero creato da /usr/bin/zip, con un file compresso e uno no.
    static func selfCheck() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), long = Data(String(repeating: "ciao ", count: 500).utf8)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try long.write(to: dir.appending(path: "a")); try Data("x".utf8).write(to: dir.appending(path: "b"))
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/zip"); p.arguments = ["-q", "t.zip", "a", "b"]; p.currentDirectoryURL = dir
        try p.run(); p.waitUntilExit()
        let z = try Data(contentsOf: dir.appending(path: "t.zip")), d = directory(z)!
        let e = try parse(Data(z[d.start..<(d.start + d.length)]), count: d.count)
        precondition(e.map(\.name) == ["a", "b"] && e[0].method == 8)
        let a = try unpack(e[0], z, at: e[0].offset), b = try unpack(e[1], z, at: e[1].offset)
        precondition(a == long && b == Data("x".utf8))
        precondition(directory(Data(repeating: 0, count: 40)) == nil)
    }
}
