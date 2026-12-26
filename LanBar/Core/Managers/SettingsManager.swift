// LanBar/Core/Managers/SettingsManager.swift
import SwiftUI
import UniformTypeIdentifiers
import ServiceManagement
import OSLog
import LanBarCore

@MainActor
final class SettingsManager: ObservableObject {
    private static let key = "appSettingsV4"
    private static let legacyDomain = "ykreo.NetPulse"

    @Published private(set) var settings: AppSettings
    private var needsMigration = false
    /// false — демо-режим: на диск ничего не пишем.
    private let persistent: Bool

    let appVersion: String
    let author = "ykreo"

    init(preview: AppSettings? = nil) {
        appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        persistent = preview == nil
        let decoder = JSONDecoder()
        if let preview {
            settings = preview
        } else if let data = UserDefaults.standard.data(forKey: Self.key) {
            if let saved = try? decoder.decode(AppSettings.self, from: data) {
                settings = saved
            } else {
                // Не затираем то, что не смогли прочитать.
                UserDefaults.standard.set(data, forKey: Self.key + ".unreadable")
                Logger.settings.error("Настройки не читаются, копия сохранена отдельно.")
                settings = AppSettings()
            }
        } else if let data = UserDefaults.standard.persistentDomain(forName: Self.legacyDomain)?[Self.key] as? Data,
                  let old = try? decoder.decode(AppSettings.self, from: data) {
            // Первый запуск после NetPulse: забираем устройства и кнопки, старый файл не трогаем.
            settings = old
            needsMigration = true
        } else {
            settings = AppSettings()
        }
    }

    /// Сохраняет перенесённые настройки и включает автозапуск, если он был включён в NetPulse.
    func finishMigrationIfNeeded() {
        guard needsMigration else { return }
        needsMigration = false
        save()
        if settings.launchAtLogin {
            do { try SMAppService.mainApp.register() } catch {
                Logger.settings.error("Автозапуск не включён: \(error.localizedDescription)")
            }
        }
        Logger.settings.info("Настройки NetPulse перенесены.")
    }

    func applyAndSave(_ newSettings: AppSettings) {
        var new = newSettings
        for i in new.devices.indices {
            new.devices[i].sortOrder = i
            if let mac = MACAddress(new.devices[i].macAddress) { new.devices[i].macAddress = mac.description }
        }
        settings = new
        save()
    }

    func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "lanbar_config.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(settings).write(to: url, options: .atomic)
        } catch { showError(error) }
    }

    /// Читает файл, но не применяет: пользователь увидит настройки в окне и сам нажмёт «Сохранить».
    func importSettings() -> AppSettings? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do { return try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: url)) } catch {
            showError(error)
            return nil
        }
    }

    private func showError(_ error: Error) {
        Logger.settings.error("\(error.localizedDescription)")
        NSAlert(error: error).runModal()
    }

    private func save() {
        guard persistent else { return }
        do { UserDefaults.standard.set(try JSONEncoder().encode(settings), forKey: Self.key) } catch {
            Logger.settings.error("Не удалось сохранить настройки: \(error.localizedDescription)")
        }
    }
}
