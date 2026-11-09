import Foundation
import ZipVaneFoundation
import ZipVaneL10n

/// One entry in a folder listing. A value type on purpose: rows can be diffed,
/// snapshotted and passed across concurrency domains without ceremony.
public struct FileItem: Identifiable, Hashable, Sendable {
    public let url: URL
    /// Real name on disk.
    public let name: String
    /// What the list should show. Hosts may override names for folders they own.
    public let displayName: String
    public let isDirectory: Bool
    public let size: Int64
    public let modified: Date
    public let created: Date?
    public let kind: FileKind
    /// 扩展名声明的类型。`kind` 是「展示用」的（改名文件是 `unknown`），
    /// 这个字段是「用户以为它是什么」——决定要不要给解压入口。
    public let declaredKind: FileKind
    public let isHidden: Bool

    public init(
        url: URL,
        name: String? = nil,
        displayName: String? = nil,
        isDirectory: Bool,
        size: Int64,
        modified: Date,
        created: Date? = nil,
        kind: FileKind,
        declaredKind: FileKind? = nil,
        isHidden: Bool = false
    ) {
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.displayName = displayName ?? name ?? url.lastPathComponent
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
        self.created = created
        self.kind = kind
        self.declaredKind = declaredKind ?? kind
        self.isHidden = isHidden
    }

    public var id: String { url.path }

    /// Filter/UI convenience: an archive that is not a folder.
    public var isArchive: Bool { kind.isArchive && !isDirectory }

    /// 扩展名是压缩包（内容是否真是压缩包另说）。改名文件仍然保留解压入口：
    /// 用户是照名字点的，就按名字给他一个「文件已损坏」的明确答复。
    public var declaresArchive: Bool { declaredKind.category == .archive && !isDirectory }

    /// Secondary line used by grid cells, e.g. `12 KB · 图片`.
    ///
    /// 压缩包只报格式（`561 KB · ZIP`），不报类别（`压缩包`）：类别标签在
    /// 压缩项目之间没有区分度，而列表徽标已经统一成格式名，两边必须一致。
    public var detail: String {
        if isDirectory {
            return kind.isArchive ? L10n.tr("压缩包文件夹") : L10n.tr("文件夹")
        }
        if kind.category == .archive,
           let format = ArchiveFormatDetector.archiveBadgeText(forFileName: name) {
            return "\(FileSizeFormat.text(size)) · \(format)"
        }
        return "\(FileSizeFormat.text(size)) · \(kind.displayName)"
    }
}

// FileSizeFormat 在 ZipVaneFoundation（全仓唯一的格式化入口），此处直接复用。
