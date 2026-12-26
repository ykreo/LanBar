// LanBar/Core/Snapshot.swift
#if DEBUG
import SwiftUI
import LanBarCore

/// Снимки интерфейса с выдуманными данными: LanBar --snapshot <папка>.
/// Настройки пользователя не читаются и не меняются, сеть не используется.
@MainActor
enum Snapshot {
    static func runIfRequested() -> Bool {
        guard let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > i + 1 else { return false }
        let folder = URL(fileURLWithPath: CommandLine.arguments[i + 1])
        let ru = Locale.preferredLanguages.first?.hasPrefix("ru") == true
        let wake = CustomAction(name: ru ? "Включить" : "Turn on", kind: .wakeOnLan, icon: "power", displayCondition: .ifOffline)
        let restart = CustomAction(name: ru ? "Перезагрузить" : "Restart", command: "reboot", icon: "arrow.clockwise")
        let off = CustomAction(name: ru ? "Выключить" : "Shut down", command: "shutdown /s /t 0", icon: "power.dotted")
        let router = Device(name: ru ? "Роутер" : "Router", host: "192.168.1.1", user: "root", icon: Device.routerIcon, actions: [restart])
        let server = Device(name: ru ? "Сервер" : "Server", host: "192.168.1.20", user: "admin", icon: "server.rack", actions: [restart, off])
        let pc = Device(name: ru ? "Игровой ПК" : "Gaming PC", host: "192.168.1.30", user: "user", macAddress: "AA:BB:CC:DD:EE:FF", icon: "pc", actions: [wake, restart, off])
        let settings = SettingsManager(preview: AppSettings(devices: [router, server, pc]))
        let network = NetworkManager(settingsManager: settings, previewStatuses: [
            router.id: .init(state: .online, latency: 2), server.id: .init(state: .online, latency: 4), pc.id: .init(state: .offline),
        ], internet: .init(state: .online, latency: 5))
        let updates = UpdateManager()
        func wrap(_ v: some View) -> AnyView {
            AnyView(v.environmentObject(settings).environmentObject(network).environmentObject(updates))
        }
        let screens: [(String, AnyView)] = [
            ("menu", wrap(MenuView())), ("settings", wrap(SettingsView())),
            ("device", wrap(DeviceEditView(device: pc) { _ in })), ("about", wrap(AboutView())),
        ]
        Task {
            for dark in [false, true] {
                for (name, view) in screens { await save(view, to: folder.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"), dark: dark) }
            }
            exit(0)
        }
        return true
    }

    private static func save(_ view: AnyView, to url: URL, dark: Bool) async {
        let host = NSHostingView(rootView: AnyView(view.background(Color(nsColor: .windowBackgroundColor))))
        let window = NSWindow(contentRect: .init(origin: .init(x: -5000, y: -5000), size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(700))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.close()
    }
}
#endif
