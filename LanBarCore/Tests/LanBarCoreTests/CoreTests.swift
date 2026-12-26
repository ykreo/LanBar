import XCTest
@testable import LanBarCore

final class CoreTests: XCTestCase {
    // MARK: Wake-on-LAN

    func testMACFormats() {
        for text in ["AA:BB:CC:01:02:03", "aa-bb-cc-01-02-03", "AABBCC010203", " aa:bb:cc:1:2:3 "] {
            XCTAssertEqual(MACAddress(text)?.description, "AA:BB:CC:01:02:03", text)
        }
        for text in ["", "AA:BB:CC:01:02", "AA:BB:CC:01:02:GG", "FF:FF:FF:FF:FF:FF", "00:00:00:00:00:00", "+A:BB:CC:01:02:03"] {
            XCTAssertNil(MACAddress(text), text)
        }
    }

    func testMagicPacket() {
        let mac = MACAddress("AA:BB:CC:01:02:03")!
        let packet = WakeOnLan.magicPacket(for: mac)
        XCTAssertEqual(packet.count, 102)
        XCTAssertEqual(Array(packet[0..<6]), [UInt8](repeating: 0xFF, count: 6))
        for i in 0..<16 { XCTAssertEqual(Array(packet[(6 + i * 6)..<(12 + i * 6)]), mac.bytes) }
    }

    func testFindMAC() {
        XCTAssertEqual(MACAddress.find(in: "? (192.168.1.5) at a:b:cc:1:2:3 on en0")?.description, "0A:0B:CC:01:02:03")
        XCTAssertNil(MACAddress.find(in: "? (192.168.1.5) at (incomplete) on en0"))
    }

    // MARK: Перенос настроек NetPulse 2.0

    func testLegacySettings() throws {
        let json = """
        {"devices":[{"id":"7B0B6C1E-0000-4000-8000-000000000001","name":"PC","host":"192.168.1.50","user":"me",
        "icon":"desktopcomputer","sortOrder":1,"actions":[
        {"id":"7B0B6C1E-0000-4000-8000-000000000002","name":"On","command":"/usr/bin/etherwake -i br-lan AA:BB:CC:01:02:03","icon":"power","displayCondition":"Если офлайн"},
        {"id":"7B0B6C1E-0000-4000-8000-000000000003","name":"Off","command":"sudo shutdown -h now","icon":"restart","displayCondition":"Если онлайн"}]}],
        "sshKeyPath":"","checkHost":"1.1.1.1","launchAtLogin":true,"hideDockIcon":true,"backgroundCheckInterval":60,"checkForUpdatesAutomatically":false}
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        let pc = settings.devices[0]
        XCTAssertEqual(pc.macAddress, "AA:BB:CC:01:02:03")
        XCTAssertEqual(pc.actions.map(\.kind), [.wakeOnLan, .ssh])
        XCTAssertEqual(pc.actions[0].command, "/usr/bin/etherwake -i br-lan AA:BB:CC:01:02:03")
        XCTAssertEqual(pc.actions[1].icon, "arrow.clockwise")
        XCTAssertTrue(settings.notificationsEnabled)
        XCTAssertTrue(settings.launchAtLogin)
        XCTAssertTrue(Validation.isValid(settings))
        // Сохранение и повторное чтение ничего не теряют.
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)), settings)
    }

    // MARK: Проверки ввода

    func testHosts() {
        for ok in ["192.168.1.1", "example.com", "nas", "pc.local", "a.technology"] { XCTAssertTrue(Validation.isHost(ok), ok) }
        for bad in ["", "-oProxyCommand=x", "192.168.1.300", "1.2.3", "a b", "a;b", "-c"] { XCTAssertFalse(Validation.isHost(bad), bad) }
    }

    func testDeviceRules() {
        let wake = CustomAction(name: "On", kind: .wakeOnLan)
        XCTAssertTrue(Validation.isDevice(Device(name: "TV", host: "192.168.1.9")))
        XCTAssertFalse(Validation.isDevice(Device(name: "PC", host: "192.168.1.9", actions: [wake])))
        XCTAssertTrue(Validation.isDevice(Device(name: "PC", host: "192.168.1.9", macAddress: "AA:BB:CC:01:02:03", actions: [wake])))
        XCTAssertFalse(Validation.isDevice(Device(name: "PC", host: "192.168.1.9", actions: [CustomAction(name: "x", command: "ls")])))
    }

    func testVersions() {
        XCTAssertTrue(Validation.isNewer("v3.0.1", than: "3.0.0"))
        XCTAssertTrue(Validation.isNewer("v3.10", than: "3.9.9"))
        XCTAssertFalse(Validation.isNewer("v3.0.0", than: "3.0"))
        XCTAssertFalse(Validation.isNewer("v2.0.0", than: "3.0.0"))
    }

    // MARK: SSH и процессы

    func testSSHArgumentsCannotInjectOptions() {
        let args = SSH.arguments(user: "-oProxyCommand=x", host: "h", keyPath: "", command: "reboot")
        XCTAssertEqual(args.suffix(5), ["-l", "-oProxyCommand=x", "--", "h", "reboot"])
        XCTAssertFalse(args.contains("StrictHostKeyChecking=no"))
    }

    func testRebootDisconnectIsSuccess() {
        func out(_ code: Int32, _ err: String) -> ProcessRunner.Output { .init(stdout: "", stderr: err, exitCode: code, timedOut: false) }
        XCTAssertTrue(SSH.isSuccess(out(255, "Connection to 192.168.1.1 closed by remote host.")))
        XCTAssertFalse(SSH.isSuccess(out(255, "Permission denied (publickey).")))
        XCTAssertFalse(SSH.isSuccess(out(255, "kex_exchange_identification: Connection closed by remote host")))
        XCTAssertFalse(SSH.isSuccess(out(1, "")))
    }

    func testLongStderrDoesNotHang() async {
        let r = await ProcessRunner.run("/bin/sh", ["-c", "head -c 300000 /dev/zero | tr '\\0' x >&2; echo ok"], timeout: 10)
        XCTAssertEqual(r.stdout, "ok\n")
        XCTAssertEqual(r.stderr.count, 300_000)
    }

    func testTimeout() async {
        let start = Date()
        let r = await ProcessRunner.run("/bin/sleep", ["20"], timeout: 0.5)
        XCTAssertTrue(r.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    // MARK: Доступность

    func testPingParser() {
        XCTAssertEqual(Reachability.parsePing("64 bytes from 1.1.1.1: icmp_seq=0 ttl=60 time=4.402 ms"), 4.402)
        XCTAssertNil(Reachability.parsePing("1 packets transmitted, 0 packets received"))
    }

    func testUnreachableHostIsOffline() async {
        // 192.0.2.0/24 зарезервирована для документации, там никогда никого нет.
        let latency = await Reachability.check("192.0.2.55")
        XCTAssertNil(latency)
    }

    func testRefusedPortMeansAlive() async {
        let latency = await Reachability.tcp("127.0.0.1", port: 1)
        XCTAssertNotNil(latency)
    }
}
