import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// TransferControls.swift
// 账本 .sql 导入 / 导出控件，放在 AllScreen 顶部，依赖 @EnvironmentObject LedgerStore。
// LedgerStore 约定接口（由其他部分实现）：
//   func exportSQL() async throws -> URL   // temp/CheckSub-export-<UUID>/CheckSub-YYYY-MM-DD.sql
//   func importSQL(from url: URL) async throws
//   var demo: Bool

extension UTType {
    /// 可互通的纯文本 SQL；系统未声明 .sql 时退回 plainText。
    static let checkSubSQL = UTType(filenameExtension: "sql", conformingTo: .plainText) ?? .plainText
}

/// 点按区高度：iPhone 按 44pt，Mac 保持紧凑。
enum TransferMetrics {
    #if os(macOS)
    static let tapHeight: CGFloat = 28
    static let minButtonWidth: CGFloat = 88
    static let cardPadding: CGFloat = 10
    #else
    static let tapHeight: CGFloat = 44
    static let minButtonWidth: CGFloat = 0
    static let cardPadding: CGFloat = 12
    #endif
}

/// macOS text styles are about 10 pt, so the Mac sizes are explicit; iPhone keeps its text styles.
enum TransferFont {
    #if os(macOS)
    static var button: Font { .system(size: 15, weight: .medium) }
    static var body: Font { .system(size: 14) }
    static var note: Font { .system(size: 13) }
    #else
    static var button: Font { .subheadline.weight(.medium) }
    static var body: Font { .footnote }
    static var note: Font { .caption }
    #endif
}

/// Explanatory text per platform: the Mac saves through a save panel and shares from a menu.
enum TransferCopy {
    #if os(macOS)
    /// Mac convention: a button that opens a panel ends with an ellipsis.
    static var importTitle: String { L10n.text("Import…", "导入…") }
    static var saveTitle: String { L10n.text("Save…", "保存…") }
    static var replaceNote: String { L10n.text("Importing replaces the ledger on this Mac. You’ll be asked to confirm first.", "导入会替换本机账本，替换前会再次确认。") }
    static var exportNote: String { L10n.text("This is a plain-text .sql file that includes subscription notes, payment methods and custom icons. Keep it safe. It isn’t shared automatically; you choose where to save it in the save panel.", "这是明文 .sql 文件，含订阅备注、付款方式和自定义图标，请妥善保管。不会自动分享，保存位置由你在保存面板中选择。") }
    static var saveHint: String { L10n.text("Opens a save panel where you choose a location, such as the Downloads folder", "打开保存面板，选择保存位置，例如「下载」文件夹") }
    static var shareHint: String { L10n.text("Opens the share menu or AirDrop so you choose who receives it", "打开分享菜单或隔空投送，由你选择发送对象") }
    #else
    static var importTitle: String { L10n.text("Import", "导入") }
    static var saveTitle: String { L10n.text("Save", "保存") }
    static var replaceNote: String { L10n.text("Importing replaces the ledger on this device.", "导入将替换本机账本。") }
    static var exportNote: String { L10n.text("This is a plain-text .sql file that includes subscription notes, payment methods and custom icons. Keep it safe. It isn’t shared automatically; you save or share it yourself.", "这是明文 .sql 文件，含订阅备注、付款方式和自定义图标，请妥善保管；不会自动分享，保存或分享需你手动点按。") }
    static var saveHint: String { L10n.text("Choose where to save, such as the Files app or iCloud Drive", "选择保存位置，例如文件 App 或 iCloud 云盘") }
    static var shareHint: String { L10n.text("Opens the system share sheet or AirDrop so you choose who receives it", "打开系统分享面板或隔空投送，由你选择发送对象") }
    #endif
}

extension Color {
    /// 卡片背景：UIKit 与 AppKit 的系统色名称不同，这里统一。
    static var transferCard: Color {
        #if os(macOS)
        return Color(nsColor: .controlBackgroundColor)
        #else
        return Color(uiColor: .secondarySystemGroupedBackground)
        #endif
    }
}

