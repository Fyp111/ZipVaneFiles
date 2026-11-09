import SwiftUI
import ZipVaneFoundation
import ZipVaneFiles
import ZipVaneL10n

/// Ready-made 「属性」 sheet: size (with exact bytes), type and extension,
/// image dimensions, media duration, recursive counts, timestamps and location.
/// Presented as a sheet, it sizes itself with medium/large detents.
public struct FilePropertiesView: View {
    public let item: FileItem
    /// Browser root, used to show a relative location.
    public var root: URL?
    /// Maps internal folder names to user-facing labels.
    public var displayName: (String) -> String

    @Environment(\.dismiss) private var dismiss
    @State private var attributes: FileAttributes?

    public init(
        item: FileItem,
        root: URL? = nil,
        displayName: @escaping (String) -> String = { $0 }
    ) {
        self.item = item
        self.root = root
        self.displayName = displayName
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: item.isDirectory ? "folder.fill" : item.kind.symbolName)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.tint)
                            .frame(width: 52, height: 52)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.displayName)
                                .font(.headline)
                                .lineLimit(2)
                            Text(typeSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section(L10n.tr("基本信息")) {
                    if let attributes {
                        LabeledContent(L10n.tr("大小"), value: FileSizeFormat.detailed(attributes.size))
                        if attributes.pixelWidth != nil {
                            LabeledContent(L10n.tr("尺寸"), value: dimensionText(attributes))
                        }
                        if let seconds = attributes.durationSeconds {
                            LabeledContent(L10n.tr("时长"), value: Self.durationText(seconds))
                        }
                        if let folders = attributes.folderCount, let files = attributes.fileCount {
                            LabeledContent(L10n.tr("包含内容"), value: L10n.tr("%lld 个文件夹 · %lld 个文件", folders, files))
                        }
                        LabeledContent(L10n.tr("创建时间"), value: Self.dateText(attributes.created))
                        LabeledContent(L10n.tr("修改时间"), value: Self.dateText(attributes.modified))
                        if attributes.isHidden {
                            LabeledContent(L10n.tr("隐藏文件"), value: L10n.tr("是"))
                        }
                    } else {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    }
                }

                if let location {
                    Section(L10n.tr("位置")) {
                        Text(location)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle(L10n.tr("属性"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("完成")) { dismiss() }
                }
            }
            .task { await load() }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #endif
    }

    private var location: String? {
        let path = attributes?.relativePath ?? root.map { FileOperations.relativePath(of: item.url, in: $0) }
        guard let path, !path.isEmpty else { return attributes == nil ? nil : "/" }
        var components = path.split(separator: "/").map(String.init)
        if !components.isEmpty {
            components[0] = displayName(components[0])
        }
        return components.joined(separator: "/")
    }

    /// Header line under the file name: `图片（PNG）` or just `文件夹`.
    private var typeSummary: String {
        guard let attributes else { return item.kind.displayName }
        guard !attributes.isDirectory, !attributes.fileExtension.isEmpty else {
            return attributes.kind.displayName
        }
        return "\(attributes.kind.displayName)（\(attributes.fileExtension.uppercased())）"
    }

    private func dimensionText(_ attributes: FileAttributes) -> String {
        guard let width = attributes.pixelWidth, let height = attributes.pixelHeight else {
            return "—"
        }
        return L10n.tr("%lld × %lld 像素", width, height)
    }

    private func load() async {
        let item = self.item
        let root = self.root
        let result = await Task.detached(priority: .userInitiated) {
            await FileOperations.attributes(of: item.url, kind: item.kind, root: root)
        }.value
        attributes = result
    }

    /// 数值型日期串（`yyyy-MM-dd HH:mm`）各语言一致，固定用 POSIX locale
    /// （zh_CN 在部分区域设置下会把数字换成当地写法）。Formatter 复用一份：
    /// 它的构造成本高，此前每次 body 都新建两个。
    private static let dateLabelFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private static func dateText(_ date: Date?) -> String {
        guard let date else { return "—" }
        return dateLabelFormatter.string(from: date)
    }

    /// `1:02:03` 超过一小时；`02:03` 一小时内；`45 秒` 不足一分钟。
    static func durationText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        guard total > 0 else { return L10n.tr("不足 1 秒") }
        if total >= 3_600 {
            return String(format: "%d:%02d:%02d", total / 3_600, total / 60 % 60, total % 60)
        }
        if total >= 60 {
            return String(format: "%d:%02d", total / 60, total % 60)
        }
        return L10n.tr("%lld 秒", total)
    }
}
