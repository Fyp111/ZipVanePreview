import CoreGraphics
import Foundation
import ZipVaneL10n
import ImageIO
import UniformTypeIdentifiers

/// A decoded image plus everything worth telling the user about it.
///
/// Decoding goes through `CGImageSourceCreateThumbnailAtIndex`, which honours the
/// EXIF orientation and downsamples while decoding — a 48 MP HEIC no longer costs
/// ~190 MB of bitmap just to fill a phone screen.
public struct ImageDocument: @unchecked Sendable {
    public let url: URL
    /// Decoded bitmap (possibly downsampled from the original).
    public let image: CGImage
    public let pixelSize: CGSize
    /// Pixel size as stored in the file.
    public let originalSize: CGSize
    /// 1 for stills, >1 for GIF / APNG / animated WebP.
    public let frameCount: Int
    /// Human readable container, e.g. `PNG`, `HEIC`.
    public let format: String
    /// Delay between frames for animations.
    public let frameDelay: TimeInterval?
    public let items: [MetadataItem]

    public var isAnimated: Bool { frameCount > 1 }
    public var isDownsampled: Bool {
        pixelSize.width < originalSize.width || pixelSize.height < originalSize.height
    }

    public init(
        url: URL,
        image: CGImage,
        pixelSize: CGSize,
        originalSize: CGSize,
        frameCount: Int,
        format: String,
        frameDelay: TimeInterval?,
        items: [MetadataItem]
    ) {
        self.url = url
        self.image = image
        self.pixelSize = pixelSize
        self.originalSize = originalSize
        self.frameCount = frameCount
        self.format = format
        self.frameDelay = frameDelay
        self.items = items
    }

    /// Loads frame 0 at up to `maxPixelSize` on the long edge.
    public static func load(url: URL, maxPixelSize: Int = 4096) throws -> ImageDocument {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw PreviewError.unsupported(L10n.tr("无法解码这张图片"))
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let original = CGSize(
            width: (properties?[kCGImagePropertyPixelWidth] as? Double) ?? 0,
            height: (properties?[kCGImagePropertyPixelHeight] as? Double) ?? 0
        )
        let frames = CGImageSourceGetCount(source)
        let limit = max(64, maxPixelSize)

        guard let image = thumbnail(source: source, index: 0, maxPixelSize: limit) else {
            throw PreviewError.unsupported(L10n.tr("无法解码这张图片"))
        }
        let size = CGSize(width: image.width, height: image.height)
        let format = formatName(source: source, url: url)
        let delay = frameDelay(source: source, index: 0, frameCount: frames)

        return ImageDocument(
            url: url,
            image: image,
            pixelSize: size,
            originalSize: original == .zero ? size : original,
            frameCount: max(1, frames),
            format: format,
            frameDelay: delay,
            items: metadataItems(
                properties: properties,
                original: original == .zero ? size : original,
                decoded: size,
                frames: max(1, frames),
                format: format
            )
        )
    }

