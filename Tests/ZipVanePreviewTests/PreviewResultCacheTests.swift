import XCTest
@testable import ZipVanePreview

final class PreviewResultCacheTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("zv-cache-tests", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // shared 是单例；各用例用唯一文件名做键，天然互不串扰。
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func makeResult(url: URL, text: String) throws -> PreviewResult {
        try PreviewEngine().load(url: url)
    }

    func testStoreThenLookupHits() throws {
        let url = try write("hit-1.txt", "缓存命中")
        let result = try makeResult(url: url, text: "缓存命中")
        let cache = PreviewResultCache.shared
        XCTAssertNil(cache.lookup(url: url, encoding: .automatic))
        cache.store(result, for: url, encoding: .automatic)
        let cached = cache.lookup(url: url, encoding: .automatic)
        XCTAssertNotNil(cached)
        XCTAssertEqual(cached?.metadata.byteCount, result.metadata.byteCount)
    }

    func testLookupMissesAfterFileModified() throws {
        let url = try write("modified.txt", "旧内容")
        let result = try makeResult(url: url, text: "旧内容")
        let cache = PreviewResultCache.shared
        cache.store(result, for: url, encoding: .automatic)
        // 模拟编辑改写：内容与修改时间都变。
        Thread.sleep(forTimeInterval: 0.05)
        try Data("全新的内容".utf8).write(to: url)
        XCTAssertNil(cache.lookup(url: url, encoding: .automatic), "文件被改写后缓存必须失效")
    }

    func testLookupMissesWithDifferentEncoding() throws {
        let url = try write("encoding.txt", "编码")
        let result = try makeResult(url: url, text: "编码")
        let cache = PreviewResultCache.shared
        cache.store(result, for: url, encoding: .automatic)
        XCTAssertNil(cache.lookup(url: url, encoding: .gb18030), "不同编码不能共用缓存")
    }

    func testMediaAndPdfResultsAreNotStored() throws {
        let url = try write("clip.mp4", "x")
        let metadata = FileMetadata.read(url: url, kind: .video)
        let result = PreviewResult(metadata: metadata, content: .media(url, isVideo: true))
        let cache = PreviewResultCache.shared
        cache.store(result, for: url, encoding: .automatic)
        XCTAssertNil(cache.lookup(url: url, encoding: .automatic), "媒体结果只是包 URL，不该占缓存")
    }

    func testInvalidateDropsEntry() throws {
        let url = try write("drop.txt", "待清除")
        let result = try makeResult(url: url, text: "待清除")
        let cache = PreviewResultCache.shared
        cache.store(result, for: url, encoding: .automatic)
        cache.invalidate(url: url)
        XCTAssertNil(cache.lookup(url: url, encoding: .automatic))
    }
}
