import AVFoundation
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

public struct MediaPreviewView: View {
    private let url: URL
    private let isVideo: Bool

    public init(url: URL, isVideo: Bool) {
        self.url = url
        self.isVideo = isVideo
    }

    public var body: some View {
        VStack(spacing: 10) {
            if isVideo {
                VideoPreview(url: url)
            } else {
                AudioPreview(url: url)
            }
        }
    }
}

// MARK: Video

