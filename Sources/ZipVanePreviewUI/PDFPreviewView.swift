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


// MARK: - PDF

/// PDFKit-backed viewer with page scrubbing.
public struct PDFPreviewView: View {
    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    public var body: some View {
        PDFKitView(url: url)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

#if canImport(UIKit)
private struct PDFKitView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .secondarySystemBackground
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
        }
    }
}
#else
private struct PDFKitView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = PDFDocument(url: url)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {}
}
#endif

// MARK: - Audio / video

/// Video through AVKit, audio through a purpose-built player. Both own the
/// `AVPlayer` for their lifetime — building one inside `body` restarts playback
/// on every redraw.
