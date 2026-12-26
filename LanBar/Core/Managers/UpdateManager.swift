// LanBar/Core/Managers/UpdateManager.swift
import SwiftUI
import OSLog
import LanBarCore

private struct GitHubRelease: Decodable {
    let tagName: String, htmlUrl: String
    enum CodingKeys: String, CodingKey { case tagName = "tag_name", htmlUrl = "html_url" }
}

/// Проверяет релизы на GitHub. Сам ничего не скачивает: открывает страницу релиза.
@MainActor
final class UpdateManager: ObservableObject {
    static let repository = URL(string: "https://github.com/ykreo/LanBar")!
    private let api = URL(string: "https://api.github.com/repos/ykreo/LanBar/releases/latest")!

    @Published private(set) var isChecking = false

    func checkForUpdates(silently: Bool) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: api)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
            if Validation.isNewer(release.tagName, than: current) {
                offer(release)
            } else if !silently {
                alert("alert.no_update.title", "alert.no_update.message")
            }
        } catch {
            Logger.app.error("Проверка обновлений: \(error.localizedDescription)")
            if !silently { alert("alert.update_error.title", "alert.update_error.message") }
        }
    }

    private func offer(_ release: GitHubRelease) {
        let box = NSAlert()
        box.messageText = String(localized: "alert.update.title")
        box.informativeText = String(format: NSLocalizedString("alert.update.available", comment: ""), release.tagName)
        box.addButton(withTitle: String(localized: "alert.update.button.download"))
        box.addButton(withTitle: String(localized: "alert.update.button.later"))
        // Открываем только страницу своего репозитория.
        if box.runModal() == .alertFirstButtonReturn, let url = URL(string: release.htmlUrl), url.scheme == "https", url.host == "github.com" {
            NSWorkspace.shared.open(url)
        }
    }

    private func alert(_ title: String.LocalizationValue, _ text: String.LocalizationValue) {
        let box = NSAlert()
        box.messageText = String(localized: title)
        box.informativeText = String(localized: text)
        box.runModal()
    }
}
