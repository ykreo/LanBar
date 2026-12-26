// LanBar/Features/Settings/SettingsView.swift
import SwiftUI
import ServiceManagement
import OSLog
import LanBarCore

/// Настройки правятся в черновике `draft` и применяются только по кнопке «Сохранить».
struct SettingsView: View {
    @EnvironmentObject private var networkManager: NetworkManager
    @EnvironmentObject private var settingsManager: SettingsManager
    @Environment(\.dismiss) private var dismiss

    @State private var draft = AppSettings()
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                DevicesTab(draft: $draft).tabItem { Label("settings.tab.devices", systemImage: "desktopcomputer") }
                GeneralTab(draft: $draft).tabItem { Label("settings.tab.general", systemImage: "gearshape") }
            }
            .padding([.top, .horizontal], 12)
            Divider()
            HStack {
                if !Validation.isValid(draft) {
                    Label("settings.invalid", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                Spacer()
                Button("common.cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("common.save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!Validation.isValid(draft))
            }
            .padding(16)
        }
        .frame(width: 560, height: 560)
        .onAppear { draft = settingsManager.settings }
        .alert("alert.launch.title", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorText ?? "") }
    }

    private func save() {
        if draft.launchAtLogin != settingsManager.settings.launchAtLogin {
            do {
                if draft.launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                draft.launchAtLogin = settingsManager.settings.launchAtLogin
                errorText = error.localizedDescription
                return
            }
        }
        settingsManager.applyAndSave(draft)
        (NSApp.delegate as? AppDelegate)?.updateActivationPolicy()
        networkManager.schedule(fast: false)
        dismiss()
    }
}

// MARK: - Устройства

private struct DevicesTab: View {
    @Binding var draft: AppSettings
    @State private var selection: Device.ID?
    @State private var editing: Device?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            List(selection: $selection) {
                ForEach(draft.devices) { device in
                    HStack(spacing: 12) {
                        Image(systemName: device.icon).font(.title3).foregroundStyle(.tint).frame(width: 28)
                        VStack(alignment: .leading) {
                            Text(device.name).fontWeight(.medium)
                            Text(device.host).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !Validation.isDevice(device) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                        Button("common.edit") { editing = device }
                    }
                    .padding(.vertical, 4)
                    .tag(device.id)
                }
                .onMove { draft.devices.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            HStack {
                Button { editing = Device(name: "", host: "") } label: { Image(systemName: "plus") }.help("help.device.add")
                Button { draft.devices.removeAll { $0.id == selection } } label: { Image(systemName: "minus") }
                    .disabled(selection == nil).help("help.device.remove")
            }
        }
        .padding(12)
        .sheet(item: $editing) { device in
            DeviceEditView(device: device) { saved in
                if let i = draft.devices.firstIndex(where: { $0.id == saved.id }) {
                    draft.devices[i] = saved
                } else {
                    draft.devices.append(saved)
                }
            }
        }
    }
}

struct DeviceEditView: View {
    @State var device: Device
    let onSave: (Device) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var editingAction: CustomAction?
    @State private var isDetecting = false
    @State private var detectFailed = false

