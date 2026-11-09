import Foundation
import UniformTypeIdentifiers
import ZipVaneL10n

/// A display-facing classification for one file. Deliberately a plain value
/// type instead of an enum: hosts can bring their own detector (magic bytes,
/// server metadata, …) without the package knowing anything about it.
public struct FileKind: Hashable, Sendable {

    /// Broad bucket used by file lists for icons, filters and colours.
    public enum Category: String, Sendable, Hashable, CaseIterable {
        case folder
        case document
        case image
        case media
        case archive
        case other

        public var displayName: String {
            switch self {
            case .folder: return L10n.tr("文件夹")
            case .document: return L10n.tr("文档")
            case .image: return L10n.tr("图片")
            case .media: return L10n.tr("音视频")
            case .archive: return L10n.tr("压缩包")
            case .other: return L10n.tr("其它")
            }
        }
    }

    /// 内置种类词表。`id` 曾是散落各处的字符串字面量，跨包消费方（预览层）
    /// 只能靠 `rawValue` 猜着对齐；现在工厂只发 preset，消费方用穷举 switch
    /// 消费——新增种类会直接编译失败，不会静默降级。
    ///
    /// 这里只收「本包能自己判定的种类」。`id` 仍是自由字符串，宿主自带的
    /// 检测器可以发任意 id，此时 `preset == nil`。
    public enum Preset: String, Sendable, Hashable, CaseIterable {
        case folder
        case unknown
        case archive
        case office
        case image
        case video
        case audio
        case pdf
        case json
        case xml
        case sourceCode
        case csv
        case spreadsheet
        case presentation
        case font
        case database
        case text
        case binary
    }

    public let id: String
    public let displayName: String
    public let symbolName: String
    public let category: Category
    /// 来自内置词表时非 nil；宿主自定义种类为 nil（`id` 才是唯一身份）。
    public let preset: Preset?

    public init(
        id: String,
        displayName: String,
        symbolName: String,
        category: Category,
        preset: Preset? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.symbolName = symbolName
        self.category = category
        self.preset = preset
    }

    public var isArchive: Bool { category == .archive }
    public var isTextual: Bool { category == .document }

    /// 认不出、或扩展名与内容不符——两种情况对用户是同一件事：
    /// 「这个文件是什么，我们说不准」。
    public var isUnknown: Bool { id == FileKind.unknownID }

    static let unknownID = "unknown"

    public static var folder: FileKind {
        make(.folder, displayName: L10n.tr("文件夹"), symbolName: "folder.fill", category: .folder)
    }

    /// 无法识别的类型：没有任何 UTI 映射的扩展名（连扩展名都救不了它）。
    /// 如实告诉用户「这是个我们看不懂的文件」，而不是冒充别的类型。
    public static var unknown: FileKind {
        make(.unknown, displayName: L10n.tr("未知文件"), symbolName: "doc.questionmark.fill", category: .other)
    }

    /// 内置种类的唯一构造器：`id` 只从 `Preset.rawValue` 来，不再写字面量。
    private static func make(
        _ preset: Preset,
        displayName: String,
        symbolName: String,
        category: Category,
        id: String? = nil
    ) -> FileKind {
        FileKind(
            id: id ?? preset.rawValue,
            displayName: displayName,
            symbolName: symbolName,
            category: category,
            preset: preset
        )
    }