    /// Decoded frames for animations, capped so an endless GIF cannot eat memory.
    public static func animatedFrames(url: URL, maxPixelSize: Int = 1600, limit: Int = 150) -> [CGImage] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [] }
        let count = min(CGImageSourceGetCount(source), limit)
        guard count > 1 else { return [] }
        return (0..<count).compactMap { thumbnail(source: source, index: $0, maxPixelSize: maxPixelSize) }
    }

    // MARK: - Decoding helpers

    private static func thumbnail(source: CGImageSource, index: Int, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) {
            return image
        }
        return CGImageSourceCreateImageAtIndex(source, index, nil)
    }

    private static func formatName(source: CGImageSource, url: URL) -> String {
        if let typeID = CGImageSourceGetType(source) {
            let identifier = typeID as String
            if let type = UTType(identifier) {
                if let ext = type.preferredFilenameExtension {
                    return ext.uppercased()
                }
                return identifier
            }
        }
        let ext = url.pathExtension.uppercased()
        return ext.isEmpty ? L10n.tr("图片") : ext
    }

    private static func frameDelay(source: CGImageSource, index: Int, frameCount: Int) -> TimeInterval? {
        guard frameCount > 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return nil
        }
        if let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any],
           let delay = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? gif[kCGImagePropertyGIFDelayTime] as? Double {
            // Browsers clamp sub-20ms delays; do the same so playback is watchable.
            return max(delay, 0.02)
        }
        if let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any],
           let delay = png["DelayTime" as CFString] as? Double {
            return max(delay, 0.02)
        }
        if let webp = properties[kCGImagePropertyWebPDictionary] as? [CFString: Any],
           let delay = webp["DelayTime" as CFString] as? Double {
            return max(delay, 0.02)
        }
        return nil
    }

    // MARK: - EXIF

    private static func metadataItems(
        properties: [CFString: Any]?,
        original: CGSize,
        decoded: CGSize,
        frames: Int,
        format: String
    ) -> [MetadataItem] {
        var items: [MetadataItem] = []
        items.append(MetadataItem(L10n.tr("尺寸"), L10n.tr("%lld × %lld 像素", Int(original.width), Int(original.height))))
        items.append(MetadataItem(L10n.tr("格式"), format))
        if frames > 1 {
            items.append(MetadataItem(L10n.tr("帧数"), L10n.tr("%lld 帧", frames)))
        }
        if decoded != original {
            items.append(MetadataItem(L10n.tr("显示分辨率"), L10n.tr("%lld × %lld 像素", Int(decoded.width), Int(decoded.height))))
        }
        if let depth = properties?[kCGImagePropertyDepth] as? Int {
            items.append(MetadataItem(L10n.tr("位深"), L10n.tr("%@ 位/通道", String(depth))))
        }
        if let model = properties?[kCGImagePropertyColorModel] as? String {
            items.append(MetadataItem(L10n.tr("色彩空间"), model))
        }
        if let profile = properties?[kCGImagePropertyProfileName] as? String, !profile.isEmpty {
            items.append(MetadataItem(L10n.tr("色彩配置"), profile))
        }
        if let orientation = properties?[kCGImagePropertyOrientation] as? Int,
           let text = orientationText(orientation) {
            items.append(MetadataItem(L10n.tr("方向"), text))
        }
        if let dpi = properties?[kCGImagePropertyDPIWidth] as? Double, dpi > 0 {
            items.append(MetadataItem(L10n.tr("分辨率"), "\(Int(dpi)) DPI"))
        }

        if let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            if let taken = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
                items.append(MetadataItem(L10n.tr("拍摄时间"), taken))
            }
            if let exposure = exif[kCGImagePropertyExifExposureTime] as? Double {
                items.append(MetadataItem(L10n.tr("快门"), exposureText(exposure)))
            }
            if let aperture = exif[kCGImagePropertyExifFNumber] as? Double {
                items.append(MetadataItem(L10n.tr("光圈"), String(format: "ƒ/%.1f", aperture)))
            }
            if let iso = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int], let first = iso.first {
                items.append(MetadataItem(L10n.tr("感光度"), "ISO \(first)"))
            }
            if let focal = exif[kCGImagePropertyExifFocalLength] as? Double {
                items.append(MetadataItem(L10n.tr("焦距"), String(format: "%.0f mm", focal)))
            }
            if let lens = exif[kCGImagePropertyExifLensModel] as? String, !lens.isEmpty {
                items.append(MetadataItem(L10n.tr("镜头"), lens))
            }
            if let bias = exif[kCGImagePropertyExifExposureBiasValue] as? Double, bias != 0 {
                items.append(MetadataItem(L10n.tr("曝光补偿"), String(format: "%+.1f EV", bias)))
            }
        }

        if let tiff = properties?[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            if let make = tiff[kCGImagePropertyTIFFMake] as? String, !make.isEmpty {
                items.append(MetadataItem(L10n.tr("相机品牌"), make))
            }
            if let model = tiff[kCGImagePropertyTIFFModel] as? String, !model.isEmpty {
                items.append(MetadataItem(L10n.tr("相机型号"), model))
            }
            if let software = tiff[kCGImagePropertyTIFFSoftware] as? String, !software.isEmpty {
                items.append(MetadataItem(L10n.tr("软件"), software))
            }
        }

        if let gps = properties?[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           let coordinate = coordinateText(gps) {
            items.append(MetadataItem(L10n.tr("位置"), coordinate))
        }

        return items
    }

    private static func exposureText(_ seconds: Double) -> String {
        guard seconds > 0 else { return "—" }
        if seconds >= 1 {
            return L10n.tr("%.1f 秒", seconds)
        }
        return L10n.tr("1/%lld 秒", Int((1 / seconds).rounded()))
    }

    private static func orientationText(_ value: Int) -> String? {
        switch value {
        case 1: return L10n.tr("正常")
        case 3: return L10n.tr("旋转 180°")
        case 6: return L10n.tr("顺时针 90°")
        case 8: return L10n.tr("逆时针 90°")
        default: return nil
        }
    }

    private static func coordinateText(_ gps: [CFString: Any]) -> String? {
        guard let latitude = gps[kCGImagePropertyGPSLatitude] as? Double,
              let longitude = gps[kCGImagePropertyGPSLongitude] as? Double else {
            return nil
        }
        let latRef = (gps[kCGImagePropertyGPSLatitudeRef] as? String) ?? (latitude >= 0 ? "N" : "S")
        let lonRef = (gps[kCGImagePropertyGPSLongitudeRef] as? String) ?? (longitude >= 0 ? "E" : "W")
        return String(format: "%.4f° %@, %.4f° %@", abs(latitude), latRef, abs(longitude), lonRef)
    }
}
