import Foundation
import Observation

/// Owns one folder space: listing, sorting and search over a plain `URL` root,
/// so the same class works for Documents, a sandboxed import folder or any
/// directory a host hands it.
///
/// Responsibilities live in sibling files, one per concern:
/// - `FileSortKey` — sort-key vocabulary (labels, icons, default direction)
/// - `FileBrowser+Pins` — pinned shortcuts and their persistence/migration
/// - `FileBrowser+Mutations` — delete/rename/create/duplicate/move
/// - `FileBrowser+Storage` — cached storage walk and folder sizes
///
/// Pins are stored as paths *relative to the root*, which keeps them valid after
/// the container moves between app launches.
@MainActor
@Observable
public final class FileBrowser {

    // MARK: - Configuration

    public struct Configuration {
        /// Folder the browser is scoped to.
        public var root: URL
        /// Folders that exist for the app's own bookkeeping and should not show
        /// up in the root listing (their contents stay reachable by URL).
        public var hiddenAtRoot: Set<String>
        /// Friendly labels for folders the app owns, applied at the root only.
        public var displayNameOverrides: [String: String]
        /// Prefix for `UserDefaults` keys, so two browsers never share state.
        public var defaultsKeyPrefix: String
        public var defaults: UserDefaults
        public var kindResolver: any FileKindResolver
        /// Pinned entries float to the top of every listing.
        public var sortsPinnedFirst: Bool
        /// 默认排序里文件夹是否置顶。名称 / 日期 / 类型 / 大小 四档全是混排，
        /// 文件夹靠自己的值争名次（与参考实现一致）。
        public var foldersFirst: Bool

        public init(
            root: URL,
            hiddenAtRoot: Set<String> = [],
            displayNameOverrides: [String: String] = [:],
            defaultsKeyPrefix: String = "fileBrowser",
            defaults: UserDefaults = .standard,
            kindResolver: any FileKindResolver = UTTypeKindResolver(),
            sortsPinnedFirst: Bool = true,
            foldersFirst: Bool = true
        ) {
            self.root = root
            self.hiddenAtRoot = hiddenAtRoot
            self.displayNameOverrides = displayNameOverrides
            self.defaultsKeyPrefix = defaultsKeyPrefix
            self.defaults = defaults
            self.kindResolver = kindResolver
            self.sortsPinnedFirst = sortsPinnedFirst
            self.foldersFirst = foldersFirst
        }
    }

    // MARK: - State

    public let root: URL
    /// 规范化后的根路径（见 `FileOperations.canonicalPath`）。
    ///
    /// 列表、置顶、排序里反复需要「这个 URL 相对根在哪」，每次去算
    /// `standardizedFileURL` 都要 `realpath()` 一次；这里只算一次，
    /// 之后全是字符串比较。
    public let rootPath: String

    public var sortKey: SortKey {
        didSet {
            defaults.set(sortKey.rawValue, forKey: keys.sort)
            guard sortKey != oldValue else { return }
            // Sensible default direction per key; the user can still flip it.
            ascending = !sortKey.prefersDescending
        }
    }

    public var ascending: Bool {
        didSet { defaults.set(ascending, forKey: keys.ascending) }
    }

    public var showHidden: Bool {
        didSet {
            defaults.set(showHidden, forKey: keys.hidden)
            invalidate()
        }
    }

    public internal(set) var pinnedPaths: Set<String> = []
    public internal(set) var storage = FileStorageSummary()

    /// Bumped whenever what is on disk changes, so views can refresh their
    /// cached listings instead of re-enumerating inside `body`.
    public private(set) var revision = 0

    public var configuration: Configuration

    // Shared with the Pins/Mutations extensions (same module, cross-file).
    let defaults: UserDefaults
    let keys: Keys
    let fileManager = FileManager.default

    struct Keys {
        let sort: String
        let ascending: String
        let hidden: String
        let pins: String

        init(prefix: String) {
            sort = "\(prefix).sort"
            ascending = "\(prefix).ascending"
            hidden = "\(prefix).showHidden"
            pins = "\(prefix).pins"
        }
    }

