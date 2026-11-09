import Foundation

/// 文件名的「哪一段可以改」规则。重命名弹窗靠它决定默认选中哪一段，
/// 与磁盘操作无关（改名本身仍走 `FileOperations.validate`）。
public enum FileNameEditing {

    /// 重命名时该默认选中的区间：**主文件名，不含扩展名**。
    ///
    /// `照片.jpg` → `0..<2`（即「照片」）：用户打开弹窗直接输入就换掉主名，
    /// `.jpg` 留在原地；想动扩展名得自己点中那一小段，手滑成本高得多。
    ///
    /// - 目录名、`.gitignore`、`trail.` 这类没有扩展名的名字 → 全选；
    /// - 空名字 → `nil`（没有可选的东西）；
    /// - 偏移按 **UTF-16** 计，与 `UITextField.selectedTextRange` 同口径，
    ///   含 emoji 的名字也不会错位。
    public static func baseNameRange(of name: String) -> Range<Int>? {
        let full = name as NSString
        guard full.length > 0 else { return nil }
        let fileExtension = full.pathExtension
        guard !fileExtension.isEmpty else { return 0..<full.length }
        // 多减 1 是那个分隔点：`照片.jpg` 的「照片」= 6 - 3 - 1 个 UTF-16 单元。
        let baseLength = full.length - fileExtension.utf16.count - 1
        guard baseLength > 0 else { return 0..<full.length }
        return 0..<baseLength
    }
}