/// 自绘按钮样式：最小高度由 TransferMetrics 决定，整个区域都可点按。
private struct TransferButtonStyle: ButtonStyle {
    #if os(macOS)
    /// Mac buttons keep their natural width instead of stretching across a wide window.
    var expands = false
    #else
    var expands = true
    #endif
    var secondary = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        #if os(macOS)
        return MacActionButtonStyle(tone: secondary ? .neutral : .accent, bordered: true, rank: secondary ? .secondary : .primary)
            .makeBody(configuration: configuration)
            .font(TransferFont.button)
        #else
        return configuration.label
            .font(TransferFont.button)
            .padding(.horizontal, 12)
            .frame(minWidth: expands ? nil : TransferMetrics.minButtonWidth,
                   maxWidth: expands ? CGFloat.infinity : nil, minHeight: TransferMetrics.tapHeight)
            #if os(macOS)
            .foregroundStyle(Color.tabSelectedText)
            #else
            .foregroundStyle(.tint)
            #endif
            .background(.tint.opacity(configuration.isPressed ? 0.24 : 0.12), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.4)
        #endif
    }
}

// MARK: - File helpers

/// 导入前复制到应用临时目录的文件。`directory` 是我们自己创建的唯一目录，用完后整体删除。
struct StagedImport: Identifiable, Equatable, Sendable {
    let id = UUID()
    let file: URL
    let directory: URL
    let name: String
    let bytes: Int64
}

enum TransferIssue: LocalizedError {
    case emptyFile, notAFile, cannotCreateTemp, exportMissing

    var errorDescription: String? {
        switch self {
        case .emptyFile: return L10n.text("The selected file is empty.", "所选文件是空的。")
        case .notAFile: return L10n.text("The selected item isn’t a file.", "所选项目不是文件。")
        case .cannotCreateTemp: return L10n.text("Couldn’t create a temporary file. Check the available storage space.", "无法创建临时文件，请检查设备可用空间。")
        case .exportMissing: return L10n.text("The export file wasn’t created. Try again.", "导出文件没有生成，请重试。")
        }
    }
}

enum TransferFiles {
    private static let chunkSize = 1 << 20

    /// 文件选择器接受的类型：.sql 扩展名（可能是系统动态类型）和一般纯文本。
    static let importTypes: [UTType] = {
        var types: [UTType] = [.checkSubSQL]
        if let bare = UTType(filenameExtension: "sql"), !types.contains(bare) { types.append(bare) }
        for type in [UTType.plainText, .utf8PlainText] where !types.contains(type) { types.append(type) }
        return types
    }()

    private static var tempRoot: URL {
        FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
    }

