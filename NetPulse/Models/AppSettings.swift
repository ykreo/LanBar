// NetPulse/Models/AppSettings.swift
// Copyright © 2025 ykreo. All rights reserved.

import Foundation

/// Главная структура, хранящая все настройки приложения.
struct AppSettings: Codable, Equatable {
    var devices: [Device]
    
    // MARK: - Общие настройки
    var sshKeyPath: String
    var checkHost: String
    var launchAtLogin: Bool
    var hideDockIcon: Bool
    var backgroundCheckInterval: TimeInterval
    var checkForUpdatesAutomatically: Bool

    /// Создает пустые настройки по умолчанию, чтобы направить пользователя на самостоятельную конфигурацию.
    static func defaultSettings() -> AppSettings {
        return AppSettings(
            devices: [], // Устройства по умолчанию пустые
            sshKeyPath: "", // Путь к ключу должен быть установлен пользователем вручную для большей безопасности
            checkHost: "1.1.1.1",
            launchAtLogin: false,
            hideDockIcon: false,
            backgroundCheckInterval: 60.0,
            checkForUpdatesAutomatically: true
        )
    }
}
