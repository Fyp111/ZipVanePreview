import AVFoundation
import CoreGraphics
import Foundation
import Observation
import ZipVaneL10n

/// 媒体播放会话：播放器生命周期、周期时间观察、播放/暂停/跳转/倍速、
/// 播完监听与元数据/波形加载。
///
/// 视频与音频预览共用同一份实现——此前两个视图各自维护一套 transport
/// 状态，逻辑逐行重复，改一处必漏另一处。视图现在只读这里的状态并
/// 调用动作方法，播放器不再出现在 View 里。
///
/// **三条起播纪律**：
/// 1. `play()` 必须等 `AVPlayerItem.status == .readyToPlay`。条目还在
///    `.unknown` 时调 `play()`，播放器会停在「已按下播放但 rate 归零」的
///    状态——按钮是暂停图标、进度条不动、画面定在第一帧（模拟器上很难
///    复现，因为预载几乎瞬时完成）。所以这里记下用户意图（`wantsPlayback`），
///    由 status 观察者补上真正的 `play()`。
/// 2. 音频会话要在播放器**之前**就绪。AVPlayer 是在条目开始装载时向系统
///    申请音频输出的，等 `play()` 再激活已经晚了。
/// 3. 会话激活不了不等于放不了。`.playback` 被系统拒绝时先退到 `.ambient`
///    再试，仍然不行也照样 `play()`——由播放器自己决定能不能出声，别把
///    一次会话握手失败放大成「这个 App 不能放视频」。真起不来时再把原因
///    告诉用户，而不是留一个按了没反应的按钮。
@MainActor
@Observable
public final class MediaPlaybackModel {

    /// 播放器用途：决定是否自动起播、是否读取波形。
    public enum Role {
        case video
        case audio
    }

