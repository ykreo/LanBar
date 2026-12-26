// LanBar/Core/Managers/NetworkManager.swift
import SwiftUI
import Network
import UserNotifications
import OSLog
import LanBarCore

@MainActor
final class NetworkManager: ObservableObject {
    enum Summary { case unknown, allOnline, partial, allOffline }

    @Published private(set) var deviceStatuses: [UUID: DeviceStatus] = [:]
    @Published private(set) var internetStatus = DeviceStatus()
    @Published private(set) var isUpdating = false
    /// Устройства, на которых сейчас выполняется команда или включение.
    @Published private(set) var busyDevices: Set<UUID> = []

    private let settingsManager: SettingsManager
    private var updateTask: Task<Void, Never>?
    private let pathMonitor = NWPathMonitor()
    private var hasNetwork = true
    /// true — снимки интерфейса: сеть не трогаем.
    private var isPreview = false

    /// Сколько ждать загрузки ПК после сигнала включения.
    private let wakeTimeout: TimeInterval = 120

    init(settingsManager: SettingsManager) {
        self.settingsManager = settingsManager
    }

    /// Готовые статусы для снимков интерфейса, без обращения к сети.
    init(settingsManager: SettingsManager, previewStatuses: [UUID: DeviceStatus], internet: DeviceStatus) {
        self.settingsManager = settingsManager
        deviceStatuses = previewStatuses
        internetStatus = internet
        isPreview = true
    }

    var summary: Summary {
        let states = settingsManager.settings.devices.map { deviceStatuses[$0.id]?.state ?? .unknown }
        if states.isEmpty || states.allSatisfy({ $0 == .unknown }) { return .unknown }
        let online = states.filter { $0 == .online }.count
        return online == states.count ? .allOnline : online == 0 ? .allOffline : .partial
    }

    // MARK: - Проверка статусов

    func start() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in self?.hasNetwork = ok }
        }
        pathMonitor.start(queue: .global(qos: .utility))
        if settingsManager.settings.notificationsEnabled {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        schedule(fast: false)
    }

    /// Пока меню открыто, проверяем каждые 5 секунд, иначе — по интервалу из настроек.
    func schedule(fast: Bool) {
        guard !isPreview else { return }
        updateTask?.cancel()
        updateTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.updateAllStatuses()
                let pause = fast ? 5 : self.settingsManager.settings.backgroundCheckInterval
                try? await Task.sleep(for: .seconds(pause))
            }
        }
    }

    func updateAllStatuses() async {
        guard !isUpdating else { return }
        isUpdating = true
        defer { isUpdating = false }

        let devices = settingsManager.settings.devices
        let checkHost = settingsManager.settings.checkHost
        async let internet = Reachability.check(checkHost, tcpFallback: false)

        await withTaskGroup(of: (Device, Double?).self) { group in
            for device in devices {
                group.addTask { (device, await Reachability.check(device.host)) }
            }
            for await (device, latency) in group {
                let old = deviceStatuses[device.id]?.state ?? .unknown
                let new = DeviceStatus(state: latency == nil ? .offline : .online, latency: latency)
                deviceStatuses[device.id] = new
                // Во время включения об устройстве сообщит wake().
                if !busyDevices.contains(device.id) { notifyChange(name: device.name, old: old, new: new.state) }
            }
        }
        let known = Set(settingsManager.settings.devices.map(\.id))
        deviceStatuses = deviceStatuses.filter { known.contains($0.key) }

        let latency = await internet
        let old = internetStatus.state
        internetStatus = DeviceStatus(state: latency == nil ? .offline : .online, latency: latency)
        notifyChange(name: String(localized: "device.internet"), old: old, new: internetStatus.state)
    }

    private func notifyChange(name: String, old: DeviceStatus.State, new: DeviceStatus.State) {
        guard old != .unknown, old != new else { return }
        // Mac сам потерял сеть (сон, Wi-Fi) — не засыпаем уведомлениями о каждом устройстве.
        if new == .offline && !hasNetwork { return }
        notify(name, String(localized: new == .online ? "status.online" : "status.offline"))
    }

    // MARK: - Действия

    func execute(_ action: CustomAction, on device: Device) {
        guard !busyDevices.contains(device.id) else { return }
        Task {
            busyDevices.insert(device.id)
            defer { busyDevices.remove(device.id) }
            switch action.kind {
            case .wakeOnLan: await wake(device, routerCommand: action.command)
            case .ssh: await runSSH(action, on: device)
            }
        }
    }

    private func runSSH(_ action: CustomAction, on device: Device) async {
        do {
            let output = try await SSH.run(user: device.user, host: device.host,
                                           keyPath: settingsManager.settings.sshKeyPath, command: action.command)
            notify("\(device.name): \(action.name)", output.isEmpty ? String(localized: "notification.command.success.body.empty") : output, always: true)
        } catch {
            fail(device, action.name, error)
        }
    }

    /// Включает ПК: сигнал прямо с Mac и, если задана, запасная команда на роутере.
    private func wake(_ device: Device, routerCommand: String) async {
        let title = "\(device.name): Wake-on-LAN"
        var errors: [String] = []
        var sent = false

        if let mac = MACAddress(device.macAddress) {
            do {
                _ = try await Task.detached { try WakeOnLan.send(to: mac) }.value
                sent = true
            } catch { errors.append(error.localizedDescription) }
        } else {
            errors.append(String(localized: "wake.error.mac"))
        }

        let command = routerCommand.trimmingCharacters(in: .whitespaces)
        if !command.isEmpty, let router = settingsManager.settings.devices.first(where: { $0.icon == Device.routerIcon }) {
            do {
                _ = try await SSH.run(user: router.user, host: router.host, keyPath: settingsManager.settings.sshKeyPath, command: command)
                sent = true
            } catch { errors.append("\(router.name): \(error.localizedDescription)") }
        }

        guard sent else {
            notify(title, errors.joined(separator: "\n"), always: true)
            return
        }

        let start = Date()
        while Date().timeIntervalSince(start) < wakeTimeout {
            if let latency = await Reachability.check(device.host) {
                deviceStatuses[device.id] = DeviceStatus(state: .online, latency: latency)
                let seconds = Int(Date().timeIntervalSince(start))
                notify(title, String(format: NSLocalizedString("wake.success", comment: ""), seconds), always: true)
                return
            }
            try? await Task.sleep(for: .seconds(2))
        }
        notify(title, String(localized: "wake.timeout"), always: true)
    }

    private func fail(_ device: Device, _ action: String, _ error: Error) {
        Logger.network.error("Команда не выполнена: \(error.localizedDescription)")
        notify("\(device.name): \(action)", String(localized: "notification.command.failed") + "\n" + error.localizedDescription, always: true)
    }

    /// always — ответ на нажатие кнопки, его показываем даже при выключенных уведомлениях о статусе.
    private func notify(_ title: String, _ body: String, always: Bool = false) {
        guard always || settingsManager.settings.notificationsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = String(body.prefix(500))
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
