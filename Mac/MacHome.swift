#if os(macOS)
import SwiftUI
import AppKit
import CoreServices

// MARK: - 菜单与视图之间的通知
extension Notification.Name {
    static let macNewSubscription = Notification.Name("checksub.mac.newSubscription")
    static let macShowTab = Notification.Name("checksub.mac.showTab")
    static let macShiftMonth = Notification.Name("checksub.mac.shiftMonth")
    static let macSaveNow = Notification.Name("checksub.mac.saveNow")
    static let macManagePayments = Notification.Name("checksub.mac.managePayments")
    static let macFocusSearch = Notification.Name("checksub.mac.focusSearch")
    static let macToggleTheme = Notification.Name("checksub.mac.toggleTheme")
    static let macWidgetSettings = Notification.Name("checksub.mac.widgetSettings")
}

enum MacAction {
    @MainActor static func post(_ name: Notification.Name, _ object: Any? = nil) {
        if name != .macToggleTheme,
           NSApp.modalWindow != nil || NSApp.keyWindow?.sheetParent != nil || NSApp.mainWindow?.attachedSheet != nil { return }
        NotificationCenter.default.post(name: name, object: object)
    }
}

/// App-drawn controls such as date pickers follow the app language, not the Mac's language or region.
/// The time zone still follows the system; system panels (open/save, share, permission prompts) stay native.
enum MacLanguage {
    static func calendar(_ language: LedgerLanguage) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = language.locale
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }
}

extension View {
    func macLocalized(_ language: LedgerLanguage) -> some View {
        environment(\.locale, language.locale)
            .environment(\.calendar, MacLanguage.calendar(language))
            .environment(\.timeZone, .autoupdatingCurrent)
    }

}

enum MacWidgetRegistration {
    // A mounted installer or a developer build must never claim the installed widget.
    @discardableResult
    static func refresh(force: Bool = false) -> Bool {
        let app = Bundle.main
        let url = app.bundleURL.resolvingSymlinksInPath()
        let installed = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        let isInstalled = installed.contains { directory in
            url.path.hasPrefix(directory.resolvingSymlinksInPath().path + "/")
        }
        guard isInstalled, let build = app.infoDictionary?["CFBundleVersion"] as? String else { return false }
        let key = "widgetRegisteredInstall"
        let installation = build + "|" + url.path
        guard force || UserDefaults.standard.string(forKey: key) != installation,
              LSRegisterURL(url as CFURL, true) == noErr else { return false }
        UserDefaults.standard.set(installation, forKey: key)
        return true
    }
}

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if MacWidgetRegistration.refresh() { WidgetSnapshot.reload() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// ⌘Q 时先由 MacAutosave 提交仍在编辑中的有效输入，再决定是否退出。
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MacAutosave.requestTermination(sender)
    }
}

/// The title bar and toolbar material belong to the NSWindow, outside the SwiftUI content.
struct MacWindowAppearance: NSViewRepresentable {
    let scheme: ColorScheme?

    final class Anchor: NSView {
        var requested: NSAppearance?
        func apply() {
            guard let window else { return }
            if NSApp.appearance?.name != requested?.name { NSApp.appearance = requested }
            if window.appearance?.name != requested?.name { window.appearance = requested }
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {
        view.requested = scheme.flatMap { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua) }
        view.apply()
    }
}

// MARK: - 菜单命令
private struct MacCommandScope: Equatable {
    let tab: AppTab
    let editable: Bool
}

private extension FocusedValues {
    @Entry var ledgerScope: MacCommandScope?
}

struct MacLedgerCommands: Commands {
    @FocusedValue(\.ledgerScope) private var scope
    @ObservedObject var store: LedgerStore
    @Environment(\.openSettings) private var openSettings

    init(store: LedgerStore) { self.store = store }

