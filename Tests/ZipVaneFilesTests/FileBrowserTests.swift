import XCTest
@testable import ZipVaneFiles

@MainActor
final class FileBrowserTests: XCTestCase {

    private var root: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZipVaneBrowserTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suiteName = "FileBrowserTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
        if let suiteName { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
    }

    // MARK: - Helpers

    @discardableResult
    private func write(_ name: String, bytes: Int, in folder: URL? = nil) throws -> URL {
        let url = (folder ?? root).appendingPathComponent(name)
        try Data(repeating: 0x42, count: bytes).write(to: url)
        return url
    }

    @discardableResult
    private func makeFolder(_ name: String, in folder: URL? = nil) throws -> URL {
        let url = (folder ?? root).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeBrowser(
        hiddenAtRoot: Set<String> = [],
        overrides: [String: String] = [:]
    ) -> FileBrowser {
        FileBrowser(configuration: .init(
            root: root,
            hiddenAtRoot: hiddenAtRoot,
            displayNameOverrides: overrides,
            defaultsKeyPrefix: "test.\(suiteName!)",
            defaults: defaults
        ))
    }

    // MARK: - Listing

    func testFoldersComeFirstThenNames() throws {
        let browser = makeBrowser()
        try write("b.txt", bytes: 1)
        try write("a.txt", bytes: 1)
        try makeFolder("z文件夹")

        let names = browser.items(in: root).map(\.name)
        XCTAssertEqual(names, ["z文件夹", "a.txt", "b.txt"])
    }

    func testSortBySizeDescendingByDefault() throws {
        let browser = makeBrowser()
        try write("small.txt", bytes: 1)
        try write("big.txt", bytes: 900)
        browser.sortKey = .size

        XCTAssertFalse(browser.ascending)
        XCTAssertEqual(browser.items(in: root).map(\.name), ["big.txt", "small.txt"])

        browser.ascending = true
        XCTAssertEqual(browser.items(in: root).map(\.name), ["small.txt", "big.txt"])
    }

    func testSortByDateUsesModificationTime() throws {
        let browser = makeBrowser()
        let old = try write("old.txt", bytes: 1)
        let fresh = try write("fresh.txt", bytes: 1)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: old.path)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 9_000)], ofItemAtPath: fresh.path)
        browser.sortKey = .date

        XCTAssertEqual(browser.items(in: root).map(\.name), ["fresh.txt", "old.txt"])
    }

    func testHiddenAtRootIsFilteredButReachable() throws {
        let archiveFolder = try makeFolder("Archives")
        try write("a.zip", bytes: 8, in: archiveFolder)
        let browser = makeBrowser(hiddenAtRoot: ["Archives"])

        XCTAssertTrue(browser.items(in: root).isEmpty)
        XCTAssertEqual(browser.items(in: archiveFolder).map(\.name), ["a.zip"])
    }

    func testDisplayNameOverrideAppliesOnlyAtRoot() throws {
        let extracted = try makeFolder("Extracted")
        let browser = makeBrowser(overrides: ["Extracted": "解压结果"])
        XCTAssertEqual(browser.items(in: root).first?.displayName, "解压结果")
        XCTAssertEqual(browser.items(in: extracted).count, 0)

        let inner = try makeFolder("Extracted", in: extracted)
        _ = inner
        XCTAssertEqual(browser.items(in: extracted).first?.displayName, "Extracted")
    }

    func testShowHiddenTogglesDotFiles() throws {
        let browser = makeBrowser()
        try write(".secret", bytes: 1)
        XCTAssertTrue(browser.items(in: root).isEmpty)
        browser.showHidden = true
        XCTAssertEqual(browser.items(in: root).map(\.name), [".secret"])
    }

    func testSearchFindsNestedAndRespectsLimit() throws {
        let browser = makeBrowser()
        let folder = try makeFolder("文档")
        try write("会议记录.txt", bytes: 1, in: folder)
        try write("会议记录2.txt", bytes: 1, in: folder)
        try write("其它.txt", bytes: 1)

        XCTAssertEqual(browser.search("会议").count, 2)
        XCTAssertEqual(browser.search("会议", limit: 1).count, 1)
        XCTAssertTrue(browser.search("   ").isEmpty)
    }

    /// 文件夹页传 `in:` 就只搜那一棵子树；不传才是整空间（搜索页 / 首页）。
    func testSearchHonoursScope() async throws {
        let browser = makeBrowser()
        let docs = try makeFolder("文档")
        let deep = try makeFolder("归档", in: docs)
        try write("会议记录.txt", bytes: 1, in: docs)
        try write("会议纪要.txt", bytes: 1, in: deep)
        try write("会议外.txt", bytes: 1)

        let scoped = await browser.searchAsync("会议", in: docs)
        XCTAssertEqual(Set(scoped.map(\.name)), ["会议记录.txt", "会议纪要.txt"])

        let whole = await browser.searchAsync("会议")
        XCTAssertEqual(Set(whole.map(\.name)), ["会议记录.txt", "会议纪要.txt", "会议外.txt"])

        // 阻塞版同一套口径（首页调试钩子用它按名字定位）。
        XCTAssertEqual(Set(browser.search("会议", in: deep).map(\.name)), ["会议纪要.txt"])
    }

    // MARK: - Pins

    func testPinFloatsToTopAndPersists() throws {
        let browser = makeBrowser()
        try write("a.txt", bytes: 1)
        let pinned = try write("z.txt", bytes: 1)
        browser.togglePin(pinned)

        XCTAssertEqual(browser.items(in: root).first?.name, "z.txt")
        XCTAssertTrue(browser.isPinned(pinned))

        // A second browser with the same defaults sees the stored pin.
        let reopened = makeBrowser()
        XCTAssertTrue(reopened.isPinned(pinned))
        XCTAssertEqual(reopened.pinnedItems.map(\.name), ["z.txt"])
    }

    func testRenameMovesPinWithTheFile() throws {
        let browser = makeBrowser()
        let file = try write("old.txt", bytes: 1)
        browser.togglePin(file)

        let target = try browser.rename(browser.item(at: file)!, to: "new.txt")
        XCTAssertTrue(browser.isPinned(target))
        XCTAssertFalse(browser.isPinned(file))
        XCTAssertEqual(browser.pinnedItems.map(\.name), ["new.txt"])
    }

    func testRenameMigratesPinsOfNestedItems() throws {
        let browser = makeBrowser()
        let folder = try makeFolder("素材")
        let inner = try write("a.txt", bytes: 1, in: folder)
        browser.togglePin(inner)

        let moved = try browser.rename(browser.item(at: folder)!, to: "素材2")
        XCTAssertTrue(browser.isPinned(moved.appendingPathComponent("a.txt")))
        XCTAssertFalse(browser.isPinned(inner))
    }

    func testDeleteRemovesFileAndItsPin() throws {
        let browser = makeBrowser()
        let file = try write("a.txt", bytes: 1)
        browser.togglePin(file)
        try browser.delete(browser.item(at: file)!)

        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(browser.pinnedItems.isEmpty)
    }

    func testSeedPinsOnlyWhenEmpty() throws {
        let browser = makeBrowser()
        try write("a.txt", bytes: 1)
        browser.seedPinsIfEmpty(["a.txt"])
        browser.seedPinsIfEmpty(["b.txt"])
        XCTAssertEqual(browser.pinnedItems.map(\.name), ["a.txt"])
    }

    // MARK: - Operations through the browser

    func testCreateFolderAndDuplicateThroughBrowser() throws {
        let browser = makeBrowser()
        _ = try browser.createFolder(named: "新文件夹")
        XCTAssertEqual(browser.items(in: root).map(\.name), ["新文件夹"])

        let file = try write("a.txt", bytes: 3)
        let copy = try browser.duplicate(browser.item(at: file)!)
        XCTAssertEqual(copy.lastPathComponent, "a 副本.txt")
        // 显式用名称升序断言（localizedStandardCompare：空格排在 "." 之前，
        // 所以 "a 副本.txt" 在 "a.txt" 前面），不依赖默认档的时间先后。
        browser.sortKey = .name
        browser.ascending = true
        // 名称升序：中文环境下汉字排在拉丁字母之前，所以「新文件夹」仍在前，
        // 但这是名称比较的结果，不是「文件夹置顶」。
        let names = browser.items(in: root).map(\.name)
        XCTAssertEqual(names, ["新文件夹", "a 副本.txt", "a.txt"])
    }

    // MARK: - Storage

    func testStorageBucketsByTopLevelFolder() async throws {
        let browser = makeBrowser()
        let archives = try makeFolder("Archives")
        let extracted = try makeFolder("Extracted")
        try write("a.zip", bytes: 100, in: archives)
        try write("b.txt", bytes: 40, in: extracted)
        try write("c.txt", bytes: 5)

        await browser.refreshStorage()

        XCTAssertEqual(browser.storage.totalBytes, 145)
        XCTAssertEqual(browser.storage.fileCount, 3)
        XCTAssertEqual(browser.storage.bytes(in: "Archives"), 100)
        XCTAssertEqual(browser.storage.bytes(in: "Extracted"), 40)
        XCTAssertEqual(browser.storage.rootBytes, 5)
        XCTAssertEqual(browser.storage.bytes(excluding: ["Archives", "Extracted"]), 5)
        XCTAssertNotNil(browser.storage.updated)
    }

    /// 根列表里隐藏的实现细节目录（`Archives` / `Extracted`）不算「文件夹」：
    /// 它们在界面上从来不作为一行出现，数进去会让卡片数字对不上眼见的行；
    /// 但它们**里面**的目录与文件照常计数（首页把内容平铺出来，是可见的）。
    func testFolderCountSkipsHiddenContainers() async throws {
        let browser = makeBrowser(hiddenAtRoot: ["Archives", "Extracted"])
        try write("散文件.txt", bytes: 10)
        let project = try makeFolder("项目")
        try write("报告.txt", bytes: 5, in: project)

        let archives = try makeFolder("Archives")
        try write("包.zip", bytes: 20, in: archives)

        let extracted = try makeFolder("Extracted")
        let result = try makeFolder("示例", in: extracted)
        try write("a.txt", bytes: 3, in: result)

        await browser.refreshStorage()

        XCTAssertEqual(browser.storage.folderCount, 2, "只有「项目」与「Extracted/示例」是用户看得到的文件夹")
        XCTAssertEqual(browser.storage.fileCount, 4)
        XCTAssertEqual(browser.storage.totalBytes, 38)
    }

    /// 大小排序依赖目录的**递归内容字节数**：目录自身的 inode size 只有
    /// 几十字节且无意义。这里验证 walk 会把文件字节累加到每一层祖先目录。
    func testDirectoryBytesAccumulateRecursively() async throws {
        let browser = makeBrowser()
        let big = try makeFolder("大文件夹")
        let nested = try makeFolder("嵌套", in: big)
        try write("a.bin", bytes: 500, in: nested)
        try write("b.bin", bytes: 100, in: big)
        try write("c.txt", bytes: 10)

        await browser.refreshStorage()

        XCTAssertEqual(browser.folderSize(at: big), 600)
        XCTAssertEqual(browser.folderSize(at: nested), 500)
        // 空目录与未遍历路径按 0 处理。
        XCTAssertEqual(browser.folderSize(at: try makeFolder("空目录")), 0)
        // 存储统计照旧按内容字节累加（占用卡要用），但**排序不再看它**：
        // 文件夹在大小排序里一律算 0，降序时落到最后；彼此按名称、随方向倒序。
        browser.sortKey = .size
        let listed = await browser.loadListing(of: root)
        let names = listed.map(\.displayName)
        XCTAssertEqual(names, ["c.txt", "空目录", "大文件夹"], "文件夹按 0 计，降序排在最后且名称倒序")
        XCTAssertEqual(browser.storage.totalBytes, 610)
    }
}