    private let icons = ["desktopcomputer", "pc", "laptopcomputer", "server.rack", "externaldrive.connected.to.line.below",
                         "tv", "gamecontroller", "printer", "camera", Device.routerIcon]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("device.edit.section.general") {
                    TextField("device.edit.field.name", text: $device.name)
                    TextField("device.edit.field.host", text: $device.host, prompt: Text(verbatim: "192.168.1.10"))
                    TextField("device.edit.field.user", text: $device.user)
                    LabeledContent("device.edit.field.mac") {
                        TextField("", text: $device.macAddress, prompt: Text(verbatim: "AA:BB:CC:DD:EE:FF")).labelsHidden()
                        Button("device.edit.mac.detect", action: detectMAC)
                            .disabled(isDetecting || !Validation.isHost(device.host))
                    }
                    if detectFailed { Text("device.edit.mac.failed").font(.caption).foregroundStyle(.orange) }
                    Picker("device.edit.field.icon", selection: $device.icon) {
                        ForEach(icons, id: \.self) { Image(systemName: $0).tag($0) }
                    }
                }
                Section {
                    ForEach(device.actions) { action in
                        HStack {
                            Image(systemName: action.icon).frame(width: 24)
                            VStack(alignment: .leading) {
                                Text(action.name)
                                Text(action.kind == .wakeOnLan ? "Wake-on-LAN" : action.command)
                                    .font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button("common.edit") { editingAction = action }
                            Button { device.actions.removeAll { $0.id == action.id } } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).help("help.action.remove")
                        }
                    }
                    .onMove { device.actions.move(fromOffsets: $0, toOffset: $1) }
                    HStack {
                        Button("help.action.add") {
                            editingAction = CustomAction(name: String(localized: "action.new.name"))
                        }
                        Spacer()
                        Menu("device.edit.preset") {
                            Button("Windows") { applyPreset(restart: "shutdown /r /t 0", off: "shutdown /s /t 0") }
                            Button("Linux / macOS") { applyPreset(restart: "sudo reboot", off: "sudo shutdown -h now") }
                            Button("OpenWrt") { applyPreset(restart: "reboot", off: nil) }
                        }
                        .fixedSize()
                        .help("device.edit.preset.help")
                    }
                } header: { Text("device.edit.section.actions") }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("common.cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("common.save") { onSave(device); dismiss() }
                    .keyboardShortcut(.defaultAction).disabled(!Validation.isDevice(device))
            }
            .padding(16)
        }
        .frame(width: 500, height: 540)
        .sheet(item: $editingAction) { action in
            ActionEditView(action: action) { saved in
                if let i = device.actions.firstIndex(where: { $0.id == saved.id }) {
                    device.actions[i] = saved
                } else {
                    device.actions.append(saved)
                }
            }
        }
    }

    private func detectMAC() {
        isDetecting = true
        Task {
            let mac = await Reachability.lookupMAC(device.host)
            if let mac { device.macAddress = mac }
            detectFailed = mac == nil
            isDetecting = false
        }
    }

    /// Заменяет кнопки питания готовым набором; остальные кнопки и запасная команда роутера остаются.
    private func applyPreset(restart: String, off: String?) {
        let oldWake = device.actions.first { $0.kind == .wakeOnLan }
        let others = device.actions.filter { $0.kind != .wakeOnLan && !["arrow.clockwise", "power.dotted"].contains($0.icon) }
        var actions: [CustomAction] = []
        if off != nil {
            actions.append(oldWake ?? CustomAction(name: String(localized: "action.preset.on"), kind: .wakeOnLan, icon: "power", displayCondition: .ifOffline))
        }
        actions.append(CustomAction(name: String(localized: "action.preset.restart"), command: restart, icon: "arrow.clockwise"))
        if let off { actions.append(CustomAction(name: String(localized: "action.preset.off"), command: off, icon: "power.dotted")) }
        device.actions = actions + others
    }
}

private struct ActionEditView: View {
    @State var action: CustomAction
    let onSave: (CustomAction) -> Void
    @Environment(\.dismiss) private var dismiss

    private let icons = ["power", "power.dotted", "arrow.clockwise", "terminal", "arrow.up.arrow.down", "play", "pause", "stop", "bell", "eject", "moon.stars"]