    var body: some Commands {
        // The app menu item is titled in the app language and stays available while a sheet is open.
        CommandGroup(replacing: .appSettings) {
            Button(L10n.text("Settings…", "设置…")) { openSettings() }.keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {
            Button(L10n.text("Add Subscription", "新增订阅")) { MacAction.post(.macNewSubscription) }.keyboardShortcut("n").disabled(scope?.editable != true)
            Button(L10n.text("Save Now", "立即保存")) { MacAction.post(.macSaveNow) }.keyboardShortcut("s").disabled(scope?.editable != true)
        }
        CommandMenu(L10n.text("Ledger", "账本")) {
            Button(L10n.text("Overview", "纵览")) { MacAction.post(.macShowTab, AppTab.overview.rawValue) }.keyboardShortcut("1").disabled(scope == nil)
            Button(L10n.text("All Subscriptions", "全部")) { MacAction.post(.macShowTab, AppTab.all.rawValue) }.keyboardShortcut("2").disabled(scope == nil)
            Divider()
            Button(L10n.text("Previous Month", "上个月")) { MacAction.post(.macShiftMonth, -1) }.keyboardShortcut("[").disabled(scope?.tab != .overview)
            Button(L10n.text("Next Month", "下个月")) { MacAction.post(.macShiftMonth, 1) }.keyboardShortcut("]").disabled(scope?.tab != .overview)
            Button(L10n.text("Go to This Month", "回到本月")) { MacAction.post(.macShiftMonth, 0) }.keyboardShortcut("t").disabled(scope?.tab != .overview)
            Divider()
            Button(L10n.text("Search Subscriptions", "搜索订阅")) { MacAction.post(.macFocusSearch) }.keyboardShortcut("f").disabled(scope == nil)
            Button(L10n.text("Payment Methods…", "付款方式…")) { MacAction.post(.macManagePayments) }.keyboardShortcut("p", modifiers: [.command, .option]).disabled(scope == nil)
            // 仅在需要用本地文件向桌面小组件提供数据时显示。
            if WidgetSnapshot.usesDownloadsFolder {
                Button(L10n.text("Desktop Widget…", "桌面小组件…")) { MacAction.post(.macWidgetSettings) }
            }
            Button(L10n.text("Toggle Light/Dark Theme", "切换深浅主题")) { MacAction.post(.macToggleTheme) }.keyboardShortcut("l", modifiers: [.command, .option])
        }
    }
}

// MARK: - 根视图
struct MacRootView: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var tab = AppTab.overview
    @State private var editor: EditorTarget?
    @State private var showPayments = false
    @State private var showWidget = false
    @State private var contentWidth: CGFloat = 1200
    @Environment(\.openSettings) private var openSettings

    @Environment(\.colorScheme) private var scheme

    private var startFailed: Bool { store.dashboard == nil && store.issue != nil }
    private var canAdd: Bool { store.dashboard != nil && !store.demo }

    var body: some View {
        // Give both tabs the viewport before AppKit asks for the window's minimum size.
        GeometryReader { viewport in
            ZStack {
                Color.pageBackground.ignoresSafeArea()
                screen(.overview, size: viewport.size) { OverviewScreen(width: viewport.size.width, onManagePayments: { showPayments = true }) }
                screen(.all, size: viewport.size) { AllScreen(width: viewport.size.width, onEdit: { editor = EditorTarget(subscription: $0) }) }
                if startFailed {
                    StartFailureView(message: store.issue ?? "") { store.reopenLedger() }
                        .zIndex(2)
                }
            }
            .frame(width: viewport.size.width, height: viewport.size.height)
            .clipped()
        }
        .frame(minWidth: 560, minHeight: 380)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
        .toolbar { toolbarContent }
        .sheet(item: $editor) { target in
            SubscriptionEditor(subscription: target.subscription)
                .environmentObject(store)
                .macLocalized(store.language)
                .frame(minWidth: 560, idealWidth: 600, minHeight: 640, idealHeight: 760)
        }
        .sheet(isPresented: $showPayments) {
            PaymentManager()
                .environmentObject(store)
                .macLocalized(store.language)
                .frame(minWidth: 520, idealWidth: 580)
        }
        .sheet(isPresented: $showWidget) {
            MacWidgetSheet().environmentObject(store).macLocalized(store.language)
        }
        .focusedSceneValue(\.ledgerScope, store.dashboard != nil && editor == nil && !showPayments && !showWidget ? MacCommandScope(tab: tab, editable: !store.demo) : nil)
        .modifier(LedgerLifecycle())
        .onReceive(NotificationCenter.default.publisher(for: .macNewSubscription)) { _ in addSubscription() }
        .onReceive(NotificationCenter.default.publisher(for: .macManagePayments)) { _ in openPayments() }
        .onReceive(NotificationCenter.default.publisher(for: .macWidgetSettings)) { _ in openWidgetSettings() }
        .onReceive(NotificationCenter.default.publisher(for: .macToggleTheme)) { _ in store.toggleTheme() }
        .onReceive(NotificationCenter.default.publisher(for: .macFocusSearch)) { _ in if store.dashboard != nil { tab = .all } }
        .onReceive(NotificationCenter.default.publisher(for: .macShowTab)) { note in
            if let raw = note.object as? String, let next = AppTab(rawValue: raw), store.dashboard != nil { tab = next }
        }
        .onOpenURL { openLedgerLink($0) }
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            HStack(alignment: .top, spacing: 3) {
                Text("CheckSub")
                    .font(.headline)
                    .padding(.top, 2)
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text(verbatim: "v" + version)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(L10n.text("Version \(version)", "版本 \(version)"))
                }
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .principal) {
            MacTabSwitcher(tab: $tab, compact: contentWidth < 720, language: L10n.language)
                .modifier(MacToolbarSurface(scheme: scheme))
                .disabled(store.dashboard == nil)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .primaryAction) {
            HStack(spacing: 2) {
                toolbarAction(.plus, L10n.text("Add Subscription", "新增订阅"), L10n.text("Add Subscription (⌘N)", "新增订阅（⌘N）"), action: addSubscription)
                    .disabled(!canAdd)
                    .accessibilityIdentifier("bottom.add")
                toolbarAction(.theme, L10n.text("Toggle Light/Dark Theme", "切换深浅主题"), L10n.text("Toggle Light/Dark Theme (⌥⌘L)", "切换深浅主题（⌥⌘L）"), action: store.toggleTheme)
                    .accessibilityIdentifier("toolbar.theme")
                    .accessibilityValue(scheme == .dark ? L10n.text("Dark", "深色") : L10n.text("Light", "浅色"))
                settingsAction
            }
            .padding(3)
            .accessibilityElement(children: .contain)
            .modifier(MacToolbarSurface(scheme: scheme))
        }
        .sharedBackgroundVisibility(.hidden)
    }

