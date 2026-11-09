import Foundation

/// 播放器时间码的唯一格式化入口：`m:ss`，超过一小时用 `h:mm:ss`。
///
/// 此前视频与音频预览各写了一份同样的实现，视图层不该再出现时间格式化。
public enum TimecodeFormat {

    public static func text(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        if total >= 3_600 {
            return String(format: "%d:%02d:%02d", total / 3_600, (total % 3_600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