    static func sizeText(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file).locale(L10n.language.locale))
    }

    /// 在后台线程调用。先取得 security-scoped 访问，再用 NSFileCoordinator 协调读取
    /// （iCloud 未下载的文件会在此时下载），按 1 MiB 分块复制到唯一临时目录，内存占用恒定；
    /// 每块之间检查取消。失败或取消时删除半成品目录。
    static func stage(_ source: URL) throws -> StagedImport {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        let directory = tempRoot.appendingPathComponent("CheckSubImport-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let destination = directory.appendingPathComponent("import.sql", isDirectory: false)
        var copied: Int64 = 0
        do {
            var coordinationError: NSError?
            var copyError: Error?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: source, options: [.withoutChanges], error: &coordinationError) { readable in
                do { copied = try copy(readable, to: destination) } catch { copyError = error }
            }
            if let copyError { throw copyError }
            if let coordinationError { throw coordinationError }
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
        return StagedImport(file: destination, directory: directory, name: source.lastPathComponent, bytes: copied)
    }

    private static func copy(_ source: URL, to destination: URL) throws -> Int64 {
        if try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true { throw TransferIssue.notAFile }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else { throw TransferIssue.cannotCreateTemp }
        let input = try FileHandle(forReadingFrom: source)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? input.close(); try? output.close() }
        var total: Int64 = 0
        while true {
            try Task.checkCancellation()
            let finished: Bool = try autoreleasepool { () throws -> Bool in
                guard let data = try input.read(upToCount: chunkSize), !data.isEmpty else { return true }
                try output.write(contentsOf: data)
                total += Int64(data.count)
                return false
            }
            if finished { break }
        }
        guard total > 0 else { throw TransferIssue.emptyFile }
        return total
    }

    /// 确认 LedgerStore 返回的是真实存在的普通文件，并返回字节数。
    static func validateExport(_ url: URL) throws -> Int64 {
        guard url.isFileURL,
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true else { throw TransferIssue.exportMissing }
        return Int64(values.fileSize ?? 0)
    }

    /// macOS 保存：在 NSSavePanel 选定的位置，用 NSFileCoordinator 协调写入并分块复制（后台线程调用）。
    static func saveCopy(_ source: URL, to destination: URL) throws {
        let scoped = destination.startAccessingSecurityScopedResource()
        defer { if scoped { destination.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: destination, options: [.forReplacing], error: &coordinationError) { writable in
            do { _ = try copy(source, to: writable) } catch { copyError = error }
        }
        if let copyError { throw copyError }
        if let coordinationError { throw coordinationError }
    }

    /// 只删除 temp 直接子目录 CheckSub-export-<UUID>/（导出文件所在目录）；其他任何位置都什么都不删。
    static func discardExport(_ file: URL) {
        guard let target = removalTarget(for: file) else { return }
        try? FileManager.default.removeItem(at: target)
    }

    static func remove(_ directory: URL) {
        try? FileManager.default.removeItem(at: directory)
    }

    private static let exportPrefix = "CheckSub-export-"

    /// 文件的父目录必须直接位于 temp 下，名称为 CheckSub-export-<UUID>，且自身不是符号链接。
    private static func removalTarget(for file: URL) -> URL? {
        let directory = file.deletingLastPathComponent()
        let name = directory.lastPathComponent
        guard name.hasPrefix(exportPrefix),
              UUID(uuidString: String(name.dropFirst(exportPrefix.count))) != nil else { return nil }
        let parent = directory.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        guard parent.path == tempRoot.path else { return nil }
        let target = parent.appendingPathComponent(name, isDirectory: true)
        guard let values = try? target.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              values.isDirectory == true, values.isSymbolicLink != true else { return nil }
        return target
    }
}

// MARK: - Model

struct ExportedFile: Identifiable, Equatable {
    let id = UUID()
    let file: URL
    let bytes: Int64
    var name: String { file.lastPathComponent }
}

/// 持有导出文件的生命周期：模型释放时兜底删除其唯一临时目录。
private final class ExportLease: @unchecked Sendable {
    private let lock = NSLock()
    private var file: URL?
    func replace(with new: URL?) -> URL? {
        lock.lock(); defer { lock.unlock() }
        let old = file
        file = new
        return old
    }
    deinit { if let file { TransferFiles.discardExport(file) } }
}

@MainActor
final class TransferModel: ObservableObject {
    enum Busy: Equatable { case idle, reading, importing, exporting, saving }
    struct Notice: Identifiable, Equatable {
        let id = UUID()
        let message: () -> String
        let failed: Bool
        var text: String { message() }
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    }

    @Published private(set) var busy = Busy.idle
    @Published var importerShown = false
    @Published var exporterShown = false
    @Published private(set) var staged: StagedImport?
    @Published private(set) var exported: ExportedFile?
    @Published private(set) var notice: Notice?

    private var job: Task<Void, Never>?
    private let lease = ExportLease()

    /// 任何一步进行中（含系统选择器和确认框）都不允许开始新操作。
    var locked: Bool { busy != .idle || importerShown || exporterShown || staged != nil }
    /// 读取与导出只读账本，可以安全取消；替换账本的导入阶段不提供取消。
    var canCancel: Bool { busy == .reading || busy == .exporting }

    func clearNotice() { notice = nil }
    func cancel() { if canCancel { job?.cancel() } }

    // MARK: Import

