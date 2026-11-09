import SwiftUI

/// 波形条：按采样值画竖向胶囊，已播放部分用主题色，其余为淡色。
struct WaveformView: View {
    let samples: [Double]
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            let count = max(samples.count, 1)
            let spacing: CGFloat = 1.5
            let barWidth = max(1.5, (proxy.size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
            HStack(alignment: .center, spacing: spacing) {
                ForEach(Array(samples.enumerated()), id: \.offset) { index, value in
                    Capsule()
                        .fill(
                            Double(index) / Double(count) <= progress
                                ? PreviewPalette.accent
                                : Color.primary.opacity(0.14)
                        )
                        .frame(width: barWidth, height: max(3, proxy.size.height * CGFloat(value)))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
        }
    }
}