    private var isValid: Bool {
        !action.name.trimmingCharacters(in: .whitespaces).isEmpty
            && (action.kind == .wakeOnLan || !action.command.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("action.edit.field.name", text: $action.name)
                Picker("action.edit.field.kind", selection: $action.kind) {
                    Text("action.kind.ssh").tag(CustomAction.Kind.ssh)
                    Text("Wake-on-LAN").tag(CustomAction.Kind.wakeOnLan)
                }
                Section {
                    TextField(action.kind == .ssh ? "action.edit.field.command" : "action.edit.field.routerCommand", text: $action.command)
                        .font(.body.monospaced())
                } footer: {
                    if action.kind == .wakeOnLan { Text("action.edit.wake.hint").font(.caption).foregroundStyle(.secondary) }
                }
                Picker("action.edit.field.icon", selection: $action.icon) {
                    ForEach(icons, id: \.self) { Image(systemName: $0).tag($0) }
                }
                Picker("action.edit.field.condition", selection: $action.displayCondition) {
                    Text("condition.always").tag(CustomAction.DisplayCondition.always)
                    Text("condition.ifOnline").tag(CustomAction.DisplayCondition.ifOnline)
                    Text("condition.ifOffline").tag(CustomAction.DisplayCondition.ifOffline)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("common.cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("common.save") { onSave(action); dismiss() }.keyboardShortcut(.defaultAction).disabled(!isValid)
            }
            .padding(16)
        }
        .frame(width: 460, height: 400)
    }
}

// MARK: - Общие

private struct GeneralTab: View {
    @EnvironmentObject private var settingsManager: SettingsManager
    @EnvironmentObject private var updateManager: UpdateManager
    @Binding var draft: AppSettings
    @State private var confirmReset = false

    private let intervals: [TimeInterval] = [10, 30, 60, 120, 300, 600]

    var body: some View {
        Form {
            Section("settings.group.behavior") {
                Toggle("settings.row.launchAtLogin.title", isOn: $draft.launchAtLogin)
                Toggle("settings.row.hideDockIcon.title", isOn: $draft.hideDockIcon)
                Toggle("settings.row.notifications.title", isOn: $draft.notificationsEnabled)
                Picker("settings.row.checkInterval.title", selection: $draft.backgroundCheckInterval) {
                    // Своё значение из старых настроек тоже показываем.
                    ForEach(Array(Set(intervals + [draft.backgroundCheckInterval])).sorted(), id: \.self) { value in
                        Text(String(format: NSLocalizedString("common.seconds", comment: ""), Int(value))).tag(value)
                    }
                }
            }
            Section("settings.group.network") {
                TextField("settings.field.checkHost.title", text: $draft.checkHost)
                LabeledContent("settings.row.sshKey.title") {
                    TextField("", text: $draft.sshKeyPath, prompt: Text("settings.sshKey.default")).labelsHidden()
                    Button("ssh.edit.button.select", action: pickKey)
                }
                if !Validation.isSSHKey(draft.sshKeyPath) {
                    Text("ssh.error.invalid_key_path").font(.caption).foregroundStyle(.orange)
                }
                LabeledContent("settings.row.knownHosts.title") {
                    Button("settings.button.reset") { confirmReset = true }
                }
                .help("settings.row.knownHosts.help")
            }
            Section("settings.group.config") {
                LabeledContent("settings.row.importExport.title") {
                    Button("settings.button.import") { if let new = settingsManager.importSettings() { draft = new } }
                    Button("settings.button.export") { settingsManager.exportSettings() }
                }
            }
            Section("settings.group.updates") {
                Toggle("settings.row.autoCheckUpdates.title", isOn: $draft.checkForUpdatesAutomatically)
                LabeledContent("settings.row.currentVersion.title") {
                    Text(settingsManager.appVersion).monospacedDigit()
                    Button("settings.button.checkNow") { Task { await updateManager.checkForUpdates(silently: false) } }
                        .disabled(updateManager.isChecking)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("settings.knownHosts.confirm", isPresented: $confirmReset) {
            Button("settings.button.reset", role: .destructive) {
                try? FileManager.default.removeItem(atPath: (SSH.knownHosts as NSString).expandingTildeInPath)
            }
        } message: { Text("settings.row.knownHosts.help") }
    }

    private func pickKey() {
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        if panel.runModal() == .OK, let url = panel.url { draft.sshKeyPath = url.path }
    }
}