    private func toolbarAction(_ glyph: MacGlyphKind, _ label: String, _ help: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            MacGlyph(kind: glyph, size: 18)
                .frame(width: 32, height: 28)
                .foregroundStyle(scheme == .dark ? Color.white : Color(white: 0.13))
        }
        .buttonStyle(MacTargetFeedback(shape: Capsule()))
        .help(help)
        .accessibilityLabel(label)
    }

    /// Opens the native Settings window. It is a main-window toolbar button, so while a sheet is open use ⌘, or the app menu instead.
    private var settingsAction: some View {
        Button { openSettings() } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 32, height: 28)
                .foregroundStyle(scheme == .dark ? Color.white : Color(white: 0.13))
        }
        .buttonStyle(MacTargetFeedback(shape: Capsule()))
        .help(L10n.text("Settings (⌘,)", "设置（⌘,）"))
        .accessibilityLabel(L10n.text("Settings", "设置"))
        .accessibilityIdentifier("toolbar.settings")
    }

    private func addSubscription() {
        guard canAdd, editor == nil, !showPayments else { return }
        editor = EditorTarget(subscription: nil)
    }

    private func openWidgetSettings() {
        guard WidgetSnapshot.usesDownloadsFolder, store.dashboard != nil, editor == nil, !showPayments else { return }
        showWidget = true
    }

    private func openPayments() {
        guard store.dashboard != nil, editor == nil else { return }
        showPayments = true
    }

    private func openLedgerLink(_ url: URL) {
        if url == WidgetSnapshot.allURL {
            tab = .all
            if store.demo && editor == nil { Task { await store.setDemo(false) } }
        } else {
            let parts = url.pathComponents
            guard url.scheme == "checksub", url.host == "calendar", parts.count == 3,
                  parts[1].range(of: "^[0-9a-f]{32}$", options: .regularExpression) != nil,
                  CivilDate(parts[2]) != nil,
                  editor == nil, !showPayments, !showWidget else { return }
            tab = .overview
            Task {
                if store.demo { await store.setDemo(false) }
                store.selectMonth(String(parts[2].prefix(7)))
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 两个页面常驻，切换只改可见性，保留筛选日、搜索词与滚动位置。
    private func screen<Content: View>(_ item: AppTab, size: CGSize, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(width: size.width, height: size.height)
            .clipped()
            // Keep the inactive native scroll view outside the wheel-event hit area.
            .offset(x: tab == item ? 0 : -size.width)
            .opacity(tab == item ? 1 : 0)
            .zIndex(tab == item ? 1 : 0)
            .allowsHitTesting(tab == item)
            .accessibilityHidden(tab != item)
    }
}

// MARK: - 顶栏导航
/// 工具栏里系统分段控件会把 Label 的文字或图标吞掉，这里用图标加文字的胶囊按钮，两项始终可读。
extension Color {
    /// 导航选中项的文字色：浅色主题用深靛，深色主题用淡薰衣草，在深紫底上也清楚。
    static var tabSelectedText: Color { Color.adaptive(light: (0.20, 0.19, 0.58), dark: (0.84, 0.82, 1.00)) }
    static var tabSelectedFill: Color { tabSelectedText.opacity(0.16) }
}

private struct MacToolbarSurface: ViewModifier {
    let scheme: ColorScheme

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        content
            .background {
                Capsule().fill(.clear)
                    .glassEffect(.regular, in: .capsule)
                    .overlay { Capsule().fill(dark ? Color(white: 0.16).opacity(0.90) : Color(white: 0.98).opacity(0.76)) }
            }
            .overlay { Capsule().strokeBorder((dark ? Color.white : .black).opacity(dark ? 0.26 : 0.17)).allowsHitTesting(false) }
            .environment(\.colorScheme, scheme)
    }
}

struct MacTabSwitcher: View {
    @Binding var tab: AppTab
    var compact = false
    /// Only here so the switcher redraws when the app language changes.
    var language: LedgerLanguage = L10n.language
    @Environment(\.colorScheme) private var scheme
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            item(.overview, L10n.text("Overview", "纵览"), L10n.text("Overview", "纵览"), .calendar, .calendarOn, "⌘1")
            item(.all, L10n.text("All Subscriptions", "全部"), L10n.text("All", "全部"), .grid, .gridOn, "⌘2")
        }
        .padding(3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.text("Sections", "页面"))
        .accessibilityIdentifier("bottom.tabs")
    }

    private func item(_ value: AppTab, _ title: String, _ short: String, _ glyph: MacGlyphKind, _ glyphOn: MacGlyphKind, _ shortcut: String) -> some View {
        let active = tab == value
        return Button { tab = value } label: {
            HStack(spacing: 6) {
                MacGlyph(kind: active ? glyphOn : glyph, size: 16)
                Text(compact ? short : title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 28)
            .foregroundStyle(active ? (scheme == .dark ? Color(red: 0.89, green: 0.87, blue: 1) : Color(red: 0.21, green: 0.17, blue: 0.56)) : (scheme == .dark ? .white : Color(white: 0.15)))
            .background {
                if active {
                    Capsule().fill(scheme == .dark ? Color(red: 0.30, green: 0.27, blue: 0.46) : Color(red: 0.89, green: 0.88, blue: 0.99)).matchedGeometryEffect(id: "tab", in: selection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(MacTargetFeedback(shape: Capsule()))
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: active)
        .help(L10n.text(title + " (" + shortcut + ")", title + "（" + shortcut + "）"))
        .accessibilityLabel(title)
        .accessibilityIdentifier("bottom." + value.rawValue)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }
}

// MARK: - 桌面小组件（本地版）
/// 桌面小组件设置：开启后在「下载/CheckSub Widget」保存订阅名称和排期，随账本更新；关闭时清除。
struct MacWidgetSheet: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var result: Result<Bool, Error>?
    @State private var confirmOff = false
    @State private var updating = false

    var body: some View {
        let enabled = store.localWidgetEnabled
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.on.rectangle.angled")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.brand)
                    .frame(width: 40, height: 40)
                    .background(Color.brand.opacity(0.14), in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("Desktop Widget", "桌面小组件")).font(.system(size: 18, weight: .bold))
                    Text(enabled ? L10n.text("On · Schedule shared with the app", "已开启 · 主应用共享排期") : L10n.text("Off", "未开启"))
                        .font(.system(size: 14))
                        .foregroundStyle(enabled ? Color.brand : Color.secondary)
                }
            }
            Text(L10n.text("When on, CheckSub saves subscription names and schedules to “Downloads/CheckSub Widget” for the desktop widget to read. Amounts, payment methods and notes stay in your ledger.",
                           "开启后，CheckSub 会把订阅名称和排期保存在「下载/CheckSub Widget」，供桌面小组件读取。账单金额、付款方式和备注保留在账本中。"))
                .font(.system(size: 15))
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                Label(L10n.text("Location: Downloads/CheckSub Widget", "保存位置：下载/CheckSub Widget"), systemImage: "folder")
                Label(L10n.text("Contents: subscription names, billing cycles, renewal dates and end dates. Updates automatically when your ledger changes.",
                                "保存内容：订阅名称、周期、续费日和到期日，账本变化后自动更新。"), systemImage: "doc.text")
                Label(L10n.text("If the widget stays empty, check Downloads folder access in System Settings, then come back and sync again.",
                                "若小组件一直没有数据，请在系统设置中检查下载文件夹权限，返回此处重新同步。"), systemImage: "info.circle")
            }
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Text(L10n.text("A manual language choice is stored separately in this folder.",
                           "手动选择的界面语言单独保存在此目录。"))
                .font(.callout).foregroundStyle(.secondary)
            if let resultText { Text(resultText).font(.callout).fixedSize(horizontal: false, vertical: true) }
            Divider()
            HStack {
                Button(L10n.text("Done", "完成")) { dismiss() }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if enabled {
                    Button(L10n.text("Sync Again", "重新同步")) { set(true) }
                    Button(L10n.text("Turn Off and Clear…", "关闭并清除…"), role: .destructive) { confirmOff = true }
                } else {
                    Button(L10n.text("Turn On Local Widget", "开启本地小组件")) { set(true) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 480)
        .disabled(updating)
        .confirmationDialog(L10n.text("Turn Off and Clear Widget Data?", "关闭并清除小组件数据？"), isPresented: $confirmOff, titleVisibility: .visible) {
            Button(L10n.text("Turn Off and Clear", "关闭并清除"), role: .destructive) { set(false) }
            Button(L10n.text("Keep", "保留"), role: .cancel) {}
        } message: {
            Text(L10n.text("Updates will stop, and the subscription names and schedules in “Downloads/CheckSub Widget” will be deleted, so the desktop widget stops updating. Subscriptions in your ledger aren’t affected.",
                           "将停止更新，并删除「下载/CheckSub Widget」里的订阅名称和排期，桌面小组件不会再更新。账本中的订阅不受影响。"))
        }
    }

    private var resultText: String? {
        switch result {
        case .success(true):
            return L10n.text("Schedule files are ready. macOS has been asked to refresh the widget.",
                             "排期文件已就绪，已请求 macOS 刷新小组件。")
        case .success(false):
            return L10n.text("Schedule sharing is off.", "已关闭排期共享。")
        case .failure(let error):
            return L10n.text("Couldn’t update widget sharing: ", "无法更新小组件共享：") + error.localizedDescription
        case nil:
            return nil
        }
    }

    private func set(_ on: Bool) {
        guard !updating else { return }
        updating = true
        Task {
            defer { updating = false }
            do {
                try await store.setLocalWidgetEnabled(on)
                result = .success(on)
            } catch { result = .failure(error) }
        }
    }
}

// MARK: - Settings (⌘,)
/// Native Settings scene content. The language rows are plain buttons with stable IDs; the selected row carries the selected trait.
struct MacSettingsView: View {
    @EnvironmentObject private var store: LedgerStore

    private let options: [LedgerLanguage] = [.system, .chinese, .english]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text("Language", "语言")).font(.system(size: 18, weight: .bold))
                Text(L10n.text("Changes apply to CheckSub and its widgets.", "此选择用于 CheckSub 和桌面小组件。"))
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 6) {
                ForEach(options, id: \.self) { option in row(option) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings.language")
        }
        .padding(24)
        .frame(width: 420)
        .background { MacSettingsWindowTitle(title: L10n.text("Settings", "设置")) }
    }

    private func title(_ option: LedgerLanguage) -> String {
        switch option {
        case .system: return L10n.text("Follow System", "跟随系统")
        case .chinese: return "简体中文"
        case .english: return "English"
        }
    }

    private func row(_ option: LedgerLanguage) -> some View {
        let selected = store.language == option
        return Button { store.setLanguage(option) } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Color.brand : Color.secondary)
                    .accessibilityHidden(true)
                Text(title(option)).font(.system(size: 15))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(selected ? Color.brand.opacity(0.12) : Color.clear, in: .rect(cornerRadius: 9))
            .contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title(option))
        .accessibilityIdentifier("settings.language." + option.rawValue)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// Titles the Settings window in the app language (the system title follows the Mac's language). The window identifier is left to SwiftUI.
private struct MacSettingsWindowTitle: NSViewRepresentable {
    let title: String

    final class Anchor: NSView {
        var title = ""
        func apply() { window?.title = title }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {
        view.title = title
        view.apply()
    }
}
#endif
