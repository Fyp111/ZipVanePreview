import ZipVaneL10n
import AVFoundation
import AVKit
import Combine
import CoreGraphics
import PDFKit
import SwiftUI
import ZipVanePreview
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

public struct ImagePreviewView: View {
    private let document: ImageDocument
    /// 全屏沉浸样式：黑底、通铺、无信息头，操作交给外层预览工具栏。
    private let fullscreen: Bool

    @State private var scale: CGFloat = 1
    @State private var frames: [CGImage] = []
    @State private var frameIndex = 0
    @State private var showsInfo = false

    public init(document: ImageDocument, fullscreen: Bool = false) {
        self.document = document
        self.fullscreen = fullscreen
    }

    public var body: some View {
        if fullscreen {
            fullBody
        } else {
            cardBody
        }
    }

    /// 全屏：图片铺满可视区域（aspectFit），黑底与系统相册查看器一致。
    private var fullBody: some View {
        ZoomableImageView(image: currentImage, scale: $scale)
            .background(Color.black)
            .task(id: document.url) { await playAnimationIfNeeded() }
    }

    private var cardBody: some View {
        VStack(spacing: 8) {
            header

            ZoomableImageView(image: currentImage, scale: $scale)
                .background(PreviewPalette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if document.isDownsampled {
                        Text(L10n.tr("已优化显示"))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(8)
                    }
                }
        }
        .task(id: document.url) { await playAnimationIfNeeded() }
        .sheet(isPresented: $showsInfo) {
            MetadataSheet(title: document.url.lastPathComponent, items: document.items)
        }
    }

    private var currentImage: CGImage {
        if frames.count > 1, frameIndex < frames.count {
            return frames[frameIndex]
        }
        return document.image
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("\(Int(document.originalSize.width)) × \(Int(document.originalSize.height))")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)

            Text(document.format)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(PreviewPalette.accent.opacity(0.12), in: Capsule())
                .foregroundStyle(PreviewPalette.accentInk)

            if document.isAnimated {
                Label(L10n.tr("%lld 帧", document.frameCount), systemImage: "square.stack.3d.up.fill")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(PreviewPalette.string)
            }

            Spacer(minLength: 0)

            if scale > 1.01 {
                Text("\(Int(scale * 100))%")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Button {
                withAnimation(.easeOut(duration: 0.2)) { scale = 1 }
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(scale > 1.01 ? 1 : 0.35)

            Button {
                showsInfo = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }

    private func playAnimationIfNeeded() async {
        guard document.isAnimated else { return }
        let url = document.url
        let loaded = await Task.detached(priority: .userInitiated) {
            ImageDocument.animatedFrames(url: url, maxPixelSize: 1600)
        }.value
        guard loaded.count > 1 else { return }
        frames = loaded
        let delay = document.frameDelay ?? 0.1
        let nanoseconds = UInt64(max(delay, 0.02) * 1_000_000_000)
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { break }
            frameIndex = (frameIndex + 1) % loaded.count
        }
    }
}
