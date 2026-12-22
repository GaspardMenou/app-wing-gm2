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
            displayVersion: "0.1",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .tv),
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [.landscapeLeft, .landscapeRight],
            capabilities: [
                .localNetwork(purposeString: "Lire et piloter les exécuteurs de grandMA2 onPC sur le réseau de régie.", bonjourServiceTypes: [])
            ]
        )
    ],
    targets: [.executableTarget(name: "AppModule", path: ".")]
)
