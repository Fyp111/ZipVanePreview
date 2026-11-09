import Foundation
import ZipVaneFoundation
import ZipVaneL10n

extension FileMetadata {

    /// 信息面板的条目：类型 / 大小 / 像素（图片才有）/ 修改时间。
    ///
    /// 预览页底栏与压缩包内条目的预览共用这一份构造，视图不再各自拼列表。
    /// 改名文件多一行「实际内容」：类型一行只能写「未知文件」，光靠它解释
    /// 不清这个文件到底怎么了。
    public var infoItems: [MetadataItem] {
        var items: [MetadataItem] = [
            MetadataItem(L10n.tr("类型"), displayType),
        ]
        if let contentConflict {
            items.append(MetadataItem(
                L10n.tr("实际内容"),
                L10n.tr("%@（与扩展名 .%@ 不符）", contentConflict.displayName, fileExtension)
            ))
        }
        items.append(MetadataItem(L10n.tr("大小"), FileSizeFormat.text(byteCount)))
        if let pixel = imagePixelSize {
            items.append(MetadataItem(
                L10n.tr("像素"),
                L10n.tr("%lld × %lld 像素", Int(pixel.width), Int(pixel.height))
            ))
        }
        items.append(MetadataItem(L10n.tr("修改时间"), FileSizeFormat.dateTime(modified)))
        return items
    }
}
