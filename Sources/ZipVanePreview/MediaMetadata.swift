import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
import ZipVaneL10n
import ImageIO

/// What the media player should show above the transport controls: duration,
/// resolution, codecs, bit rate and the tags embedded in the file.
public struct MediaMetadata: @unchecked Sendable {
    public let url: URL
    public let isVideo: Bool
    public let duration: TimeInterval?
    public let pixelSize: CGSize?
    public let frameRate: Double?
    public let videoCodec: String?
    public let audioCodec: String?
    public let bitRate: Int?
    public let sampleRate: Double?
    public let channelCount: Int?
    public let title: String?
    public let artist: String?
    public let album: String?
    public let artwork: CGImage?
    public let items: [MetadataItem]

    public init(
        url: URL,
        isVideo: Bool,
        duration: TimeInterval?,
        pixelSize: CGSize?,
        frameRate: Double?,
        videoCodec: String?,
        audioCodec: String?,
        bitRate: Int?,
        sampleRate: Double?,
        channelCount: Int?,
        title: String?,
        artist: String?,
        album: String?,
        artwork: CGImage?,
        items: [MetadataItem]
    ) {
        self.url = url
        self.isVideo = isVideo
        self.duration = duration
        self.pixelSize = pixelSize
        self.frameRate = frameRate
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.bitRate = bitRate
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.title = title
        self.artist = artist
        self.album = album
        self.artwork = artwork
        self.items = items
    }

    /// `1:23` / `1:02:03`, empty when the duration is unknown.
    public var durationText: String {
        guard let duration, duration.isFinite, duration > 0 else { return "" }
        let total = Int(duration.rounded())
        if total >= 3_600 {
            return String(format: "%d:%02d:%02d", total / 3_600, (total % 3_600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Reads an AVAsset once and reports everything the player UI wants. Async
/// because `AVAsset.load(_:)` is; the caller runs it while the player warms up.
public enum MediaInspector {

    public static func inspect(url: URL) async -> MediaMetadata {
        let asset = AVURLAsset(url: url)
        var duration: TimeInterval?
        if let value = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(value)
            if seconds.isFinite, seconds > 0 { duration = seconds }
        }

        let videoTracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []

        var pixelSize: CGSize?
        var frameRate: Double?
        var videoCodec: String?
        if let track = videoTracks.first {
            if let natural = try? await track.load(.naturalSize) {
                // Account for rotation metadata so portrait clips read 1080 × 1920.
                let transform = (try? await track.load(.preferredTransform)) ?? .identity
                let rotated = natural.applying(transform)
                let size = CGSize(width: abs(rotated.width), height: abs(rotated.height))
                pixelSize = size == .zero ? nil : size
            }
            if let rate = try? await track.load(.nominalFrameRate), rate > 0 {
                frameRate = Double(rate)
            }
            if let formats = try? await track.load(.formatDescriptions), let format = formats.first {
                videoCodec = codecName(CMFormatDescriptionGetMediaSubType(format))
            }
        }

        var audioCodec: String?
        var sampleRate: Double?
        var channelCount: Int?
        var bitRate: Int?
        if let track = audioTracks.first {
            if let formats = try? await track.load(.formatDescriptions), let format = formats.first {
                audioCodec = codecName(CMFormatDescriptionGetMediaSubType(format))
                if let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
                    if description.mSampleRate > 0 { sampleRate = description.mSampleRate }
                    if description.mChannelsPerFrame > 0 { channelCount = Int(description.mChannelsPerFrame) }
                }
            }
            if let rate = try? await track.load(.estimatedDataRate), rate > 0 {
                bitRate = Int(rate)
            }
        }

        var title: String?
        var artist: String?
        var album: String?
        var artwork: CGImage?
        if let common = try? await asset.load(.commonMetadata) {
            for item in common {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    title = await stringValue(item)
                case .commonKeyArtist, .commonKeyAuthor:
                    if artist == nil { artist = await stringValue(item) }
                case .commonKeyAlbumName:
                    album = await stringValue(item)
                case .commonKeyArtwork:
                    artwork = await artworkImage(item)
                default:
                    break
                }
            }
        }

        let isVideo = !videoTracks.isEmpty
        let items = metadataItems(
            duration: duration,
            pixelSize: pixelSize,
            frameRate: frameRate,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            bitRate: bitRate,
            sampleRate: sampleRate,
            channelCount: channelCount,
            isVideo: isVideo
        )

        return MediaMetadata(
            url: url,
            isVideo: isVideo,
            duration: duration,
            pixelSize: pixelSize,
            frameRate: frameRate,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            bitRate: bitRate,
            sampleRate: sampleRate,
            channelCount: channelCount,
            title: title?.isEmpty == false ? title : nil,
            artist: artist?.isEmpty == false ? artist : nil,
            album: album?.isEmpty == false ? album : nil,
            artwork: artwork,
            items: items
        )
    }

    // MARK: - Helpers

    private static func stringValue(_ item: AVMetadataItem) async -> String? {
        guard let text = try? await item.load(.stringValue), !text.isEmpty else { return nil }
        return text
    }

    private static func artworkImage(_ item: AVMetadataItem) async -> CGImage? {
        guard let data = try? await item.load(.dataValue) else { return nil }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 640,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func metadataItems(
        duration: TimeInterval?,
        pixelSize: CGSize?,
        frameRate: Double?,
        videoCodec: String?,
        audioCodec: String?,
        bitRate: Int?,
        sampleRate: Double?,
        channelCount: Int?,
        isVideo: Bool
    ) -> [MetadataItem] {
        var items: [MetadataItem] = []
        if let duration, duration > 0 {
            let total = Int(duration.rounded())
            let text = total >= 3_600
                ? String(format: "%d:%02d:%02d", total / 3_600, (total % 3_600) / 60, total % 60)
                : String(format: "%d:%02d", total / 60, total % 60)
            items.append(MetadataItem(L10n.tr("时长"), text))
        }
        if let pixelSize {
            items.append(MetadataItem(L10n.tr("分辨率"), "\(Int(pixelSize.width)) × \(Int(pixelSize.height))"))
        }
        if let frameRate, frameRate > 0 {
            items.append(MetadataItem(L10n.tr("帧率"), String(format: "%.2f fps", frameRate)))
        }
        if let videoCodec {
            items.append(MetadataItem(L10n.tr("视频编码"), videoCodec))
        }
        if let audioCodec {
            items.append(MetadataItem(L10n.tr("音频编码"), audioCodec))
        }
        if let sampleRate, sampleRate > 0 {
            items.append(MetadataItem(L10n.tr("采样率"), String(format: "%.1f kHz", sampleRate / 1_000)))
        }
        if let channelCount, channelCount > 0 {
            items.append(MetadataItem(L10n.tr("声道"), channelText(channelCount)))
        }
        if let bitRate, bitRate > 0 {
            items.append(MetadataItem(L10n.tr("码率"), "\(Int((Double(bitRate) / 1_000).rounded())) kbps"))
        }
        if !isVideo, items.allSatisfy({ $0.label != L10n.tr("时长") }) {
            items.insert(MetadataItem(L10n.tr("类型"), L10n.tr("音频")), at: 0)
        }
        return items
    }

    private static func channelText(_ count: Int) -> String {
        switch count {
        case 1: return L10n.tr("单声道")
        case 2: return L10n.tr("立体声")
        case 6: return L10n.tr("5.1 环绕")
        case 8: return L10n.tr("7.1 环绕")
        default: return L10n.tr("%lld 声道", count)
        }
    }

    /// FourCC → the name people actually recognise.
    static func codecName(_ code: FourCharCode) -> String {
        let text = fourCC(code)
        switch text {
        case "avc1", "avc3": return "H.264"
        case "hvc1", "hev1": return "HEVC (H.265)"
        case "vp09": return "VP9"
        case "av01": return "AV1"
        case "mp4v": return "MPEG-4"
        case "ap4h", "ap4x": return "ProRes"
        case "jpeg": return "Motion JPEG"
        case "aac ", "mp4a": return "AAC"
        case "alac": return "ALAC"
        case "ac-3": return "Dolby Digital"
        case "ec-3": return "Dolby Digital Plus"
        case "opus": return "Opus"
        case "lpcm", "sowt", "twos", "in24", "in32", "fl32": return "PCM"
        default: return text
        }
    }

    static func fourCC(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        let text = String(bytes: bytes, encoding: .ascii) ?? ""
        return text.trimmingCharacters(in: .whitespaces)
    }
}

/// Peak envelope for the audio scrubber. Decoded as 32-bit float PCM and reduced
/// to one maximum per bucket, so a 10-minute track costs a few hundred doubles.
public enum AudioWaveform {

    public static func samples(url: URL, buckets: Int = 160) async -> [Double] {
        let bucketCount = max(16, buckets)
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) } ?? 0
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return [] }
        return await Task.detached(priority: .utility) {
            read(track: track, asset: asset, duration: duration, buckets: bucketCount)
        }.value
    }

