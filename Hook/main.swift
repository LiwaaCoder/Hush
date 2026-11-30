// hush-hook <claude|codex> <event|ask|reply|hold>
// Forwards one hook payload to Hush. If Hush isn't running, it exits 0 right away,
// so the agent always falls back to its normal behaviour.
import Foundation

signal(SIGPIPE, SIG_IGN)
let args = CommandLine.arguments
guard args.count >= 3 else { exit(0) }
let payload = FileHandle.standardInput.readDataToEndOfFile()

let home = FileManager.default.homeDirectoryForCurrentUser.path
let path = home + "/Library/Application Support/Hush/hush.sock"
let fd = socket(AF_UNIX, SOCK_STREAM, 0)
guard fd >= 0 else { exit(0) }
var addr = sockaddr_un()
addr.sun_family = sa_family_t(AF_UNIX)
let capacity = MemoryLayout.size(ofValue: addr.sun_path)
guard path.utf8.count < capacity else { exit(0) }
withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
let ok = withUnsafePointer(to: &addr) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
}
guard ok == 0 else { exit(0) }

func send(_ data: Data) -> Bool {
    data.withUnsafeBytes { buf in
        var sent = 0
        while sent < buf.count {
            let n = write(fd, buf.baseAddress! + sent, buf.count - sent)
            if n <= 0 { return false }
            sent += n
        }
        return true
    }
}
// Which app is the agent living in? (VS Code, Terminal, …)
let host = (ProcessInfo.processInfo.environment["__CFBundleIdentifier"] ?? "").filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
guard send(Data("\(args[1]) \(args[2]) \(payload.count) \(host.isEmpty ? "-" : String(host.prefix(120)))\n".utf8)), send(payload) else { exit(0) }
if args[2] == "event" { exit(0) }

var response = Data()
var chunk = [UInt8](repeating: 0, count: 65536)
while true {
    let n = read(fd, &chunk, chunk.count)
    if n <= 0 { break }
    response.append(chunk, count: n)
}
guard let obj = try? JSONSerialization.jsonObject(with: response) as? [String: Any] else { exit(0) }
if let out = obj["out"] as? String, !out.isEmpty { FileHandle.standardOutput.write(Data(out.utf8)) }
if let err = obj["err"] as? String, !err.isEmpty { FileHandle.standardError.write(Data(err.utf8)) }
exit(Int32(obj["code"] as? Int ?? 0))
