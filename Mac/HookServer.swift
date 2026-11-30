import Foundation

struct HookCall {
    var agent: AgentKind
    var mode: String
    var payload: [String: Any]
    var host: String?
    var responder: Responder?
}

/// One waiting hook. Answer it once, or let it go.
final class Responder {
    private var fd: Int32
    private var source: DispatchSourceRead?
    private let lock = NSLock()
    var onGone: (() -> Void)?

    init(fd: Int32) {
        self.fd = fd
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        s.setEventHandler { [weak self] in
            var b: UInt8 = 0
            if recv(fd, &b, 1, Int32(MSG_DONTWAIT)) == 0 { let g = self?.onGone; self?.close(); g?() }
        }
        s.setCancelHandler { Darwin.close(fd) }
        source = s
        s.resume()
    }
    @discardableResult
    func answer(out: String = "", err: String = "", code: Int = 0) -> Bool {
        lock.lock(); let open = fd; lock.unlock()
        guard open >= 0, let d = try? JSONSerialization.data(withJSONObject: ["out": out, "err": err, "code": code]) else { return false }
        var ok = true
        d.withUnsafeBytes { buf in
            var sent = 0
            while sent < buf.count {
                let n = write(open, buf.baseAddress! + sent, buf.count - sent)
                if n <= 0 { ok = false; return }
                sent += n
            }
        }
        close()
        return ok
    }
    func release() { answer() }
    private func close() {
        lock.lock(); fd = -1; lock.unlock()
        onGone = nil
        source?.cancel(); source = nil
    }
    deinit { source?.cancel() }
}

final class HookServer {
    private var listener: DispatchSourceRead?
    private let queue = DispatchQueue(label: "hush.hooks", attributes: .concurrent)
    let onCall: (HookCall) -> Void
    init(onCall: @escaping (HookCall) -> Void) { self.onCall = onCall }

    /// False when another Hush is already listening.
    func start(path: String) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        guard path.utf8.count < MemoryLayout.size(ofValue: addr.sun_path) else { return false }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let call: (Int32, (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 = { s, f in
            withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f(s, $0, len) } }
        }
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        let alive = call(probe, connect) == 0
        Darwin.close(probe)
        if alive { Darwin.close(fd); return false }
        unlink(path)
        guard call(fd, bind) == 0, listen(fd, 64) == 0 else { Darwin.close(fd); return false }
        chmod(path, 0o600)
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        s.setEventHandler { [weak self] in
            let c = accept(fd, nil, nil)
            guard c >= 0 else { return }
            self?.queue.async { self?.handle(c) }
        }
        s.resume()
        listener = s
        return true
    }

    private func handle(_ fd: Int32) {
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else { Darwin.close(fd); return }
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)

        var head = Data(); var b: UInt8 = 0
        while head.count < 256, read(fd, &b, 1) == 1, b != 10 { head.append(b) }
        let parts = String(decoding: head, as: UTF8.self).split(separator: " ")
        guard parts.count == 4, let agent = AgentKind(rawValue: String(parts[0])), let n = Int(parts[2]), n >= 0, n < 64_000_000 else { Darwin.close(fd); return }
        var body = Data(capacity: n)
        var chunk = [UInt8](repeating: 0, count: 65536)
        while body.count < n {
            let r = read(fd, &chunk, min(chunk.count, n - body.count))
            if r <= 0 { Darwin.close(fd); return }
            body.append(chunk, count: r)
        }
        guard let payload = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { Darwin.close(fd); return }
        let mode = String(parts[1])
        var responder: Responder?
        if mode == "event" { Darwin.close(fd) } else { responder = Responder(fd: fd) }
        DispatchQueue.main.async { self.onCall(HookCall(agent: agent, mode: mode, payload: payload, host: parts[3] == "-" ? nil : String(parts[3]), responder: responder)) }
    }
}
