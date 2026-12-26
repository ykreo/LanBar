import Foundation

/// Проверка настроек. Чистые функции: ничего не меняют и не сохраняют.
public enum Validation {
    public static func isIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy {
            (1...3).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isNumber } && Int($0)! <= 255
        }
    }

    /// IP, домен или локальное имя вроде `nas` и `pc.local`. Имя не может начинаться с «-»,
    /// иначе ssh и ping приняли бы его за свой параметр.
    public static func isHost(_ text: String) -> Bool {
        if isIPv4(text) { return true }
        // Только цифры и точки, но не IP — скорее всего опечатка.
        if text.allSatisfy({ $0.isNumber || $0 == "." }) { return false }
        let pattern = #"^(?=.{1,253}$)[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    public static func isUser(_ text: String) -> Bool {
        !text.isEmpty && !text.hasPrefix("-") && text.rangeOfCharacter(from: .controlCharacters) == nil
            && text == text.trimmingCharacters(in: .whitespaces)
    }

    public static func isDevice(_ device: Device) -> Bool {
        !device.name.trimmingCharacters(in: .whitespaces).isEmpty
            && isHost(device.host)
            && (!device.needsSSH || isUser(device.user))
            && (device.macAddress.isEmpty ? !device.needsMAC : MACAddress(device.macAddress) != nil)
            && device.actions.allSatisfy { $0.kind == .wakeOnLan || !$0.command.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Пустой путь допустим: тогда ssh использует ключ по умолчанию.
    public static func isSSHKey(_ path: String) -> Bool {
        if path.isEmpty { return true }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: (path as NSString).expandingTildeInPath, isDirectory: &isDirectory)
            && !isDirectory.boolValue
    }

    public static func isValid(_ settings: AppSettings) -> Bool {
        isHost(settings.checkHost) && isSSHKey(settings.sshKeyPath) && settings.devices.allSatisfy(isDevice)
    }

    /// Новее ли версия `tag` (например, «v3.1.0»), чем `current`.
    public static func isNewer(_ tag: String, than current: String) -> Bool {
        func numbers(_ s: String) -> [Int] {
            s.drop { $0 == "v" || $0 == "V" }.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let a = numbers(tag), b = numbers(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}