    private static func read(track: AVAssetTrack, asset: AVAsset, duration: Double, buckets: Int) -> [Double] {
        guard let reader = try? AVAssetReader(asset: asset) else { return [] }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }

        var peaks = [Double](repeating: 0, count: buckets)
        var sampleIndex = 0
        var bucketSize = 512

        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(
                block,
                atOffset: 0,
                lengthAtOffsetOut: nil,
                totalLengthOut: &length,
                dataPointerOut: &pointer
            )
            guard status == noErr, let pointer, length > 0 else { continue }

            let frameCount = length / MemoryLayout<Float>.size
            // First block tells us the real sample rate, so bucket widths line up
            // with the duration instead of guessing.
            if sampleIndex == 0, duration > 0, frameCount > 0 {
                let estimated = Int(duration * 44_100 * 2)
                bucketSize = max(1, estimated / buckets)
            }
            pointer.withMemoryRebound(to: Float.self, capacity: frameCount) { floats in
                for index in 0..<frameCount {
                    let bucket = min(buckets - 1, (sampleIndex + index) / bucketSize)
                    let value = Double(abs(floats[index]))
                    if value > peaks[bucket] { peaks[bucket] = value }
                }
            }
            sampleIndex += frameCount
            if sampleIndex > 40_000_000 { break }
        }
        reader.cancelReading()

        let maximum = peaks.max() ?? 0
        guard maximum > 0 else { return [] }
        return peaks.map { max(0.02, $0 / maximum) }
    }
}
