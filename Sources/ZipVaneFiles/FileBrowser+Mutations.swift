import Foundation

/// Destructive and structural file operations, with pin bookkeeping wired in:
/// pins are dropped when the item disappears and follow it on rename/move.
extension FileBrowser {

    public func delete(_ item: FileItem) throws {
        try delete(item.url)
    }

    public func delete(_ url: URL) throws {
        try FileOperations.remove(url)
        removePins(under: url)
        invalidate()
    }

    /// 后台递归删除 + 主线程 pin 清理：删除大目录（几千文件的解压结果）
    /// 时 `removeItem` 可能要跑数秒，不能让它冻住主线程。
    public func deleteAsync(_ url: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            try FileOperations.remove(url)
        }.value
        removePins(under: url)
        invalidate()
    }

    /// 被删条目若在置顶列表里（或其子路径被置顶），一并摘除。
    private func removePins(under url: URL) {
        let path = relativePath(url)
        var changed = false
        if pinnedPaths.remove(path) != nil { changed = true }
        let prefix = path + "/"
        for pinned in pinnedPaths where pinned.hasPrefix(prefix) {
            pinnedPaths.remove(pinned)
            changed = true
        }
        if changed { persistPins() }
    }

    /// Renames in place; pins follow the item.
    @discardableResult
    public func rename(_ item: FileItem, to newName: String) throws -> URL {
        try rename(item.url, to: newName)
    }

    @discardableResult
    public func rename(_ url: URL, to newName: String) throws -> URL {
        let target = try FileOperations.rename(url, to: newName)
        migratePins(from: url, to: target)
        invalidate()
        return target
    }

    @discardableResult
    public func createFolder(named name: String, in folder: URL? = nil) throws -> URL {
        let url = try FileOperations.createFolder(named: name, in: folder ?? root)
        invalidate()
        return url
    }

    @discardableResult
    public func duplicate(_ item: FileItem) throws -> URL {
        let url = try FileOperations.duplicate(item.url)
        invalidate()
        return url
    }

    @discardableResult
    public func move(_ item: FileItem, to folder: URL) throws -> URL {
        let target = try FileOperations.move(item.url, into: folder)
        migratePins(from: item.url, to: target)
        invalidate()
        return target
    }
}
