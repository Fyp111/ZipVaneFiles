import Foundation
import ZipVaneL10n

/// Everything the file layer can fail at, with user-facing Chinese copy so hosts
/// can surface `localizedDescription` without translating anything themselves.
public enum FileOperationError: LocalizedError, Equatable, Sendable {
    case emptyName
    case invalidName(String)
    case alreadyExists(String)
    case notFound(String)
    case notADirectory(String)
    case sameLocation
    case cannotMoveIntoItself(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            return L10n.tr("名称不能为空")
        case .invalidName(let reason):
            return reason
        case .alreadyExists(let name):
            return L10n.tr("「%@」已存在", name)
        case .notFound(let name):
            return L10n.tr("找不到「%@」，它可能已被移动或删除", name)
        case .notADirectory(let name):
            return L10n.tr("「%@」不是文件夹", name)
        case .sameLocation:
            return L10n.tr("位置没有变化")
        case .cannotMoveIntoItself(let name):
            return L10n.tr("不能把「%@」移动到它自己里面", name)
        case .io(let message):
            return message
        }
    }
}
