// swift-tools-version: 6.0
import PackageDescription

/// A zero-dependency preview framework: the core module turns file bytes into
/// renderable models, the UI module renders those models with SwiftUI.
let package = Package(
    name: "ZipVanePreview",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "ZipVanePreview", targets: ["ZipVanePreview"]),
        .library(name: "ZipVanePreviewUI", targets: ["ZipVanePreviewUI"])
    ],
    dependencies: [
        // 多语言运行时：预览文案（类型名、元数据标签、提示）走 L10n 表。
        .package(url: "https://github.com/fuyunpeng/ZipVaneL10n.git", from: "0.1.0"),
        // 文件类型知识与格式化：ZipVaneFoundation（不再链接引擎底座 CUnrar/CZlib）。
        .package(url: "https://github.com/fuyunpeng/ZipVaneCore.git", from: "0.1.0"),
        // 主题色板的唯一来源（品牌色 / 卡片 / 页面底色）。
        .package(url: "https://github.com/fuyunpeng/ZipVaneTheme.git", from: "0.1.0")
    ],
    targets: [
        .target(
            name: "ZipVanePreview",
            dependencies: [
                .product(name: "ZipVaneL10n", package: "ZipVaneL10n"),
                // 文件类型知识 / 格式化；
                .product(name: "ZipVaneFoundation", package: "ZipVaneCore"),
                // Office 预览要把 docx/xlsx 当 ZIP 翻目录，只有这里需要引擎门面。
                .product(name: "ZipVaneCore", package: "ZipVaneCore")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "ZipVanePreviewUI",
            dependencies: [
                "ZipVanePreview",
                .product(name: "ZipVaneL10n", package: "ZipVaneL10n"),
                .product(name: "ZipVaneFoundation", package: "ZipVaneCore"),
                .product(name: "ZipVaneTheme", package: "ZipVaneTheme")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ZipVanePreviewTests",
            dependencies: ["ZipVanePreview"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
