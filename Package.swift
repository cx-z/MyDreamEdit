// swift-tools-version:5.9
//
// Headless test harness for `Core/Analytics`.
//
// The real iOS app is built via `Dreamova.xcodeproj`; this package exists
// purely so the platform-independent core of the analytics SDK can be
// validated with `swift test` (i.e., on macOS, no iOS Simulator required).
//
// Files that import UIKit are excluded — their integration tests belong
// in an XCTest unit-test bundle inside the Xcode project once the
// project's test target is wired up.
import PackageDescription

let package = Package(
    name: "DreamovaAnalytics",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "DreamovaAnalyticsCore", targets: ["DreamovaAnalyticsCore"]),
        .library(name: "DreamovaRemoteConfigCore", targets: ["DreamovaRemoteConfigCore"])
    ],
    targets: [
        .target(
            name: "DreamovaAnalyticsCore",
            path: "Dreamova",
            exclude: [
                // UIKit-dependent: integration-tested via XCTest in the app project.
                "Core/Analytics/Lifecycle/AnalyticsLifecycleObserver.swift",
                "Core/Analytics/Lifecycle/AnalyticsScreenTrackable.swift",
                "Core/Analytics/Envelope/AnalyticsDeviceContext.swift",
                "Core/Analytics/Envelope/AnalyticsSessionTracker.swift",
                "Core/Analytics/Queue/AnalyticsBatcher.swift",
                // Transitively depend on the excluded files above.
                "Core/Analytics/Client/AnalyticsClient.swift",
                "Core/Analytics/Envelope/AnalyticsEnvelopeAssembler.swift"
            ],
            sources: [
                "Core/Analytics",
                "Core/Runtime/AppEnvironment.swift"
            ],
            swiftSettings: [
                .unsafeFlags(["-default-isolation", "MainActor"])
            ]
        ),
        .testTarget(
            name: "DreamovaAnalyticsCoreTests",
            dependencies: ["DreamovaAnalyticsCore"],
            path: "Tests/DreamovaAnalyticsCoreTests",
            swiftSettings: [
                .unsafeFlags(["-default-isolation", "MainActor"])
            ]
        ),
        .target(
            name: "DreamovaRemoteConfigCore",
            path: "Dreamova",
            exclude: [
                // UIKit-dependent: integration-tested via XCTest in the app project.
                "Core/RemoteConfig/Identity/IDFVDeviceIDProvider.swift"
            ],
            sources: [
                "Core/RemoteConfig"
            ],
            swiftSettings: [
                .unsafeFlags(["-default-isolation", "MainActor"])
            ]
        ),
        .testTarget(
            name: "DreamovaRemoteConfigCoreTests",
            dependencies: ["DreamovaRemoteConfigCore"],
            path: "Tests/DreamovaRemoteConfigCoreTests",
            swiftSettings: [
                .unsafeFlags(["-default-isolation", "MainActor"])
            ]
        )
    ]
)
