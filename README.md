# ZipVanePreview

文件预览框架：核心模块把文件字节转换为可渲染模型，UI 模块负责 SwiftUI 展示。

## 平台

- iOS 17+
- macOS 14+

## 安装

```swift
dependencies: [
    .package(url: "https://github.com/fuyunpeng/ZipVanePreview.git", from: "0.1.0")
]
```

## 产品

| Product | 说明 |
| --- | --- |
| `ZipVanePreview` | 文件类型识别、预览模型与元数据 |
| `ZipVanePreviewUI` | 图片、文本、PDF、音视频等 SwiftUI 预览组件 |

## 依赖

- `ZipVaneL10n`
- `ZipVaneCore`
- `ZipVaneTheme`

## 测试

```bash
swift test
```
