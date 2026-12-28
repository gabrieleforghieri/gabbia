import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main struct Main {
    static func main() {
        // Menu e messaggi di macOS nella stessa lingua dell'app (cambiandola, dal prossimo avvio).
        UserDefaults.standard.set([Language.current.rawValue], forKey: "AppleLanguages")
        if CommandLine.arguments.contains("--self-check") { Proxy.selfCheck(); Bundled.selfCheck(); try! RemoteZip.selfCheck(); try! Catalog.selfCheck()
            precondition(Cage.escape("a\\b\r\nkill\t\u{1b}é€") == "a\\\\b\\nkill\\x09e")
            precondition(Language.current != .en || tr("a", "b") == "a")
            print("ok"); return }
        // Gabbia --install file…: installa nella VM già accesa.
        if let i = CommandLine.arguments.firstIndex(of: "--install") {
            Task {
                let cage = Cage()
                var failed: Int32 = 0
                for f in CommandLine.arguments[(i + 1)...] {
                    do { try await cage.installPackage(URL(filePath: f)); print("\(f): installed") } catch { print("\(f): \(error.localizedDescription)"); failed = 1 }
                }
                exit(failed)
            }
            dispatchMain()
        }
        GabbiaApp.main()
    }
}

struct GabbiaApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        Window("Gabbia", id: "main") { ContentView(cage: delegate.cage, store: delegate.store) }
            .windowResizability(.contentMinSize)
            .defaultSize(width: 420, height: 820)
        Window("Settings", id: "settings") { SettingsView(cage: delegate.cage, store: delegate.store) }
            .windowResizability(.contentSize)
            .commandsRemoved()
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    let cage = Cage(), store = Store()

    func applicationDidFinishLaunching(_ n: Notification) { cage.watchVolumes() }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await cage.stop()
            Cage.killAll()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

// MARK: Finestra

struct ContentView: View {
    @Bindable var cage: Cage
    @Bindable var store: Store
    @State private var picking = false
    @State private var confirmReset = false
    @State private var showTraffic = false
    @State private var asking: Android?
    @AppStorage("license") private var licensed = false
    @Environment(\.openWindow) private var openWindow
    @State private var dropping = false
    @AppStorage(Language.key) private var language = Language.en

    private static let extensions = ["apk", "xapk", "apks", "apkm", "zip"]
    private static let types = extensions.compactMap { UTType(filenameExtension: $0) }

    private var isOn: Bool { cage.phase == .on || cage.phase == .booting }
    private var hasSystem: Bool { store.installed.contains(cage.config.android.id) }
    private var canStart: Bool { hasSystem && store.progress[cage.config.android.id] == nil }

