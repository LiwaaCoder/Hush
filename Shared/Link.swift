import CryptoKit
import Foundation
import Network

/// A private link: Bonjour discovery + TLS with a key that only ever travels in the pairing QR code.
enum Link {
    static let service = "_hush._tcp"

    static func parameters(key: Data) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let identity = Data("hush-v1".utf8)
        let code = Data(HMAC<SHA256>.authenticationCode(for: identity, using: SymmetricKey(data: key)))
        let dd: (Data) -> __DispatchData = { d in d.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, dd(code), dd(identity))
        sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions,
            tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.noDelay = true
        let p = NWParameters(tls: tls, tcp: tcp)
        p.includePeerToPeer = false // peer-to-peer Wi-Fi keeps the radio awake
        return p
    }

    static func send(_ wire: Wire, on c: NWConnection) {
        guard let body = try? JSONEncoder().encode(wire) else { return }
        var n = UInt32(body.count).bigEndian
        c.send(content: Data(bytes: &n, count: 4) + body, completion: .contentProcessed { e in if e != nil { c.cancel() } })
    }

    static func receive(on c: NWConnection, _ got: @escaping (Wire) -> Void) {
        c.receive(minimumIncompleteLength: 4, maximumLength: 4) { head, _, _, err in
            guard let head, head.count == 4, err == nil else { c.cancel(); return }
            let n = head.reduce(0) { $0 << 8 | Int($1) }
            guard n > 0, n < 1_000_000 else { c.cancel(); return }
            c.receive(minimumIncompleteLength: n, maximumLength: n) { body, _, _, err in
                guard let body, body.count == n, err == nil else { c.cancel(); return }
                if let w = try? JSONDecoder().decode(Wire.self, from: body) { got(w) }
                receive(on: c, got)
            }
        }
    }
}

struct Pairing: Codable, Equatable {
    var service: String
    var key: Data

    var url: URL {
        let k = key.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        var c = URLComponents()
        c.scheme = "hush"; c.host = "pair"
        c.queryItems = [.init(name: "s", value: service), .init(name: "k", value: k)]
        return c.url!
    }
    init(service: String, key: Data) { self.service = service; self.key = key }
    init?(url: URL) {
        guard url.scheme == "hush", url.host == "pair",
              let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let s = q.first(where: { $0.name == "s" })?.value,
              var k = q.first(where: { $0.name == "k" })?.value else { return nil }
        k = k.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while k.count % 4 != 0 { k += "=" }
        guard let d = Data(base64Encoded: k), d.count == 32 else { return nil }
        service = s; key = d
    }
}
