// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FlowOps",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "FlowOpsCore", targets: ["FlowOpsCore"]),
        .executable(name: "flowops", targets: ["flowops-cli"]),
    ],
    targets: [
        .target(name: "FlowOpsCore"),
        .executableTarget(name: "flowops-cli", dependencies: ["FlowOpsCore"]),
        .testTarget(name: "FlowOpsCoreTests", dependencies: ["FlowOpsCore"]),
    ]
)
