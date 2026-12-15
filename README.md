# ZipVanePreview

[![CI](https://github.com/Fyp111/ZipVanePreview/actions/workflows/ci.yml/badge.svg)](https://github.com/Fyp111/ZipVanePreview/actions/workflows/ci.yml)

文件预览框架：核心模块把文件字节转换为可渲染模型，UI 模块负责 SwiftUI 展示。

## 定位（先看这里）

- **一句话**：ZipVane 的**文件预览层**——把"一个文件的字节"变成"能看的东西"，并给出配套的 SwiftUI 视图。
- **它解决什么**：统一识别文件类型、抽取元数据，并支持图片、文本、Markdown、CSV/表格、PDF、音频、视频、Office 等预览；核心与界面分离，带结果缓存。
- **在体系中的位置**：领域层，依赖 `ZipVaneL10n`、`ZipVaneCore`、`ZipVaneTheme`；被 `ZipVaneKit` 使用。
- **什么时候用**：需要在 App 里点开文件看内容、看元数据、播放音视频时。
- **什么时候不用**：只处理压缩包结构本身（用 `ZipVaneCore`）、编辑图片（用 `ImageEditKit`）。
- **体系全图**：见 [ZipVaneKit 的整套体系地图](https://github.com/Fyp111/ZipVaneKit#整套体系地图)。

## 平台

- iOS 17+
- macOS 14+

## 安装

```swift
dependencies: [
    .package(url: "https://github.com/Fyp111/ZipVanePreview.git", from: "0.1.0")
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