    var body: some View {
        let _ = language  // cambiando lingua si ridisegna
        ZStack {
            switch cage.phase {
            case .on, .booting:
                let s = cage.running.screen.size, (w, h) = cage.landscape ? (s.height, s.width) : (s.width, s.height)
                VStack(spacing: 0) {
                    ScreenView(cage: cage, rotation: cage.rotation)
                        .aspectRatio(CGFloat(w) / CGFloat(h), contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 18))
                        .overlay { if dropping { RoundedRectangle(cornerRadius: 18).strokeBorder(.tint, lineWidth: 4) } }
                        .accessibilityLabel(tr("Android screen", "Schermo di Android"))
                    if cage.showsNavigation {
                        HStack(spacing: 56) {
                            key(tr("Back", "Indietro"), "arrowtriangle.backward.fill", 4)
                            key("Home", "circle.fill", 3)
                            key(tr("Recent apps", "App recenti"), "square.fill", 187)
                        }
                        .frame(height: Self.navigationHeight)
                    }
                }
                if cage.phase == .booting || cage.busy != nil { spinner }
                if cage.done { Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(.green).transition(.opacity) }
            case .off: home
            case .stopping: spinner
            }
        }
        .animation(.easeOut(duration: 0.2), value: cage.done)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(10)
        .frame(minWidth: 400, minHeight: 320)
        .dropDestination(for: URL.self) { urls, _ in
            let apps = urls.filter { Self.extensions.contains($0.pathExtension.lowercased()) }
            guard cage.phase == .on, !apps.isEmpty else { return false }
            Task { await cage.install(apps) }
            return true
        } isTargeted: { dropping = $0 && cage.phase == .on }
        .toolbar {
            ToolbarItemGroup {
                icon(isOn ? tr("Turn off", "Spegni") : tr("Turn on", "Accendi"), "power") { Task { if isOn { await cage.stop() } else { await cage.start() } } }
                    .disabled(cage.phase == .stopping || !canStart)
                icon(tr("Install an APK or XAPK (or drop it on the screen)", "Installa APK o XAPK (o trascinalo sullo schermo)"), "plus.app") { picking = true }.disabled(cage.phase != .on || cage.busy != nil)
                icon(cage.landscape ? tr("Portrait", "Metti in verticale") : tr("Landscape", "Metti in orizzontale"), cage.landscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate") { Task { await cage.rotate() } }
                    .disabled(cage.phase != .on)
                Toggle(isOn: Binding(get: { cage.internet }, set: { on in Task { await cage.setInternet(on) } })) {
                    Label("Internet", systemImage: cage.internet ? "globe" : "network.slash")
                }
                .disabled(cage.phase != .on)
                .help(cage.internet ? tr("Close the internet", "Chiudi Internet") : tr("Open the internet (traffic leaves from your IP address)", "Apri Internet (il traffico esce dal tuo indirizzo IP)"))
                icon(tr("Sites contacted", "Siti contattati"), "list.bullet.rectangle") { showTraffic.toggle() }
                icon(tr("Reset: erase everything and start from a clean Android", "Azzera: cancella tutto e riparti da un Android pulito"), "trash") { confirmReset = true }
                    .disabled(cage.phase == .stopping || cage.phase == .booting || !canStart)
                icon(tr("Settings", "Impostazioni"), "gearshape") { openWindow(id: "settings") }
            }
        }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background { Look.backdrop(cage.config.android.glow) }
        .tint(Look.accent).preferredColorScheme(.dark)
        .inspector(isPresented: $showTraffic) {
            List(Array(cage.traffic.enumerated().reversed()), id: \.offset) { Text($0.element).font(.caption.monospaced()).textSelection(.enabled) }
                .overlay { if cage.traffic.isEmpty { Image(systemName: "network.slash").font(.largeTitle).foregroundStyle(.tertiary) } }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: Self.types, allowsMultipleSelection: true) { r in
            if case .success(let urls) = r { Task { await cage.install(urls) } }
        }
        .confirmationDialog(tr("Erase the apps, accounts and files of this Android?", "Cancellare app, account e file di questo Android?"), isPresented: $confirmReset) {
            Button(tr("Reset", "Azzera"), role: .destructive) { Task { await cage.reset() } }
        }
        .alert(cage.message ?? "", isPresented: Binding(get: { cage.message != nil }, set: { if !$0 { cage.message = nil } })) {}
        .onChange(of: store.installed, initial: true) {
            if !hasSystem, !store.missing.contains(cage.config.system), let a = store.catalog.first(where: { store.installed.contains($0.id) }) { cage.config.system = a.id }
        }
        .license($asking, store)
        .alert(store.error ?? "", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {}
        .task { await store.refresh() }
        .onChange(of: cage.landscape) { fitWindow() }
        .onChange(of: cage.showsNavigation) { if cage.phase == .on { fitWindow() } }
        .onChange(of: cage.phase) { if cage.phase == .booting { fitWindow() } }
    }

    /// Un pulsante solo (installa o avvia), sotto la versione e i servizi Google.
    private var home: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 28) {
                Cover(android: cage.config.android, side: 230).shadow(color: cage.config.android.glow.opacity(0.35), radius: 40, y: 14).accessibilityHidden(true)
                controls
            }
            controls  // finestra bassa: senza copertina
        }
    }

    private var controls: some View {
        let a = cage.config.android, p = store.progress[a.id], missing = store.missing.contains(a.id), width = 260.0
        return VStack(spacing: 18) {
            Button {
                if p != nil { store.pause(a) } else if missing { store.error = a.missingMessage } else if hasSystem { Task { await cage.start() } } else if licensed { store.download(a) } else { asking = a }
            } label: {
                Label(p.map { "\(Int($0 * 100))%" } ?? (missing ? tr("Connect the disk", "Collega il disco") : hasSystem ? tr("Start Android", "Avvia Android") : tr("Install Android", "Installa Android")),
                      systemImage: p != nil ? "pause.fill" : missing ? "externaldrive" : hasSystem ? "play.fill" : "arrow.down")
                    .font(Look.title(17)).monospacedDigit().foregroundStyle(p == nil ? .black : .white)
                    .frame(width: width, height: 52)
                    .background(alignment: .leading) { if let p { Look.accent.frame(width: width * p) } }
                    .background(p == nil ? Look.bright : Look.line).clipShape(.capsule).contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .help(p != nil ? tr("Pause the download", "Metti in pausa il download") : "Android \(a.name)" + (a.sweet.isEmpty ? "" : " · \(a.sweet)"))
            HStack(spacing: 16) {
                Picker(tr("Version", "Versione"), selection: $cage.config.system) {
                    ForEach(store.catalog.filter { $0.google == a.google }) { v in
                        Text("Android \(v.name)" + (store.installed.contains(v.id) || store.missing.contains(v.id) ? "" : " · \(v.size)")).tag(v.id)
                    }
                }
                .labelsHidden().pickerStyle(.menu).buttonStyle(.borderless).fixedSize()
                Toggle(tr("Google services", "Servizi Google"), isOn: Binding(get: { a.google }, set: { cage.config.system = "\(a.level)\($0 ? "g" : "")" }))
                    .toggleStyle(.switch).controlSize(.mini).fixedSize()
                    .disabled(!store.catalog.contains { $0.level == a.level && $0.google != a.google })
            }
            .font(.callout).foregroundStyle(Look.soft)
        }
    }

    private var spinner: some View {
        ProgressView().controlSize(.large).padding(24).background(.regularMaterial, in: .rect(cornerRadius: 14))
    }

    private static let navigationHeight = 40.0

    private func key(_ name: String, _ image: String, _ code: Int) -> some View {
        Button { cage.type(.code(code)) } label: { Image(systemName: image).font(.system(size: 14)).foregroundStyle(Look.soft).frame(width: 48, height: 32).contentShape(.rect) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }

    private func icon(_ name: String, _ image: String, action: @escaping () -> Void) -> some View {
        Button(name, systemImage: image, action: action).help(name)
    }

    /// Dà alla finestra la forma dello schermo di Android, tenendo il lato lungo e restando nello schermo del Mac.
    private func fitWindow() {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain && $0.sheetParent == nil }), let area = w.screen?.visibleFrame, !w.styleMask.contains(.fullScreen) else { return }
        let c = w.contentLayoutRect.size, bar = w.frame.height - c.height, s = cage.running.screen.size, ratio = CGFloat(s.width) / CGFloat(s.height), pad = 20.0
        let nav = cage.showsNavigation ? Self.navigationHeight : 0
        let long = min(max(c.width, c.height), cage.landscape ? area.width : area.height - bar) - pad - (cage.landscape ? 0 : nav), short = long * ratio
        let size = cage.landscape ? CGSize(width: long + pad, height: short + pad + nav + bar) : CGSize(width: max(400, short + pad), height: long + pad + nav + bar)
        let x = min(max(w.frame.midX - size.width / 2, area.minX), area.maxX - size.width), y = min(max(w.frame.maxY - size.height, area.minY), area.maxY - size.height)
        w.setFrame(CGRect(origin: CGPoint(x: x, y: y), size: size), display: true, animate: true)
    }
}

