// swift-tools-version: 6.0

import Foundation
import PackageDescription

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let rustReleaseLibDir = packageRoot
    .appendingPathComponent("rust/diskette-core/target/release")
    .path

let package = Package(
    name: "Diskette",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(name: "DisketteKit", targets: ["DisketteKit"]),
        .executable(name: "Diskette", targets: ["Diskette"]),
    ],
    targets: [
        .target(
            name: "CDisketteCore",
            path: "Sources/CDisketteCore",
            publicHeadersPath: "include"
        ),
        .target(
            name: "DisketteKit",
            dependencies: ["CDisketteCore"],
            path: "Sources/DisketteKit",
            linkerSettings: [
                .unsafeFlags(["-L", rustReleaseLibDir, "-ldiskette_core"]),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .executableTarget(
            name: "Diskette",
            dependencies: ["DisketteKit"],
            path: "Sources/Diskette"
        ),
        .testTarget(
            name: "DisketteKitTests",
            dependencies: ["DisketteKit"],
            path: "Tests/DisketteKitTests"
        ),
    ]
)
