import Foundation

extension FileBrowser {

    // MARK: - Queries

    public func isPinned(_ url: URL) -> Bool {
        pinnedPaths.contains(relativePath(url))
    }

    /// Pinned entries that still exist on disk, resolved back to absolute URLs.
    public var pinnedItems: [FileItem] {
        pinnedPaths.sorted().compactMap { path in
            let url = url(forRelativePath: path)
            guard fileManager.fileExists(atPath: url.path) else { return nil }
            return makeItem(url)
        }
    }

    // MARK: - Mutations

    public func pin(_ url: URL) {
        pinnedPaths.insert(relativePath(url))
        persistPins()
        invalidate()
    }

    public func unpin(_ url: URL) {
        pinnedPaths.remove(relativePath(url))
        persistPins()
        invalidate()
    }

    public func togglePin(_ url: URL) {
        if isPinned(url) { unpin(url) } else { pin(url) }
    }

    public func removePin(_ path: String) {
        pinnedPaths.remove(path)
        persistPins()
    }

    /// Screenshot/demo hook: seed pins only when none are stored yet.
    public func seedPinsIfEmpty(_ paths: [String]) {
        guard pinnedPaths.isEmpty, !paths.isEmpty else { return }
        pinnedPaths.formUnion(paths)
        persistPins()
    }

    // MARK: - Bookkeeping

    func persistPins() {
        defaults.set(Array(pinnedPaths), forKey: keys.pins)
    }

    /// Keeps a pin attached to the item after a rename or move, including pins
    /// on anything nested inside a renamed folder.
    func migratePins(from oldURL: URL, to newURL: URL) {
        let oldPath = relativePath(oldURL)
        let newPath = relativePath(newURL)
        var changed = false
        if pinnedPaths.remove(oldPath) != nil {
            pinnedPaths.insert(newPath)
            changed = true
        }
        let prefix = oldPath + "/"
        for path in pinnedPaths where path.hasPrefix(prefix) {
            pinnedPaths.remove(path)
            pinnedPaths.insert(newPath + "/" + path.dropFirst(prefix.count))
            changed = true
        }
        if changed {
            persistPins()
            invalidate()
        }
    }
}
