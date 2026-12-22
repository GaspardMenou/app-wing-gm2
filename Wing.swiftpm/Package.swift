// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Wing",
    platforms: [.iOS("17.0")],
    products: [
        .iOSApplication(
            name: "Wing",
            targets: ["AppModule"],
            bundleIdentifier: "fr.gaspardmenou.wing",
            displayVersion: "0.3.2",
            bundleVersion: "5",
            appIcon: .placeholder(icon: .tv),
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [.landscapeLeft, .landscapeRight],
            capabilities: [
                .localNetwork(purposeString: "Trouver le relais Wing et piloter grandMA2 sur le réseau de régie.", bonjourServiceTypes: ["_wing-gm2._tcp"])
            ]
        )
    ],
    targets: [.executableTarget(name: "AppModule", path: ".")]
)
