// swift-tools-version: 5.10
import PackageDescription

// Логика LanBar без интерфейса: модели, Wake-on-LAN, SSH, проверка сети.
// Вынесена отдельно, чтобы её можно было тестировать командой `swift test`.
let package = Package(
    name: "LanBarCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "LanBarCore", targets: ["LanBarCore"])],
    targets: [
        .target(name: "LanBarCore"),
        .testTarget(name: "LanBarCoreTests", dependencies: ["LanBarCore"]),
    ]
)
