import Foundation
import ZipVaneL10n

extension FileBrowser {

    /// User-facing sort keys. Lives outside the browser core because it is
    /// presentation vocabulary: labels, icons and per-key default direction.
    ///
    /// **声明顺序就是 chip 顺序**：默认 / 名称 / 日期 / 类型 / 大小，与参考
    /// 实现一致。原始值（`rawValue`）是持久化用的，改名会丢用户偏好。
    public enum SortKey: String, CaseIterable, Identifiable, Sendable {
        /// 默认：文件夹 → 压缩包 → 其余，组序固定；组内按修改时间（含文件夹组）。
        case defaultOrder = "default"
        case name
        /// 日期：全部条目（含文件夹）按修改时间。
        case date
        case kind
        case size

        public var id: String { rawValue }

        public var displayName: String {
            switch self {
            case .defaultOrder: return L10n.tr("默认")
            case .name: return L10n.tr("名称")
            case .date: return L10n.tr("日期")
            case .kind: return L10n.tr("类型")
            case .size: return L10n.tr("大小")
            }
        }

        public var symbolName: String {
            switch self {
            case .defaultOrder: return "arrow.up.arrow.down"
            case .name: return "textformat.abc"
            case .date: return "clock"
            case .kind: return "square.grid.2x2"
            case .size: return "arrow.up.arrow.down.square"
            }
        }

        /// 每档点开时的默认方向，与参考实现一致：默认↓ 名称↑ 日期↓ 类型↑ 大小↓。
        /// 大小与日期都是「新/大在前」，名称与类型都是「从 A 到 Z」读着顺。
        public var prefersDescending: Bool {
            switch self {
            case .name, .kind: return false
            case .defaultOrder, .date, .size: return true
            }
        }
    }
}