// MARK: Impostazioni

struct SettingsView: View {
    @Bindable var cage: Cage
    let store: Store
    @AppStorage("google") private var google = false

    @AppStorage(Language.key) private var language = Language.en

    private static let ram = [2, 3, 4, 6, 8, 12, 16].filter { $0 <= max(2, Config.hostGB / 2) }

    var body: some View {
        let _ = language
        HStack(alignment: .top, spacing: 24) {
            VStack(spacing: 20) {
                Systems(cage: cage, store: store)
                downloads
            }
            .frame(width: 5 * 100 + 4 * 14)
            VStack(alignment: .leading, spacing: 18) {
                group(tr("Virtual machine", "Macchina virtuale")) {
                    row(tr("Memory", "Memoria"), "memorychip") { Picker(tr("Memory", "Memoria"), selection: $cage.config.ram) { ForEach(Self.ram, id: \.self) { Text("\($0) GB") } } }
                    row(tr("Processors", "Processori"), "cpu") { Picker(tr("Processors", "Processori"), selection: $cage.config.cores) { ForEach(1...Config.hostCores, id: \.self) { Text("\($0)") } } }
                    row(tr("Screen", "Schermo"), "iphone") {
                        Picker(tr("Screen", "Schermo"), selection: $cage.config.screen) { Text(tr("Phone", "Telefono")).tag(Screen.phone); Text(tr("HD phone", "Telefono HD")).tag(Screen.sharp); Text("Tablet").tag(Screen.tablet) }
                    }
                    row(tr("Navigation buttons", "Pulsanti di navigazione"), "arrowtriangle.backward.circle") {
                        Toggle(tr("Navigation buttons", "Pulsanti di navigazione"), isOn: $cage.navButtons).toggleStyle(.switch).controlSize(.mini)
                    }
                    .help(tr("Back, Home and Recents under the screen, only while Android uses gestures",
                             "Indietro, Home e Recenti sotto lo schermo, solo mentre Android usa i gesti"))
                    row("Internet", "speedometer") {
                        HStack(spacing: 6) {
                            // Vale mentre si scrive; vuoto o 0 = illimitata.
                            TextField(tr("Maximum internet speed in KB/s", "Velocità massima di Internet in KB/s"),
                                      text: Binding(get: { cage.speed == 0 ? "" : "\(Int(cage.speed / 1000))" }, set: { cage.speed = (Double($0.filter(\.isASCII).filter(\.isNumber).prefix(7)) ?? 0) * 1000 }),
                                      prompt: Text(tr("Unlimited", "Illimitata")))
                                .textFieldStyle(.plain).multilineTextAlignment(.trailing).monospacedDigit().foregroundStyle(Look.bright)
                                .padding(.horizontal, 8).padding(.vertical, 4).frame(width: 86).background(Look.line, in: .rect(cornerRadius: 6))
                            if cage.speed > 0 { Text("KB/s").foregroundStyle(Look.soft) }
                            Menu {
                                ForEach([200, 400, 1000, 5000], id: \.self) { k in Button(k < 1000 ? "\(k) KB/s" : "\(k / 1000) MB/s") { cage.speed = Double(k) * 1000 } }
                                Button(tr("Unlimited", "Illimitata")) { cage.speed = 0 }
                            } label: { Image(systemName: "chevron.up.chevron.down").foregroundStyle(Look.accent) }
                                .menuIndicator(.hidden).accessibilityLabel(tr("Suggested speeds", "Velocità consigliate"))
                        }
                    }
                }
                if google {
                    group(tr("Google apps", "App Google")) {
                        ForEach(GoogleApp.allCases, id: \.self) { app in
                            Toggle(isOn: Binding(get: { !cage.googleOff.contains(app) }, set: { cage.setGoogle(app, $0) })) {
                                Text(app.name).foregroundStyle(Look.text).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .toggleStyle(.switch).controlSize(.mini).padding(.horizontal, 14).padding(.vertical, 5)
                        }
                    }
                }
                VStack(spacing: 0) {
                    row(tr("Language", "Lingua"), "character.bubble") {
                        Picker(tr("Language", "Lingua"), selection: $language) { Text("English").tag(Language.en); Text("Italiano").tag(Language.it) }
                    }
                }
                .padding(.vertical, 5).card()
                Spacer(minLength: 0)
                if cage.needsRestart {
                    Button { Task { await cage.restart() } } label: { Label(tr("Restart Android", "Riavvia Android"), systemImage: "arrow.clockwise").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 40) }
                        .buttonStyle(.plain).foregroundStyle(.white).background(Look.accent, in: .rect(cornerRadius: 10)).help(tr("Changes apply from the next start", "Le modifiche valgono dal prossimo avvio"))
                }
            }
            .frame(width: 290)
        }
        .padding(24)
        .frame(height: 720, alignment: .top)
        .navigationTitle(tr("Settings", "Impostazioni"))
        .background { Look.backdrop() }
        .tint(Look.accent).preferredColorScheme(.dark)
    }

