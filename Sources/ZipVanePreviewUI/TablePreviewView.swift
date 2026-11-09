import ZipVaneL10n
import SwiftUI
import ZipVaneFoundation
import ZipVanePreview

/// CSV / TSV as a scrollable grid with a sticky-looking header row.
public struct TablePreviewView: View {
    private let table: CSVDocument
    /// 每列宽度只在构造时算一次：`width(for:)` 此前每渲染一个单元格就把
    /// 前 120 行重扫一遍，一屏 R 行 × C 列就是 R×C×120 次字符统计。
    private let columnWidths: [CGFloat]

    public init(table: CSVDocument) {
        self.table = table
        var widths: [CGFloat] = []
        widths.reserveCapacity(table.columnCount)
        for column in 0..<table.columnCount {
            var longest = table.headers.indices.contains(column) ? table.headers[column].count : 0
            for row in table.rows.prefix(120) where row.indices.contains(column) {
                longest = max(longest, row[column].count)
            }
            widths.append(min(max(CGFloat(longest) * 7 + 26, 82), 240))
        }
        self.columnWidths = widths
    }

    public var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(L10n.tr("%lld 列 · %lld 行", table.columnCount, table.totalRowCount))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Text(table.delimiterName)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                    .foregroundStyle(.secondary)
                if table.isTruncated {
                    Text(L10n.tr("仅显示前 %lld 行", table.rows.count))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Spacer()
            }
            .padding(.horizontal, 4)

            AnchoredScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(Array(table.rows.enumerated()), id: \.offset) { index, cells in
                            row(cells, isHeader: false)
                                .background(index.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.025))
                        }
                    } header: {
                        row(table.headers, isHeader: true)
                            .background(PreviewPalette.surface)
                    }
                }
            }
            .background(PreviewPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func row(_ cells: [String], isHeader: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<max(cells.count, table.columnCount), id: \.self) { index in
                Text(index < cells.count ? cells[index] : "")
                    .font(.system(size: 12, weight: isHeader ? .semibold : .regular, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: index < columnWidths.count ? columnWidths[index] : 82, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                if index < table.columnCount - 1 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.06))
                        .frame(width: 1)
                }
            }
        }
        .background(isHeader ? Color.primary.opacity(0.05) : Color.clear)
    }
}

/// Offset / hex / ASCII dump for files without a renderer.
public struct HexPreviewView: View {
    private let rows: [HexRow]
    private let totalBytes: Int64

    public init(rows: [HexRow], totalBytes: Int64) {
        self.rows = rows
        self.totalBytes = totalBytes
    }

    public var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L10n.tr("二进制视图 · 显示前 %@", FileSizeFormat.text(rows.count * 16)))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(L10n.tr("共 %@", FileSizeFormat.text(totalBytes)))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 4)

            AnchoredScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(rows) { row in
                        HStack(spacing: 12) {
                            Text(row.offset)
                                .foregroundStyle(.secondary)
                            Text(row.hex)
                                .foregroundStyle(.primary)
                            Text(row.ascii)
                                .foregroundStyle(PreviewPalette.string)
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(12)
            }
            .background(PreviewPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}
