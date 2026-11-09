import AVFoundation
import SwiftUI
import ZipVaneL10n
import ZipVanePreview
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// 视频预览：纯 AVFoundation 实现（AVPlayerLayer + 自绘控件）。
///
/// 刻意不使用 AVKit 的 `VideoPlayer`/`AVPlayerViewController`：它们内建
/// AirPlay 投屏按钮与输出路由探测，会让 App 进程发起联网调用，在国行
/// iPhone 上触发「允许使用无线数据」弹窗。本 App 是纯本机应用，视频
/// 播放经 `OfflinePlayer`（外部播放已关闭）+ `AVPlayerLayer` 渲染，
/// 从组件层面杜绝任何联网动作。
///
/// 播放状态与播放器都在 `MediaPlaybackModel`；本视图只负责画面与控件。
struct VideoPreview: View {
    let url: URL

    @State private var playback: MediaPlaybackModel
    @State private var showsInfo = false

    init(url: URL) {
        self.url = url
        _playback = State(initialValue: MediaPlaybackModel(url: url, role: .video))
    }

    var body: some View {
        VStack(spacing: 10) {
            canvas
            if playback.isReady {
                transport
            }
            if let message = playback.failureMessage {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 6)
            }
            infoStrip
        }
        .task { await playback.prepare() }
        .onDisappear { playback.teardown() }
        .sheet(isPresented: $showsInfo) {
            MetadataSheet(title: url.lastPathComponent, items: playback.metadata?.items ?? [])
        }
    }

    // MARK: Canvas

    private var canvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.9))

            if let player = playback.player {
                PlayerLayerCanvas(player: player)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onTapGesture { playback.togglePlayback() }

                if !playback.isActive {
                    Image(systemName: "play.fill")
                        .font(.system(size: 38, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .shadow(color: .black.opacity(0.45), radius: 10)
                        .transition(.opacity)
                        // 纯装饰：不参与命中测试，否则点正中间的大图标会被它
                        // 吃掉，而画面上的轻点手势才是真正的播放/暂停开关。
                        .allowsHitTesting(false)
                } else if playback.isWaiting {
                    ProgressView()
                        .tint(.white)
                        .allowsHitTesting(false)
                }
            }

            if !playback.isReady {
                ProgressView()
                    .tint(.white)
            }
        }
        .aspectRatio(playback.aspectRatio, contentMode: .fit)
        .frame(maxHeight: 460)
        .animation(.easeInOut(duration: 0.15), value: playback.isActive)
    }

    // MARK: Transport

    private var transport: some View {
        HStack(spacing: 12) {
            Button {
                playback.togglePlayback()
            } label: {
                Image(systemName: playback.isActive ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(PreviewPalette.accent, in: Circle())
            }
            .buttonStyle(.plain)

            Slider(
                value: Binding(
                    get: { min(playback.currentTime, max(playback.duration, 0.01)) },
                    set: { playback.scrub(to: $0) }
                ),
                in: 0...max(playback.duration, 0.01)
            ) { editing in
                playback.isScrubbing = editing
                if !editing { playback.commitScrub() }
            }
            .tint(PreviewPalette.accentInk)

            Text(TimecodeFormat.text(playback.currentTime))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 4)
    }

    // MARK: Info

    private var infoStrip: some View {
        HStack(spacing: 10) {
            if let metadata = playback.metadata {
                Text(metadata.durationText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(metadata.items.first(where: { $0.label == L10n.tr("分辨率") })?.value ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if let codec = metadata.videoCodec {
                    Text("·").foregroundStyle(.tertiary)
                    Text(codec)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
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
}

// MARK: - Player layer canvas

#if canImport(UIKit) && !os(watchOS)
struct PlayerLayerCanvas: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerView {
        PlayerLayerView()
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        view.playerLayer.player = player
    }
}

final class PlayerLayerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        playerLayer.videoGravity = .resizeAspect
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
#else
struct PlayerLayerCanvas: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerLayerView {
        PlayerLayerView()
    }

    func updateNSView(_ view: PlayerLayerView, context: Context) {
        view.playerLayer.player = player
    }
}

final class PlayerLayerView: NSView {
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override func makeBackingLayer() -> CALayer {
        AVPlayerLayer()
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
#endif
