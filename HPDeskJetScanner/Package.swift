// swift-tools-version: 6.0
import Foundation
import PackageDescription

let brewPrefix = ProcessInfo.processInfo.environment["HOMEBREW_PREFIX"] ?? "/opt/homebrew"

let package = Package(
    name: "HPDeskJetScanner",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(
            name: "HPDeskJetScanner",
            targets: ["HPDeskJetScanner"]
        )
    ],
    targets: [
        .target(
            name: "CLibUSB",
            path: "Sources/CLibUSB",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-I\(brewPrefix)/include"])
            ],
            linkerSettings: [
                .linkedLibrary("usb-1.0"),
                .unsafeFlags(["-L\(brewPrefix)/lib"])
            ]
        ),
        .executableTarget(
            name: "HPDeskJetScanner",
            dependencies: ["CLibUSB"],
            path: "Sources/HPDeskJetScanner",
            swiftSettings: [
                .unsafeFlags(["-I\(brewPrefix)/include"])
            ],
            linkerSettings: [
                .linkedLibrary("usb-1.0"),
                .unsafeFlags([
                    "-L\(brewPrefix)/lib",
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                    "-Xlinker", "-rpath", "-Xlinker", "\(brewPrefix)/lib"
                ])
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