    /// Dove vanno le immagini di Android; app e dati restano sul Mac.
    private var downloads: some View {
        row(tr("Download to", "Scarica in"), store.folder == nil ? "internaldrive" : "externaldrive") {
            HStack(spacing: 6) {
                if !store.folderConnected { Text(tr("Not connected", "Scollegato")).foregroundStyle(.orange) }
                Menu(store.folder.map(Shelf.disk) ?? tr("This Mac", "Questo Mac")) {
                    Button(tr("This Mac", "Questo Mac")) { store.choose(nil) }
                    Button(tr("Choose a folder or disk…", "Scegli una cartella o un disco…")) { pickFolder() }
                }
                .disabled(!store.progress.isEmpty)
            }
        }
        .padding(.vertical, 5).card()
        .help(store.folder?.path ?? tr("Android images go here; your apps always stay on the Mac", "Qui vanno le immagini di Android; le tue app restano sempre sul Mac"))
    }

    private func pickFolder() {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        p.directoryURL = store.folder
        if p.runModal() == .OK, let u = p.url { store.choose(u) }
    }

    private func group(_ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).font(Look.title(17)).foregroundStyle(Look.text)
            VStack(spacing: 0) { content() }.padding(.vertical, 5).card()
        }
    }

    private func row(_ name: String, _ icon: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(Look.bright).frame(width: 20).accessibilityHidden(true)
            Text(name).foregroundStyle(Look.text)
            Spacer()
            control().labelsHidden().pickerStyle(.menu).buttonStyle(.borderless).fixedSize()
        }
        .padding(.horizontal, 14).frame(height: 36)
    }
}

