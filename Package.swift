// swift-tools-version: 6.0
import PackageDescription

/// A reusable local-file layer: browsing, sorting, pinning, storage accounting
/// and the file operations that go with them (rename / move / copy / duplicate /
/// delete / create folder). No third-party dependencies, no app-specific types —
/// drop it into any iOS or macOS project.
let package = Package(
    name: "ZipVaneFiles",
    defaultLocalization: "zh-Hans",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "ZipVaneFiles", targets: ["ZipVaneFiles"]),
        .library(name: "ZipVaneFilesUI", targets: ["ZipVaneFilesUI"])
    ],
    dependencies: [
        // 多语言运行时：错误文案、类型名与排序标签走 L10n 表。
        .package(url: "https://github.com/fuyunpeng/ZipVaneL10n.git", from: "0.1.0"),
        // 文件类型知识与格式化：ZipVaneFoundation（不再链接引擎底座 CUnrar/CZlib）。
        .package(url: "https://github.com/fuyunpeng/ZipVaneCore.git", from: "0.1.0")
    ],
    targets: [
        .target(
            name: "ZipVaneFiles",
            dependencies: [
                .product(name: "ZipVaneL10n", package: "ZipVaneL10n"),
                .product(name: "ZipVaneFoundation", package: "ZipVaneCore")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "ZipVaneFilesUI",
            dependencies: [
                "ZipVaneFiles",
                .product(name: "ZipVaneL10n", package: "ZipVaneL10n"),
                .product(name: "ZipVaneFoundation", package: "ZipVaneCore")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ZipVaneFilesTests",
            dependencies: ["ZipVaneFiles"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
