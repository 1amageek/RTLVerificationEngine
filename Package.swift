// swift-tools-version: 6.4
import PackageDescription

let circuiteFoundationDependency: Package.Dependency = .package(
    url: "https://github.com/1amageek/CircuiteFoundation.git",
    exact: "26.1021.1"
)

let logicDesignDependency: Package.Dependency = .package(
    url: "https://github.com/1amageek/LogicDesign.git",
    revision: "9fbffcb1dfbf37517dfc05aa0f37f53c6a5e7659"
)

let timingEngineDependency: Package.Dependency = .package(url: "https://github.com/1amageek/TimingEngine.git",
    revision: "ebd5b91fa534c9087dfd6c87ef423ecf8b93a1d3"
)

let toolQualificationDependency: Package.Dependency = .package(
    url: "https://github.com/1amageek/ToolQualification.git",
    exact: "26.1021.1"
)

let logicEngineDependency: Package.Dependency = .package(url: "https://github.com/1amageek/LogicEngine.git",
    revision: "6e16272ac963c7e370d3c8311633462b27dc886d"
)

let package = Package(
    name: "RTLVerificationEngine",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "RTLVerificationCore", targets: ["RTLVerificationCore"]),
        .library(name: "RTLLint", targets: ["RTLLint"]),
        .library(name: "CDCAnalysis", targets: ["CDCAnalysis"]),
        .library(name: "RDCAnalysis", targets: ["RDCAnalysis"]),
        .library(name: "FormalEquivalence", targets: ["FormalEquivalence"]),
        .library(name: "RTLVerificationEngine", targets: ["RTLVerificationEngine"]),
        .executable(name: "rtl-verify", targets: ["RTLVerificationCLI"]),
    ],
    dependencies: [
        circuiteFoundationDependency,
        logicDesignDependency,
        timingEngineDependency,
        toolQualificationDependency,
        logicEngineDependency,
    ],
    targets: [
        .target(
            name: "RTLVerificationCore",
            dependencies: [
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationCrypto", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationFileSystem", package: "CircuiteFoundation"),
                .product(name: "LogicIR", package: "LogicDesign"),
                .product(name: "LogicDesignSerialization", package: "LogicDesign"),
                .product(name: "PowerIntent", package: "LogicDesign"),
                .product(name: "LogicDesign", package: "LogicDesign"),
                .product(name: "TimingCore", package: "TimingEngine")
            ],
            exclude: ["DESIGN.md", "ConstraintContext/DESIGN.md"]
        ),
        .target(
            name: "RTLLint",
            dependencies: ["RTLVerificationCore"],
            exclude: ["DESIGN.md"]
        ),
        .target(
            name: "CDCAnalysis",
            dependencies: ["RTLVerificationCore"],
            exclude: ["DESIGN.md"]
        ),
        .target(
            name: "RDCAnalysis",
            dependencies: ["RTLVerificationCore"]
        ),
        .target(
            name: "FormalEquivalence",
            dependencies: [
                .product(name: "LogicEngineRuntime", package: "LogicEngine"),
                "RTLVerificationCore",
                .product(name: "LogicEngineCore", package: "LogicEngine"),
                .product(name: "LogicIR", package: "LogicDesign"),
                .product(name: "LogicDesignSerialization", package: "LogicDesign"),
            ], exclude: ["DESIGN.md", "ActualCellProof/DESIGN.md"]
        ),
        .target(
            name: "RTLVerificationEngine",
            dependencies: ["RTLVerificationCore", "RTLLint", "CDCAnalysis", "RDCAnalysis", "FormalEquivalence", .product(name: "ToolQualification", package: "ToolQualification")]
        ),
        .executableTarget(
            name: "RTLVerificationCLI",
            dependencies: [
                "RTLVerificationEngine",
                "RTLVerificationCore",
                "FormalEquivalence",
                .product(name: "LogicEngineCore", package: "LogicEngine"),
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationCrypto", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationFileSystem", package: "CircuiteFoundation"),
                .product(name: "LogicIR", package: "LogicDesign"),
                .product(name: "LogicDesignSerialization", package: "LogicDesign"),
                .product(name: "PowerIntent", package: "LogicDesign"),
            ],
            exclude: ["DESIGN.md"]
        ),
        .testTarget(
            name: "RTLVerificationEngineTests",
            dependencies: [
                "RTLVerificationCore",
                "RTLLint",
                "CDCAnalysis",
                "RDCAnalysis",
                "FormalEquivalence",
                "RTLVerificationEngine",
                .product(name: "CircuiteFoundationCrypto", package: "CircuiteFoundation"),
                .product(name: "ToolQualification", package: "ToolQualification"),
                .product(name: "LogicEngineCore", package: "LogicEngine"),
                .product(name: "PowerIntent", package: "LogicDesign"),
            ],
            resources: [.copy("Fixtures")]
        ),
    ]
)