/// Al primo download si accetta la licenza di Google.
private struct License: ViewModifier {
    @Binding var asking: Android?
    let store: Store
    @AppStorage("license") private var licensed = false
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.confirmationDialog(tr("Google's Android SDK licence", "Licenza Android SDK di Google"), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { a in
            Button(tr("Accept and download", "Accetta e scarica")) { licensed = true; store.download(a) }
            Button(tr("Read", "Leggi")) { openURL(URL(string: "https://developer.android.com/studio/terms")!) }
        }
    }
}

extension View {
    fileprivate func license(_ asking: Binding<Android?>, _ store: Store) -> some View { modifier(License(asking: asking, store: store)) }
}

/// Tutte le versioni di Android, con o senza Google: scarica, scegli, elimina.
struct Systems: View {
    @Bindable var cage: Cage
    @Bindable var store: Store
    @AppStorage("google") private var google = false
    @AppStorage("license") private var licensed = false
    @AppStorage(Language.key) private var language = Language.en
    @State private var asking: Android?
    @State private var removing: Android?
    @State private var hovered: String?

    var body: some View {
        let _ = language
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Android").font(Look.title(24)).foregroundStyle(Look.text)
                Spacer()
                Toggle(tr("Google services", "Servizi Google"), isOn: $google).toggleStyle(.switch).controlSize(.small).foregroundStyle(Look.soft)
                    .help(tr("With the Play Store from Android 9 on. It has its own disk: the other version keeps its apps", "Da Android 9 anche con Play Store. Ha un disco separato: le app dell'altra versione restano dove sono"))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100, maximum: 100), spacing: 14)], alignment: .leading, spacing: 14) {
                ForEach(store.catalog.filter { $0.google == google }) { tile($0) }
            }
        }
        .onAppear { google = cage.config.android.google }
        .license($asking, store)
        .confirmationDialog(tr("Delete Android \(removing?.name ?? "") and its apps?", "Eliminare Android \(removing?.name ?? "") con le sue app?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { a in
            Button(tr("Delete", "Elimina"), role: .destructive) { store.remove(a) }
        }
    }

    private func inUse(_ a: Android) -> Bool { cage.phase != .off && cage.running.android.id == a.id }

    private func tile(_ a: Android) -> some View {
        let installed = store.installed.contains(a.id), missing = store.missing.contains(a.id), selected = installed && cage.config.system == a.id, p = store.progress[a.id]
        return VStack(alignment: .leading, spacing: 5) {
            Cover(android: a, side: 100)
                .saturation(installed || p != nil || hovered == a.id ? 1 : 0.8).opacity(installed || p != nil || hovered == a.id ? 1 : 0.85)
                .overlay {
                    if let p {
                        ZStack {
                            Color.black.opacity(0.45)
                            Circle().stroke(.white.opacity(0.25), lineWidth: 4).frame(width: 42, height: 42)
                            Circle().trim(from: 0, to: p).stroke(.white, style: .init(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)).frame(width: 42, height: 42)
                            Image(systemName: "pause.fill").foregroundStyle(.white)
                        }
                        .clipShape(.rect(cornerRadius: 8))
                    }
                }
                .overlay { if selected { RoundedRectangle(cornerRadius: 8).strokeBorder(Look.bright, lineWidth: 2.5) } }
                .overlay(alignment: .topTrailing) {
                    if installed || missing, p == nil, hovered == a.id, !inUse(a) {
                        Button { removing = a } label: { Image(systemName: "trash.fill").font(.system(size: 10)).foregroundStyle(.white).frame(width: 24, height: 24).background(.black.opacity(0.55), in: .circle) }
                            .buttonStyle(.plain).padding(6).help(tr("Delete Android \(a.name)", "Elimina Android \(a.name)"))
                    }
                }
            HStack(spacing: 4) {
                if let p { Text("\(Int(p * 100))%") }
                else if store.outdated.contains(a.id) { Image(systemName: "arrow.triangle.2.circlepath"); Text(tr("Update", "Aggiorna")) }
                else if installed { Image(systemName: selected ? "checkmark.circle.fill" : "circle"); Text(selected ? tr("In use", "In uso") : tr("Ready", "Pronto")) }
                else if missing { Image(systemName: "externaldrive.badge.xmark"); Text(tr("Unplugged", "Scollegato")) }
                else { Image(systemName: "arrow.down"); Text(a.size) }
            }
            .font(.caption.weight(.medium)).monospacedDigit()
            .foregroundStyle(selected || p != nil || store.outdated.contains(a.id) ? Look.bright : Look.soft)
            .contentShape(.rect)
            .onTapGesture { if store.outdated.contains(a.id), !inUse(a) { store.download(a) } else { tap(a) } }
        }
        .contentShape(.rect)
        .onTapGesture { tap(a) }
        .onHover { hovered = $0 ? a.id : hovered == a.id ? nil : hovered }
        .animation(.easeOut(duration: 0.15), value: hovered)
        .help(hint(a))
        .contextMenu { if installed || missing, !inUse(a) { Button(tr("Delete Android \(a.name)", "Elimina Android \(a.name)"), role: .destructive) { removing = a } } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hint(a)).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton).accessibilityAction { tap(a) }
        .accessibilityActions {
            if installed || missing, !inUse(a) { Button(tr("Delete", "Elimina")) { removing = a } }
            if store.outdated.contains(a.id), !inUse(a) { Button(tr("Update", "Aggiorna")) { store.download(a) } }
        }
    }

    private func hint(_ a: Android) -> String {
        if let p = store.progress[a.id] { return tr("Android \(a.name): \(Int(p * 100))%, click to pause", "Android \(a.name): \(Int(p * 100))%, clic per mettere in pausa") }
        if store.missing.contains(a.id) { return a.missingMessage }
        return (store.installed.contains(a.id) ? tr("Use Android \(a.name)", "Usa Android \(a.name)") : tr("Download Android \(a.name)", "Scarica Android \(a.name)")) + (a.sweet.isEmpty ? "" : " · \(a.sweet)")
    }

    private func tap(_ a: Android) {
        if store.progress[a.id] != nil { store.pause(a) } else if store.missing.contains(a.id) { store.error = a.missingMessage } else if store.installed.contains(a.id) { cage.config.system = a.id } else if licensed { store.download(a) } else { asking = a }
    }
}

