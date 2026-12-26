import Foundation

/// Запуск системных программ (ping, ssh, arp) с ограничением по времени.
public enum ProcessRunner {
    public struct Output: Sendable {
        public let stdout: String
        public let stderr: String
        public let exitCode: Int32
        public let timedOut: Bool
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var _out = Data(), _err = Data(), _timedOut = false
        var out: Data { get { lock.withLock { _out } } set { lock.withLock { _out = newValue } } }
        var err: Data { get { lock.withLock { _err } } set { lock.withLock { _err = newValue } } }
        var timedOut: Bool { get { lock.withLock { _timedOut } } set { lock.withLock { _timedOut = newValue } } }
    }

    public static func run(_ path: String, _ arguments: [String], timeout: TimeInterval) async -> Output {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                let outPipe = Pipe(), errPipe = Pipe()
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = outPipe
                process.standardError = errPipe
                do { try process.run() } catch {
                    continuation.resume(returning: Output(stdout: "", stderr: error.localizedDescription, exitCode: -1, timedOut: false))
                    return
                }
                let box = Box()
                // Оба потока читаем одновременно, иначе длинный вывод ошибок подвесит программу.
                let group = DispatchGroup()
                DispatchQueue.global().async(group: group) { box.out = outPipe.fileHandleForReading.readDataToEndOfFile() }
                DispatchQueue.global().async(group: group) { box.err = errPipe.fileHandleForReading.readDataToEndOfFile() }
                let killer = DispatchWorkItem {
                    guard process.isRunning else { return }
                    box.timedOut = true
                    process.terminate()
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                process.waitUntilExit()
                killer.cancel()
                _ = group.wait(timeout: .now() + 2)
                continuation.resume(returning: Output(
                    stdout: String(decoding: box.out, as: UTF8.self),
                    stderr: String(decoding: box.err, as: UTF8.self),
                    exitCode: process.terminationStatus,
                    timedOut: box.timedOut
                ))
            }
        }
    }
}

public enum SSH {
    /// Отдельный файл с ключами устройств, чтобы не трогать общий known_hosts.
    public static let knownHosts = "~/.ssh/lanbar_known_hosts"

    public struct Failure: LocalizedError {
        public let message: String
        public var errorDescription: String? { message }
    }

    public static func arguments(user: String, host: String, keyPath: String, command: String) -> [String] {
        var args = [
            "-o", "BatchMode=yes",                      // не ждать пароль, которого никто не введёт
            "-o", "StrictHostKeyChecking=accept-new",   // запомнить устройство и отказать, если его подменили
            "-o", "UserKnownHostsFile=\(knownHosts)",
            "-o", "ConnectTimeout=5",
            "-o", "ServerAliveInterval=5",
            "-o", "ServerAliveCountMax=3",
        ]
        if !keyPath.isEmpty {
            args += ["-o", "IdentitiesOnly=yes", "-i", (keyPath as NSString).expandingTildeInPath]
        }
        return args + ["-l", user, "--", host, command]
    }

    public static func run(user: String, host: String, keyPath: String, command: String) async throws -> String {
        guard Validation.isUser(user), Validation.isHost(host) else { throw Failure(message: "Invalid SSH user or host") }
        let result = await ProcessRunner.run("/usr/bin/ssh", arguments(user: user, host: host, keyPath: keyPath, command: command), timeout: 60)
        if isSuccess(result) { return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) }
        if result.timedOut { throw Failure(message: "SSH timeout (60 s)") }
        let text = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        throw Failure(message: text.isEmpty ? "SSH exit code \(result.exitCode)" : text)
    }

    /// Перезагрузка и выключение обрывают связь со стороны устройства — это успех, а не ошибка.
    static func isSuccess(_ result: ProcessRunner.Output) -> Bool {
        if result.timedOut { return false }
        if result.exitCode == 0 { return true }
        return result.exitCode == 255 && result.stderr.contains("closed by remote host")
            && !result.stderr.contains("kex_exchange")
    }
}
