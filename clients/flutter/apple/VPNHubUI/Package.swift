// swift-tools-version: 5.9
// The iPhone and Mac screens of VPN-HUB, in SwiftUI. The app logic stays
// in Dart (lib/native_bridge.dart); the host app connects the two through
// a Backend.
import PackageDescription

let package = Package(
    name: "VPNHubUI",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "VPNHubUI", targets: ["VPNHubUI"]),
    ],
    targets: [
        .target(name: "VPNHubUI"),
    ]
)
