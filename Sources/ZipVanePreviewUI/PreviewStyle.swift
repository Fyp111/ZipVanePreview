import SwiftUI
import ZipVanePreview
import ZipVaneTheme

/// Shared colours and small building blocks for every renderer.
///
/// 主题色（品牌色 / 页面底色 / 卡片底）不再在这里定义，一律从 `ThemeStore`
/// 读当前色板——全 App 只有 `ZipVaneTheme` 一套色值，预览器只是消费者。
/// 这里只保留代码高亮用的语法色（多色，不属于主题）。
public enum PreviewPalette {
    // Single values chosen to stay readable on both light and dark surfaces,
    // so the renderers do not need per-scheme variants.
    /// 语法高亮：关键字。只给代码里的 token 用，不当主题色。
    public static let keyword = Color(red: 0.49, green: 0.36, blue: 0.96)
    public static let string = Color(red: 0.13, green: 0.58, blue: 0.42)
    public static let comment = Color(red: 0.52, green: 0.55, blue: 0.61)
    public static let number = Color(red: 0.74, green: 0.41, blue: 0.14)
    public static let type = Color(red: 0.16, green: 0.48, blue: 0.85)

    /// 品牌主色（当前主题）。只当填充用：播放按钮底、进度/波形填充、徽标底。
    public static var accent: Color { ThemeStore.shared.current.accent }

    /// 品牌色的「文字版」：浅色模式更深，保证小字对比度；深色模式回品牌色。
    public static var accentInk: Color { ThemeStore.shared.current.accentInk }

    /// 页面底色（#FAFAFA / 深色 #0E0F17）。
    public static var canvas: Color { ThemeStore.shared.current.canvas }

    /// 卡片 / 内容底（白 / 深色 #1C1D29）。
    public static var surface: Color { ThemeStore.shared.current.card }

    public static func color(for kind: TokenKind) -> Color {
        switch kind {
        case .plain: return .primary
        case .keyword: return keyword
        case .string: return string
        case .comment: return comment
        case .number: return number
        case .type: return type
        }
    }
}

/// A scroll container that anchors small content to the top-leading corner.
/// Plain SwiftUI ScrollView centers content that is smaller than the viewport,
/// which looks wrong for text, tables and hex dumps.
public struct AnchoredScrollView<Content: View>: View {
    private let axes: Axis.Set
    private let showsIndicators: Bool
    @ViewBuilder private let content: () -> Content

    public init(_ axes: Axis.Set = .vertical, showsIndicators: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.axes = axes
        self.showsIndicators = showsIndicators
        self.content = content
    }

    public var body: some View {
        GeometryReader { proxy in
            ScrollView(axes, showsIndicators: showsIndicators) {
                content()
                    .frame(
                        minWidth: proxy.size.width,
                        minHeight: proxy.size.height,
                        alignment: .topLeading
                    )
            }
        }
    }
}

/// Keeps scrollable content anchored top-leading even when it is smaller than
/// the viewport (SwiftUI centers short content by default).
/// Placeholder shown for formats without an in-app renderer. No system
/// QuickLook escape hatch: the in-app pipeline owns every preview.
public struct UnsupportedPreview: View {
    private let message: String
    private let url: URL
    /// 由调用方给出的判定结果；`nil` 时退化成「只看扩展名」。
    /// 这里**不能**自己调 `FileTypeDetector.kind(for:)`——那是读 512B 的磁盘
    /// IO，而这个视图是在 body 里构造的（R13）。
    private let kind: FilePreviewKind?

    public init(message: String, url: URL, kind: FilePreviewKind? = nil) {
        self.message = message
        self.url = url
        self.kind = kind
    }

    public var body: some View {
        VStack(spacing: 14) {
            Image(systemName: (kind ?? FileTypeDetector.declaredKind(for: url)).symbolName)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(PreviewPalette.accent.opacity(0.85))
            Text(message)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }
}
