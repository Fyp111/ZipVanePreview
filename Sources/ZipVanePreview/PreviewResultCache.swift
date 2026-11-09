import Foundation

/// 解码结果缓存。
///
/// 预览页跑在惰性容器（分页 LazyHStack）里，单元格滑出保留距离就会被
/// 卸载；滑回来或环回跳页的落点都是全新实例，若不缓存就要重新解码——
/// 表现为边界跳页闪一下「正在准备预览…」。命中缓存则挂载即出内容。
///
/// 以「URL + 文本编码」为键，存取时校验文件修改时间与大小，文件被
/// 编辑改写后自动失效。成本按解码位图量级估算，交给 NSCache 在内存
/// 吃紧时自行逐出。
public final class PreviewResultCache: @unchecked Sendable {

    public static let shared = PreviewResultCache()

    /// NSCache 只收对象，用盒子包住值语义的结果。
    private final class Box {
        let result: PreviewResult
        let encoding: TextEncodingOption

        init(result: PreviewResult, encoding: TextEncodingOption) {
            self.result = result
            self.encoding = encoding
        }
    }

    private let cache = NSCache<NSURL, Box>()
    private let lock = NSLock()

    private init() {
        cache.countLimit = 12
        cache.totalCostLimit = 256 * 1024 * 1024
    }

    /// 命中返回缓存结果；文件在解码后被修改过则视为未命中并清掉旧条目。
    public func lookup(url: URL, encoding: TextEncodingOption) -> PreviewResult? {
        lock.lock()
        let box = cache.object(forKey: url as NSURL)
        lock.unlock()
        guard let box else { return nil }
        guard box.encoding == encoding else { return nil }
        guard isUnchanged(url: url, result: box.result) else {
            cache.removeObject(forKey: url as NSURL)
            return nil
        }
        return box.result
    }

    public func store(_ result: PreviewResult, for url: URL, encoding: TextEncodingOption) {
        // 媒体/视频/PDF 的结果只是包了个文件 URL，缓存无收益还挤占额度。
        switch result.content {
        case .media, .pdf:
            return
        default:
            break
        }
        lock.lock()
        cache.setObject(
            Box(result: result, encoding: encoding),
            forKey: url as NSURL,
            cost: cost(of: result)
        )
        lock.unlock()
    }

    public func invalidate(url: URL) {
        lock.lock()
        cache.removeObject(forKey: url as NSURL)
        lock.unlock()
    }

    /// 校验文件自解码后是否未被改动。注意不能用 `URL.resourceValues`——
    /// 它对同一 URL 实例有缓存，文件改写后仍返回旧值；`attributesOfItem`
    /// 每次都真实 stat，与 FileMetadata.read 同源同义。
    private func isUnchanged(url: URL, result: PreviewResult) -> Bool {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard let attrs else { return false }
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let modified = attrs[.modificationDate] as? Date
        return size == result.metadata.byteCount && modified == result.metadata.modified
    }

    /// 解码位图量级估算（宽×高×4），文本类退回源文件字节数，供 NSCache 记账。
    private func cost(of result: PreviewResult) -> Int {
        if let size = result.metadata.imagePixelSize {
            return Int(size.width * size.height * 4)
        }
        return max(Int(result.metadata.byteCount), 64 * 1024)
    }
}
