import AVFoundation
import AVKit
import Combine
import CoreGraphics
import PDFKit
import SwiftUI
import ZipVaneL10n
import ZipVanePreview
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

public struct MetadataSheet: View {
    private let title: String
    private let items: [MetadataItem]

    @Environment(\.dismiss) private var dismiss

    public init(title: String, items: [MetadataItem]) {
        self.title = title
        self.items = items
    }

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(items) { item in
                        LabeledContent(item.label) {
                            Text(item.value)
                                .multilineTextAlignment(.trailing)
                                .textSelection(.enabled)
                        }
                        .font(.subheadline)
                    }
                }
            }
            .navigationTitle(L10n.tr("文件信息"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("完成")) { dismiss() }
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #endif
    }
}
