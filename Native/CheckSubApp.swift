import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

@main
struct CheckSubApp: App {
    @StateObject private var store = LedgerStore()
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    #endif

    var body: some Scene {
        #if os(macOS)
        Window("CheckSub", id: "main") {
            MacRootView()
                .environmentObject(store)
                .tint(.brand)
                .macLocalized(store.language)
                .background { MacWindowAppearance(scheme: preferredScheme).frame(width: 0, height: 0) }
        }
        .defaultSize(width: 1200, height: 820)
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowResizability(.contentMinSize)
        .commands { MacLedgerCommands(store: store) }

        Settings {
            MacSettingsView()
                .environmentObject(store)
                .tint(.brand)
                .macLocalized(store.language)
                .background { MacWindowAppearance(scheme: preferredScheme).frame(width: 0, height: 0) }
        }
        #else
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(.brand)
                .preferredColorScheme(preferredScheme)
                .environment(\.locale, store.language.locale)
        }
        #endif
    }

    private var preferredScheme: ColorScheme? {
        switch store.preference {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }
}

enum AppTab: String, Hashable { case overview, all }

extension LedgerStore {
    /// 启动失败后的重试：清掉旧错误再重新打开账本。
    func reopenLedger() {
        issue = nil
        Task { await start() }
    }
}

struct EditorTarget: Identifiable {
    let id = UUID()
    let subscription: Subscription?
}

/// iPhone 与 Mac 根视图共用：启动账本、前台回来或跨日时刷新、操作失败时弹窗。
struct LedgerLifecycle: ViewModifier {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var started = false

    private var issueShown: Binding<Bool> {
        // 启动失败时由整页错误视图承担，不再叠加弹窗。
        Binding(get: { store.issue != nil && store.dashboard != nil }, set: { if !$0 { store.issue = nil } })
    }

    func body(content: Content) -> some View {
        content
            .alert(L10n.text("Action Not Completed", "操作未完成"), isPresented: issueShown) {
                Button(L10n.text("OK", "好"), role: .cancel) {}
                Button(L10n.text("Retry", "重试")) { Task { await store.refresh() } }
            } message: {
                Text(store.issue ?? "")
            }
            .task {
                await store.start()
                started = true
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshIfReady() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshIfReady() }
    }

    /// 启动尚未成功时不走 refresh，交给错误页的重试。
    private func refreshIfReady() {
        guard started, store.dashboard != nil else { return }
        Task { await store.refresh() }
    }
}

struct StartFailureView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(L10n.text("Couldn’t Open the Ledger", "无法打开账本")).font(.headline)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(L10n.text("Retry", "重试"), action: onRetry)
                .buttonStyle(.glassProminent)
                .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.pageBackground)
    }
}

#if os(iOS)
struct RootView: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab = AppTab.overview
    @State private var editor: EditorTarget?
    @State private var showPayments = false
    @State private var keyboardVisible = false

    private var startFailed: Bool { store.dashboard == nil && store.issue != nil }
    private var barVisible: Bool { editor == nil && !showPayments && !keyboardVisible && !startFailed }

    var body: some View {
        ZStack {
            Color.pageBackground.ignoresSafeArea()
            screen(.overview) { OverviewScreen(onManagePayments: { showPayments = true }) }
            screen(.all) { AllScreen(onEdit: { editor = EditorTarget(subscription: $0) }) }
            if startFailed {
                StartFailureView(message: store.issue ?? "") { store.reopenLedger() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if barVisible {
                BottomBar(tab: $tab, ready: store.dashboard != nil, canAdd: store.dashboard != nil && !store.demo) {
                    editor = EditorTarget(subscription: nil)
                }
                .padding(.top, 8)
                .padding(.bottom, 4)
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: barVisible)
        .sheet(item: $editor) { target in
            SubscriptionEditor(subscription: target.subscription).environmentObject(store)
        }
        .sheet(isPresented: $showPayments) {
            PaymentManager().environmentObject(store)
        }
        .modifier(LedgerLifecycle())
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
        .onOpenURL { openAll($0) }
    }

    /// checksub://all：切到「全部」；正在示例账本时退出示例。
    /// 已打开编辑器时不关闭它也不退出示例，避免丢掉未保存的草稿。
    private func openAll(_ url: URL) {
        guard url == WidgetSnapshot.allURL else { return }
        tab = .all
        if store.demo && editor == nil {
            Task { await store.setDemo(false) }
        }
    }

    /// 两个页面常驻，切换只改可见性，保留筛选日、搜索词与滚动位置。
    private func screen<Content: View>(_ item: AppTab, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .opacity(tab == item ? 1 : 0)
            .allowsHitTesting(tab == item)
            .accessibilityHidden(tab != item)
    }
}

private struct BottomBar: View {
    @Binding var tab: AppTab
    let ready: Bool
    let canAdd: Bool
    let onAdd: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection

    var body: some View {
        GeometryReader { proxy in
            let diameter: CGFloat = 56
            let inset: CGFloat = 16
            let width = min(208, proxy.size.width - 2 * (inset + diameter + 8))
            GlassEffectContainer(spacing: 8) {
                ZStack {
                    HStack(spacing: 0) {
                        tabButton(.overview, L10n.text("Overview", "纵览"), "calendar")
                        tabButton(.all, L10n.text("All Subscriptions", "全部"), "square.grid.2x2")
                    }
                    .padding(4)
                    .frame(width: width, height: diameter)
                    .glassEffect(.regular, in: .capsule)
                    HStack {
                        Spacer(minLength: 0)
                        Button(action: onAdd) {
                            Image(systemName: "plus")
                                .font(.system(size: 25, weight: .semibold))
                                .frame(width: diameter, height: diameter)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .disabled(!canAdd)
                        .accessibilityLabel(L10n.text("Add Subscription", "新增订阅"))
                        .accessibilityHint(canAdd ? "" : L10n.text("The sample ledger is read-only", "示例账本为只读"))
                        .accessibilityIdentifier("bottom.add")
                    }
                    .padding(.horizontal, inset)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 56)
        .sensoryFeedback(.selection, trigger: tab)
    }

    private func tabButton(_ item: AppTab, _ label: String, _ symbol: String) -> some View {
        let active = tab == item
        return Button { tab = item } label: {
            VStack(spacing: 2) {
                Image(systemName: active && item == .all ? symbol + ".fill" : symbol)
                    .font(.system(size: 18, weight: active ? .semibold : .medium))
                Text(label).font(.caption2.weight(active ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(active ? Color.brand : Color.primary)
            .background {
                if active {
                    Capsule().fill(Color.brand.opacity(0.16)).matchedGeometryEffect(id: "tab", in: selection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!ready)
        .accessibilityLabel(label)
        .accessibilityIdentifier("bottom." + item.rawValue)
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: active)
    }
}
#endif