    /// Best guess from the extension and Uniform Type Identifier — cheap, no
    /// file I/O. Hosts that want byte sniffing implement `FileKindResolver`.
    public static func inferred(for url: URL) -> FileKind {
        let ext = url.pathExtension.lowercased()

        if archiveExtensions.contains(ext) {
            return make(.archive, displayName: L10n.tr("压缩包"), symbolName: "shippingbox.fill", category: .archive)
        }
        if officeExtensions.contains(ext) {
            return make(.office, displayName: L10n.tr("Office 文档"), symbolName: "doc.text.below.ecg.fill", category: .document)
        }

        guard let type = UTType(filenameExtension: ext) else { return .unknown }

        if type.conforms(to: .image) {
            return make(.image, displayName: L10n.tr("图片"), symbolName: "photo.fill", category: .image)
        }
        if type.conforms(to: .movie) || type.conforms(to: .video) {
            return make(.video, displayName: L10n.tr("视频"), symbolName: "video.fill", category: .media)
        }
        if type.conforms(to: .audio) {
            return make(.audio, displayName: L10n.tr("音频"), symbolName: "waveform", category: .media)
        }
        if type.conforms(to: .pdf) {
            return make(.pdf, displayName: L10n.tr("PDF"), symbolName: "doc.richtext.fill", category: .document)
        }
        if type.conforms(to: .json) {
            return make(.json, displayName: L10n.tr("JSON"), symbolName: "curlybraces", category: .document)
        }
        if type.conforms(to: .xml) {
            return make(.xml, displayName: L10n.tr("XML"), symbolName: "chevron.left.slash.chevron.right", category: .document)
        }
        if type.conforms(to: .sourceCode) {
            return make(.sourceCode, displayName: L10n.tr("代码"), symbolName: "chevron.left.forwardslash.chevron.right", category: .document)
        }
        if type.conforms(to: .commaSeparatedText) || type.conforms(to: .delimitedText) {
            return make(.csv, displayName: L10n.tr("表格"), symbolName: "tablecells", category: .document)
        }
        if type.conforms(to: .spreadsheet) {
            return make(.spreadsheet, displayName: L10n.tr("表格"), symbolName: "tablecells", category: .document)
        }
        if type.conforms(to: .presentation) {
            return make(.presentation, displayName: L10n.tr("演示文稿"), symbolName: "rectangle.on.rectangle", category: .document)
        }
        if type.conforms(to: .font) {
            return make(.font, displayName: L10n.tr("字体"), symbolName: "textformat", category: .other)
        }
        if type.conforms(to: .database) {
            return make(.database, displayName: L10n.tr("数据库"), symbolName: "cylinder.split.1x2.fill", category: .other)
        }
        if type.conforms(to: .text) {
            return make(.text, displayName: L10n.tr("文本"), symbolName: "doc.text.fill", category: .document)
        }
        if type.conforms(to: .archive) {
            return make(.archive, displayName: L10n.tr("压缩包"), symbolName: "shippingbox.fill", category: .archive)
        }
        // 认得出 UTI、但没有对应内置种类（如 `.dmg` 走了别的 UTI 分支）：
        // id 保持扩展名，preset 留空——消费方按类目兜底。
        let label = ext.isEmpty ? L10n.tr("二进制") : ext.uppercased()
        return FileKind(
            id: ext.isEmpty ? Preset.binary.rawValue : ext,
            displayName: ext.isEmpty ? L10n.tr("二进制") : label,
            symbolName: "square.grid.3x3.fill",
            category: .other,
            preset: ext.isEmpty ? .binary : nil
        )
    }

    public static let archiveExtensions: Set<String> = [
        "zip", "zipx", "rar", "7z", "tar", "gz", "tgz", "bz2", "tbz", "tbz2",
        "xz", "txz", "zst", "lz", "lzma", "cab", "iso", "jar", "apk", "ipa", "xpi"
    ]

    public static let officeExtensions: Set<String> = [
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key",
        "epub", "rtf", "odt", "ods", "odp"
    ]
}

/// Decides what a file is. Implement this to plug in your own detection.
public protocol FileKindResolver: Sendable {
    func kind(for url: URL, isDirectory: Bool) -> FileKind

    /// 完整结论（含「扩展名声明的类型」与文件头内容）。列表需要它才能区分
    /// 「真的是压缩包」与「只是名字像压缩包」。不实现时按 `kind` 包一层。
    func inspection(for url: URL, isDirectory: Bool) -> FileTypeInspection
}

extension FileKindResolver {
    public func inspection(for url: URL, isDirectory: Bool) -> FileTypeInspection {
        let declared = isDirectory ? FileKind.folder : FileKind.inferred(for: url)
        return FileTypeInspection(
            declaredKind: declared,
            kind: kind(for: url, isDirectory: isDirectory),
            content: nil
        )
    }
}

/// Default resolver: folders plus extension inference, verified against the
/// first bytes of the file. 名字与内容打架时不猜——直接给「未知文件」。
public struct UTTypeKindResolver: FileKindResolver {
    public init() {}

    public func kind(for url: URL, isDirectory: Bool) -> FileKind {
        inspection(for: url, isDirectory: isDirectory).kind
    }

    public func inspection(for url: URL, isDirectory: Bool) -> FileTypeInspection {
        isDirectory
            ? FileTypeInspection(declaredKind: .folder, kind: .folder, content: nil)
            : FileTypeInspector.inspect(url: url)
    }
}