    func requestImport(demo: Bool) {
        guard !demo else { return say(L10n.text("The sample ledger is read-only. Leave the sample ledger before importing.", "示例账本只读，请先退出示例再导入。"), failed: true) }
        guard !locked else { return }
        notice = nil
        importerShown = true
    }

    func importerFinished(_ result: Result<[URL], Error>) {
        importerShown = false
        switch result {
        case .failure(let error):
            fail(L10n.text("Couldn’t open the selected file", "无法打开所选文件"), error)
        case .success(let urls):
            guard let url = urls.first, busy == .idle, staged == nil else { return }
            busy = .reading
            job = Task { [weak self] in
                do {
                    let item = try await TransferModel.background { try TransferFiles.stage(url) }
                    if Task.isCancelled { TransferFiles.remove(item.directory); self?.cancelled(); return }
                    guard let self else { TransferFiles.remove(item.directory); return }
                    self.staged = item
                    self.busy = .idle
                } catch is CancellationError {
                    self?.cancelled()
                } catch {
                    self?.fail(L10n.text("Couldn’t read the selected file", "无法读取所选文件"), error)
                }
            }
        }
    }

    /// 确认框被取消或关闭：丢弃已复制的临时文件，账本保持原样。
    func discardStaged() {
        guard let item = staged, busy == .idle else { return }
        staged = nil
        TransferFiles.remove(item.directory)
    }

    func confirmImport(_ item: StagedImport, into store: LedgerStore) {
        guard busy == .idle, staged?.id == item.id else { return }
        staged = nil
        busy = .importing
        // 导入任务不随视图消失而取消，临时目录在结束时（成功、失败或取消）统一删除。
        job = Task { [weak self] in
            defer { TransferFiles.remove(item.directory) }
            do {
                try await store.importSQL(from: item.file)
                self?.finish(L10n.text("Ledger replaced with “" + item.name + "”.", "已用「" + item.name + "」替换账本。"), failed: false)
            } catch is CancellationError {
                await store.refresh()
                self?.cancelled(L10n.text("Import canceled. The current ledger was reloaded.", "导入已取消，已重新载入当前账本。"))
            } catch {
                self?.fail(L10n.text("Import failed. Your existing ledger was kept", "导入失败，现有账本已保留"), error)
            }
        }
    }

    // MARK: Export

    func requestExport(from store: LedgerStore) {
        guard !store.demo else { return say(L10n.text("The sample ledger doesn’t contain your data. Leave the sample ledger before exporting.", "示例账本不含你的数据，请先退出示例再导出。"), failed: true) }
        guard !locked else { return }
        notice = nil
        busy = .exporting
        job = Task { [weak self] in
            var produced: URL?
            do {
                let url = try await store.exportSQL()
                produced = url
                try Task.checkCancellation()
                let bytes = try TransferFiles.validateExport(url)
                guard let self else { throw CancellationError() }
                produced = nil
                self.adopt(ExportedFile(file: url, bytes: bytes))
            } catch is CancellationError {
                if let produced { TransferFiles.discardExport(produced) }
                self?.cancelled()
            } catch {
                if let produced { TransferFiles.discardExport(produced) }
                self?.fail(L10n.text("Export failed", "导出失败"), error)
            }
        }
    }

    private func adopt(_ file: ExportedFile) {
        let old = lease.replace(with: file.file)
        exported = file
        busy = .idle
        notice = nil
        if let old, old != file.file { TransferFiles.discardExport(old) }
    }

    /// 用户点「完成」：只删除导出文件所在的唯一目录。保存面板打开时不可删除。
    func dismissExport() {
        guard !exporterShown, busy == .idle else { return }
        exported = nil
        if let old = lease.replace(with: nil) { TransferFiles.discardExport(old) }
    }

    // MARK: Save

