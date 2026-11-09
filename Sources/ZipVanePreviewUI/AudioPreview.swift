import SwiftUI
import ZipVanePreview
import ZipVaneL10n
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// 音频预览：封面 / 波形 + 标题 + 进度 + 传输控件。
///
/// 播放器、时间观察、倍速与波形加载都在 `MediaPlaybackModel`；
/// 本视图只做排版与转发点击。
struct AudioPreview: View {
    let url: URL

    @State private var playback: MediaPlaybackModel
    @State private var showsInfo = false

    init(url: URL) {
        self.url = url
        _playback = State(initialValue: MediaPlaybackModel(url: url, role: .audio))
    }

    var body: some View {
        VStack(spacing: 16) {
            artwork
            titleBlock
            scrubber
            transport
            if let message = playback.failureMessage {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
            infoStrip
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 22)
        .background(PreviewPalette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .task { await playback.prepare() }
        .onDisappear { playback.teardown() }
        .sheet(isPresented: $showsInfo) {
            MetadataSheet(title: url.lastPathComponent, items: playback.metadata?.items ?? [])
        }
    }

    // MARK: Pieces

    private var artwork: some View {
        ZStack {
            if let image = playback.metadata?.artwork {
                #if canImport(UIKit)
                Image(uiImage: UIImage(cgImage: image))
                    .resizable()
                    .scaledToFill()
                #else
                Image(nsImage: NSImage(cgImage: image, size: .zero))
                    .resizable()
                    .scaledToFill()
                #endif
            } else if playback.waveform.count > 4 {
                WaveformView(samples: playback.waveform, progress: playback.progress)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 18)
            } else {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 64, weight: .light))
                    .foregroundStyle(PreviewPalette.accentInk)
                    .symbolEffect(.variableColor.iterative, isActive: playback.isPlaying)
            }
        }
        .frame(height: 168)
        .frame(maxWidth: .infinity)
        .background(PreviewPalette.accent.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var titleBlock: some View {
        VStack(spacing: 3) {
            Text(playback.metadata?.title ?? url.lastPathComponent)
                .font(.system(.headline, design: .rounded))
                .lineLimit(1)
                .truncationMode(.middle)
            Text(playback.trackSubtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var scrubber: some View {
        VStack(spacing: 4) {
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

            HStack {
                Text(TimecodeFormat.text(playback.currentTime))
                Spacer()
                Text(TimecodeFormat.text(playback.duration))
            }
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(.secondary)
        }
    }

    private var transport: some View {
        HStack(spacing: 26) {
            Menu {
                ForEach(MediaPlaybackModel.speedChoices, id: \.self) { rate in
                    Button {
                        playback.setSpeed(rate)
                    } label: {
                        Label(
                            speedLabel(rate),
                            systemImage: playback.speed == rate ? "checkmark" : "speedometer"
                        )
                    }
                }
            } label: {
                Text(speedLabel(playback.speed))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Button { playback.skip(-15) } label: {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            Button {
                playback.togglePlayback()
            } label: {
                ZStack {
                    Image(systemName: playback.isActive ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(PreviewPalette.accent, in: Circle())
                    // 已按下播放但还在准备：给个明确的等待反馈，别让用户以为没响应。
                    if playback.isWaiting, !playback.isPlaying {
                        ProgressView()
                            .tint(.white)
                            .allowsHitTesting(false)
                    }
                }
            }
            .buttonStyle(.plain)

            Button { playback.skip(15) } label: {
                Image(systemName: "goforward.15")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Button {
                showsInfo = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    /// 只列出音频相关的三条元数据，其余留给信息面板。
    private var infoStrip: some View {
        Group {
            if let metadata = playback.metadata, !metadata.items.isEmpty {
                HStack(spacing: 8) {
                    ForEach(metadata.items.filter { Self.audioLabels.contains($0.label) }) { item in
                        Text(item.value)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(PreviewPalette.accent.opacity(0.10), in: Capsule())
                            .foregroundStyle(PreviewPalette.accentInk)
                    }
                }
            }
        }
    }

    /// 只列出音频相关的三条元数据，其余留给信息面板。
    /// 用计算属性而非 static let：切语言后这些标签要跟着重新求值。
    private static var audioLabels: Set<String> {
        [L10n.tr("音频编码"), L10n.tr("采样率"), L10n.tr("码率")]
    }

    /// 倍速文案：`1.0×` / `1.5×`，去掉多余的小数位。
    private func speedLabel(_ rate: Double) -> String {
        "\(rate == 1 ? "1.0" : String(format: "%.2g", rate))×"
    }
}
