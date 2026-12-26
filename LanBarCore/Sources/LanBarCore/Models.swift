import Foundation

/// Кнопка действия у устройства.
public struct CustomAction: Codable, Equatable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case ssh
        case wakeOnLan
        public var id: String { rawValue }
    }

    /// Русские rawValue — формат файла настроек NetPulse 2.0, менять их нельзя.
    public enum DisplayCondition: String, Codable, CaseIterable, Identifiable, Sendable {
        case always = "Всегда"
        case ifOnline = "Если онлайн"
        case ifOffline = "Если офлайн"
        public var id: String { rawValue }
    }

    public var id: UUID
    public var name: String
    public var kind: Kind
    /// Для SSH — команда. Для Wake-on-LAN — необязательная запасная команда, которую выполнит роутер.
    public var command: String
    public var icon: String
    public var displayCondition: DisplayCondition

    public init(id: UUID = UUID(), name: String, kind: Kind = .ssh, command: String = "",
                icon: String = "terminal", displayCondition: DisplayCondition = .ifOnline) {
        self.id = id
        self.name = name
        self.kind = kind
        self.command = command
        self.icon = icon
        self.displayCondition = displayCondition
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        command = try c.decodeIfPresent(String.self, forKey: .command) ?? ""
        let savedIcon = try c.decodeIfPresent(String.self, forKey: .icon) ?? "terminal"
        // «restart» в SF Symbols — это треугольник перемотки, а не перезагрузка.
        icon = savedIcon == "restart" ? "arrow.clockwise" : savedIcon
        displayCondition = try c.decodeIfPresent(DisplayCondition.self, forKey: .displayCondition) ?? .ifOnline
        // В NetPulse 2.0 типа не было: включение ПК узнаём по команде etherwake.
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind)
            ?? (command.contains("etherwake") ? .wakeOnLan : .ssh)
    }

    public func isVisible(isOnline: Bool) -> Bool {
        switch displayCondition {
        case .always: return true
        case .ifOnline: return isOnline
        case .ifOffline: return !isOnline
        }
    }
}

/// Устройство в сети.
public struct Device: Codable, Identifiable, Equatable, Hashable, Sendable {
    public static let routerIcon = "wifi.router"

    public var id: UUID
    public var name: String
    public var host: String
    public var user: String
    public var macAddress: String
    public var icon: String
    public var actions: [CustomAction]
    public var sortOrder: Int

    public init(id: UUID = UUID(), name: String, host: String, user: String = "", macAddress: String = "",
                icon: String = "desktopcomputer", actions: [CustomAction] = [], sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.host = host
        self.user = user
        self.macAddress = macAddress
        self.icon = icon
        self.actions = actions
        self.sortOrder = sortOrder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        host = try c.decode(String.self, forKey: .host)
        user = try c.decodeIfPresent(String.self, forKey: .user) ?? ""
        icon = try c.decodeIfPresent(String.self, forKey: .icon) ?? "desktopcomputer"
        actions = try c.decodeIfPresent([CustomAction].self, forKey: .actions) ?? []
        sortOrder = try c.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        let savedMAC = try c.decodeIfPresent(String.self, forKey: .macAddress) ?? ""
        // MAC из старой команды etherwake переносим в отдельное поле.
        macAddress = savedMAC.isEmpty
            ? actions.lazy.filter { $0.kind == .wakeOnLan }.compactMap { MACAddress.find(in: $0.command)?.description }.first ?? ""
            : savedMAC
    }

    public var needsMAC: Bool { actions.contains { $0.kind == .wakeOnLan } }
    public var needsSSH: Bool { actions.contains { $0.kind == .ssh } }
}

/// Все настройки приложения.
public struct AppSettings: Codable, Equatable, Sendable {
    public var devices: [Device]
    /// Пустая строка — ssh сам возьмёт ключ по умолчанию.
    public var sshKeyPath: String
    public var checkHost: String
    public var launchAtLogin: Bool
    public var hideDockIcon: Bool
    public var backgroundCheckInterval: TimeInterval
    public var checkForUpdatesAutomatically: Bool
    public var notificationsEnabled: Bool

    public init(devices: [Device] = [], sshKeyPath: String = "", checkHost: String = "1.1.1.1",
                launchAtLogin: Bool = false, hideDockIcon: Bool = true, backgroundCheckInterval: TimeInterval = 60,
                checkForUpdatesAutomatically: Bool = true, notificationsEnabled: Bool = true) {
        self.devices = devices
        self.sshKeyPath = sshKeyPath
        self.checkHost = checkHost
        self.launchAtLogin = launchAtLogin
        self.hideDockIcon = hideDockIcon
        self.backgroundCheckInterval = backgroundCheckInterval
        self.checkForUpdatesAutomatically = checkForUpdatesAutomatically
        self.notificationsEnabled = notificationsEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        devices = try c.decodeIfPresent([Device].self, forKey: .devices) ?? []
        sshKeyPath = try c.decodeIfPresent(String.self, forKey: .sshKeyPath) ?? d.sshKeyPath
        checkHost = try c.decodeIfPresent(String.self, forKey: .checkHost) ?? d.checkHost
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        hideDockIcon = try c.decodeIfPresent(Bool.self, forKey: .hideDockIcon) ?? d.hideDockIcon
        let interval = try c.decodeIfPresent(TimeInterval.self, forKey: .backgroundCheckInterval) ?? d.backgroundCheckInterval
        backgroundCheckInterval = min(max(interval, 10), 3600)
        checkForUpdatesAutomatically = try c.decodeIfPresent(Bool.self, forKey: .checkForUpdatesAutomatically) ?? d.checkForUpdatesAutomatically
        notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? d.notificationsEnabled
    }
}
