import AVFoundation
import AVKit
import Combine
import CoreGraphics
import PDFKit
import SwiftUI
import ZipVanePreview
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Pinch / double-tap zoom with real panning. UIKit's scroll view does the heavy
/// lifting; SwiftUI's `scaleEffect` cannot scroll past the original frame.
struct ZoomableImageView: View {
    let image: CGImage
    @Binding var scale: CGFloat

    var body: some View {
        #if canImport(UIKit)
        ScrollZoomView(image: UIImage(cgImage: image), scale: $scale)
        #else
        GeometryReader { proxy in
            Image(nsImage: NSImage(cgImage: image, size: .zero))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .scaleEffect(scale)
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in scale = min(max(value.magnification, 1), 8) }
                )
        }
        #endif
    }
}

#if canImport(UIKit)
private struct ScrollZoomView: UIViewRepresentable {
    let image: UIImage
    @Binding var scale: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(scale: $scale) }

    func makeUIView(context: Context) -> ZoomScrollView {
        let scroll = ZoomScrollView()
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 8
        scroll.bouncesZoom = true
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.delegate = context.coordinator
        scroll.backgroundColor = .clear

        scroll.imageView.image = image
        scroll.imageView.contentMode = .scaleAspectFit
        scroll.imageView.isUserInteractionEnabled = true
        scroll.addSubview(scroll.imageView)

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        context.coordinator.scrollView = scroll
        return scroll
    }

    func updateUIView(_ scroll: ZoomScrollView, context: Context) {
        if scroll.imageView.image !== image {
            scroll.imageView.image = image
        }
        if abs(scroll.zoomScale - scale) > 0.01 {
            scroll.setZoomScale(scale, animated: false)
        }
    }

    /// Scroll view that keeps the image view matching its own bounds, so the
    /// aspect-fit layout is correct from the very first layout pass.
    final class ZoomScrollView: UIScrollView {
        let imageView = UIImageView()

        override func layoutSubviews() {
            super.layoutSubviews()
            if zoomScale <= 1.001 {
                if imageView.frame.size != bounds.size {
                    imageView.frame = CGRect(origin: .zero, size: bounds.size)
                }
            } else {
                // After zooming out, re-centre a smaller-than-viewport image.
                var frame = imageView.frame
                if frame.width < bounds.width {
                    frame.origin.x = (bounds.width - frame.width) / 2
                }
                if frame.height < bounds.height {
                    frame.origin.y = (bounds.height - frame.height) / 2
                }
                imageView.frame = frame
            }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var scrollView: UIScrollView?
        private var scale: Binding<CGFloat>

        init(scale: Binding<CGFloat>) {
            self.scale = scale
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            (scrollView as? ZoomScrollView)?.imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            scale.wrappedValue = scrollView.zoomScale
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? UIScrollView else { return }
            if scrollView.zoomScale > 1.05 {
                scrollView.setZoomScale(1, animated: true)
            } else {
                let point = gesture.location(in: scrollView)
                let target: CGFloat = 2.5
                let size = CGSize(
                    width: scrollView.bounds.width / target,
                    height: scrollView.bounds.height / target
                )
                let rect = CGRect(
                    x: point.x - size.width / 2,
                    y: point.y - size.height / 2,
                    width: size.width,
                    height: size.height
                )
                scrollView.zoom(to: rect, animated: true)
            }
        }
    }
}
#endif