    private nonisolated static let itemKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .fileSizeKey,
        .contentModificationDateKey,
        .creationDateKey,
        .isHiddenKey
    ]

    // MARK: - Lifecycle

    public init(configuration: Configuration) {
        self.configuration = configuration
        self.root = configuration.root
        self.rootPath = FileOperations.canonicalPath(configuration.root)
        self.defaults = configuration.defaults
        self.keys = Keys(prefix: configuration.defaultsKeyPrefix)

        let storedSort = configuration.defaults.string(forKey: keys.sort).flatMap(SortKey.init(rawValue:))
        let initialSort = storedSort ?? .defaultOrder
        let storedAscending = configuration.defaults.object(forKey: keys.ascending) as? Bool
        self.sortKey = initialSort
        // 没存过方向时跟着排序键的默认方向走（日期/大小倒序，其余升序）。
        self.ascending = storedAscending ?? !initialSort.prefersDescending
        self.showHidden = configuration.defaults.object(forKey: keys.hidden) as? Bool ?? false
        self.pinnedPaths = Set(configuration.defaults.stringArray(forKey: keys.pins) ?? [])
    }

    public convenience init(
        root: URL,
        defaults: UserDefaults = .standard,
        keyPrefix: String = "fileBrowser"
    ) {
        self.init(configuration: Configuration(root: root, defaultsKeyPrefix: keyPrefix, defaults: defaults))
    }

    // MARK: - Listing

    public func items(in folder: URL) -> [FileItem] {
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !showHidden { options.insert(.skipsHiddenFiles) }
        let isRoot = FileOperations.canonicalPath(folder) == rootPath
        let urls = ((try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: Array(Self.itemKeys),
            options: options
        )) ?? []).filter { url in
            isRoot ? !configuration.hiddenAtRoot.contains(url.lastPathComponent) : true
        }
        let items = urls.compactMap { makeItem($0, atRoot: isRoot) }
        return sorted(items)
    }

    /// Deep search; the enumerator is lazy, so `limit` is cheap.
    ///
    /// - Parameter scope: 搜索起点。`nil`（默认）遍历整个空间；文件夹页传当前
    ///   这一层，结果就只包含它自身与它的子目录，不会冒出别处的同名文件。
    public func search(_ query: String, in scope: URL? = nil, limit: Int = 200) -> [FileItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !showHidden { options.insert(.skipsHiddenFiles) }
        guard let enumerator = fileManager.enumerator(
            at: scope ?? root,
            includingPropertiesForKeys: Array(Self.itemKeys),
            options: options
        ) else { return [] }

        var results: [FileItem] = []
        for case let url as URL in enumerator {
            if results.count >= limit { break }
            if url.lastPathComponent.localizedCaseInsensitiveContains(trimmed),
               let item = makeItem(url) {
                results.append(item)
            }
        }
        return sorted(results)
    }

    /// Marks the cached listings stale. Mutations call this themselves; hosts
    /// call it after they change files behind the browser's back (extraction).
    public func invalidate() {
        revision &+= 1
    }

    /// Folder listing computed off the main actor — safe to call from `task`.
    public func loadListing(of folder: URL) async -> [FileItem] {
        let rootPath = self.rootPath
        let showHidden = self.showHidden
        let hidden = configuration.hiddenAtRoot
        let overrides = configuration.displayNameOverrides
        let resolver = configuration.kindResolver
        let items = await Task.detached(priority: .userInitiated) {
            Self.listing(
                folder: folder,
                rootPath: rootPath,
                showHidden: showHidden,
                hiddenAtRoot: hidden,
                displayNameOverrides: overrides,
                resolver: resolver
            )
        }.value
        return sorted(items)
    }

    /// Deep search without blocking the main thread. Views debounce the query
    /// and keep only the latest result.
    ///
    /// - Parameter scope: 搜索起点。文件夹页传当前目录 → 只搜这一层及其子目录；
    ///   独立搜索页不传 → 整个空间。
    public func searchAsync(_ query: String, in scope: URL? = nil, limit: Int = 200) async -> [FileItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let start = scope ?? self.root
        let showHidden = self.showHidden
        let resolver = configuration.kindResolver
        let results = await Task.detached(priority: .userInitiated) {
            Self.deepSearch(
                from: start,
                query: trimmed,
                limit: limit,
                showHidden: showHidden,
                resolver: resolver
            )
        }.value
        return sorted(results)
    }

    /// Fresh snapshot of a single URL, e.g. after an edit elsewhere.
    public func item(at url: URL) -> FileItem? {
        makeItem(url, atRoot: FileOperations.canonicalPath(url.deletingLastPathComponent()) == rootPath)
    }

    func makeItem(_ url: URL, atRoot: Bool = false) -> FileItem? {
        Self.makeItem(
            url,
            atRoot: atRoot,
            displayNameOverrides: configuration.displayNameOverrides,
            resolver: configuration.kindResolver
        )
    }

    // MARK: - Paths

    public func relativePath(_ url: URL) -> String {
        FileOperations.relativePath(ofPath: FileOperations.canonicalPath(url), inRootPath: rootPath)
    }

    public func url(forRelativePath path: String) -> URL {
        root.appendingPathComponent(path)
    }

    // MARK: - Sorting

    /// 按当前 `sortKey` / `ascending` 重排一组条目。
    ///
    /// 规则全部在 `FileSorting`（与首页合并列表共用），这里只多管一件事：
    /// 置顶条目永远在最前，与排序键无关。
    /// 排序 chip 切换时页面手里已经有快照，重排即可，不必再扫一遍磁盘。
    ///
    /// **先算键、再排序**：`comesBefore` 比较一次就要用两行的排序键，而
    /// `Row(item)` 会取 `url.pathExtension` 并 `lowercased()`、置顶判定要
    /// 把 URL 规范化成相对路径。放在比较闭包里等于每条目算 log n 次——
    /// 上千个文件时是几万次字符串分配，排序这一下就是可见的卡顿。
    public func sorted(_ items: [FileItem]) -> [FileItem] {
        guard items.count > 1 else { return items }
        let pinsFirst = configuration.sortsPinnedFirst
        let key = sortKey
        let ascending = ascending
        let foldersFirst = configuration.foldersFirst

        var decorated: [(item: FileItem, row: FileSorting.Row, pinned: Bool)] = []
        decorated.reserveCapacity(items.count)
        for item in items {
            decorated.append((
                item,
                FileSorting.Row(item),
                pinsFirst ? isPinned(item.url) : false
            ))
        }
        decorated.sort { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            return FileSorting.comesBefore(
                lhs.row,
                rhs.row,
                key: key,
                ascending: ascending,
                foldersFirst: foldersFirst
            )
        }
        return decorated.map(\.item)
    }

    // MARK: - Off-main helpers

    nonisolated private static func listing(
        folder: URL,
        rootPath: String,
        showHidden: Bool,
        hiddenAtRoot: Set<String>,
        displayNameOverrides: [String: String],
        resolver: any FileKindResolver
    ) -> [FileItem] {
        let fileManager = FileManager.default
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !showHidden { options.insert(.skipsHiddenFiles) }
        let isRoot = FileOperations.canonicalPath(folder) == rootPath
        let urls = ((try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: Array(itemKeys),
            options: options
        )) ?? []).filter { url in
            isRoot ? !hiddenAtRoot.contains(url.lastPathComponent) : true
        }
        return urls.compactMap { url in
            makeItem(
                url,
                atRoot: isRoot,
                displayNameOverrides: displayNameOverrides,
                resolver: resolver
            )
        }
    }

    nonisolated private static func deepSearch(
        from start: URL,
        query: String,
        limit: Int,
        showHidden: Bool,
        resolver: any FileKindResolver
    ) -> [FileItem] {
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !showHidden { options.insert(.skipsHiddenFiles) }
        guard let enumerator = FileManager.default.enumerator(
            at: start,
            includingPropertiesForKeys: Array(itemKeys),
            options: options
        ) else { return [] }

        var results: [FileItem] = []
        for case let url as URL in enumerator {
            if results.count >= limit { break }
            guard url.lastPathComponent.localizedCaseInsensitiveContains(query) else { continue }
            if let item = makeItem(url, resolver: resolver) {
                results.append(item)
            }
        }
        return results
    }

    /// Shared value-level snapshot used by both the blocking and async paths.
    nonisolated static func makeItem(
        _ url: URL,
        atRoot: Bool = false,
        displayNameOverrides: [String: String] = [:],
        resolver: any FileKindResolver
    ) -> FileItem? {
        guard let values = try? url.resourceValues(forKeys: itemKeys) else { return nil }
        let isDirectory = values.isDirectory ?? false
        let name = url.lastPathComponent
        let override = atRoot ? displayNameOverrides[name] : nil
        // 一次裁决把「展示类型」与「扩展名声明的类型」一起拿到：列表要靠后者
        // 判断这一行还要不要给解压入口（改名的 .zip 仍然给，解压时报损坏）。
        let inspection = resolver.inspection(for: url, isDirectory: isDirectory)
        return FileItem(
            url: url,
            name: name,
            displayName: override ?? name,
            isDirectory: isDirectory,
            size: Int64(values.fileSize ?? 0),
            modified: values.contentModificationDate ?? .distantPast,
            created: values.creationDate,
            kind: inspection.kind,
            declaredKind: inspection.declaredKind,
            isHidden: values.isHidden ?? name.hasPrefix(".")
        )
    }
}
