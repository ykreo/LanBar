// LanBar/Application/AppDelegate.swift
import SwiftUI
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settingsManager: SettingsManager?
    private var networkManager: NetworkManager?
    private var updater: UpdateManager?

    func setup(settingsManager: SettingsManager, networkManager: NetworkManager, updater: UpdateManager) {
        self.settingsManager = settingsManager
        self.networkManager = networkManager
        self.updater = updater
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if Snapshot.runIfRequested() { return }
        #endif
        updateActivationPolicy()
        for name in [NSWindow.didBecomeMainNotification, NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityChanged), name: name, object: nil)
        }
        settingsManager?.finishMigrationIfNeeded()
        networkManager?.start()
        if settingsManager?.settings.checkForUpdatesAutomatically == true {
            Task { await updater?.checkForUpdates(silently: true) }
        }
    }

    @objc private func windowVisibilityChanged() {
        DispatchQueue.main.async { self.updateActivationPolicy() }
    }

    /// Показывает или прячет иконку в Dock. Пока открыто обычное окно, иконка видна.
    func updateActivationPolicy() {
        guard let settings = settingsManager?.settings else { return }
        let menuWindow: AnyClass? = NSClassFromString("SwiftUI._SwiftUI_MenuBarExtraWindow")
        let hasWindows = NSApp.windows.contains { window in
            window.isVisible && window.canBecomeMain && !(menuWindow.map { window.isKind(of: $0) } ?? false)
        }
        NSApp.setActivationPolicy(settings.hideDockIcon && !hasWindows ? .accessory : .regular)
        if hasWindows { NSApp.activate(ignoringOtherApps: true) }
    }
}
