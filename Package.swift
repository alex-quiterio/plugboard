// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Plugboard",
    platforms: [.macOS(.v14)],
    targets: [
        // Domain: the Tuya local protocol, plug discovery, the plug list. No AppKit.
        .target(name: "PlugboardCore"),
        // App: the menu bar panel and the command line (setup, list, on, off).
        .executableTarget(name: "Plugboard", dependencies: ["PlugboardCore"]),
    ]
)
