// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "DuoLife",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "DuoLife", targets: ["DuoLife"]),
        .library(name: "DuoLifeCore", targets: ["DuoLifeCore"]),
    ],
    targets: [
        .target(
            name: "DuoLifeCore",
            path: "Sources/DuoLifeCore"
        ),
        .executableTarget(
            name: "DuoLife",
            dependencies: ["DuoLifeCore"],
            path: "Sources/DuoLife"
        ),
        .executableTarget(
            name: "TestRunner",
            dependencies: ["DuoLifeCore"],
            path: "Tests/TestRunner"
        ),
    ]
)
