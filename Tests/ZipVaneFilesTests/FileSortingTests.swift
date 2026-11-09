import XCTest
@testable import ZipVaneFiles

/// 排序规则回归：规则本身逐条对齐参考实现（截图上逐行核对过）。
final class FileSortingTests: XCTestCase {

    private let docs = FileKind(id: "text", displayName: "文本", symbolName: "doc", category: .document)
    private let imageKind = FileKind(id: "image", displayName: "图片", symbolName: "photo", category: .image)
    private let zipKind = FileKind(id: "archive", displayName: "压缩包", symbolName: "box", category: .archive)
    private let folderKind = FileKind.folder

    private func row(
        _ name: String,
        folder: Bool = false,
        size: Int64 = 0,
        date: Date = .distantPast,
        kind: FileKind? = nil,
        ext: String? = nil
    ) -> FileSorting.Row {
        FileSorting.Row(
            name: name,
            modified: date,
            size: size,
            isDirectory: folder,
            category: folder ? .folder : (kind ?? docs).category,
            fileExtension: ext ?? (name.contains(".") ? name.split(separator: ".").last.map(String.init)! : "")
        )
    }

    private func order(
        _ rows: [FileSorting.Row],
        key: FileBrowser.SortKey,
        ascending: Bool
    ) -> [String] {
        rows.sorted {
            FileSorting.comesBefore($0, $1, key: key, ascending: ascending)
        }.map(\.name)
    }

    func testDigitAwareNameOrdering() {
        let a = row("文件2.txt")
        let b = row("文件10.txt")
        XCTAssertTrue(FileSorting.comesBefore(a, b, key: .name, ascending: true))
        XCTAssertTrue(FileSorting.comesBefore(b, a, key: .name, ascending: false))
    }

    /// 名称排序是纯名称、全混排：文件夹不置顶，夹在文件名中间。
    func testNameSortMixesFolders() {
        let rows = [row("b.txt"), row("20261029(3)", folder: true), row("a.zip", kind: zipKind)]
        XCTAssertEqual(order(rows, key: .name, ascending: true), ["20261029(3)", "a.zip", "b.txt"])
        XCTAssertEqual(order(rows, key: .name, ascending: false), ["b.txt", "a.zip", "20261029(3)"])
    }

    /// 日期排序也是混排：文件夹不置顶，倒序时靠前的文件夹是因为它「新」。
    func testDateSortDoesNotPinFolders() {
        let base = Date(timeIntervalSince1970: 1_000)
        let rows = [
            row("旧文件夹", folder: true, date: base.addingTimeInterval(10)),
            row("新文件.txt", date: base.addingTimeInterval(100)),
            row("旧文件.txt", date: base)
        ]
        XCTAssertEqual(
            order(rows, key: .date, ascending: false),
            ["新文件.txt", "旧文件夹", "旧文件.txt"]
        )
        XCTAssertEqual(
            order(rows, key: .date, ascending: true),
            ["旧文件.txt", "旧文件夹", "新文件.txt"]
        )
    }

    /// 默认排序：文件夹 → 压缩包 → 其余，**组序固定**；组内按修改时间，方向翻转
    /// ——文件夹组也跟着翻（参考图默认↓ `…(3)(1)` 在前，默认↑ `…(3)` 在前）。
    func testDefaultOrderPinsGroupsAndFlipsInsideThem() {
        let base = Date(timeIntervalSince1970: 1_000_000)
        let rows = [
            // 文件夹两个：名称顺序与时间顺序故意相反，用来钉住「按时间排」。
            row("20261029-131421(3)", folder: true, date: base.addingTimeInterval(10)),
            row("20261029-131421(3)(1)", folder: true, date: base.addingTimeInterval(20)),
            // 压缩包四个：最老的那个也压在普通文件前面。
            row("App使用教程.zip", date: base.addingTimeInterval(-2_000), kind: zipKind),
            row("x-131515.zip", date: base.addingTimeInterval(-30), kind: zipKind),
            row("x-131421(2).zip", date: base.addingTimeInterval(-20), kind: zipKind),
            row("x-131421(3).zip", date: base.addingTimeInterval(-5), kind: zipKind),
            // 其余：一个新、一个旧。
            row("zipvane.log", date: base.addingTimeInterval(-40)),
            row("老图片.png", date: base.addingTimeInterval(-80), kind: imageKind)
        ]

        XCTAssertEqual(
            order(rows, key: .defaultOrder, ascending: false),
            [
                "20261029-131421(3)(1)", "20261029-131421(3)",
                "x-131421(3).zip", "x-131421(2).zip", "x-131515.zip", "App使用教程.zip",
                "zipvane.log", "老图片.png"
            ]
        )
        // 正序：组序不动，三个组各自镜像。
        XCTAssertEqual(
            order(rows, key: .defaultOrder, ascending: true),
            [
                "20261029-131421(3)", "20261029-131421(3)(1)",
                "App使用教程.zip", "x-131515.zip", "x-131421(2).zip", "x-131421(3).zip",
                "老图片.png", "zipvane.log"
            ]
        )
    }

