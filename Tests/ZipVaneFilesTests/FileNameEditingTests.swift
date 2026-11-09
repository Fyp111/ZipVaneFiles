import XCTest
@testable import ZipVaneFiles

/// 重命名弹窗的默认选中区间：只圈主文件名，扩展名留给用户手动点。
final class FileNameEditingTests: XCTestCase {

    func testSelectsBaseNameOnly() {
        XCTAssertEqual(FileNameEditing.baseNameRange(of: "照片.jpg"), 0..<2)
        XCTAssertEqual(FileNameEditing.baseNameRange(of: "report.docx"), 0..<6)
    }

    func testKeepsOnlyLastExtension() {
        // 「备份.tar.gz」在 Finder 里同样只把最后一段 `.gz` 当扩展名。
        XCTAssertEqual(FileNameEditing.baseNameRange(of: "备份.tar.gz"), 0..<6)
    }

    func testNamesWithoutExtensionSelectEverything() {
        XCTAssertEqual(FileNameEditing.baseNameRange(of: "我的文件夹"), 0..<5)
        XCTAssertEqual(FileNameEditing.baseNameRange(of: ".gitignore"), 0..<10)
        XCTAssertEqual(FileNameEditing.baseNameRange(of: "trail."), 0..<6)
    }

    func testOffsetsAreUTF16() {
        // emoji 占两个 UTF-16 单元，按 Character 数算会少一位、选区错位一个字。
        XCTAssertEqual(FileNameEditing.baseNameRange(of: "🌞.png"), 0..<2)
    }

    func testEmptyNameHasNoSelection() {
        XCTAssertNil(FileNameEditing.baseNameRange(of: ""))
    }
}
