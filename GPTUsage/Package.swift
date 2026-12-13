// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GPTQuotaBar",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "GPTQuotaBar", targets: ["GPTQuotaBar"])],
    targets: [.executableTarget(name: "GPTQuotaBar")]
)
