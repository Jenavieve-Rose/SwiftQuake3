// swift-tools-version: 6.4
// SPDX-License-Identifier: GPL-2.0-or-later
import PackageDescription

/// The settings every SwiftQuake3 module compiles with.
///
/// They turn on four upcoming language features and strict memory safety, and make every warning an error.
/// Strictness is a project rule, not a per-target choice (design doc, section 5.1).
let strictSwiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .strictMemorySafety(),
    .treatAllWarnings(as: .error),
]

/// An engine module and the modules it may import.
///
/// ``engineModules`` lists one for each module, and the package makes a library product and a target from
/// each entry.
///
/// ```swift
/// EngineModule(name: "Quake3Commands", dependencies: ["Quake3Foundation"])
/// ```
struct EngineModule {
    /// The module's name, which is also its target, its library product and its folder in `Sources`.
    let name: String

    /// The names of the engine modules this one may import.
    let dependencies: [String]
}

/// The engine's modules, from the lowest layer to the highest.
///
/// This table *is* the layering of design doc section 6: a module can only reach what is listed here, so
/// nothing depends upward.
let engineModules: [EngineModule] = [
    // Core
    EngineModule(name: "Quake3Foundation", dependencies: []),
    EngineModule(name: "Quake3Commands", dependencies: ["Quake3Foundation"]),
    // Data
    EngineModule(name: "Quake3FileSystem", dependencies: ["Quake3Commands", "Quake3Foundation"]),
    EngineModule(name: "Quake3Assets", dependencies: ["Quake3FileSystem", "Quake3Foundation"]),
    // Runtime
    EngineModule(name: "Quake3Collision", dependencies: ["Quake3Assets", "Quake3Foundation"]),
    EngineModule(name: "Quake3VM", dependencies: ["Quake3FileSystem", "Quake3Commands", "Quake3Foundation"]),
    EngineModule(name: "Quake3Networking", dependencies: ["Quake3Commands", "Quake3Foundation"]),
    // Game
    EngineModule(name: "Quake3BotLibrary", dependencies: ["Quake3FileSystem", "Quake3Foundation"]),
    EngineModule(
        name: "Quake3Game",
        dependencies: [
            "Quake3BotLibrary", "Quake3Networking", "Quake3Collision", "Quake3Assets", "Quake3FileSystem",
            "Quake3Commands", "Quake3Foundation",
        ]
    ),
    EngineModule(
        name: "Quake3Server",
        dependencies: [
            "Quake3BotLibrary", "Quake3Game", "Quake3Networking", "Quake3VM", "Quake3Collision", "Quake3Assets",
            "Quake3FileSystem", "Quake3Commands", "Quake3Foundation",
        ]
    ),
    EngineModule(
        name: "Quake3Client",
        dependencies: [
            "Quake3BotLibrary", "Quake3Game", "Quake3Networking", "Quake3VM", "Quake3Collision", "Quake3Assets",
            "Quake3FileSystem", "Quake3Commands", "Quake3Foundation",
        ]
    ),
    EngineModule(
        name: "Quake3Host",
        dependencies: [
            "Quake3Client", "Quake3Server", "Quake3Game", "Quake3VM", "Quake3Networking", "Quake3FileSystem",
            "Quake3Commands", "Quake3Foundation",
        ]
    ),
    // Backends
    EngineModule(
        name: "Quake3MetalRenderer",
        dependencies: [
            "Quake3Client", "Quake3Game", "Quake3Assets", "Quake3FileSystem", "Quake3Commands", "Quake3Foundation",
        ]
    ),
    EngineModule(
        name: "Quake3Audio",
        dependencies: [
            "Quake3Client", "Quake3Game", "Quake3Assets", "Quake3FileSystem", "Quake3Commands", "Quake3Foundation",
        ]
    ),
]

/// The names of the targets that hold bytecode translated to Swift, in `Generated/<name>` (design decision D-16).
///
/// Each has one committed file. A script in `Scripts` writes the rest from `.qvm` files before the engine is built.
let translationTargets = ["TranslatedVM", "TranslatedTestPrograms"]

/// The names of the engine modules that have a test target, `Tests/<Module>Tests`.
///
/// A phase adds its module here with its first test (audit A0.2).
let testedModules = [
    "Quake3Foundation", "Quake3Commands", "Quake3FileSystem", "Quake3Assets", "Quake3Collision", "Quake3VM",
    "Quake3Networking", "Quake3BotLibrary", "Quake3Game", "Quake3Server", "Quake3Client", "Quake3Host",
    "Quake3MetalRenderer", "Quake3Audio",
]

/// Modules a test target uses besides its own module and `Quake3TestSupport`, by tested module.
///
/// The host's tests run whole sessions on the Metal renderer, to compare the pipelined back end with the plain
/// one (T13.7). The bot library's tests answer its calls to the engine with the port's collision code (T14.2).
let extraTestDependencies: [String: [String]] = [
    "Quake3Host": ["Quake3MetalRenderer"], "Quake3BotLibrary": ["Quake3Collision"],
]

/// The names of the tested modules whose test folder has a `Fixtures` folder.
///
/// Tests read fixtures from the source tree, so the folder is kept out of the target instead of copied into it.
let modulesWithFixtures = testedModules

/// The engine package: a library for each engine module, the `q3tool` executable and the test targets.
let package = Package(
    name: "SwiftQuake3Engine",
    platforms: [.macOS(.v27)],
    products: engineModules.map { .library(name: $0.name, targets: [$0.name]) } + [
        .executable(name: "q3tool", targets: ["q3tool"]),
        // The app runs the retail bytecode translated to Swift when it was translated before the build (D-16).
        .library(name: "TranslatedVM", targets: ["TranslatedVM"]),
        // Test-only: lets the app test target share retail-data discovery and tags.
        .library(name: "Quake3TestSupport", targets: ["Quake3TestSupport"]),
    ],
    targets: engineModules.map { module in
        .target(
            name: module.name,
            dependencies: module.dependencies.map { .byName(name: $0) },
            swiftSettings: strictSwiftSettings
        )
    }
        + translationTargets.map { name in
            .target(
                name: name, dependencies: ["Quake3VM"], path: "Generated/\(name)", swiftSettings: strictSwiftSettings)
        } + [
            .executableTarget(
                name: "q3tool",
                dependencies: [
                    "Quake3VM", "TranslatedVM", "Quake3Audio", "Quake3Client", "Quake3FileSystem", "Quake3Commands",
                    "Quake3Foundation",
                ],
                swiftSettings: strictSwiftSettings
            ),
            .target(
                name: "Quake3TestSupport",
                dependencies: [
                    "Quake3Collision", "Quake3Assets", "Quake3FileSystem", "Quake3Commands", "Quake3Foundation",
                ],
                path: "Tests/Quake3TestSupport",
                swiftSettings: strictSwiftSettings
            ),
            .testTarget(
                name: "Quake3TestSupportTests",
                dependencies: ["Quake3TestSupport", "Quake3FileSystem"],
                swiftSettings: strictSwiftSettings
            ),
        ]
        + testedModules.map { name in
            .testTarget(
                name: "\(name)Tests",
                dependencies: [.byName(name: name), "Quake3TestSupport"]
                    + (name == "Quake3VM" ? translationTargets.map { .byName(name: $0) } : [])
                    + (extraTestDependencies[name] ?? []).map { .byName(name: $0) },
                exclude: modulesWithFixtures.contains(name) ? ["Fixtures"] : [],
                swiftSettings: strictSwiftSettings
            )
        },
    swiftLanguageModes: [.v6]
)
