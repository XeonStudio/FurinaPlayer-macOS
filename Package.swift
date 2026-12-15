// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FurinaPlayer",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .executable(name: "FurinaPlayer", targets: ["FurinaPlayerApp"]),
        .library(name: "FurinaCoreDSP", targets: ["FurinaCoreDSP"])
    ],
    targets: [
        .target(
            name: "FurinaCoreDSP",
            path: "Sources/FurinaCoreDSP",
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("include"),
                .headerSearchPath("src"),
                .unsafeFlags(["-std=c++20", "-O3"])
            ],
            linkerSettings: [
                .linkedFramework("Accelerate")
            ]
        ),
        .target(
            name: "FurinaAudioBridge",
            dependencies: ["FurinaCoreDSP"],
            path: "Sources/FurinaAudioBridge",
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("include"),
                .unsafeFlags(["-std=c++20", "-fobjc-arc"])
            ],
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AudioUnit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("MediaToolbox"),
                .linkedFramework("IOKit"),
                .linkedFramework("Accelerate"),
                .linkedFramework("Foundation"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "FurinaPlayerApp",
            dependencies: ["FurinaCoreDSP", "FurinaAudioBridge"],
            path: "Sources/FurinaPlayerApp",
            exclude: ["Resources"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("MediaPlayer"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("CoreImage"),
                .linkedFramework("WebKit"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .testTarget(
            name: "FurinaDspTests",
            dependencies: ["FurinaCoreDSP", "FurinaAudioBridge"],
            path: "Tests/FurinaDspTests"
        )
    ],
    cxxLanguageStandard: .cxx20
)
