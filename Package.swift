// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "EvacPlan",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "EvacSketch", resources: [.copy("Resources/AppIcon.icns"), .copy("Resources/SafetySigns")])]
)
