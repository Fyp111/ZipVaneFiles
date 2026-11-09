import Foundation

/// 排序规则唯一出处：文件夹页（`FileBrowser`）与首页合并列表（`LibraryEntry`）
/// 都走这里，两个列表才不会各写一套 tie-break 然后慢慢跑偏。
///
/// 规则逐条对齐参考实现（十张截图逐行核对过，正序/倒序互为镜像）：
///
/// - **默认**：三组、组序固定不随方向变——文件夹 → 压缩包 → 其余。组内一律
///   按修改时间（方向翻转）→ 名称（方向翻转），**文件夹组内也一样翻转**：参考
///   图默认↓ 是 `…131421(3)(1)` 在 `…131421(3)` 之前，点成默认↑ 就换回来。
///   证据二：`App 使用教程….zip`（3 星期前）排在一堆「5 天前」的文件之前、而
///   倒序/正序里文件夹都在最上，只有「分组固定 + 组内时间」能同时满足。
/// - **名称**：全部混排（文件夹不置顶），纯名称，方向翻转。
/// - **日期**：全部混排（文件夹也参与，所以倒序时文件夹在最前、正序时在最后），
///   修改时间，方向翻转 → 名称。
/// - **类型**：文件夹 → 压缩包 → 其余**按扩展名字母序**，整体随方向翻转 → 名称。
///   参考图升序是 文件夹 → ZIP → JPEG → LOG → PNG，正是字母序，而不是「文档 /
///   图片 / 音视频」这种语义分组。
/// - **大小**：文件夹一律按 0（不置顶），方向翻转 → 名称。所以升序时文件夹在
///   最前、降序时在最后。
///
/// 名称一律走 `localizedStandardCompare`：数字感知（「文件2」<「文件10」）、
/// 中文按拼音，绝不能用 Swift 的 `<`（那是按 Unicode 标量比）。
public enum FileSorting {

    /// 参与排序的一行事实。集中成一个值，两个列表才不会漏字段。
    public struct Row: Sendable {
        public var name: String
        public var modified: Date
        public var size: Int64
        public var isDirectory: Bool
        public var category: FileKind.Category
        public var fileExtension: String

        public init(
            name: String,
            modified: Date,
            size: Int64,
            isDirectory: Bool,
            category: FileKind.Category,
            fileExtension: String
        ) {
            self.name = name
            self.modified = modified
            self.size = size
            self.isDirectory = isDirectory
            self.category = category
            self.fileExtension = fileExtension.lowercased()
        }
    }

    /// 一行是否排在另一行前面。
    ///
    /// - Parameter foldersFirst: 只有「默认」用得上（文件夹单独一组并置顶）。名称 /
    ///   日期 / 类型 / 大小 四档都是全混排，文件夹靠自己的值争名次——参考 App 里
    ///   点名称升序，文件夹就夹在 `.png` 和 `.zip` 中间。
    public static func comesBefore(
        _ lhs: Row,
        _ rhs: Row,
        key: FileBrowser.SortKey,
        ascending: Bool,
        foldersFirst: Bool = true
    ) -> Bool {
        switch key {
        case .defaultOrder:
            return defaultOrder(lhs, rhs, ascending: ascending, foldersFirst: foldersFirst)
        case .name:
            return nameTie(lhs.name, rhs.name, ascending: ascending)
        case .date:
            return dateThenName(lhs, rhs, ascending: ascending)
        case .kind:
            return kindThenName(lhs, rhs, ascending: ascending)
        case .size:
            return sizeThenName(lhs, rhs, ascending: ascending)
        }
    }

