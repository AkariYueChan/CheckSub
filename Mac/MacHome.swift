#if os(macOS)
import SwiftUI
import AppKit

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

/// The product UI is English-only. App-drawn controls such as date pickers read these environment values
/// instead of the Mac's language and region. The time zone still follows the system; system panels
/// (open/save, share, permission prompts) are not touched and stay native.
enum MacEnglish {
    static let locale = Locale(identifier: "en_US")
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }
}

extension View {
    func macEnglish() -> some View {
        environment(\.locale, MacEnglish.locale)
            .environment(\.calendar, MacEnglish.calendar)
            .environment(\.timeZone, .autoupdatingCurrent)
    }
}

final class MacAppDelegate: NSObject, NSApplicationDelegate {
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
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Subscription") { MacAction.post(.macNewSubscription) }.keyboardShortcut("n").disabled(scope?.editable != true)
            Button("Save Now") { MacAction.post(.macSaveNow) }.keyboardShortcut("s").disabled(scope?.editable != true)
        }
        CommandMenu("Ledger") {
            Button("Overview") { MacAction.post(.macShowTab, AppTab.overview.rawValue) }.keyboardShortcut("1").disabled(scope == nil)
            Button("All Subscriptions") { MacAction.post(.macShowTab, AppTab.all.rawValue) }.keyboardShortcut("2").disabled(scope == nil)
            Divider()
            Button("Previous Month") { MacAction.post(.macShiftMonth, -1) }.keyboardShortcut("[").disabled(scope?.tab != .overview)
            Button("Next Month") { MacAction.post(.macShiftMonth, 1) }.keyboardShortcut("]").disabled(scope?.tab != .overview)
            Button("Go to This Month") { MacAction.post(.macShiftMonth, 0) }.keyboardShortcut("t").disabled(scope?.tab != .overview)
            Divider()
            Button("Search Subscriptions") { MacAction.post(.macFocusSearch) }.keyboardShortcut("f").disabled(scope == nil)
            Button("Payment Methods…") { MacAction.post(.macManagePayments) }.keyboardShortcut("p", modifiers: [.command, .option]).disabled(scope == nil)
            // 仅在需要用本地文件向桌面小组件提供数据时显示。
            if WidgetSnapshot.usesDownloadsFolder {
                Button("Desktop Widget…") { MacAction.post(.macWidgetSettings) }
            }
            Button("Toggle Light/Dark Theme") { MacAction.post(.macToggleTheme) }.keyboardShortcut("l", modifiers: [.command, .option])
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
                .macEnglish()
                .frame(minWidth: 560, idealWidth: 600, minHeight: 640, idealHeight: 760)
        }
        .sheet(isPresented: $showPayments) {
            PaymentManager()
                .environmentObject(store)
                .macEnglish()
                .frame(minWidth: 520, idealWidth: 580)
        }
        .sheet(isPresented: $showWidget) {
            MacWidgetSheet().environmentObject(store).macEnglish()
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
                        .accessibilityLabel("Version \(version)")
                }
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .principal) {
            MacTabSwitcher(tab: $tab, compact: contentWidth < 720)
                .modifier(MacToolbarSurface(scheme: scheme))
                .disabled(store.dashboard == nil)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .primaryAction) {
            HStack(spacing: 2) {
                toolbarAction(.plus, "Add Subscription", "Add Subscription (⌘N)", action: addSubscription)
                    .disabled(!canAdd)
                    .accessibilityIdentifier("bottom.add")
                toolbarAction(.theme, "Toggle Light/Dark Theme", "Toggle Light/Dark Theme (⌥⌘L)", action: store.toggleTheme)
                    .accessibilityIdentifier("toolbar.theme")
                    .accessibilityValue(scheme == .dark ? "Dark" : "Light")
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
    @Environment(\.colorScheme) private var scheme
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            item(.overview, "Overview", "Overview", .calendar, .calendarOn, "⌘1")
            item(.all, "All Subscriptions", "All", .grid, .gridOn, "⌘2")
        }
        .padding(3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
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
        .help(title + " (" + shortcut + ")")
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
    @State private var result: String?
    @State private var confirmOff = false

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
                    Text("Desktop Widget").font(.system(size: 18, weight: .bold))
                    Text(enabled ? "On · Schedule shared with the app" : "Off")
                        .font(.system(size: 14))
                        .foregroundStyle(enabled ? Color.brand : Color.secondary)
                }
            }
            Text("When on, CheckSub saves subscription names and schedules to “Downloads/CheckSub Widget” for the desktop widget to read. Amounts, payment methods and notes stay in your ledger.")
                .font(.system(size: 15))
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                Label("Location: Downloads/CheckSub Widget", systemImage: "folder")
                Label("Contents: subscription names, billing cycles, renewal dates and end dates. Updates automatically when your ledger changes.", systemImage: "doc.text")
                Label("If the widget stays empty, check Downloads folder access in System Settings, then come back and sync again.", systemImage: "info.circle")
            }
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if let result { Text(result).font(.callout).fixedSize(horizontal: false, vertical: true) }
            Divider()
            HStack {
                Button("Done") { dismiss() }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if enabled {
                    Button("Sync Again") { set(true) }
                    Button("Turn Off and Clear…", role: .destructive) { confirmOff = true }
                } else {
                    Button("Turn On Local Widget") { set(true) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 480)
        .confirmationDialog("Turn Off and Clear Widget Data?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Turn Off and Clear", role: .destructive) { set(false) }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("Updates will stop, and the subscription names and schedules in “Downloads/CheckSub Widget” will be deleted, so the desktop widget stops updating. Subscriptions in your ledger aren’t affected.")
        }
    }

    private func set(_ on: Bool) {
        do {
            try store.setLocalWidgetEnabled(on)
            result = on ? "Schedule files are ready. macOS has been asked to refresh the widget." : "Schedule sharing is off."
        } catch {
            result = "Couldn’t update widget sharing: " + error.localizedDescription
        }
    }
}
#endif
