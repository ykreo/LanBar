// LanBar/LanBarApp.swift
import SwiftUI

@main
struct LanBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @StateObject private var settingsManager: SettingsManager
    @StateObject private var networkManager: NetworkManager
    @StateObject private var updateManager: UpdateManager

    init() {
        let settings = SettingsManager()
        let network = NetworkManager(settingsManager: settings)
        let updater = UpdateManager()
        _settingsManager = StateObject(wrappedValue: settings)
        _networkManager = StateObject(wrappedValue: network)
        _updateManager = StateObject(wrappedValue: updater)
        appDelegate.setup(settingsManager: settings, networkManager: network, updater: updater)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(networkManager)
                .environmentObject(settingsManager)
        } label: {
            MenuBarIcon(summary: networkManager.summary)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(networkManager)
                .environmentObject(settingsManager)
                .environmentObject(updateManager)
        }

        Window("window.title.about", id: "about") {
            AboutView()
                .environmentObject(settingsManager)
                .environmentObject(updateManager)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
    }
}

/// Иконка в строке меню. Состояние видно и по форме, и по цвету.
private struct MenuBarIcon: View {
    let summary: NetworkManager.Summary

    var body: some View {
        Image(nsImage: image).accessibilityLabel(Text("LanBar"))
    }

    // MenuBarExtra перекрашивает обычные символы, поэтому цвет задаём через AppKit.
    private var image: NSImage {
        let (name, color): (String, NSColor?) = switch summary {
        case .unknown: ("network", nil)
        case .allOnline: ("checkmark.circle.fill", .systemGreen)
        case .partial: ("circle.lefthalf.filled", .systemOrange)
        case .allOffline: ("xmark.circle.fill", .systemRed)
        }
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: "LanBar") ?? NSImage()
        guard let color, let colored = symbol.withSymbolConfiguration(.init(paletteColors: [color])) else {
            symbol.isTemplate = true
            return symbol
        }
        colored.isTemplate = false
        return colored
    }
}
