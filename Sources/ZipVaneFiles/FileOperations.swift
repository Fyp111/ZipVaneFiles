import Foundation
import ZipVaneL10n

/// Everything worth knowing about one file or folder, gathered in one pass so
/// callers can render a properties panel without touching `FileManager`.
public struct FileAttributes: Hashable, Sendable {
    public let url: URL
    public let kind: FileKind
    public let isDirectory: Bool
    public let size: Int64
    public let created: Date?
    public let modified: Date?
    /// Files inside a folder (recursive); `nil` for plain files.
    public let fileCount: Int?
    /// Folders inside a folder (recursive); `nil` for plain files.
    public let folderCount: Int?
    /// Path relative to the browser root, when one was supplied.
    public let relativePath: String?
    /// Lowercased extension without the dot; empty for folders and dotfiles.
    public let fileExtension: String
    public let isHidden: Bool
    /// Pixel dimensions of an image file; `nil` for everything else.
    public let pixelWidth: Int?
    public let pixelHeight: Int?
    /// Duration in seconds of an audio/video file; `nil` for everything else.
    public let durationSeconds: Double?

    public init(
        url: URL,
        kind: FileKind,
        isDirectory: Bool,
        size: Int64,
        created: Date?,
        modified: Date?,
        fileCount: Int?,
        folderCount: Int?,
        relativePath: String?,
        fileExtension: String = "",
        isHidden: Bool = false,
        pixelWidth: Int? = nil,
        pixelHeight: Int? = nil,
        durationSeconds: Double? = nil
    ) {
        self.url = url
        self.kind = kind
        self.isDirectory = isDirectory
        self.size = size
        self.created = created
        self.modified = modified
        self.fileCount = fileCount
        self.folderCount = folderCount
        self.relativePath = relativePath
        self.fileExtension = fileExtension
        self.isHidden = isHidden
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.durationSeconds = durationSeconds
    }
}

/// Stateless file operations. Every entry point is `nonisolated` and takes plain
/// URLs, so it can run off the main actor or from a background task.
public enum FileOperations {

    // MARK: - Inspection

    public static func attributes(
        of url: URL,
        kind: FileKind? = nil,
        root: URL? = nil,
        includeHidden: Bool = false
    ) async -> FileAttributes {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .fileSizeKey, .creationDateKey,
            .contentModificationDateKey, .isHiddenKey
        ]
        let values = try? url.resourceValues(forKeys: keys)
        let isDirectory = values?.isDirectory ?? false
        let resolvedKind = kind ?? (isDirectory ? .folder : FileKind.inferred(for: url))
        let counts = isDirectory ? entryCount(in: url, includeHidden: includeHidden) : (files: 0, folders: 0)

        // 媒体细节按类型各取所需：图片量像素，音视频量时长。
        var pixelWidth: Int?
        var pixelHeight: Int?
        var durationSeconds: Double?
        if !isDirectory {
            switch resolvedKind.category {
            case .image:
                let dimensions = pixelDimensions(of: url)
                pixelWidth = dimensions?.width
                pixelHeight = dimensions?.height
            case .media:
                durationSeconds = await mediaDuration(of: url)
            default:
                break
            }
        }

