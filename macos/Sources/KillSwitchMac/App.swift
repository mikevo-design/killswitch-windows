import SwiftUI
import GuardCore

@MainActor final class Model: ObservableObject {
    @Published var interfaces: [String] = []
    @Published var tunnel = ""
    @Published var endpoint = UserDefaults.standard.string(forKey: "endpoint") ?? ""
    @Published var message = "Experimental macOS preview. Protection has not been verified."
    @Published var busy = false

    func refresh() {
        do { interfaces = try Backend.interfaces(); if !interfaces.contains(tunnel) { tunnel = "" } }
        catch { message = error.localizedDescription }
    }
    func perform(_ operation: @escaping @Sendable () throws -> String) {
        guard !busy else { return }
        busy = true
        Task {
            let result = await Task.detached { () -> Result<String, Error> in Result { try operation() } }.value
            switch result { case .success(let value): message = value; case .failure(let error): message = error.localizedDescription }
            busy = false
        }
    }
    func enable() {
        do {
            let policy = try Policy(tunnel: tunnel, endpoint: endpoint.trimmingCharacters(in: .whitespaces))
            UserDefaults.standard.set(policy.endpoint, forKey: "endpoint")
            perform { "Rules loaded; this is not proof of protection.\n" + (try Backend.enable(policy)) }
        } catch { message = error.localizedDescription }
    }
}

@main struct KillSwitchMacApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        WindowGroup("Kill Switch · macOS preview") { ContentView(model: model) }
            .windowResizability(.contentSize)
    }
}

struct ContentView: View {
    @ObservedObject var model: Model
    @State private var help = false
    private let lime = Color(red: 0.71, green: 1, blue: 0)
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                if let url = Bundle.module.url(forResource: "logo", withExtension: "png"), let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable().interpolation(.none).scaledToFit().frame(width: 100, height: 100)
                }
                Text("KILL SWITCH").font(.system(size: 27, weight: .bold, design: .monospaced))
                Spacer()
                Button { help.toggle() } label: { Image(systemName: "questionmark.circle") }.popover(isPresented: $help) {
                    Text("This experimental port loads rules into a dedicated PF anchor. PF must already be enabled. It does not alter /etc/pf.conf, clear existing states or disconnect your VPN. Rules remain after quitting, but may disappear after reboot or another PF reload. Existing connections can survive. Select the correct utun manually; macOS may recycle its name. Do not rely on this preview to prevent leaks.").padding().frame(width: 340)
                }
            }
            Text("macOS · EXPERIMENTAL").font(.caption.monospaced()).foregroundStyle(lime)
            Text("Select your VPN interface").font(.headline)
            HStack {
                Picker("VPN", selection: $model.tunnel) {
                    Text("Select…").tag("")
                    ForEach(model.interfaces, id: \.self) { Text($0).tag($0) }
                }
                Button("Refresh") { model.refresh() }
            }
            TextField("VPN server IPv4", text: $model.endpoint).textFieldStyle(.roundedBorder)
            HStack {
                Button("Load experimental rules") { model.enable() }.tint(lime)
                Button("Remove app rules") { model.perform { try Backend.disable(); return "App rules removed. Other PF rules were left in place." } }
            }.disabled(model.busy)
            if model.busy { ProgressView().controlSize(.small) }
            Text(model.message).font(.caption).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(28).frame(width: 470).background(Color(red: 0.035, green: 0.047, blue: 0.035))
        .preferredColorScheme(.dark).onAppear { model.refresh() }
    }
}
