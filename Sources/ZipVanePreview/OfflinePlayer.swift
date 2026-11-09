//
//  OfflinePlayer.swift
//  ZipVanePreview
//
//  ZipVane 是纯本机应用：绝不发起任何联网调用，也因此绝不能触发
//  国行 iPhone 的「允许"App"使用无线数据？」联网授权弹窗。
//

import AVFoundation

/// 统一的 AVPlayer 工厂。
///
/// 为什么不能直接 `AVPlayer(url:)`：AVPlayer 默认 `allowsExternalPlayback == true`，
/// 框架会为 AirPlay 投屏做输出路由探测（socket/mDNS 查询局域网设备）。这是
/// App 进程第一次调用联网 API 的地方——哪怕播放的是纯本地文件——在国行
/// 设备上就会触发联网授权弹窗。关掉外部播放后不再有 AirPlay 探测，
/// 本地播放完全不受影响。
///
/// 预览界面统一经这里创建播放器；不要在预览模块里直接 `AVPlayer(url:)`。
public enum OfflinePlayer {
    public static func make(url: URL, actionAtItemEnd: AVPlayer.ActionAtItemEnd = .pause) -> AVPlayer {
        let player = AVPlayer(url: url)
        // 关闭 AirPlay / 外部播放：预览不需要投屏，也永远不该有联网动作。
        player.allowsExternalPlayback = false
        #if !os(macOS)
        player.usesExternalPlaybackWhileExternalScreenIsActive = false
        #endif
        player.actionAtItemEnd = actionAtItemEnd
        return player
    }
}