    /// iPhone：弹出 UIDocumentPickerViewController（见 ExportPicker）；Mac：NSSavePanel。
    /// 都只引用真实命名的导出文件，保存位置由用户在系统面板里选择。
    func requestSave() {
        guard let item = exported, !locked else { return }
        guard (try? TransferFiles.validateExport(item.file)) != nil else {
            exported = nil
            if let old = lease.replace(with: nil) { TransferFiles.discardExport(old) }
            return say(L10n.text("The export file no longer exists. Export again.", "导出文件已不存在，请重新导出。"), failed: true)
        }
        notice = nil
        exporterShown = true
        #if os(macOS)
        presentSavePanel(for: item)
        #endif
    }

    func saveFinished(_ result: Result<URL, Error>) {
        exporterShown = false
        switch result {
        case .success(let url): say(L10n.text("Saved to “\(url.lastPathComponent)”.", "已保存到「\(url.lastPathComponent)」。"), failed: false)
        case .failure(let error): fail(L10n.text("Save failed", "保存失败"), error)
        }
    }

    func saveCancelled() { exporterShown = false }

    #if os(macOS)
    private func presentSavePanel(for item: ExportedFile) {
        let panel = NSSavePanel()
        panel.title = L10n.text("Save Ledger Export", "保存账本导出")
        panel.allowedContentTypes = [.checkSubSQL]
        panel.nameFieldStringValue = item.name
        panel.canCreateDirectories = true
        panel.begin { [weak self] response in
            let target = response == .OK ? panel.url : nil
            Task { @MainActor in self?.copySaved(item, to: target) }
        }
    }

    /// 面板确认后在后台协调复制；复制期间 busy == .saving，其他操作都被锁定。
    private func copySaved(_ item: ExportedFile, to target: URL?) {
        exporterShown = false
        guard let target else { return }
        busy = .saving
        job = Task { [weak self] in
            do {
                try await TransferModel.background { try TransferFiles.saveCopy(item.file, to: target) }
                self?.finish(L10n.text("Saved to “\(target.lastPathComponent)”.", "已保存到「\(target.lastPathComponent)」。"), failed: false)
            } catch {
                self?.fail(L10n.text("Save failed", "保存失败"), error)
            }
        }
    }
    #endif

    // MARK: Helpers

    private func say(_ text: @escaping @autoclosure () -> String, failed: Bool) {
        notice = Notice(message: text, failed: failed)
    }
    private func finish(_ text: @escaping @autoclosure () -> String, failed: Bool) {
        busy = .idle
        say(text(), failed: failed)
    }
    private func cancelled(_ text: @escaping @autoclosure () -> String = L10n.text("Canceled. Your ledger wasn’t changed.", "已取消，账本没有改动。")) { finish(text(), failed: false) }

    private func fail(_ lead: @escaping @autoclosure () -> String, _ error: Error) {
        busy = .idle
        if (error as? CocoaError)?.code == .userCancelled { return }
        say(lead() + L10n.text(": ", "：") + error.localizedDescription, failed: true)
    }

    /// 在后台线程执行阻塞工作；任务被取消时转发给内部任务。
    nonisolated private static func background<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        let task = Task.detached(priority: .userInitiated) { try work() }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

}

// MARK: - Save picker (iPhone)

#if !os(macOS)
/// 用 UIDocumentPickerViewController(forExporting:asCopy:) 保存导出文件的副本。
/// 传入的是真实命名的 CheckSub-YYYY-MM-DD.sql 文件 URL，不经过 SwiftUI Transferable。
struct ExportPicker: UIViewControllerRepresentable {
    let file: URL
    let onPicked: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPicked: onPicked, onCancel: onCancel) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPicked: (URL) -> Void
        let onCancel: () -> Void
        init(onPicked: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPicked = onPicked
            self.onCancel = onCancel
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPicked(url) } else { onCancel() }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onCancel() }
    }
}
#endif

