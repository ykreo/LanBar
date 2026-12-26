// LanBar/Features/Menu/MenuView.swift
import SwiftUI
import LanBarCore

struct MenuView: View {
    @EnvironmentObject private var manager: NetworkManager
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss

    private var maxListHeight: CGFloat { (NSScreen.main?.visibleFrame.height ?? 800) * 0.7 }

    var body: some View {
        VStack(spacing: 0) {
            header
            if settings.settings.devices.isEmpty {
                emptyState
            } else {
                // Прокрутка появляется, только если список не помещается на экран.
                ViewThatFits(in: .vertical) {
                    list
                    ScrollView { list }
                }
                .frame(maxHeight: maxListHeight)
            }
            Divider()
            footer
        }
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { manager.schedule(fast: true) }
        .onDisappear { manager.schedule(fast: false) }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("LanBar").font(.headline)
            Spacer()
            Image(systemName: "globe").foregroundStyle(manager.internetStatus.color)
            Text("device.internet").foregroundStyle(.secondary)
            if let latency = manager.internetStatus.latency {
                LatencyText(latency: latency)
            } else {
                Text(manager.internetStatus.label).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
    }

    private var list: some View {
        VStack(spacing: 8) {
            ForEach(settings.settings.devices) { DeviceCard(device: $0) }
        }
        .padding(.horizontal, 12).padding(.bottom, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "desktopcomputer.and.arrow.down").font(.system(size: 36)).foregroundStyle(.secondary)
            Text("menu.unconfigured.title").font(.headline)
            Text("menu.unconfigured.description").multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("menu.unconfigured.button", action: showSettings).buttonStyle(.borderedProminent)
        }
        .padding(24)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button { Task { await manager.updateAllStatuses() } } label: { Image(systemName: "arrow.clockwise") }
                .disabled(manager.isUpdating).help("menu.footer.refresh")
            Button { openWindow(id: "about"); dismiss() } label: { Image(systemName: "info.circle") }
                .help("menu.footer.about.tooltip")
            Spacer()
            Button("menu.footer.settings", action: showSettings).keyboardShortcut(",")
            Button("menu.footer.quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func showSettings() { openSettings(); dismiss() }
}

private struct LatencyText: View {
    let latency: Double
    var body: some View {
        Text(latency < 1 ? "<1 ms" : "\(Int(latency.rounded())) ms").monospacedDigit().foregroundStyle(.secondary)
    }
}

private struct DeviceCard: View {
    @EnvironmentObject private var manager: NetworkManager
    let device: Device

    private var status: DeviceStatus { manager.deviceStatuses[device.id] ?? DeviceStatus() }
    private var isBusy: Bool { manager.busyDevices.contains(device.id) }
    private var actions: [CustomAction] {
        device.actions.filter { $0.isVisible(isOnline: status.state == .online) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: device.icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(status.color)
                    .frame(width: 34, height: 34)
                    .background(status.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 1) {
                    Text(device.name).fontWeight(.medium).lineLimit(1)
                    Text(isBusy ? "status.executing" : status.label).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if isBusy {
                    ProgressView().controlSize(.small)
                } else if let latency = status.latency {
                    LatencyText(latency: latency).font(.caption)
                }
            }
            if !actions.isEmpty {
                // До двух кнопок в ряд: длинные названия не обрезаются.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: min(actions.count, 2)), spacing: 8) {
                    ForEach(actions) { ActionButton(action: $0, device: device) }
                }
                .disabled(isBusy)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }
}

private struct ActionButton: View {
    @EnvironmentObject private var manager: NetworkManager
    let action: CustomAction
    let device: Device

    var body: some View {
        if action.kind == .wakeOnLan {
            button.buttonStyle(.borderedProminent)   // главная кнопка — включение
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private var button: some View {
        Button { manager.execute(action, on: device) } label: {
            Label(action.name, systemImage: action.icon).lineLimit(1).frame(maxWidth: .infinity)
        }
    }
}