    /// 分组是硬的：最旧的文件夹、最旧的压缩包也排在最新的普通文件前面。
    func testDefaultOrderRanksBeatDates() {
        let base = Date(timeIntervalSince1970: 1_000_000)
        let rows = [
            row("新文件.txt", date: base),
            row("旧压缩包.zip", date: base.addingTimeInterval(-90_000), kind: zipKind),
            row("旧文件夹", folder: true, date: base.addingTimeInterval(-99_000))
        ]
        XCTAssertEqual(
            order(rows, key: .defaultOrder, ascending: false),
            ["旧文件夹", "旧压缩包.zip", "新文件.txt"]
        )
        XCTAssertEqual(
            order(rows, key: .defaultOrder, ascending: true),
            ["旧文件夹", "旧压缩包.zip", "新文件.txt"]
        )
    }

    /// 类型排序：文件夹 → 压缩包 → 其余按扩展名字母序；整体随方向翻转。
    func testKindSortUsesFoldersThenArchivesThenExtension() {
        let rows = [
            row("a.png", kind: imageKind),
            row("b.log"),
            row("c.jpg", kind: imageKind),
            row("d.zip", kind: zipKind),
            row("e", folder: true)
        ]
        XCTAssertEqual(
            order(rows, key: .kind, ascending: true),
            ["e", "d.zip", "c.jpg", "b.log", "a.png"]
        )
        XCTAssertEqual(
            order(rows, key: .kind, ascending: false),
            ["a.png", "b.log", "c.jpg", "d.zip", "e"]
        )
    }

    /// 大小排序：文件夹一律按 0，不置顶——升序在最前，降序在最后。
    /// 文件夹之间同样按名称 tie-break 并随方向翻转，整列镜像不会缺一块。
    func testSizeSortTreatsFoldersAsZero() {
        let rows = [
            row("安文件夹", folder: true, size: 9_999),
            row("佐文件夹", folder: true, size: 1),
            row("小的.bin", size: 10),
            row("大的.bin", size: 100)
        ]
        XCTAssertEqual(
            order(rows, key: .size, ascending: true),
            ["安文件夹", "佐文件夹", "小的.bin", "大的.bin"]
        )
        XCTAssertEqual(
            order(rows, key: .size, ascending: false),
            ["大的.bin", "小的.bin", "佐文件夹", "安文件夹"]
        )
    }

    /// 同尺寸 tie-break 跟着方向翻转，整列镜像才不会看起来乱。
    func testTieBreakFlipsWithDirection() {
        let a = row("a.txt", size: 5, date: Date(timeIntervalSince1970: 100))
        let b = row("b.txt", size: 5, date: Date(timeIntervalSince1970: 100))
        XCTAssertTrue(FileSorting.comesBefore(a, b, key: .size, ascending: true))
        XCTAssertTrue(FileSorting.comesBefore(b, a, key: .size, ascending: false))
    }

    /// 每档点开时的默认方向：默认↓ 名称↑ 日期↓ 类型↑ 大小↓。
    func testDefaultDirectionPerKey() {
        XCTAssertTrue(FileBrowser.SortKey.defaultOrder.prefersDescending)
        XCTAssertFalse(FileBrowser.SortKey.name.prefersDescending)
        XCTAssertTrue(FileBrowser.SortKey.date.prefersDescending)
        XCTAssertFalse(FileBrowser.SortKey.kind.prefersDescending)
        XCTAssertTrue(FileBrowser.SortKey.size.prefersDescending)
    }

    /// chip 顺序就是声明顺序：默认 / 名称 / 日期 / 类型 / 大小。
    func testSortKeyOrder() {
        XCTAssertEqual(
            FileBrowser.SortKey.allCases.map(\.rawValue),
            ["default", "name", "date", "kind", "size"]
        )
    }
}
