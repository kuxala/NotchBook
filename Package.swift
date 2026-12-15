// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ReadNotch",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "ReadNotchCore", targets: ["ReadNotchCore"]),
        .executable(name: "ReadNotch", targets: ["ReadNotch"])
    ],
    targets: [
        .target(
            name: "ReadNotchCore",
            path: "Sources/ReadNotchCore"
        ),
        .executableTarget(
            name: "ReadNotch",
            dependencies: ["ReadNotchCore"],
            path: "Sources/ReadNotch"
        ),
        .executableTarget(
            name: "ReadNotchSelfTest",
            dependencies: ["ReadNotchCore"],
            path: "Sources/ReadNotchSelfTest"
        ),
        .testTarget(
            name: "ReadNotchCoreTests",
            dependencies: ["ReadNotchCore"],
            path: "Tests/ReadNotchCoreTests"
        )
    ]
)
