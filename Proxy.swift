import Foundation
import Network

/// Unica via d'uscita verso Internet: l'emulatore passa qui ogni connessione TCP e ogni richiesta DNS.
/// Raggiunge solo IPv4 pubblici, con banda e connessioni limitate. Gira nell'app, fuori dalla VM:
/// root dentro Android non può cambiarne le regole. Finché non si chiama `open`, rifiuta tutto.
nonisolated final class Proxy: @unchecked Sendable {  // tutto lo stato vive su `queue`
    /// Posta (spam), SSH, Telnet, SMB, desktop remoto, database, adb: quello che i malware usano contro gli altri.
    static let blockedPorts: Set<UInt16> = [1433, 2222, 2323, 3306, 3389, 5432, 5555, 5900, 6379, 7547, 8291, 27017]
    static func allowed(_ port: UInt16) -> Bool { [80, 443, 853].contains(port) || (port >= 1024 && !blockedPorts.contains(port)) }
    static let maxConnections = 96

    private let queue = DispatchQueue(label: "gabbia.proxy")
    private let resolver = DispatchQueue(label: "gabbia.dns", attributes: .concurrent)
    private var listener: NWListener?
    private var dns: DispatchSourceRead?
    private var pendingLookups = 0
    private var names: [UInt32: String] = [:]
    private var live: [ObjectIdentifier: NWConnection] = [:]
    private var budgetTime = Date.distantPast
    private var isOpen = false
    private var bytesPerSecond = 0.0  // 0 = senza limite
    private var forbidden: Set<UInt32> = []
    private let onEvent: @Sendable (String) -> Void

    init(onEvent: @escaping @Sendable (String) -> Void) { self.onEvent = onEvent }

    func start(port: UInt16, dnsPort: UInt16) throws {
        let p = NWParameters.tcp
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        p.allowLocalEndpointReuse = true
        let l = try NWListener(using: p)
        l.newConnectionHandler = { [weak self] in self?.accept($0) }
        l.stateUpdateHandler = { [onEvent] s in if case .failed(let e) = s { onEvent(tr("⛔︎ filter not started: \(e)", "⛔︎ filtro non avviato: \(e)")) } }
        let source = try Self.dnsSocket(dnsPort)
        source.setEventHandler { [weak self] in self?.readDNS(Int32(source.handle)) }
        source.setCancelHandler { Darwin.close(Int32(source.handle)) }
        queue.async {
            self.listener = l; self.dns = source
            l.start(queue: self.queue); source.activate()
        }
    }

    /// `forbidden`: IPv4 aggiuntivi da negare (l'IP pubblico di casa, che riporterebbe al router).
    func open(forbidden: Set<UInt32>) { queue.async { self.forbidden = forbidden; self.isOpen = true } }

    func limit(_ bps: Double) { queue.async { self.bytesPerSecond = bps; self.budgetTime = .distantPast } }

    func close() {
        queue.sync {
            self.isOpen = false
            self.live.values.forEach { $0.cancel() }
        }
    }

    func stop() {
        close()
        queue.sync { self.listener?.cancel(); self.listener = nil; self.dns?.cancel(); self.dns = nil }
    }

    // MARK: Regole

    static func ipv4(_ s: String) -> UInt32? {
        var a = in_addr()
        return inet_pton(AF_INET, s, &a) == 1 ? UInt32(bigEndian: a.s_addr) : nil
    }

    static func isPublic(_ ip: UInt32) -> Bool {
        let blocked: [(UInt32, UInt32)] = [
            (0x0000_0000, 8), (0x0A00_0000, 8), (0x6440_0000, 10), (0x7F00_0000, 8), (0xA9FE_0000, 16),
            (0xAC10_0000, 12), (0xC000_0000, 24), (0xC000_0200, 24), (0xC058_6300, 24), (0xC0A8_0000, 16),
            (0xC612_0000, 15), (0xC633_6400, 24), (0xCB00_7100, 24), (0xE000_0000, 3),
        ]
        return !blocked.contains { net, bits in (ip ^ net) >> (32 - bits) == 0 }
    }

    struct Request: Equatable { var host: String; var port: UInt16; var forward: Data? }

    /// `forward` è nil per CONNECT, altrimenti la testata da inoltrare al server.
    static func parse(_ head: String) -> Request? {
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ")
        guard first.count == 3 else { return nil }
        if first[0] == "CONNECT" {
            guard let c = first[1].lastIndex(of: ":"), let port = UInt16(first[1][first[1].index(after: c)...]) else { return nil }
            return Request(host: String(first[1][..<c]), port: port, forward: nil)
        }
        guard let u = URLComponents(string: String(first[1])), u.scheme?.lowercased() == "http", let host = u.host else { return nil }
        let target = (u.percentEncodedPath.isEmpty ? "/" : u.percentEncodedPath) + (u.percentEncodedQuery.map { "?" + $0 } ?? "")
        // Una richiesta per connessione: così ogni destinazione passa dal controllo.
        let kept = lines.filter { l in !l.isEmpty && !["connection:", "proxy-"].contains { l.lowercased().hasPrefix($0) } }
        let out = (["\(first[0]) \(target) \(first[2])"] + kept + ["Connection: close", "", ""]).joined(separator: "\r\n")
        return Request(host: host, port: UInt16(exactly: u.port ?? 80) ?? 0, forward: Data(out.utf8))
    }

    /// Nomi della rete locale: chiederli farebbe partire richieste mDNS verso la LAN.
    static func isLocalName(_ h: String) -> Bool {
        let h = h.lowercased().trimmingCharacters(in: ["."])
        return (!h.contains(".") && ipv4(h) == nil) || ["local", "home.arpa", "lan", "internal", "ts.net"].contains { h.hasSuffix("." + $0) }
    }

    private static func resolve(_ host: String) -> [UInt32] {
        guard !isLocalName(host) else { return [] }
        var hints = addrinfo(), res: UnsafeMutablePointer<addrinfo>?
        hints.ai_family = AF_INET  // ponytail: solo IPv4, l'IPv6 di casa è globale e indistinguibile dalla LAN
        hints.ai_socktype = SOCK_STREAM
        guard getaddrinfo(host, nil, &hints, &res) == 0 else { return [] }
        defer { freeaddrinfo(res) }
        return sequence(first: res, next: { $0?.pointee.ai_next }).compactMap { $0?.pointee.ai_addr }.map {
            $0.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
        }
    }

    // MARK: Connessioni

    private func accept(_ c: NWConnection) {
        guard isOpen, live.count < Self.maxConnections * 2 else { return c.cancel() }
        track(c)
        c.start(queue: queue)
        readHead(c, Data())
    }

    private func track(_ c: NWConnection) {
        live[ObjectIdentifier(c)] = c
        c.stateUpdateHandler = { [weak self, weak c] s in
            guard let self, let c else { return }
            switch s {
            case .waiting, .failed: c.cancel()  // irraggiungibile: niente tentativi infiniti
            case .cancelled: self.live[ObjectIdentifier(c)] = nil
            default: break
            }
        }
    }

    private func readHead(_ c: NWConnection, _ acc: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] d, _, end, err in
            guard let self else { return }
            let acc = acc + (d ?? Data())
            guard let r = acc.range(of: Data("\r\n\r\n".utf8)) else {
                if end || err != nil || acc.count > 65536 { c.cancel() } else { self.readHead(c, acc) }
                return
            }
            guard let req = Self.parse(String(decoding: acc[..<r.lowerBound], as: UTF8.self)) else { return self.refuse(c, tr("invalid request", "richiesta non valida")) }
            guard Self.allowed(req.port) else { return self.refuse(c, tr("\(req.host):\(req.port) (port not allowed)", "\(req.host):\(req.port) (porta non ammessa)")) }
            let rest = Data(acc[r.upperBound...])
            self.resolver.async {
                let ips = Self.resolve(req.host)
                self.queue.async { self.connect(c, req, ips, rest) }
            }
        }
    }

    private func connect(_ c: NWConnection, _ req: Request, _ ips: [UInt32], _ rest: Data) {
        // Basta un solo indirizzo interno per rifiutare: niente DNS rebinding. Ci si collega all'IP già controllato.
        guard let ip = ips.first else { return refuse(c, "\(req.host) (DNS)") }
        guard ips.allSatisfy({ Self.isPublic($0) && !forbidden.contains($0) }) else { return refuse(c, tr("\(req.host) (local network)", "\(req.host) (rete locale)")) }
        guard isOpen else { return c.cancel() }
        var be = ip.bigEndian
        let addr = IPv4Address(Data(bytes: &be, count: 4))!
        let up = NWConnection(host: .ipv4(addr), port: NWEndpoint.Port(rawValue: req.port)!, using: .tcp)
        track(up)
        up.start(queue: queue)
        onEvent("→ \(names[ip] ?? req.host):\(req.port)")
        if let f = req.forward {
            up.send(content: f + rest, completion: .idempotent)
        } else {
            c.send(content: Data("HTTP/1.1 200 OK\r\n\r\n".utf8), completion: .idempotent)
            if !rest.isEmpty { up.send(content: rest, completion: .idempotent) }
        }
        pump(c, up, closing: false)
        pump(up, c, closing: true)
    }

    // MARK: DNS

    /// UDP su tutte le interfacce (senza root macOS non dà la 53 su 127.0.0.1) ma legato a lo0: dalla LAN non si vede.
    private static func dnsSocket(_ port: UInt16) throws -> DispatchSourceRead {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        var lo = if_nametoindex("lo0"), a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian
        guard fd >= 0, setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &lo, 4) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
              withUnsafeBytes(of: &a, { bind(fd, $0.baseAddress!.assumingMemoryBound(to: sockaddr.self), 16) }) == 0
        else { let e = errno; if fd >= 0 { Darwin.close(fd) }; throw POSIXError(.init(rawValue: e) ?? .EIO) }
        return DispatchSource.makeReadSource(fileDescriptor: fd, queue: nil)
    }

    private func readDNS(_ fd: Int32) {
        var buf = [UInt8](repeating: 0, count: 1500), from = sockaddr_in(), len = socklen_t(16)
        let n = withUnsafeMutableBytes(of: &from) { recvfrom(fd, &buf, buf.count, 0, $0.baseAddress!.assumingMemoryBound(to: sockaddr.self), &len) }
        guard n > 0, from.sin_addr.s_addr == UInt32(0x7F00_0001).bigEndian, let q = Self.parseDNS(Array(buf[..<n])) else { return }
        let peer = from
        queue.async {
            guard self.isOpen, self.pendingLookups < 32 else { return Self.reply(fd, peer, q, []) }
            guard q.type == 1 else { return Self.reply(fd, peer, q, []) }  // solo IPv4: niente AAAA
            self.pendingLookups += 1
            self.resolver.async {
                let ips = Self.resolve(q.name).filter(Self.isPublic)
                self.queue.async {
                    self.pendingLookups -= 1
                    if self.names.count > 4096 { self.names.removeAll() }
                    for ip in ips { self.names[ip] = q.name }
                    if ips.isEmpty { self.onEvent("⛔︎ \(q.name) (DNS)") }
                    if self.dns != nil { Self.reply(fd, peer, q, Array(ips.prefix(8))) }
                }
            }
        }
    }

    struct Question { var id: [UInt8]; var name: String; var type: UInt16; var raw: [UInt8] }

    static func parseDNS(_ p: [UInt8]) -> Question? {
        guard p.count > 16, p[2] & 0x80 == 0, p[4] == 0, p[5] == 1 else { return nil }
        var i = 12, labels: [String] = []
        while i < p.count, p[i] != 0 {
            let n = Int(p[i])
            guard n < 64, i + 1 + n < p.count else { return nil }
            let l = p[(i + 1)...(i + n)]
            guard l.allSatisfy({ (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) || $0 == 0x2D || $0 == 0x5F }) else { return nil }
            labels.append(String(decoding: l, as: UTF8.self)); i += n + 1
        }
        guard !labels.isEmpty, i + 5 <= p.count else { return nil }
        return Question(id: Array(p[0..<2]), name: labels.joined(separator: "."), type: UInt16(p[i + 1]) << 8 | UInt16(p[i + 2]), raw: Array(p[12..<(i + 5)]))
    }

    private static func reply(_ fd: Int32, _ to: sockaddr_in, _ q: Question, _ ips: [UInt32]) {
        var r = q.id + [0x81, 0x80, 0, 1, 0, UInt8(ips.count), 0, 0, 0, 0] + q.raw, to = to
        for ip in ips { r += [0xC0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4] + (0..<4).map { UInt8(truncatingIfNeeded: ip >> (24 - 8 * $0)) } }
        _ = withUnsafeBytes(of: &to) { sendto(fd, r, r.count, 0, $0.baseAddress!.assumingMemoryBound(to: sockaddr.self), 16) }
    }

    private func refuse(_ c: NWConnection, _ why: String) {
        onEvent("⛔︎ \(why)")
        c.send(content: Data("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8),
               completion: .contentProcessed { _ in c.cancel() })
    }

    /// Copia client→server o server→client. Quando il server chiude, si chiude tutto.
    private func pump(_ a: NWConnection, _ b: NWConnection, closing: Bool) {
        a.receive(minimumIncompleteLength: 1, maximumLength: 32768) { [weak self] d, _, end, err in
            guard let self, err == nil else { a.cancel(); b.cancel(); return }
            let d = d ?? Data()
            b.send(content: d, contentContext: end ? .finalMessage : .defaultMessage, isComplete: end, completion: .contentProcessed { e in
                if e != nil || (end && closing) { a.cancel(); b.cancel(); return }
                if end { return }
                self.queue.asyncAfter(deadline: .now() + self.delay(d.count)) { self.pump(a, b, closing: closing) }
            })
        }
    }

    /// Tetto di banda globale: ogni blocco prenota il suo tempo di trasmissione.
    private func delay(_ bytes: Int) -> Double {
        guard bytesPerSecond > 0 else { return 0 }
        budgetTime = max(budgetTime, Date()).addingTimeInterval(Double(bytes) / bytesPerSecond)
        return budgetTime.timeIntervalSinceNow
    }

    static func selfCheck() {
        for bad in ["192.168.1.1", "10.0.2.2", "127.0.0.1", "100.100.1.1", "172.31.255.1", "169.254.1.1", "0.0.0.0", "224.0.0.251", "255.255.255.255", "198.19.0.1"] {
            precondition(!isPublic(ipv4(bad)!), bad)
        }
        for ok in ["1.1.1.1", "8.8.8.8", "172.32.0.1", "100.128.0.1", "192.169.0.1", "223.255.255.1"] { precondition(isPublic(ipv4(ok)!), ok) }
        for p: UInt16 in [22, 23, 25, 445, 587, 3389, 5555] { precondition(!allowed(p)) }
        for p: UInt16 in [80, 443, 5228, 8080] { precondition(allowed(p)) }
        for h in ["nas", "nas.local", "nas.local.", "pve.tail1.ts.net"] { precondition(isLocalName(h), h) }
        precondition(!isLocalName("a.com") && !isLocalName("1.1.1.1"))
        let q = parseDNS([1, 2, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1, 97, 3, 99, 111, 109, 0, 0, 1, 0, 1])!
        precondition(q.name == "a.com" && q.type == 1 && parseDNS([1, 2, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 60, 97, 3, 99, 0, 0]) == nil)
        precondition(parse("CONNECT a.com:443 HTTP/1.1") == Request(host: "a.com", port: 443, forward: nil))
        precondition(parse("GET / HTTP/1.1\r\nHost: x") == nil)
        let g = parse("GET http://a.com/x?y=1 HTTP/1.1\r\nHost: a.com\r\nProxy-Connection: keep-alive")!
        precondition(g.port == 80 && String(decoding: g.forward!, as: UTF8.self) == "GET /x?y=1 HTTP/1.1\r\nHost: a.com\r\nConnection: close\r\n\r\n")
    }
}