    public static let speedChoices: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 2]

    public let url: URL
    public let role: Role

    public private(set) var player: AVPlayer?
    public private(set) var isReady = false
    /// 真正在播放（`timeControlStatus == .playing`）。按下播放但还在等待时
    /// 这里是 false，由 `isWaiting` 表达，避免按钮骗人。
    public private(set) var isPlaying = false
    /// 已按下播放、播放器正在准备/缓冲（`waitingToPlayAtSpecifiedRate`）。
    public private(set) var isWaiting = false
    public private(set) var currentTime: Double = 0
    public private(set) var duration: Double = 0
    public private(set) var metadata: MediaMetadata?
    public private(set) var waveform: [Double] = []
    public private(set) var speed: Double = 1
    /// 播放失败时的人话原因；非空时视图要提示，而不是静默不动。
    public private(set) var failureMessage: String?

    /// 拖动进度条期间暂停回写时间，避免观察者与手指抢同一个值。
    public var isScrubbing = false

    /// 用户意图：按过播放且没按暂停。条目没 ready 时先记着，ready 再起播。
    private var wantsPlayback = false

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failedObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var controlObservation: NSKeyValueObservation?
    /// 起播失败时的退避重试（音频会话刚复位、输出路由刚切换）。
    private var retryTask: Task<Void, Never>?
    /// 上一次激活音频会话是否成功。只影响报错文案，不阻止播放。
    private var sessionReady = true

    public init(url: URL, role: Role) {
        self.url = url
        self.role = role
    }

    /// 播放进度 0...1。
    public var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    /// 按钮该显示暂停图标：已在播放，或用户按下了播放但还在准备/缓冲。
    /// 前者是事实，后者是意图——两者都不该退回 ▶（否则就是「点了没反应」）。
    public var isActive: Bool { isPlaying || isWaiting }

    /// 画面宽高比（元数据缺失时按 16:9）。
    public var aspectRatio: CGFloat {
        guard let size = metadata?.pixelSize, size.height > 0 else { return 16 / 9 }
        return size.width / size.height
    }

    /// 音频副标题：艺人 · 专辑，都没有时回落到扩展名。
    public var trackSubtitle: String {
        var parts: [String] = []
        if let artist = metadata?.artist { parts.append(artist) }
        if let album = metadata?.album { parts.append(album) }
        if parts.isEmpty { parts.append(url.pathExtension.uppercased()) }
        return parts.joined(separator: " · ")
    }

    // MARK: - 生命周期

    public func prepare() async {
        if let existing = player {
            // 翻页回来：播放器还在，但 `teardown` 已经把观察者摘掉了。
            // 少了定时观察者，`isPlaying` 既是死的、进度条也不动——用户看到
            // 的就是「点播放没反应」。所以这里必须把观察者补回去。
            installObservers(on: existing)
        } else {
            // 播放器建起来之前先把会话弄好：AVPlayer 在条目装载时就会申请
            // 音频输出，late 激活救不回一个已经被拒绝的条目。
            sessionReady = activateAudioSession()
            let created = OfflinePlayer.make(url: url)
            player = created
            installObservers(on: created)
            // 视频进页面即播；音频等用户点播放。
            if role == .video { play() }
        }
        isReady = true

        if metadata == nil {
            let inspected = await MediaInspector.inspect(url: url)
            metadata = inspected
            refreshDuration(fallback: inspected.duration)
        }

        if role == .audio, waveform.isEmpty {
            waveform = await AudioWaveform.samples(url: url)
        }
    }

    /// 装观察者。翻页来回会重复调用，每个观察者各自去重（`nil` 才算没装）。
    private func installObservers(on player: AVPlayer) {
        if timeObserver == nil {
            timeObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                queue: .main
            ) { [weak self] time in
                Task { @MainActor in
                    guard let self, !self.isScrubbing else { return }
                    let seconds = CMTimeGetSeconds(time)
                    if seconds.isFinite { self.currentTime = seconds }
                }
            }
        }

        guard let item = player.currentItem else { return }

        if statusObservation == nil {
            // 起播闸门：条目 ready 之前按下的播放，在这里补上。
            statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                let status = item.status
                let message = item.error?.localizedDescription
                Task { @MainActor in self?.handleItemStatus(status, error: message) }
            }
        }

        if endObserver == nil {
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.handleReachedEnd() }
            }
        }

        if failedObserver == nil {
            failedObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] note in
                let message = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?
                    .localizedDescription
                Task { @MainActor in self?.handleItemStatus(.failed, error: message) }
            }
        }

        if controlObservation == nil {
            // 按钮状态跟着播放器真实状态走：被来电/其它 App 打断时也会正确复位。
            controlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
                let status = player.timeControlStatus
                Task { @MainActor in self?.handleTimeControlStatus(status) }
            }
        }
    }

    public func teardown() {
        wantsPlayback = false
        retryTask?.cancel()
        player?.pause()
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        if let failedObserver { NotificationCenter.default.removeObserver(failedObserver) }
        failedObserver = nil
        statusObservation?.invalidate()
        statusObservation = nil
        controlObservation?.invalidate()
        controlObservation = nil
        isPlaying = false
        isWaiting = false
        // 刻意不 setActive(false)：预览是左右翻页的，相邻页各自持有一份
        // 会话，某一页划走时关掉会话会把正在播的那一页一起打断。
        // 退到后台时系统自己会收回。
    }

    // MARK: - 播放控制

    public func togglePlayback() {
        isActive ? pause() : play()
    }

    public func play() {
        wantsPlayback = true
        failureMessage = nil
        if player == nil {
            // 兜底：`prepare()` 还没跑完（首帧慢、从压缩包里刚导出）时点播放，
            // 不能因为 player 还是 nil 就静默什么都不做。
            let created = OfflinePlayer.make(url: url)
            player = created
            isReady = true
            installObservers(on: created)
        }
        // 视频也要激活：默认的 soloAmbient 会静音键一拨就没声音，音频更不用说。
        sessionReady = activateAudioSession()
        // 本地文件不需要缓冲窗口：不等 AVPlayer 慢慢评估带宽/缓冲。
        player?.automaticallyWaitsToMinimizeStalling = false
        // 停在结尾时点播放：从头开始，而不是原地不动。
        if duration > 0, currentTime >= duration - 0.15 {
            seek(to: 0)
        }
        startPlaybackIfPossible()
    }

    public func pause() {
        wantsPlayback = false
        retryTask?.cancel()
        player?.pause()
        isPlaying = false
        isWaiting = false
    }

    public func seek(to seconds: Double) {
        guard let player else { return }
        currentTime = seconds
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    /// 拖动进度条：只移动显示位置，不真的 seek（每帧 seek 会卡顿）。
    public func scrub(to seconds: Double) {
        currentTime = seconds
    }

    /// 松手：按当前显示位置真正跳转。
    public func commitScrub() {
        seek(to: currentTime)
    }

    public func skip(_ seconds: Double) {
        seek(to: min(max(currentTime + seconds, 0), max(duration, 0)))
    }

    public func setSpeed(_ rate: Double) {
        speed = rate
        guard let player else { return }
        player.defaultRate = Float(rate)
        if isPlaying { player.rate = Float(rate) }
    }

    // MARK: - 内部

    /// 时长：容器解析出来的值优先，解不出时用元数据里的（`AVPlayerItem` 在
    /// 条目 ready 之前报 `indefinite`，别拿它盖掉已知值）。
    private func refreshDuration(fallback: Double?) {
        if let seconds = player?.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 {
            duration = seconds
        } else if let fallback, fallback.isFinite, fallback > 0 {
            duration = fallback
        }
    }

    /// 条目状态变化：ready 之后再真正起播，失败就给出原因。
    private func handleItemStatus(_ status: AVPlayerItem.Status, error: String?) {
        switch status {
        case .readyToPlay:
            failureMessage = nil
            refreshDuration(fallback: metadata?.duration)
            if wantsPlayback { startPlaybackIfPossible() }
        case .failed:
            wantsPlayback = false
            isPlaying = false
            isWaiting = false
            failureMessage = error
        case .unknown:
            if wantsPlayback { isWaiting = true }
        @unknown default:
            break
        }
    }

    private func handleTimeControlStatus(_ status: AVPlayer.TimeControlStatus) {
        switch status {
        case .playing:
            isPlaying = true
            isWaiting = false
        case .waitingToPlayAtSpecifiedRate:
            isPlaying = false
            isWaiting = wantsPlayback
        case .paused:
            isPlaying = false
            // 已按下播放却退回暂停：可能正在退避重试，别把按钮弹回 ▶。
            isWaiting = wantsPlayback
        @unknown default:
            break
        }
    }

    /// 只在条目 ready 时真正 `play()`；没 ready 就交给 status 观察者。
    private func startPlaybackIfPossible() {
        guard let player, let item = player.currentItem, item.status == .readyToPlay else {
            isWaiting = wantsPlayback
            return
        }
        player.defaultRate = Float(speed)
        player.play()
        // 立刻反映，随后由 timeControlStatus 观察者校正（缓冲时会先 false）。
        isPlaying = player.timeControlStatus == .playing
        isWaiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        startStallWatch()
    }

    /// 起播看门狗：**只认时间轴有没有真的往前走**。
    ///
    /// 之前用 `timeControlStatus` 判定，被系统拒绝起播时它会「闪一下 .playing
    /// 再退回 .paused」（真机日志：`did play rate=1.0` → 20ms 后 `rate=0.0`），
    /// 任何一次采样撞上那一瞬间就以为播起来了，于是按钮永远停在暂停图标、
    /// 进度条永远 0:00、也不报错——比直接报错更让人困惑。
    ///
    /// 现在每 0.5 秒看一次 `currentTime`，3 秒内一格都没动就认定起不来：
    /// 顺手再试两次激活会话 + `play()`（覆盖路由切换的瞬时抖动），仍然不动
    /// 就把状态复位成「未播放」，把原因交给界面。
    private func startStallWatch() {
        retryTask?.cancel()
        guard wantsPlayback else { return }
        let baseline = currentTime
        retryTask = Task { [weak self] in
            for attempt in 0..<6 {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled, self.wantsPlayback else { return }
                guard let player = self.player else { return }
                let moved = abs(player.currentTime().seconds - baseline) > 0.15
                if player.timeControlStatus == .playing, moved { return }
                // 还在装载就多给点时间，别把慢素材判成坏素材。
                if player.currentItem?.status == .unknown { continue }
                if attempt % 2 == 1 {
                    self.sessionReady = self.activateAudioSession()
                    player.play()
                }
            }
            guard let self, !Task.isCancelled, self.wantsPlayback else { return }
            if self.player?.currentItem?.status == .unknown { return }
            // 3 秒没动过：别让按钮继续假装在播。
            self.wantsPlayback = false
            self.isPlaying = false
            self.isWaiting = false
            self.player?.pause()
            if let reason = self.player?.currentItem?.error?.localizedDescription {
                self.failureMessage = reason
            } else if self.sessionReady {
                self.failureMessage = L10n.tr("这个文件暂时无法播放")
            } else {
                self.failureMessage = L10n.tr("系统音频不可用，暂时无法播放")
            }
        }
    }

    private func handleReachedEnd() {
        wantsPlayback = false
        isPlaying = false
        isWaiting = false
        retryTask?.cancel()
        currentTime = duration
    }

    /// 激活音频输出。返回 false 表示系统连 `.ambient` 都不让激活——典型是
    /// OSStatus 2003329396（'what'）：媒体服务刚复位、输出路由异常，或 App
    /// 不在前台。返回值只用来选报错文案，不阻止播放。
    ///
    /// 两级回退是有意的：`.playback` 抢占系统音频（静音键拨下去也有声），
    /// 系统不给就退到 `.ambient`（与他人混音，几乎总能激活，代价是跟随静音
    /// 键）。都没有也照样放——AVPlayer 自己还会再试一次。
    @discardableResult
    private func activateAudioSession() -> Bool {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            return true
        } catch {
            do {
                try session.setCategory(.ambient, mode: .default)
                try session.setActive(true)
                return true
            } catch {
                return false
            }
        }
        #else
        return true
        #endif
    }
}