// MARK: - View
struct TransferControls: View {
    @EnvironmentObject private var store: LedgerStore
    @StateObject private var model = TransferModel()
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        card
            .modifier(SavePresenter(model: model))
            .confirmationDialog(L10n.text("Replace the Current Ledger?", "替换当前账本？"), isPresented: confirmShown, titleVisibility: .visible, presenting: model.staged) { item in
                Button(L10n.text("Replace Ledger and Import", "替换账本并导入"), role: .destructive) { model.confirmImport(item, into: store) }
                    .accessibilityIdentifier("transfer.confirm")
                Button(L10n.text("Cancel", "取消"), role: .cancel) { model.discardStaged() }
            } message: { item in
                Text(confirmMessage(item))
            }
            .onChange(of: model.notice) { _, new in
                if let new { AccessibilityNotification.Announcement(new.text).post() }
            }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            #if os(macOS)
            // Mac：只留两个轻量按钮，靠右；导入替换说明放进悬停提示，确认对话框里再次明确。
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                buttons.fixedSize()
            }
            #else
            buttons
            #endif
            if model.busy != .idle { progress }
            if let file = model.exported { exportRow(file) }
            if let notice = model.notice { noticeRow(notice) }
            #if !os(macOS)
            Text(TransferCopy.replaceNote)
                .font(TransferFont.note)
                .foregroundStyle(.secondary)
            #endif
        }
        .padding(idleOnMac ? 0 : TransferMetrics.cardPadding)
        .background(idleOnMac ? Color.clear : Color.transferCard, in: .rect(cornerRadius: 12))
    }

    /// Mac 空闲时只显示两个按钮，不画卡片底；有进度、导出结果或提示时才出现面板。
    private var idleOnMac: Bool {
        #if os(macOS)
        return model.busy == .idle && model.exported == nil && model.notice == nil
        #else
        return false
        #endif
    }

    private func confirmMessage(_ item: StagedImport) -> String {
        let size = TransferFiles.sizeText(item.bytes)
        return L10n.text("This replaces all existing subscriptions, notes, payment methods and custom icons with the contents of “\(item.name)” (\(size)). This can’t be undone. If the file isn’t valid, your ledger won’t change.", "将用「\(item.name)」（\(size)）替换现有全部订阅、备注、付款方式和自定义图标，无法撤销。文件无效时现有账本不会改动。")
    }

    private var confirmShown: Binding<Bool> {
        Binding(get: { model.staged != nil }, set: { if !$0 { model.discardStaged() } })
    }

    private var layout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    private var buttons: some View {
        layout {
            Button { model.requestImport(demo: store.demo) } label: {
                #if os(macOS)
                HStack(spacing: 6) {
                    MacGlyph(kind: .importTray, size: 16)
                    Text(TransferCopy.importTitle)
                }
                #else
                Label(TransferCopy.importTitle, systemImage: "tray.and.arrow.down")
                #endif
            }
            .disabled(model.locked)
            .accessibilityIdentifier("transfer.import")
            .help(TransferCopy.replaceNote)
            .accessibilityHint(L10n.text("Choose a .sql file. You’ll confirm before the ledger is replaced", "选择 .sql 文件；替换账本前会先让你确认"))
            .fileImporter(isPresented: $model.importerShown,
                          allowedContentTypes: TransferFiles.importTypes,
                          allowsMultipleSelection: false,
                          onCompletion: { model.importerFinished($0) })

            Button { model.requestExport(from: store) } label: {
                #if os(macOS)
                HStack(spacing: 6) {
                    MacGlyph(kind: .exportTray, size: 16)
                    Text(L10n.text("Export", "导出"))
                }
                #else
                Label(L10n.text("Export", "导出"), systemImage: "tray.and.arrow.up")
                #endif
            }
            .disabled(model.locked)
            .accessibilityIdentifier("transfer.export")
            .help(L10n.text("Export as a plain-text .sql file. It isn’t shared automatically.", "导出为明文 .sql 文件，不会自动分享。"))
            .accessibilityHint(L10n.text("Creates a .sql file with notes, payment methods and custom icons. It isn’t shared automatically", "生成包含备注、付款方式和自定义图标的 .sql 文件，不会自动分享"))
        }
        .buttonStyle(TransferButtonStyle())
    }

    private var progressText: String {
        switch model.busy {
        case .reading: return L10n.text("Reading file…", "正在读取文件…")
        case .importing: return L10n.text("Importing. Don’t quit…", "正在导入，请勿退出…")
        case .exporting: return L10n.text("Creating export file…", "正在生成导出文件…")
        case .saving: return L10n.text("Saving…", "正在保存…")
        case .idle: return ""
        }
    }

    private var progress: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(progressText).font(TransferFont.body)
            Spacer(minLength: 0)
            if model.canCancel {
                Button(L10n.text("Cancel", "取消")) { model.cancel() }
                    .buttonStyle(TransferButtonStyle(expands: false, secondary: true))
                    .accessibilityIdentifier("transfer.cancel")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func exportRow(_ file: ExportedFile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: L10n.text("Created \(file.name) (\(TransferFiles.sizeText(file.bytes)))", "已生成 \(file.name)（\(TransferFiles.sizeText(file.bytes))）"))
                .font(TransferFont.body)
                .lineLimit(2)
            Text(TransferCopy.exportNote)
                .font(TransferFont.note)
                .foregroundStyle(.secondary)
            exportActions(file)
        }
    }

    private func exportActions(_ file: ExportedFile) -> some View {
        layout {
            Button { model.requestSave() } label: {
                #if os(macOS)
                HStack(spacing: 6) { MacGlyph(kind: .folder, size: 16); Text(TransferCopy.saveTitle) }
                #else
                Label(TransferCopy.saveTitle, systemImage: "folder")
                #endif
            }
                .accessibilityIdentifier("transfer.save")
                .accessibilityHint(TransferCopy.saveHint)
            ShareLink(item: file.file, preview: SharePreview(file.name)) {
                #if os(macOS)
                HStack(spacing: 6) { MacGlyph(kind: .exportTray, size: 16); Text(L10n.text("Share", "分享")) }
                #else
                Label(L10n.text("Share", "分享"), systemImage: "square.and.arrow.up")
                #endif
            }
            .buttonStyle(TransferButtonStyle(secondary: true))
            .accessibilityIdentifier("transfer.share")
            .accessibilityHint(TransferCopy.shareHint)
            Button { model.dismissExport() } label: {
                #if os(macOS)
                HStack(spacing: 6) { MacGlyph(kind: .check, size: 16); Text(L10n.text("Done", "完成")) }
                #else
                Text(L10n.text("Done", "完成"))
                #endif
            }
                .buttonStyle(TransferButtonStyle(secondary: true))
                .accessibilityIdentifier("transfer.done")
                .accessibilityHint(L10n.text("Deletes this temporary export file", "删除这个临时导出文件"))
        }
        .buttonStyle(TransferButtonStyle())
        .disabled(model.locked)
    }

    private func noticeRow(_ notice: TransferModel.Notice) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: notice.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(notice.failed ? Color.orange : Color.green)
                .accessibilityHidden(true)
            Text(notice.text).font(TransferFont.body).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            #if os(macOS)
            MacIconAction(kind: .clear, label: L10n.text("Dismiss Message", "关闭提示"), help: L10n.text("Dismiss Message", "关闭提示")) { model.clearNotice() }
                .accessibilityIdentifier("transfer.dismissNotice")
            #else
            Button { model.clearNotice() } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .frame(minWidth: TransferMetrics.tapHeight, minHeight: TransferMetrics.tapHeight)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.text("Dismiss Message", "关闭提示"))
            .accessibilityIdentifier("transfer.dismissNotice")
            #endif
        }
    }
}

/// iPhone：用 sheet 承载 UIDocumentPickerViewController；Mac 的 NSSavePanel 由模型直接弹出，这里不附加任何东西。
private struct SavePresenter: ViewModifier {
    @ObservedObject var model: TransferModel

    func body(content: Content) -> some View {
        #if os(macOS)
        content
        #else
        content.sheet(isPresented: $model.exporterShown, onDismiss: { model.saveCancelled() }) {
            if let file = model.exported?.file {
                ExportPicker(file: file,
                             onPicked: { model.saveFinished(.success($0)) },
                             onCancel: { model.saveCancelled() })
                    .ignoresSafeArea()
            }
        }
        #endif
    }
}
