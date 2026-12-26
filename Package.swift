// swift-tools-version:5.9
// Лише для швидких тестів логіки (`swift test`). Сам застосунок збирається через TabNotebook.xcodeproj.
import PackageDescription

let package = Package(
    name: "TabNotebookCore",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "Core", path: "TabNotebook/Core"),
        .executableTarget(name: "Preview", dependencies: ["Core"], path: "Tools/Preview"),
        .testTarget(name: "CoreTests", dependencies: ["Core"], path: "Tests/CoreTests"),
    ]
)
