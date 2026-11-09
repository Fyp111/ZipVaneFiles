import XCTest
@testable import ZipVaneFiles

/// 副标题里的类型名：压缩包只报**格式**（ZIP / 7Z / GZ…），绝不报类别
/// （「压缩包」）。类别名在压缩项目之间毫无区分度，而且会和列表徽标打架——
/// 同一屏里出现「ZIP」和「压缩包」两种标签，看起来像两类东西。
final class FileItemDetailTests: XCTestCase {

    private func item(_ name: String, isDirectory: Bool = false) -> FileItem {
        let url = URL(fileURLWithPath: "/tmp/" + name)
        return FileItem(
            url: url,
            isDirectory: isDirectory,
            size: 1024,
            modified: Date(timeIntervalSince1970: 0),
            kind: isDirectory ? .folder : FileKind.inferred(for: url)
        )
    }

    func testArchiveDetailNamesFormat() {
        XCTAssertTrue(item("相册.zip").detail.hasSuffix("· ZIP"))
        XCTAssertTrue(item("包.7z").detail.hasSuffix("· 7Z"))
        XCTAssertTrue(item("备份.rar").detail.hasSuffix("· RAR"))
        // 复合后缀按容器缩写，不能退化成「TAR」或「GZ」以外的类别名。
        XCTAssertTrue(item("备份.tar.gz").detail.hasSuffix("· GZ"))
    }

    func testArchiveDetailNeverSaysCategoryName() {
        for name in ["相册.zip", "包.7z", "备份.tar.gz", "镜像.iso"] {
            XCTAssertFalse(item(name).detail.contains("压缩包"), name)
        }
    }

    /// 我们认识但还解不了的容器（iso / cab）：如实显示扩展名，也不是类别名。
    func testUnsupportedArchiveFallsBackToExtension() {
        XCTAssertTrue(item("镜像.iso").detail.hasSuffix("· ISO"))
        XCTAssertTrue(item("安装包.cab").detail.hasSuffix("· CAB"))
    }

    /// 非压缩包维持类别名，不受这次改动影响。
    func testNonArchiveKeepsCategoryLabel() {
        XCTAssertTrue(item("照片.jpg").detail.hasSuffix("· 图片"))
        XCTAssertTrue(item("笔记.txt").detail.hasSuffix("· 文本"))
        XCTAssertTrue(item("文件夹", isDirectory: true).detail == "文件夹")
    }
}
