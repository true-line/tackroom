// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "tackroom",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "TackroomCore"),
        .target(name: "TackroomSystem"),
        .executableTarget(name: "tackroom-launch", dependencies: ["TackroomCore", "TackroomSystem"]),
        .executableTarget(
            name: "tackroom",
            dependencies: ["TackroomCore", "TackroomSystem"],
            linkerSettings: [
                // Gives the bare executable a bundle ID and a readable name in macOS prompts.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Support/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "TackroomCoreTests", dependencies: ["TackroomCore"]),
    ]
)
