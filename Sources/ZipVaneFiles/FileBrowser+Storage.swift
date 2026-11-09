import Foundation

/// Cached storage accounting for the browser root: a single background walk
/// publishes totals, per-top-level-folder buckets and per-directory recursive
/// sizes (which is what size-sorting ranks folders by).
extension FileBrowser {

    /// Size used by sorting: directories rank by recursive content size from
    /// the storage walk (their own inode `size` is meaningless), files by
    /// themselves. Falls back to 0 for directories not yet walked.
    public func folderSize(at url: URL) -> Int64 {
        storage.directoryBytes[FileOperations.canonicalPath(url)] ?? 0
    }

    /// Walks the whole root off the main actor and publishes the totals.
    /// - Parameter ifOlderThan: skip the walk when the last one is still fresh,
    ///   which keeps navigation and typing from re-scanning the whole space.
    public func refreshStorage(ifOlderThan seconds: TimeInterval = 0) async {
        if seconds > 0, let updated = storage.updated,
           Date().timeIntervalSince(updated) < seconds {
            return
        }
        let root = self.root
        let includeHidden = showHidden
        // 根列表里隐藏的实现细节目录（App 的 `Archives` / `Extracted`）不该算进
        // 「用户的文件夹数」：它们在任何界面都不作为一行出现，内容还被平铺到首页。
        let containers = configuration.hiddenAtRoot
        let summary = await Task.detached(priority: .utility) {
            Self.computeStorage(root: root, includeHidden: includeHidden, containers: containers)
        }.value
        storage = summary
    }

    nonisolated private static func computeStorage(
        root: URL,
        includeHidden: Bool,
        containers: Set<String>
    ) -> FileStorageSummary {
        var summary = FileStorageSummary()
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !includeHidden { options.insert(.skipsHiddenFiles) }
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: options
        ) else { return summary }

        let rootPath = FileOperations.canonicalPath(root)
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            let path = FileOperations.canonicalPath(url)
            let relative = path.hasPrefix(rootPath + "/") ? String(path.dropFirst(rootPath.count + 1)) : ""
            let components = relative.split(separator: "/").map(String.init)

            if values?.isDirectory == true {
                // 只看根下一级：容器本身不计数，它里面的目录（解压出来的那几层）
                // 照常算——那些在首页是平铺可见的。
                let isContainer = components.count == 1 && containers.contains(components[0])
                if !isContainer { summary.folderCount += 1 }
                continue
            }
            let size = Int64(values?.fileSize ?? 0)
            summary.totalBytes += size
            summary.fileCount += 1

            // Files sitting directly at the root land in the "" bucket.
            let bucket = components.count > 1 ? components[0] : ""
            summary.buckets[bucket, default: 0] += size
            // Attribute the file to every ancestor directory, so a size sort
            // can rank folders by real content instead of inode bytes.
            if !components.isEmpty {
                var ancestor = rootPath
                for component in components.dropLast() {
                    ancestor += "/" + component
                    summary.directoryBytes[ancestor, default: 0] += size
                }
            }
        }
        summary.updated = Date()
        return summary
    }
}
