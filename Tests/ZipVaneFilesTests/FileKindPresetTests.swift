import XCTest
@testable import ZipVaneFiles

/// `FileKind` 的内置词表：工厂只发 `Preset`，`id` 与 `preset` 必须同源。
/// 这层测试挡住「工厂里又冒出一个手写 id」的回归——预览层是按 preset 穷举的。
final class FileKindPresetTests: XCTestCase {

    func testFactoryEmitsPresetForEveryBuiltinKind() {
        let cases: [(String, FileKind.Preset)] = [
            ("photo.png", .image),
            ("movie.mp4", .video),
            ("song.mp3", .audio),
            ("paper.pdf", .pdf),
            ("data.json", .json),
            ("code.swift", .sourceCode),
            ("notes.txt", .text),
            ("sheet.csv", .csv),
            ("bundle.zip", .archive),
            ("contract.docx", .office),
            ("type.ttf", .font)
        ]
        for (name, expected) in cases {
            let kind = FileKind.inferred(for: URL(fileURLWithPath: "/tmp/\(name)"))
            XCTAssertEqual(kind.preset, expected, name)
            XCTAssertEqual(kind.id, expected.rawValue, name)
        }
    }

    func testFolderAndUnknownCarryTheirPreset() {
        XCTAssertEqual(FileKind.folder.preset, .folder)
        XCTAssertEqual(FileKind.folder.id, FileKind.Preset.folder.rawValue)
        XCTAssertEqual(FileKind.unknown.preset, .unknown)
        XCTAssertTrue(FileKind.unknown.isUnknown)
    }

    func testHostProvidedKindKeepsFreeFormID() {
        let custom = FileKind(
            id: "com.example.custom",
            displayName: "自定义",
            symbolName: "doc",
            category: .document
        )
        XCTAssertNil(custom.preset)
        XCTAssertEqual(custom.id, "com.example.custom")
    }
}
