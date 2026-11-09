import Foundation
import ZipVaneFoundation
import ZipVaneL10n

/// 一行文件在「类型」上的结论。
///
/// 三个字段各有各的用处，不能互相替代：
/// - `declaredKind`：扩展名声明的类型。决定这一行**是否还走压缩包流程**
///   （单击解压、长按解压），也就是「用户以为它是什么」。
/// - `kind`：**展示用**的类型。扩展名与内容冲突时是 `.unknown`，
///   图标、徽标、网格、排序全部看它，保证同一屏不会一半按内容一半按名字。
/// - `content`：文件头判定的真实内容，只在需要解释「为什么是未知」时用。
public struct FileTypeInspection: Sendable, Hashable {

    public let declaredKind: FileKind
    public let kind: FileKind
    public let content: FileContent?

    public init(declaredKind: FileKind, kind: FileKind, content: FileContent?) {
        self.declaredKind = declaredKind
        self.kind = kind
        self.content = content
    }

    /// 扩展名说是压缩包。
    public var declaresArchive: Bool { declaredKind.category == .archive }

    /// 扩展名说是压缩包，内容却说不是：点解压要给「文件已损坏」而不是闷头失败。
    public var isUnreadableArchive: Bool { declaresArchive && kind.id == FileKind.unknown.id }

    /// 名字在撒谎（任意方向）。
    public var isRenamed: Bool { kind.id == FileKind.unknown.id }
}

/// 「扩展名 + 文件头」合成一个结论。全仓唯一的类型裁决入口。
///
/// 只有扩展名声明了**会被解压或预览解读**的类型（压缩包 / 图片 / 音视频）才多读
/// 一次 512 字节；其它文件零额外 IO——列表里上千个 .txt 不该为此各开一次文件。
public enum FileTypeInspector {

    public static func inspect(
        url: URL,
        isDirectory: Bool = false,
        declared declaredKind: FileKind? = nil
    ) -> FileTypeInspection {
        let declared = declaredKind ?? FileKind.inferred(for: url)
        guard !isDirectory, shouldSniff(declared) else {
            return FileTypeInspection(declaredKind: declared, kind: declared, content: nil)
        }
        let content = ContentSniffer.sniff(url: url)
        return resolve(declared: declared, fileName: url.lastPathComponent, content: content)
    }

    /// 纯函数版本：内容已知时不再读盘（预览层已经把文件头读过了）。
    public static func resolve(
        declared: FileKind,
        fileName: String,
        content: FileContent
    ) -> FileTypeInspection {
        let verdict = ContentInspector.verdict(
            declared: family(of: declared.category),
            fileName: fileName,
            content: content
        )
        return FileTypeInspection(
            declaredKind: declared,
            kind: verdict == .conflict ? .unknown : declared,
            content: content
        )
    }

    /// 声明成文档的类型不嗅探：文档不会被当成压缩包解，判错的代价远小于
    /// 每次列目录都把每个 .txt / .pdf 打开一遍。
    static func shouldSniff(_ declared: FileKind) -> Bool {
        switch declared.category {
        case .archive, .image, .media: return true
        case .folder, .document, .other: return false
        }
    }

    public static func family(of category: FileKind.Category) -> FileFamily {
        switch category {
        case .folder, .other: return .other
        case .document: return .document
        case .image: return .image
        case .media: return .media
        case .archive: return .archive
        }
    }
}
