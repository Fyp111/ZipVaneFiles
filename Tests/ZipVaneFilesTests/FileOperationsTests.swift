import XCTest
@testable import ZipVaneFiles

final class FileOperationsTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZipVaneFilesTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    // MARK: - Helpers

    @discardableResult
    private func write(_ name: String, bytes: Int, in folder: URL? = nil) throws -> URL {
        let url = (folder ?? root).appendingPathComponent(name)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        return url
    }

    @discardableResult
    private func makeFolder(_ name: String, in folder: URL? = nil) throws -> URL {
        let url = (folder ?? root).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func appendUInt32(_ value: UInt32, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    private func appendUInt16(_ value: UInt16, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    // MARK: - Name validation

    func testValidateNameTrimsAndAccepts() throws {
        XCTAssertEqual(try FileOperations.validate(name: "  报告.pdf  "), "报告.pdf")
    }

    func testValidateNameRejectsEmptyAndSeparators() {
        XCTAssertThrowsError(try FileOperations.validate(name: "   ")) { error in
            XCTAssertEqual(error as? FileOperationError, .emptyName)
        }
        XCTAssertThrowsError(try FileOperations.validate(name: "a/b.txt"))
        XCTAssertThrowsError(try FileOperations.validate(name: "a:b.txt"))
        XCTAssertThrowsError(try FileOperations.validate(name: ".."))
    }

    // MARK: - Rename

    func testRenameMovesFileAndKeepsContents() throws {
        let file = try write("old.txt", bytes: 32)
        let renamed = try FileOperations.rename(file, to: "new.txt")
        XCTAssertEqual(renamed.lastPathComponent, "new.txt")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: renamed).count, 32)
    }

    func testRenameRejectsExistingName() throws {
        try write("a.txt", bytes: 1)
        let file = try write("b.txt", bytes: 1)
        XCTAssertThrowsError(try FileOperations.rename(file, to: "a.txt")) { error in
            XCTAssertEqual(error as? FileOperationError, .alreadyExists("a.txt"))
        }
    }

    func testRenameMissingFileThrowsNotFound() {
        let ghost = root.appendingPathComponent("ghost.txt")
        XCTAssertThrowsError(try FileOperations.rename(ghost, to: "x.txt"))
    }

    // MARK: - Folders

    func testCreateFolderAndRejectDuplicate() throws {
        let folder = try FileOperations.createFolder(named: "素材", in: root)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertThrowsError(try FileOperations.createFolder(named: "素材", in: root))
    }

    // MARK: - Duplicate / copy / move

    func testDuplicateUsesIncrementingSuffix() throws {
        let file = try write("报告.pdf", bytes: 10)
        let first = try FileOperations.duplicate(file)
        XCTAssertEqual(first.lastPathComponent, "报告 副本.pdf")
        let second = try FileOperations.duplicate(file)
        XCTAssertEqual(second.lastPathComponent, "报告 副本 2.pdf")
        XCTAssertEqual(try Data(contentsOf: second).count, 10)
    }

    func testUniqueDestinationForFolderWithoutExtension() throws {
        let folder = try makeFolder("素材")
        let target = FileOperations.uniqueDestination(for: folder, in: root)
        XCTAssertEqual(target.lastPathComponent, "素材 副本")
    }

    func testCopyIntoFolderKeepsName() throws {
        let file = try write("a.txt", bytes: 4)
        let destination = try makeFolder("备份")
        let copied = try FileOperations.copy(file, into: destination)
        XCTAssertEqual(copied.deletingLastPathComponent().lastPathComponent, "备份")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testMoveIntoFolder() throws {
        let file = try write("a.txt", bytes: 4)
        let destination = try makeFolder("归档")
        let moved = try FileOperations.move(file, into: destination)
        XCTAssertEqual(moved.lastPathComponent, "a.txt")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testMoveFolderIntoItselfThrows() throws {
        let folder = try makeFolder("素材")
        let child = try makeFolder("子目录", in: folder)
        XCTAssertThrowsError(try FileOperations.move(folder, into: child)) { error in
            XCTAssertEqual(error as? FileOperationError, .cannotMoveIntoItself("素材"))
        }
    }

    func testMoveCollisionThrowsUnlessOverwriting() throws {
        let file = try write("a.txt", bytes: 2)
        let destination = try makeFolder("归档")
        try write("a.txt", bytes: 9, in: destination)
        XCTAssertThrowsError(try FileOperations.move(file, into: destination))
        let moved = try FileOperations.move(file, into: destination, overwrite: true)
        XCTAssertEqual(try Data(contentsOf: moved).count, 2)
    }

    // MARK: - Inspection

    func testRecursiveSizeAndEntryCount() throws {
        let folder = try makeFolder("素材")
        try write("a.bin", bytes: 100, in: folder)
        let nested = try makeFolder("深层", in: folder)
        try write("b.bin", bytes: 50, in: nested)

        XCTAssertEqual(FileOperations.size(of: folder, isDirectory: true), 150)
        let counts = FileOperations.entryCount(in: folder)
        XCTAssertEqual(counts.files, 2)
        XCTAssertEqual(counts.folders, 1)
    }

    func testAttributesCarryCountsAndRelativePath() async throws {
        let folder = try makeFolder("素材")
        try write("a.bin", bytes: 20, in: folder)
        let attributes = await FileOperations.attributes(of: folder, root: root)
        XCTAssertTrue(attributes.isDirectory)
        XCTAssertEqual(attributes.size, 20)
        XCTAssertEqual(attributes.fileCount, 1)
        XCTAssertEqual(attributes.folderCount, 0)
        XCTAssertEqual(attributes.relativePath, "素材")
        XCTAssertNotNil(attributes.modified)
        XCTAssertEqual(attributes.fileExtension, "")
        XCTAssertFalse(attributes.isHidden)
        XCTAssertNil(attributes.pixelWidth)
        XCTAssertNil(attributes.durationSeconds)
    }

    func testAttributesCarryExtensionAndHiddenFlag() async throws {
        let file = try write("报告.PDF", bytes: 8)
        let hidden = try write(".secret", bytes: 3)
        let attributes = await FileOperations.attributes(of: file, root: root)
        XCTAssertEqual(attributes.fileExtension, "pdf")
        XCTAssertFalse(attributes.isHidden)
        XCTAssertNil(attributes.pixelWidth)
        XCTAssertNil(attributes.durationSeconds)
        let hiddenAttributes = await FileOperations.attributes(of: hidden, root: root)
        XCTAssertTrue(hiddenAttributes.isHidden)
    }

    func testAttributesReadImageDimensions() async throws {
        // 1×1 PNG，ImageIO 应能读出像素尺寸。
        let png: [UInt8] = [
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
            0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
            0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
            0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
            0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
            0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82
        ]
        let url = root.appendingPathComponent("pixel.png")
        try Data(png).write(to: url)
        let attributes = await FileOperations.attributes(of: url, root: root)
        XCTAssertEqual(attributes.pixelWidth, 1)
        XCTAssertEqual(attributes.pixelHeight, 1)
        XCTAssertEqual(attributes.fileExtension, "png")
    }

    func testMediaDurationReadsWavLength() async throws {
        // 0.05 秒 8kHz 单声道 WAV（44 字节头 + 400 样本）。
        var wav = Data(Array("RIFF".utf8))
        appendUInt32(36 + 400, to: &wav)
        wav.append(Data(Array("WAVEfmt ".utf8)))
        appendUInt32(16, to: &wav)
        appendUInt16(1, to: &wav)      // PCM
        appendUInt16(1, to: &wav)      // mono
        appendUInt32(8_000, to: &wav)  // sample rate
        appendUInt32(8_000, to: &wav)  // byte rate
        appendUInt16(1, to: &wav)      // block align
        appendUInt16(8, to: &wav)      // bits
        wav.append(Data(Array("data".utf8)))
        appendUInt32(400, to: &wav)
        wav.append(Data(repeating: 0x80, count: 400))
        let url = root.appendingPathComponent("tone.wav")
        try wav.write(to: url)

        let duration = await FileOperations.mediaDuration(of: url)
        let seconds = try XCTUnwrap(duration)
        XCTAssertEqual(seconds, 0.05, accuracy: 0.02)

        let attributes = await FileOperations.attributes(of: url, root: root)
        XCTAssertEqual(attributes.durationSeconds.map { Double(Int($0 * 100)) }, 5)
        XCTAssertNil(attributes.pixelWidth)
    }

    func testRelativePathAndDescendantChecks() throws {
        let folder = try makeFolder("a")
        let nested = try makeFolder("b", in: folder)
        XCTAssertEqual(FileOperations.relativePath(of: nested, in: root), "a/b")
        XCTAssertTrue(FileOperations.isDescendant(nested, of: root))
        XCTAssertTrue(FileOperations.isDescendant(nested, of: folder))
        XCTAssertFalse(FileOperations.isDescendant(root, of: folder))
        XCTAssertFalse(FileOperations.isDescendant(folder, of: folder))
    }

    /// 前缀相同但不是子目录（`/a/b` 与 `/a/bc`）不能被当成父子关系——旧实现
    /// 只做 `hasPrefix`，`bc` 会被误判成 `b` 里的东西。
    func testRelativePathRespectsPathBoundary() throws {
        let folder = try makeFolder("b")
        let sibling = try makeFolder("bc")
        XCTAssertEqual(FileOperations.relativePath(of: sibling, in: folder), "bc")
        XCTAssertFalse(FileOperations.isDescendant(sibling, of: folder))
    }

    /// 规范化只做字符串处理：`/private` 前缀剥掉、尾部斜杠去掉，
    /// 且不解析符号链接（那不是纯字符串操作）。
    func testCanonicalPathIsCheapAndNormalized() {
        XCTAssertEqual(FileOperations.canonicalPath("/private/var/mobile/Doc/"), "/var/mobile/Doc")
        XCTAssertEqual(FileOperations.canonicalPath("/var/mobile/Doc"), "/var/mobile/Doc")
        XCTAssertEqual(FileOperations.canonicalPath("/"), "/")
        // 根带 /private、子项不带（或反之）时仍能算出相对路径。
        XCTAssertEqual(
            FileOperations.relativePath(
                of: URL(fileURLWithPath: "/private/var/mobile/Doc/a.txt"),
                in: URL(fileURLWithPath: "/var/mobile/Doc")
            ),
            "a.txt"
        )
    }

    func testRemoveMissingFileThrows() {
        XCTAssertThrowsError(try FileOperations.remove(root.appendingPathComponent("nope")))
    }
}
