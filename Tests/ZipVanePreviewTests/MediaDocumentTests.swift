import CoreGraphics
import ImageIO
import XCTest
import ZipVaneL10n
@testable import ZipVanePreview

final class MediaDocumentTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZipVaneMediaTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    // MARK: - Fixtures

    private func makeImage(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: 0.4, green: 0.3, blue: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func writePNG(width: Int, height: Int) throws -> URL {
        let url = root.appendingPathComponent("photo.png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, makeImage(width: width, height: height), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private func writeGIF(frameCount: Int) throws -> URL {
        let url = root.appendingPathComponent("anim.gif")
        let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            "com.compuserve.gif" as CFString,
            frameCount,
            nil
        )!
        let properties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ]
        CGImageDestinationSetProperties(destination, properties as CFDictionary)
        for index in 0..<frameCount {
            let frame: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1 + Double(index) * 0.01]
            ]
            CGImageDestinationAddImage(destination, makeImage(width: 64, height: 48), frame as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private func appendUInt32(_ value: UInt32, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    private func appendUInt16(_ value: UInt16, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    /// 1 second of 440 Hz, 16-bit mono PCM — enough for AVFoundation to inspect.
    private func writeWAV(sampleRate: Int = 44_100, seconds: Double = 1) throws -> URL {
        let frames = Int(Double(sampleRate) * seconds)
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        appendUInt32(UInt32(36 + frames * 2), to: &data)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        appendUInt32(16, to: &data)
        appendUInt16(1, to: &data)                       // PCM
        appendUInt16(1, to: &data)                       // mono
        appendUInt32(UInt32(sampleRate), to: &data)
        appendUInt32(UInt32(sampleRate * 2), to: &data)  // byte rate
        appendUInt16(2, to: &data)                       // block align
        appendUInt16(16, to: &data)                      // bits per sample
        data.append(contentsOf: Array("data".utf8))
        appendUInt32(UInt32(frames * 2), to: &data)
        for index in 0..<frames {
            let value = sin(2 * Double.pi * 440 * Double(index) / Double(sampleRate)) * 0.5
            appendUInt16(UInt16(bitPattern: Int16(value * 32_767)), to: &data)
        }
        let url = root.appendingPathComponent("tone.wav")
        try data.write(to: url)
        return url
    }

    // MARK: - Images

    func testImageDocumentDownsamplesLargeStills() throws {
        let url = try writePNG(width: 2_000, height: 1_200)
        let document = try ImageDocument.load(url: url, maxPixelSize: 400)

        XCTAssertEqual(document.originalSize.width, 2_000)
        XCTAssertEqual(document.originalSize.height, 1_200)
        XCTAssertEqual(max(document.pixelSize.width, document.pixelSize.height), 400)
        XCTAssertTrue(document.isDownsampled)
        XCTAssertEqual(document.frameCount, 1)
        XCTAssertFalse(document.isAnimated)
        XCTAssertEqual(document.format, "PNG")
        XCTAssertTrue(document.items.contains { $0.label == L10n.tr("尺寸") && $0.value.contains("2,000") || $0.value.contains("2000") })
    }

    func testSmallImageIsNotUpscaled() throws {
        let url = try writePNG(width: 120, height: 90)
        let document = try ImageDocument.load(url: url, maxPixelSize: 1200)
        XCTAssertEqual(document.pixelSize.width, 120)
        XCTAssertEqual(document.pixelSize.height, 90)
        XCTAssertFalse(document.isDownsampled)
    }

    func testAnimatedGIFFrameCountAndDelay() throws {
        let url = try writeGIF(frameCount: 3)
        let document = try ImageDocument.load(url: url, maxPixelSize: 200)

        XCTAssertEqual(document.frameCount, 3)
        XCTAssertTrue(document.isAnimated)
        XCTAssertEqual(document.frameDelay ?? 0, 0.1, accuracy: 0.02)
        XCTAssertEqual(ImageDocument.animatedFrames(url: url, maxPixelSize: 64).count, 3)
    }

    func testPreviewEngineRoutesImageToDocument() throws {
        let url = try writePNG(width: 300, height: 200)
        let result = try PreviewEngine().load(url: url)
        guard case let .image(document) = result.content else {
            return XCTFail("expected image content, got \(result.content)")
        }
        XCTAssertEqual(document.format, "PNG")
        XCTAssertEqual(document.pixelSize, CGSize(width: 300, height: 200))
    }

    // MARK: - Audio / video

    func testMediaInspectorReadsAudioMetadata() async throws {
        let url = try writeWAV()
        let metadata = await MediaInspector.inspect(url: url)

        XCTAssertFalse(metadata.isVideo)
        XCTAssertEqual(try XCTUnwrap(metadata.duration), 1, accuracy: 0.15)
        XCTAssertEqual(metadata.audioCodec, "PCM")
        XCTAssertEqual(try XCTUnwrap(metadata.sampleRate), 44_100, accuracy: 1)
        XCTAssertEqual(metadata.channelCount, 1)
        XCTAssertTrue(metadata.durationText.hasPrefix("0:0"))
        XCTAssertTrue(metadata.items.contains { $0.label == "音频编码" && $0.value == "PCM" })
        XCTAssertTrue(metadata.items.contains { $0.label == "声道" && $0.value == "单声道" })
    }

    func testAudioWaveformProducesNormalisedPeaks() async throws {
        let url = try writeWAV()
        let samples = await AudioWaveform.samples(url: url, buckets: 64)

        XCTAssertEqual(samples.count, 64)
        XCTAssertEqual(try XCTUnwrap(samples.max()), 1, accuracy: 0.001)
        XCTAssertTrue(samples.allSatisfy { $0 >= 0 && $0 <= 1 })
    }

    func testCodecNamesAreHumanReadable() {
        XCTAssertEqual(MediaInspector.fourCC(0x6176_6331), "avc1")     // 'avc1'
        XCTAssertEqual(MediaInspector.codecName(0x6176_6331), "H.264")
        XCTAssertEqual(MediaInspector.codecName(0x6876_6331), "HEVC (H.265)")
        XCTAssertEqual(MediaInspector.codecName(0x6C70_636D), "PCM")
    }
}
