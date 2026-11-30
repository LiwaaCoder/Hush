import CoreImage.CIFilterBuiltins
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var phone: PhoneLink
    @ObservedObject private var prefs = Prefs.shared
    @State private var claude = HookSettings.connected(.claude)
    @State private var codex = HookSettings.connected(.codex)
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var error: String?
    @State private var stale = HookSettings.outdated(.claude) || HookSettings.outdated(.codex)
    @State private var newReply = ""

    var body: some View {
        Form {
            Section {
                Toggle(isOn: agent(.claude, $claude)) { label(.claude, "Claude Code") }
                Toggle(isOn: agent(.codex, $codex)) { label(.codex, "Codex") }
                if stale {
                    HStack {
                        Text("New: live terminal output.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Update") {
                            do { for a in [AgentKind.claude, .codex] where HookSettings.outdated(a) { try HookSettings.set(a, on: true) }; stale = false }
                            catch { self.error = "Couldn't update the settings, so nothing was changed." }
                        }
                    }
                }
                if codex { Text("Type /hooks in Codex once and trust Hush.").font(.callout).foregroundStyle(.secondary) }
                if let error { Text(error).font(.callout).foregroundStyle(.red) }
            }
            Section("Quick replies") {
                ForEach(prefs.replies, id: \.self) { r in
                    HStack {
                        Text(r); Spacer()
                        Button { prefs.replies.removeAll { $0 == r } } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.tertiary) }
                            .buttonStyle(.plain).accessibilityLabel("Remove \(r)")
                    }
                }
                HStack {
                    TextField("", text: $newReply, prompt: Text("Add a reply")).labelsHidden().onSubmit(add)
                    Button("Add", action: add).disabled(newReply.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            Section("iPhone") {
                Toggle("Show on my iPhone", isOn: $prefs.phoneOn)
                if prefs.phoneOn {
                    if let p = phone.problem { Text(p).font(.callout).foregroundStyle(.orange) }
                    if phone.connected {
                        HStack { Label("Connected", systemImage: "iphone").foregroundStyle(.green); Spacer(); Button("Forget this iPhone") { phone.unpair() } }
                    } else if let p = phone.pairing {
                        HStack(spacing: 16) {
                            QR(text: p.url.absoluteString).frame(width: 116, height: 116)
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Install Hush on your iPhone, then point its camera here.").fixedSize(horizontal: false, vertical: true)
                                Button("New code") { phone.unpair() }
                            }
                        }
                    }
                    DisclosureGroup("Stay live while the phone sleeps") {
                        Text("Uses your own Apple push key (.p8) from developer.apple.com.").font(.callout).foregroundStyle(.secondary)
                        HStack {
                            Text(prefs.apnsKeyPath.isEmpty ? "No key chosen" : (prefs.apnsKeyPath as NSString).lastPathComponent).foregroundStyle(.secondary)
                            Spacer(); Button("Choose…", action: pick)
                        }
                        TextField("Key ID", text: $prefs.apnsKeyID)
                        TextField("Team ID", text: $prefs.apnsTeam)
                    }
                }
            }
            Section("Character") {
                HStack(spacing: 6) {
                    ForEach(Character_.allCases.filter { $0 != .prompt }) { c in
                        Button { prefs.home = c } label: {
                            Spark(agent: .claude, avatar: Avatar(character: c, hue: 0), phase: .done, size: 20, animated: false)
                                .frame(width: 54, height: 40)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(prefs.home == c ? 0.14 : 0.04)))
                        }.buttonStyle(.plain).accessibilityLabel(c.rawValue).accessibilityAddTraits(prefs.home == c ? .isSelected : [])
                    }
                }
            }
            Section("Background") {
                HStack(spacing: 12) {
                    ForEach(Backdrop.allCases) { b in
                        Button { prefs.backdrop = b } label: {
                            Group {
                                if b == .match { Circle().fill(AngularGradient(colors: (0..<Avatar.hues).map(Avatar.tone) + [Avatar.tone(0)], center: .center)) }
                                else { Circle().fill(LinearGradient(colors: [.black, b.color(nil)], startPoint: .top, endPoint: .center)) }
                            }
                            .frame(width: 28, height: 28)
                            .overlay(Circle().strokeBorder(Color.accentColor.opacity(prefs.backdrop == b ? 1 : 0), lineWidth: 2.5).padding(-4))
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
                        }
                        .buttonStyle(.plain).help(b.name).accessibilityLabel(b.name).accessibilityAddTraits(prefs.backdrop == b ? .isSelected : [])
                    }
                }.padding(.vertical, 4)
            }
            Section("Feel") {
                Toggle("Open by itself when asked something", isOn: $prefs.pop)
                Toggle("Stay open while working", isOn: $prefs.stay)
                Toggle("Show what it says while working", isOn: $prefs.notes)
                Toggle("Show code", isOn: $prefs.code)
                Toggle("Peek at new code as it's written", isOn: $prefs.peek).disabled(!prefs.code)
                Toggle("Soft sounds", isOn: $prefs.sound)
                Toggle("⌃⌥Y to allow, ⌃⌥N to refuse", isOn: $prefs.shortcuts)
                Toggle("Let Codex pause briefly for a quick reply", isOn: $prefs.codexHold)
                Toggle("Open at login", isOn: Binding(get: { login }, set: { on in
                    do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister(); login = on } catch { self.error = error.localizedDescription }
                }))
            }
        }
        .formStyle(.grouped).frame(width: 460, height: 600).fontDesign(.rounded)
    }
    private func label(_ a: AgentKind, _ n: String) -> some View { HStack(spacing: 10) { Orb(agent: a, phase: .working, size: 11); Text(n) } }
    private func agent(_ a: AgentKind, _ b: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { b.wrappedValue }, set: { on in
            do { try HookSettings.set(a, on: on); b.wrappedValue = on; error = nil }
            catch { self.error = "Couldn't update \(a.name)'s settings, so nothing was changed." }
        })
    }
    private func add() {
        let t = newReply.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty, !prefs.replies.contains(t) { prefs.replies.append(t) }
        newReply = ""
    }
    private func pick() {
        let o = NSOpenPanel(); o.allowsMultipleSelection = false
        if o.runModal() == .OK, let u = o.url { prefs.apnsKeyPath = u.path }
    }
}

struct QR: View {
    var text: String
    var body: some View {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8); f.correctionLevel = "M"
        let img = f.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
        return Group { if let img { Image(decorative: img, scale: 1).interpolation(.none).resizable().padding(8).background(.white).clipShape(RoundedRectangle(cornerRadius: 12)) } }
            .accessibilityLabel("Pairing code")
    }
}
