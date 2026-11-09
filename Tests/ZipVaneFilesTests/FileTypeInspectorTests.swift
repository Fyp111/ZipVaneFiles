import XCTest
@testable import ZipVaneFiles

/// 扩展名与内容与图标/徽标的对应关系：同一行只能有一个结论。
final class FileTypeInspectorTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("zv-inspector-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + [0x00, 0x00, 0x00, 0x0D]
    private let zip: [UInt8] = [0x50, 0x4B, 0x03, 0x04] + Array(repeating: 0x00, count: 28)

    private func write(_ name: String, _ bytes: [UInt8]) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(bytes).write(to: url)
        return url
    }

    func testPictureRenamedToZipIsUnknownButStillOffersExtraction() throws {
        let url = try write("笔记截图.zip", png)
        let inspection = FileTypeInspector.inspect(url: url)

        XCTAssertTrue(inspection.kind.isUnknown, "图标/标签必须是未知文件，不能是图片")
        XCTAssertTrue(inspection.declaresArchive)
        XCTAssertTrue(inspection.isUnreadableArchive, "解压入口要给「文件已损坏」")
        XCTAssertEqual(inspection.content, .image("PNG"))
    }

    func testArchiveRenamedToPictureIsUnknown() throws {
        let url = try write("天空.png", zip)
        let inspection = FileTypeInspector.inspect(url: url)

        XCTAssertTrue(inspection.kind.isUnknown)
        XCTAssertFalse(inspection.declaresArchive)
        XCTAssertFalse(inspection.isUnreadableArchive)
    }

    func testNormalFilesKeepTheirDeclaredKind() throws {
        let image = try write("照片.png", png)
        XCTAssertEqual(FileTypeInspector.inspect(url: image).kind.category, .image)

        // 内容同类但格式细节不同（JPEG 装进 .png）：仍是图片，不判未知。
        let jpegInsidePng = try write("改名.png", [0xFF, 0xD8, 0xFF, 0xE0] + Array(repeating: 0x20, count: 16))
        XCTAssertEqual(FileTypeInspector.inspect(url: jpegInsidePng).kind.category, .image)

        let archive = try write("相册.zip", zip)
        XCTAssertEqual(FileTypeInspector.inspect(url: archive).kind.category, .archive)
    }

    func testZipBasedDocumentIsNotTreatedAsRenamed() throws {
        // .docx 的内容本来就是 ZIP 容器，不能判成改名。
        let docx = try write("报告.docx", zip)
        let inspection = FileTypeInspector.inspect(url: docx)
        XCTAssertFalse(inspection.kind.isUnknown)
        XCTAssertEqual(inspection.kind.category, .document)
    }

    @MainActor
    func testBrowserListingCarriesDeclaredKind() throws {
        _ = try write("笔记截图.zip", png)
        let browser = FileBrowser(root: root, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let item = try XCTUnwrap(browser.items(in: root).first)

        XCTAssertTrue(item.kind.isUnknown)
        XCTAssertTrue(item.declaresArchive)
        XCTAssertTrue(item.detail.hasSuffix("未知文件"), item.detail)
    }
}
