import AVFoundation
import XCTest
@testable import ZipVanePreview

/// 播放会话的回归测试：预览页是「左右翻页」的，滑走再滑回来会让
/// `teardown()` 把观察者摘掉。此前 `prepare()` 因为 `player != nil` 直接
/// 早退，观察者永远装不回去——表现就是「点播放没反应」，进度条也不动。
final class MediaPlaybackSessionTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZipVanePlayback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    /// 2 秒 440 Hz 单声道 16-bit PCM，足够 AVPlayer 真的走时间轴。
    private func writeWAV(seconds: Double = 2) throws -> URL {
        let sampleRate = 22_050
        let frames = Int(Double(sampleRate) * seconds)
        var data = Data()
        func u32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }

        data.append(contentsOf: Array("RIFF".utf8))
        u32(UInt32(36 + frames * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        data.append(contentsOf: Array("data".utf8))
        u32(UInt32(frames * 2))
        for index in 0..<frames {
            let value = sin(2 * Double.pi * 440 * Double(index) / Double(sampleRate)) * 0.5
            u16(UInt16(bitPattern: Int16(value * 32_767)))
        }
        let url = root.appendingPathComponent("tone.wav")
        try data.write(to: url)
        return url
    }

    func testPlaybackStartsAfterPagingAwayAndBack() async throws {
        let url = try writeWAV()
        let model = await MediaPlaybackModel(url: url, role: .audio)
        await model.prepare()

        // 模拟滑到相邻文件：视图 onDisappear 会 teardown。
        await model.teardown()
        // 再滑回来：同一个模型重新 prepare。
        await model.prepare()

        await model.play()
        try await Task.sleep(nanoseconds: 900_000_000)

        let advanced = await model.currentTime
        let playing = await model.isPlaying
        let status = await model.player?.timeControlStatus ?? .paused
        XCTAssertGreaterThan(advanced, 0.2, "翻页回来点播放后时间轴必须前进（当前 \(advanced)s）")
        XCTAssertTrue(playing, "按钮状态必须跟随播放（timeControlStatus=\(status.rawValue)）")
    }

    func testPlayWithoutPrepareCreatesPlayerOnDemand() async throws {
        let url = try writeWAV()
        let model = await MediaPlaybackModel(url: url, role: .audio)
        // 故意不 prepare：模拟页面刚出现、任务还没跑完就点了播放。
        await model.play()
        try await Task.sleep(nanoseconds: 700_000_000)

        let advanced = await model.currentTime
        let hasPlayer = await model.player != nil
        XCTAssertTrue(hasPlayer, "点播放必须能自建播放器，而不是静默什么都不做")
        XCTAssertGreaterThan(advanced, 0.15, "时间轴没有前进（\(advanced)s）")
    }

    func testTeardownStopsPlaybackAndReleasesObservers() async throws {
        let url = try writeWAV()
        let model = await MediaPlaybackModel(url: url, role: .audio)
        await model.prepare()
        await model.play()
        try await Task.sleep(nanoseconds: 400_000_000)

        await model.teardown()
        let playingAfter = await model.isPlaying
        XCTAssertFalse(playingAfter, "teardown 之后不能还报「正在播放」")

        let frozen = await model.currentTime
        try await Task.sleep(nanoseconds: 500_000_000)
        let later = await model.currentTime
        XCTAssertEqual(later, frozen, accuracy: 0.01, "观察者必须已摘除，时间不能再涨")
    }
}
