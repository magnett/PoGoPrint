// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PoGoPrint",
    platforms: [.macOS(.v13)],
    targets: [
        // Prepares and sends photos. Also runs for every job of the virtual printer.
        .executableTarget(
            name: "pogo",
            linkerSettings: [
                // Embedded so macOS can show a reason when asking for Bluetooth access.
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                              "-Xlinker", "__info_plist", "-Xlinker", "Support/Info.plist"])
            ]),
        // The menu bar app. make-app puts it in a bundle together with pogo.
        .executableTarget(name: "PoGoPrintApp"),
    ]
)