    /// Finder-style comparison. Every list must use this — never Swift's `<`.
    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        lhs.localizedStandardCompare(rhs)
    }

    /// 类型排序的分组名次：文件夹 → 压缩包 → 其余。其余之间靠扩展名字母序，
    /// 这样同一种文件天然挨在一起（所有 .png 一组、所有 .zip 一组）。
    public static func kindRank(_ category: FileKind.Category) -> Int {
        switch category {
        case .folder: return 0
        case .archive: return 1
        default: return 2
        }
    }

    /// 默认排序的分组名次：文件夹 → 压缩包 → 其余。
    ///
    /// 组序**不随方向翻转**——参考实现里不管默认↑ 还是默认↓，文件夹都在最上、
    /// 压缩包都紧跟其后；翻转的只有组内顺序。
    public static func defaultRank(_ row: Row, foldersFirst: Bool = true) -> Int {
        if foldersFirst, row.isDirectory { return 0 }
        if row.category == .archive { return 1 }
        return 2
    }

    // MARK: - Per-key comparisons

    private static func defaultOrder(
        _ lhs: Row,
        _ rhs: Row,
        ascending: Bool,
        foldersFirst: Bool
    ) -> Bool {
        let lhsRank = defaultRank(lhs, foldersFirst: foldersFirst)
        let rhsRank = defaultRank(rhs, foldersFirst: foldersFirst)
        if lhsRank != rhsRank { return lhsRank < rhsRank }
        // 组内按修改时间，方向照样翻转。文件夹组不是例外：`…(3)(1)` 与 `…(3)`
        // 在默认↓ 里是前者在前，点成默认↑ 就换成后者在前。
        return dateThenName(lhs, rhs, ascending: ascending)
    }

    private static func dateThenName(_ lhs: Row, _ rhs: Row, ascending: Bool) -> Bool {
        if let decided = decide(ordered(lhs.modified, rhs.modified), ascending: ascending) {
            return decided
        }
        return nameTie(lhs.name, rhs.name, ascending: ascending)
    }

    private static func kindThenName(_ lhs: Row, _ rhs: Row, ascending: Bool) -> Bool {
        let ranks = ordered(kindRank(lhs.category), kindRank(rhs.category))
        if let decided = decide(ranks, ascending: ascending) { return decided }
        let extensions = compare(lhs.fileExtension, rhs.fileExtension)
        if let decided = decide(extensions, ascending: ascending) { return decided }
        return nameTie(lhs.name, rhs.name, ascending: ascending)
    }

    private static func sizeThenName(_ lhs: Row, _ rhs: Row, ascending: Bool) -> Bool {
        // 文件夹一律按 0：目录内容体积是「里面有什么」，不是目录自己的大小，
        // 而且列表里那行根本不显示体积，拿它排序用户无法解释。
        let lhsSize = lhs.isDirectory ? 0 : lhs.size
        let rhsSize = rhs.isDirectory ? 0 : rhs.size
        if let decided = decide(ordered(lhsSize, rhsSize), ascending: ascending) {
            return decided
        }
        // 体积相同就按名称，方向照样翻转——不要为文件夹开「恒升序」的口子，
        // 那只是让整列有一块不跟着镜像，看着像坏了。
        return nameTie(lhs.name, rhs.name, ascending: ascending)
    }

    // MARK: - Primitives

    private static func decide(_ result: ComparisonResult, ascending: Bool) -> Bool? {
        guard result != .orderedSame else { return nil }
        return ascending ? result == .orderedAscending : result == .orderedDescending
    }

    private static func nameTie(_ lhs: String, _ rhs: String, ascending: Bool) -> Bool {
        decide(compare(lhs, rhs), ascending: ascending) ?? false
    }

    private static func ordered<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
        if lhs == rhs { return .orderedSame }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }
}

public extension FileSorting.Row {
    /// 从列表条目直接取排序事实。文件夹的 `size` 保留原值，大小排序里按 0 处理
    /// 由 `FileSorting` 统一负责，调用方不用各记一遍。
    init(_ item: FileItem) {
        self.init(
            name: item.displayName,
            modified: item.modified,
            size: item.size,
            isDirectory: item.isDirectory,
            category: item.kind.category,
            fileExtension: item.url.pathExtension
        )
    }
}