// MARK: Schermo

struct ScreenView: NSViewRepresentable {
    let cage: Cage
    let rotation: Int
    func makeNSView(context: Context) -> ScreenNSView { ScreenNSView(cage: cage) }
    func updateNSView(_ v: ScreenNSView, context: Context) { v.rotation = rotation }
    static func dismantleNSView(_ v: ScreenNSView, coordinator: ()) { v.close() }
}

/// Legge i fotogrammi dalla memoria condivisa dell'emulatore e gli manda tocchi e tasti.
final class ScreenNSView: NSView {
    private let cage: Cage
    private var link: CADisplayLink?
    private var shm: UnsafeRawBufferPointer?
    private var lastFrame: UInt32 = .max
    private let pixels = CALayer()
    var rotation = 0 { didSet { needsLayout = true } }

    init(cage: Cage) {
        self.cage = cage
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = .black
        pixels.contentsGravity = .resize
        layer?.addSublayer(pixels)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        link?.invalidate(); link = nil
        guard window != nil else { return }
        window?.makeFirstResponder(self)
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    func close() {
        link?.invalidate(); link = nil
        if let s = shm { munmap(UnsafeMutableRawPointer(mutating: s.baseAddress), s.count) }
        shm = nil
    }

    private func attach() {
        let fd = gabbia_shm_open("videmulator\(Port.console)")
        guard fd >= 0 else { return }
        defer { Darwin.close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_size > 32, let p = mmap(nil, Int(st.st_size), PROT_READ, MAP_SHARED, fd, 0), p != MAP_FAILED else { return }
        shm = UnsafeRawBufferPointer(start: p, count: Int(st.st_size))
    }

    @objc private func tick() {
        guard let shm else { return attach() }
        // Intestazione: larghezza, altezza, fps, numero fotogramma (UInt32), poi timestamp (UInt64) e pixel.
        let w = Int(shm.load(fromByteOffset: 0, as: UInt32.self)), h = Int(shm.load(fromByteOffset: 4, as: UInt32.self))
        let frame = shm.load(fromByteOffset: 12, as: UInt32.self)
        // I valori arrivano dalla VM: si controllano prima di usarli.
        guard frame != lastFrame, (1...4096).contains(w), (1...4096).contains(h), 24 + w * h * 4 <= shm.count else { return }
        lastFrame = frame
        let data = Data(bytes: shm.baseAddress! + 24, count: w * h * 4)
        guard let provider = CGDataProvider(data: data as CFData) else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        pixels.contents = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)  /* BGRA */,
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // Android disegna girato nello stesso schermo verticale: qui lo si raddrizza.
        pixels.bounds = !rotation.isMultiple(of: 2) ? CGRect(x: 0, y: 0, width: bounds.height, height: bounds.width) : bounds
        pixels.position = CGPoint(x: bounds.midX, y: bounds.midY)
        pixels.setAffineTransform(CGAffineTransform(rotationAngle: -.pi / 2 * CGFloat(rotation)))
        CATransaction.commit()
    }

    // MARK: Input

    private func pointer(_ e: NSEvent, _ buttons: Int) {
        let p = convert(e.locationInWindow, from: nil)
        let s = cage.running.screen.size, u = p.x / bounds.width, v = p.y / bounds.height
        let (x, y) = switch rotation { case 1: (1 - v, u); case 2: (1 - u, 1 - v); case 3: (v, 1 - u); default: (u, v) }
        cage.pointer(x: min(max(Int(x * CGFloat(s.width)), 0), s.width - 1), y: min(max(Int(y * CGFloat(s.height)), 0), s.height - 1), buttons: buttons)
    }
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); pointer(e, 1) }
    override func mouseDragged(with e: NSEvent) { pointer(e, 1) }
    override func mouseUp(with e: NSEvent) { pointer(e, 0) }

    private var scroll = 0.0
    override func scrollWheel(with e: NSEvent) {
        scroll += e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / 20 : e.scrollingDeltaY
        while abs(scroll) >= 1 { pointer(e, scroll > 0 ? 8 : 16); scroll -= scroll > 0 ? 1 : -1 }
    }

    /// Codici tasto Mac → Android: cancella, Esc (indietro), frecce.
    private static let codes: [UInt16: Int] = [51: 67, 117: 112, 53: 4, 123: 21, 124: 22, 125: 20, 126: 19]
    override func keyDown(with e: NSEvent) {
        if let c = Self.codes[e.keyCode] {
            cage.type(.code(c))
        } else if !e.modifierFlags.contains(.command), let s = e.characters, !s.isEmpty {
            cage.type(.text(s))
        } else {
            super.keyDown(with: e)
        }
    }
    /// ⌘V: unico passaggio di appunti, dal Mac ad Android e solo a comando.
    @objc func paste(_ sender: Any?) {
        if let s = NSPasteboard.general.string(forType: .string) { cage.type(.text(String(s.prefix(2000)))) }
    }
}
