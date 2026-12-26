import Foundation
import Network

public enum Reachability {
    /// Порты для проверки компьютеров, которые не отвечают на ping (Windows по умолчанию его блокирует):
    /// служба RPC, обнаружение устройств, общий доступ к файлам, удалённый рабочий стол, SSH.
    static let fallbackPorts: [UInt16] = [135, 5357, 445, 3389, 22]

    /// Задержка в миллисекундах или nil, если устройство не отвечает.
    public static func check(_ host: String, tcpFallback: Bool = true) async -> Double? {
        guard Validation.isHost(host) else { return nil }
        // Вторая попытка нужна, чтобы один потерянный пакет не давал ложное «офлайн».
        for _ in 0..<2 {
            let result = await ProcessRunner.run("/sbin/ping", ["-c", "1", "-W", "1500", host], timeout: 5)
            if result.exitCode == 0, let ms = parsePing(result.stdout) { return ms }
        }
        guard tcpFallback else { return nil }
        return await withTaskGroup(of: Double?.self) { group in
            for port in fallbackPorts { group.addTask { await tcp(host, port: port) } }
            for await ms in group where ms != nil { group.cancelAll(); return ms }
            return nil
        }
    }

    static func parsePing(_ output: String) -> Double? {
        guard let start = output.range(of: "time="),
              let end = output[start.upperBound...].range(of: " ms") else { return nil }
        return Double(output[start.upperBound..<end.lowerBound])
    }

    /// Ответом считается и открытый порт, и явный отказ: отказать может только включённое устройство.
    static func tcp(_ host: String, port: UInt16, timeout: TimeInterval = 1.5) async -> Double? {
        let connection = NWConnection(host: .init(host), port: .init(rawValue: port)!, using: .tcp)
        let queue = DispatchQueue(label: "lanbar.tcp")
        let start = Date()
        return await withCheckedContinuation { continuation in
            nonisolated(unsafe) var finished = false   // меняется только внутри queue
            @Sendable func finish(_ alive: Bool) {
                guard !finished else { return }
                finished = true
                connection.cancel()
                continuation.resume(returning: alive ? Date().timeIntervalSince(start) * 1000 : nil)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .waiting(.posix(.ECONNREFUSED)), .failed(.posix(.ECONNREFUSED)): finish(true)
                case .failed: finish(false)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }

    /// MAC устройства из таблицы соседей macOS. Работает, если устройство недавно было в сети.
    public static func lookupMAC(_ host: String) async -> String? {
        guard Validation.isHost(host) else { return nil }
        _ = await ProcessRunner.run("/sbin/ping", ["-c", "1", "-W", "1000", host], timeout: 3)
        let result = await ProcessRunner.run("/usr/sbin/arp", ["-n", host], timeout: 3)
        return MACAddress.find(in: result.stdout)?.description
    }
}