        return FileAttributes(
            url: url,
            kind: resolvedKind,
            isDirectory: isDirectory,
            size: size(of: url, isDirectory: isDirectory, includeHidden: includeHidden),
            created: values?.creationDate,
            modified: values?.contentModificationDate,
            fileCount: isDirectory ? counts.files : nil,
            folderCount: isDirectory ? counts.folders : nil,
            relativePath: root.map { relativePath(of: url, in: $0) },
            fileExtension: url.pathExtension.lowercased(),
            isHidden: values?.isHidden ?? url.lastPathComponent.hasPrefix("."),
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            durationSeconds: durationSeconds
        )
    }

    /// Recursive byte size. Folder walks tolerate entries disappearing mid-walk.
    public static func size(of url: URL, isDirectory: Bool, includeHidden: Bool = false) -> Int64 {
        let fileManager = FileManager.default
        guard isDirectory else {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            return Int64(values?.fileSize ?? 0)
        }
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !includeHidden { options.insert(.skipsHiddenFiles) }
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey],
            options: options
        ) else { return 0 }

        var total: Int64 = 0
        for case let child as URL in enumerator {
            let values = try? child.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            if values?.isDirectory != true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }

    /// Files and folders inside a directory, recursively.
    public static func entryCount(in url: URL, includeHidden: Bool = false) -> (files: Int, folders: Int) {
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !includeHidden { options.insert(.skipsHiddenFiles) }
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: options
        ) else { return (0, 0) }

        var files = 0
        var folders = 0
        for case let child as URL in enumerator {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true { folders += 1 } else { files += 1 }
        }
        return (files, folders)
    }

    /// 规范化路径：**不碰磁盘**。
    ///
    /// `standardizedFileURL` / `resolvingSymlinksInPath()` 每次调用都会做一次
    /// `realpath()`。列表里逐行查置顶、排序时逐次比较目录大小都走这里，一行
    /// 一次就是每帧几百次系统调用——长按菜单抬起、列表重排那一下的卡顿就是
    /// 这么攒出来的。这个函数只做两件纯字符串的事：去掉 iOS 容器常见的
    /// `/private` 前缀（`/var` 与 `/private/var` 指向同一处），去掉尾部斜杠。
    /// 比较用、拼相对路径用，不能拿它去访问文件。
    public static func canonicalPath(_ url: URL) -> String {
        canonicalPath(url.path)
    }

    /// - Parameter path: 已经是绝对路径的字符串（`URL.path`）。
    public static func canonicalPath(_ path: String) -> String {
        var result = path
        if result.hasPrefix("/private/") {
            result.removeFirst("/private".count)
        }
        if result.count > 1, result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    /// `url` expressed relative to `root` (no leading slash).
    ///
    /// 只做字符串运算；`root` 建议直接传 `FileBrowser.rootPath`（已经规范化过），
    /// 免得每次调用都重新算一遍。
    public static func relativePath(of url: URL, in root: URL) -> String {
        relativePath(ofPath: canonicalPath(url), inRootPath: canonicalPath(root))
    }

    /// 同上，参数是已经 `canonicalPath` 过的字符串。
    public static func relativePath(ofPath target: String, inRootPath rootPath: String) -> String {
        if target == rootPath { return "" }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard target.hasPrefix(prefix) else { return (target as NSString).lastPathComponent }
        return String(target.dropFirst(prefix.count))
    }

    public static func isDescendant(_ url: URL, of parent: URL) -> Bool {
        let parentPath = canonicalPath(parent)
        let target = canonicalPath(url)
        guard target != parentPath else { return false }
        return target.hasPrefix(parentPath.hasSuffix("/") ? parentPath : parentPath + "/")
    }

    // MARK: - Validation

    /// Trims and validates a file name. Returns the cleaned name.
    public static func validate(name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw FileOperationError.emptyName }
        guard trimmed != "." , trimmed != ".." else {
            throw FileOperationError.invalidName(L10n.tr("这个名称不可用"))
        }
        guard !trimmed.contains("/"), !trimmed.contains(":") else {
            throw FileOperationError.invalidName(L10n.tr("名称不能包含 / 或 :"))
        }
        guard trimmed.count <= 255 else {
            throw FileOperationError.invalidName(L10n.tr("名称过长（最多 255 个字符）"))
        }
        guard !trimmed.unicodeScalars.contains(where: { $0.value < 0x20 }) else {
            throw FileOperationError.invalidName(L10n.tr("名称不能包含控制字符"))
        }
        return trimmed
    }

    // MARK: - Mutations

    /// Renames in place. Returns the new URL; the caller is responsible for
    /// updating anything that stored the old path.
    @discardableResult
    public static func rename(_ url: URL, to newName: String) throws -> URL {
        let cleaned = try validate(name: newName)
        let parent = url.deletingLastPathComponent()
        let target = parent.appendingPathComponent(cleaned)
        guard target.standardizedFileURL != url.standardizedFileURL else { return url }

        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else {
            throw FileOperationError.notFound(url.lastPathComponent)
        }
        guard !fileManager.fileExists(atPath: target.path) else {
            throw FileOperationError.alreadyExists(cleaned)
        }
        do {
            try fileManager.moveItem(at: url, to: target)
        } catch {
            throw FileOperationError.io(error.localizedDescription)
        }
        return target
    }

    @discardableResult
    public static func createFolder(named name: String, in parent: URL) throws -> URL {
        let cleaned = try validate(name: name)
        let target = parent.appendingPathComponent(cleaned)
        let fileManager = FileManager.default
        guard !fileManager.fileExists(atPath: target.path) else {
            throw FileOperationError.alreadyExists(cleaned)
        }
        do {
            try fileManager.createDirectory(at: target, withIntermediateDirectories: false)
        } catch {
            throw FileOperationError.io(error.localizedDescription)
        }
        return target
    }

    public static func remove(_ url: URL) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else {
            throw FileOperationError.notFound(url.lastPathComponent)
        }
        do {
            try fileManager.removeItem(at: url)
        } catch {
            throw FileOperationError.io(error.localizedDescription)
        }
    }

    /// Moves an item into `directory`. Refuses to move a folder into itself.
    @discardableResult
    public static func move(_ url: URL, into directory: URL, overwrite: Bool = false) throws -> URL {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw FileOperationError.notADirectory(directory.lastPathComponent)
        }
        guard isDescendant(directory, of: url) == false else {
            throw FileOperationError.cannotMoveIntoItself(url.lastPathComponent)
        }
        let target = directory.appendingPathComponent(url.lastPathComponent)
        guard target.standardizedFileURL != url.standardizedFileURL else {
            throw FileOperationError.sameLocation
        }
        if fileManager.fileExists(atPath: target.path) {
            guard overwrite else { throw FileOperationError.alreadyExists(target.lastPathComponent) }
            try remove(target)
        }
        do {
            try fileManager.moveItem(at: url, to: target)
        } catch {
            throw FileOperationError.io(error.localizedDescription)
        }
        return target
    }

    /// Copies an item into `directory`, keeping its name.
    @discardableResult
    public static func copy(_ url: URL, into directory: URL, overwrite: Bool = false) throws -> URL {
        let fileManager = FileManager.default
        let target = directory.appendingPathComponent(url.lastPathComponent)
        guard target.standardizedFileURL != url.standardizedFileURL else {
            throw FileOperationError.sameLocation
        }
        if fileManager.fileExists(atPath: target.path) {
            guard overwrite else { throw FileOperationError.alreadyExists(target.lastPathComponent) }
            try remove(target)
        }
        do {
            try fileManager.copyItem(at: url, to: target)
        } catch {
            throw FileOperationError.io(error.localizedDescription)
        }
        return target
    }

    /// Duplicates an item next to itself: `报告.pdf` → `报告 副本.pdf`.
    @discardableResult
    public static func duplicate(_ url: URL, suffix: String = L10n.tr("副本")) throws -> URL {
        let directory = url.deletingLastPathComponent()
        let target = uniqueDestination(for: url, in: directory, suffix: suffix)
        do {
            try FileManager.default.copyItem(at: url, to: target)
        } catch {
            throw FileOperationError.io(error.localizedDescription)
        }
        return target
    }

    /// A free name in `directory`: prefers `proposed` verbatim, then falls back
    /// to `基础 2.ext`, `基础 3.ext`, … Paste and import both land here so
    /// conflicting names never overwrite anything.
    public static func uniqueName(proposed: String, in directory: URL) -> String {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.appendingPathComponent(proposed).path) else {
            return proposed
        }
        let ext = (proposed as NSString).pathExtension
        let base = ext.isEmpty ? proposed : String(proposed.dropLast(ext.count + 1))
        var index = 2
        while true {
            let stem = "\(base) \(index)"
            let name = ext.isEmpty ? stem : "\(stem).\(ext)"
            if !fileManager.fileExists(atPath: directory.appendingPathComponent(name).path) {
                return name
            }
            index += 1
        }
    }

    /// A free name in `directory`, based on `url`: `报告.pdf` → `报告 副本.pdf`,
    /// then `报告 副本 2.pdf`, `报告 副本 3.pdf`, …
    public static func uniqueDestination(for url: URL, in directory: URL, suffix: String = L10n.tr("副本")) -> URL {
        let fileManager = FileManager.default
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        func candidate(_ index: Int) -> URL {
            let stem = index <= 1 ? "\(base) \(suffix)" : "\(base) \(suffix) \(index)"
            let name = ext.isEmpty ? stem : "\(stem).\(ext)"
            return directory.appendingPathComponent(name)
        }
        var index = 1
        var target = candidate(index)
        while fileManager.fileExists(atPath: target.path) {
            index += 1
            target = candidate(index)
        }
        return target
    }
}
