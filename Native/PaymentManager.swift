import SwiftUI

// MARK: - Shared helpers (also used by SubscriptionEditor)

struct PaymentKindInfo: Identifiable {
    let id: String
    let label: String
    let glyph: String
}

enum PaymentKinds {
    static var all: [PaymentKindInfo] { [
        PaymentKindInfo(id: "bank_card", label: L10n.text("Bank Card", "银行卡"), glyph: L10n.text("B", "卡")),
        PaymentKindInfo(id: "alipay", label: L10n.text("Alipay", "支付宝"), glyph: L10n.text("A", "支")),
        PaymentKindInfo(id: "wechat_pay", label: L10n.text("WeChat Pay", "微信支付"), glyph: L10n.text("W", "微")),
        PaymentKindInfo(id: "gift_card", label: L10n.text("Gift Card", "礼品卡"), glyph: L10n.text("G", "礼")),
        PaymentKindInfo(id: "apple_pay", label: "Apple Pay", glyph: "Pay"),
        PaymentKindInfo(id: "paypal", label: "PayPal", glyph: "P"),
    ] }

    static func info(_ kind: String) -> PaymentKindInfo {
        all.first { $0.id == kind } ?? PaymentKindInfo(id: kind, label: L10n.text("Payment Method", "付款方式"), glyph: L10n.text("$", "付"))
    }
}

enum PaymentText {
    static func title(_ method: Payment) -> String {
        method.label.isEmpty ? PaymentKinds.info(method.kind).label : method.label
    }

    /// Unified card network name: aliases or abbreviations (such as cup or the Chinese Mastercard name) also display as a clear network name.
    static func network(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == "其他" ? L10n.text("Other", "其他") : (CardNetworkMark.displayName(trimmed) ?? trimmed)
    }

    static func details(_ method: Payment) -> [String] {
        var parts: [String] = []
        if !method.label.isEmpty { parts.append(PaymentKinds.info(method.kind).label) }
        if !method.network.isEmpty { parts.append(network(method.network)) }
        if !method.last4.isEmpty { parts.append(L10n.text("Ending in ", "尾号 ") + method.last4) }
        return parts
    }
}

enum EditorFailure {
    static func text(_ error: Error) -> String {
        let text = error.localizedDescription
        return text.isEmpty ? L10n.text("Something went wrong. Please try again.", "操作未完成，请重试。") : text
    }
}

/// A message that resolves its text when it is shown, so stored errors and notices follow a language switch.
struct EditorMessage {
    private let en: () -> String
    private let zh: () -> String
    init(_ en: @escaping @autoclosure () -> String, _ zh: @escaping @autoclosure () -> String) { self.en = en; self.zh = zh }
    var text: String { L10n.text(en(), zh()) }
    /// Adds language-specific text around the message without resolving it early.
    func decorated(prefix: (en: String, zh: String) = ("", ""), suffix: (en: String, zh: String) = ("", "")) -> EditorMessage {
        let e = en, z = zh
        return EditorMessage(prefix.en + e() + suffix.en, prefix.zh + z() + suffix.zh)
    }
    static func failure(_ error: Error, _ en: String = "", _ zh: String = "") -> EditorMessage {
        let d = error.localizedDescription
        return EditorMessage((d.isEmpty ? "Something went wrong. Please try again." : d) + en, (d.isEmpty ? "操作未完成，请重试。" : d) + zh)
    }
}

// MARK: - Platform helpers
// iOS keeps its original controls. macOS gets Mac-sized sheets, wrapped chips and no software-keyboard APIs.

enum EditorKeyboard { case decimal, number }

enum EditorText {
    static var rowHint: String {
        #if os(macOS)
        return L10n.text("Click an item to edit it; right-click to delete. A payment method that’s in use can’t be deleted.", "点按一项即可修改；右键可删除。正在使用的付款方式不能删除。")
        #else
        return L10n.text("Tap an item to edit it; swipe left or long-press to delete. A payment method that’s in use can’t be deleted.", "点按一项即可修改；左滑或长按可删除。正在使用的付款方式不能删除。")
        #endif
    }
}

extension Color {
    /// Error text: macOS uses a readable red that adapts to light and dark appearance; iOS keeps the system red.
    static var editorError: Color {
        #if os(macOS)
        return Color.adaptive(light: (0.70, 0.08, 0.14), dark: (1.0, 0.60, 0.58))
        #else
        return Color.red
        #endif
    }

    /// Checkmark disc: on macOS it contrasts with the white checkmark in light and dark appearance; iOS keeps indigo.
    static var editorCheckFill: Color {
        #if os(macOS)
        return Color.adaptive(light: (0.30, 0.27, 0.80), dark: (0.45, 0.44, 0.95))
        #else
        return Color.indigo
        #endif
    }

    static var editorPlaceholderFill: Color {
        #if os(iOS)
        return Color(uiColor: .tertiarySystemFill)
        #else
        return Color.primary.opacity(0.08)
        #endif
    }
}

/// Text sizes for the payment and icon panels. iOS keeps its sizes; macOS raises the 10 pt
/// footnote/caption styles to readable desktop sizes.
enum PanelFont {
    static var detail: Font {
        #if os(macOS)
        return .callout
        #else
        return .footnote
        #endif
    }

    static var chip: Font {
        #if os(macOS)
        return .system(size: 13, weight: .medium)
        #else
        return .footnote.weight(.medium)
        #endif
    }

    /// Payment rows: macOS primary 16 pt, secondary 13 pt; iOS keeps its sizes.
    static var rowTitle: Font {
        #if os(macOS)
        return .system(size: 16, weight: .semibold)
        #else
        return .body.weight(.semibold)
        #endif
    }

    static var rowDetail: Font {
        #if os(macOS)
        return .system(size: 13)
        #else
        return .footnote
        #endif
    }

    static var usageFont: Font {
        #if os(macOS)
        return .system(size: 13)
        #else
        return .caption
        #endif
    }

    /// Usage line: adaptive secondary colour on macOS (indigo was unreadable on dark); iOS keeps its accent.
    static func usageColor(_ used: Int) -> Color {
        #if os(macOS)
        return Color.secondary
        #else
        return used > 0 ? Color.indigo : Color.secondary
        #endif
    }
}

/// Placeholder text stays inside the field on both platforms (macOS Form would otherwise turn the title into a side label).
struct EditorTextField: View {
    let title: String
    @Binding var text: String
    let axis: Axis

    init(_ title: String, text: Binding<String>, axis: Axis = .horizontal) {
        self.title = title
        _text = text
        self.axis = axis
    }

    var body: some View {
        #if os(macOS)
        TextField(title, text: $text, prompt: Text(title), axis: axis).labelsHidden()
        #else
        TextField(title, text: $text, axis: axis)
        #endif
    }
}

struct EditorSpinner: View {
    var body: some View {
        #if os(macOS)
        ProgressView().controlSize(.small)
        #else
        ProgressView()
        #endif
    }
}

struct EditorFlowLayout: Layout {
    var spacing: CGFloat = 8

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        var origins: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += row + spacing; row = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: min(widest, width), height: y + row), origins)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 480
        return arrange(width, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let origins = arrange(bounds.width, subviews).origins
        for (index, origin) in origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                                  anchor: .topLeading, proposal: .unspecified)
        }
    }
}

/// iOS: one horizontally scrolling row. macOS: chips wrap onto several lines so nothing hides off-screen.
struct EditorChipRow<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        #if os(macOS)
        EditorFlowLayout(spacing: 8) { content }
        #else
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { content } }
        #endif
    }
}

extension View {
    @ViewBuilder func inlineTitleBar() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder func keyboardDismissal() -> some View {
        #if os(iOS)
        scrollDismissesKeyboard(.interactively)
        #else
        self
        #endif
    }

    @ViewBuilder func editorKeyboard(_ kind: EditorKeyboard) -> some View {
        #if os(iOS)
        keyboardType(kind == .decimal ? .decimalPad : .numberPad)
        #else
        self
        #endif
    }

    /// Grouped form with a bounded sheet size, so a wide landscape Mac window never stretches the fields.
    @ViewBuilder func editorFormStyle() -> some View {
        #if os(macOS)
        formStyle(.grouped)
            .frame(minWidth: 480, idealWidth: 560, maxWidth: 640, minHeight: 460, idealHeight: 660, maxHeight: 820)
        #else
        self
        #endif
    }

    /// Payment manager list: content height follows the row count (clamped 220-550 pt); the system title bar and
    /// bottom bar sit outside this frame. Width stays 440-600 pt; long notes scroll inside the List.
    @ViewBuilder func paymentListFrame(rows: Int) -> some View {
        #if os(macOS)
        let height = min(max(CGFloat(rows) * 74 + 54, 220), 550)
        listStyle(.inset)
            .frame(minWidth: 440, idealWidth: 520, maxWidth: 600, minHeight: height, idealHeight: height, maxHeight: height)
        #else
        self
        #endif
    }

    @ViewBuilder func macRowButton() -> some View {
        #if os(macOS)
        buttonStyle(.borderless).frame(maxWidth: .infinity, alignment: .leading)
        #else
        self
        #endif
    }

    @ViewBuilder func macShortcut(_ shortcut: KeyboardShortcut) -> some View {
        #if os(macOS)
        keyboardShortcut(shortcut)
        #else
        self
        #endif
    }

    @ViewBuilder func macControlSize(_ size: ControlSize) -> some View {
        #if os(macOS)
        controlSize(size)
        #else
        self
        #endif
    }

    /// macOS dialog buttons: the primary button is solid and high-contrast, the secondary is outlined and high-contrast; iOS is unchanged.
    @ViewBuilder func macDialogButton(primary: Bool) -> some View {
        #if os(macOS)
        buttonStyle(MacDialogButtonStyle(primary: primary))
        #else
        self
        #endif
    }

    /// Spinner placed in a solid accent button: always drawn white using the dark appearance.
    @ViewBuilder func macOnPrimary() -> some View {
        #if os(macOS)
        environment(\.colorScheme, .dark)
        #else
        self
        #endif
    }

    /// Two-way choice for the subscription payment type: macOS uses a horizontal radio group (body-colour text with a round radio marker, higher contrast than the system segmented selection); iOS keeps the segmented control.
    @ViewBuilder func billingModePickerStyle() -> some View {
        #if os(macOS)
        pickerStyle(.radioGroup).horizontalRadioGroupLayout()
        #else
        pickerStyle(.segmented)
        #endif
    }

    @ViewBuilder func macRowPadding() -> some View {
        #if os(macOS)
        padding(.vertical, 5)
        #else
        self
        #endif
    }
}

// MARK: LAYOUT

/// Wallet logos copied verbatim from the bundled library (App/resources/logos.sqlite3):
/// alipay and wechat from simple-icons 15.0.0, paypal from svgl. WeChat is recoloured white for its green card.
private enum WalletArt {
    static let alipay = ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#1677FF"><path d="M19.695 15.07c3.426 1.158 4.203 1.22 4.203 1.22V3.846c0-2.124-1.705-3.845-3.81-3.845H3.914C1.808.001.102 1.722.102 3.846v16.31c0 2.123 1.706 3.845 3.813 3.845h16.173c2.105 0 3.81-1.722 3.81-3.845v-.157s-6.19-2.602-9.315-4.119c-2.096 2.602-4.8 4.181-7.607 4.181-4.75 0-6.361-4.19-4.112-6.949.49-.602 1.324-1.175 2.617-1.497 2.025-.502 5.247.313 8.266 1.317a16.796 16.796 0 0 0 1.341-3.302H5.781v-.952h4.799V6.975H4.77v-.953h5.81V3.591s0-.409.411-.409h2.347v2.84h5.744v.951h-5.744v1.704h4.69a19.453 19.453 0 0 1-1.986 5.06c1.424.52 2.702 1.011 3.654 1.333m-13.81-2.032c-.596.06-1.71.325-2.321.869-1.83 1.608-.735 4.55 2.968 4.55 2.151 0 4.301-1.388 5.99-3.61-2.403-1.182-4.438-2.028-6.637-1.809"/></svg>"##
    static let wechat = ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#FFFFFF"><path d="M8.691 2.188C3.891 2.188 0 5.476 0 9.53c0 2.212 1.17 4.203 3.002 5.55a.59.59 0 0 1 .213.665l-.39 1.48c-.019.07-.048.141-.048.213 0 .163.13.295.29.295a.326.326 0 0 0 .167-.054l1.903-1.114a.864.864 0 0 1 .717-.098 10.16 10.16 0 0 0 2.837.403c.276 0 .543-.027.811-.05-.857-2.578.157-4.972 1.932-6.446 1.703-1.415 3.882-1.98 5.853-1.838-.576-3.583-4.196-6.348-8.596-6.348zM5.785 5.991c.642 0 1.162.529 1.162 1.18a1.17 1.17 0 0 1-1.162 1.178A1.17 1.17 0 0 1 4.623 7.17c0-.651.52-1.18 1.162-1.18zm5.813 0c.642 0 1.162.529 1.162 1.18a1.17 1.17 0 0 1-1.162 1.178 1.17 1.17 0 0 1-1.162-1.178c0-.651.52-1.18 1.162-1.18zm5.34 2.867c-1.797-.052-3.746.512-5.28 1.786-1.72 1.428-2.687 3.72-1.78 6.22.942 2.453 3.666 4.229 6.884 4.229.826 0 1.622-.12 2.361-.336a.722.722 0 0 1 .598.082l1.584.926a.272.272 0 0 0 .14.047c.134 0 .24-.111.24-.247 0-.06-.023-.12-.038-.177l-.327-1.233a.582.582 0 0 1-.023-.156.49.49 0 0 1 .201-.398C23.024 18.48 24 16.82 24 14.98c0-3.21-2.931-5.837-6.656-6.088V8.89c-.135-.01-.27-.027-.407-.03zm-2.53 3.274c.535 0 .969.44.969.982a.976.976 0 0 1-.969.983.976.976 0 0 1-.969-.983c0-.542.434-.982.97-.982zm4.844 0c.535 0 .969.44.969.982a.976.976 0 0 1-.969.983.976.976 0 0 1-.969-.983c0-.542.434-.982.969-.982z"/></svg>"##
    static let paypal = ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="7.056000232696533 3 37.35095977783203 45"><path fill="#002991" d="M38.914 13.35c0 5.574-5.144 12.15-12.927 12.15H18.49l-.368 2.322L16.373 39H7.056l5.605-36h15.095c5.083 0 9.082 2.833 10.555 6.77a9.687 9.687 0 0 1 .603 3.58z"/><path fill="#60CDFF" d="M44.284 23.7A12.894 12.894 0 0 1 31.53 34.5h-5.206L24.157 48H14.89l1.483-9 1.75-11.178.367-2.322h7.497c7.773 0 12.927-6.576 12.927-12.15 3.825 1.974 6.055 5.963 5.37 10.35z"/><path fill="#008CFF" d="M38.914 13.35C37.31 12.511 35.365 12 33.248 12h-12.64L18.49 25.5h7.497c7.773 0 12.927-6.576 12.927-12.15z"/></svg>"##

    /// Rendered once with the app's LunaSVG renderer, so the marks appear immediately and work in demo mode.
    static let images: [String: CGImage] = {
        var result: [String: CGImage] = [:]
        for (kind, svg) in [("alipay", alipay), ("wechat_pay", wechat), ("paypal", paypal)] {
            if let image = SVGRenderer.render(Data(svg.utf8), pixels: 128) { result[kind] = image }
        }
        return result
    }()
}

/// One payment mark for every surface (manager list, subscription form, home rows).
/// Every kind draws the same 3:2 card inside the size × 1.5 frame, so rows line up.
struct PaymentIconView: View {
    let kind: String
    let network: String
    var size: CGFloat = 36
    @Environment(\.colorScheme) private var scheme
    @Environment(\.locale) private var locale // re-render glyph text when the interface language changes

    var body: some View {
        let _ = locale
        mark
            .frame(width: size * 1.2, height: size * 0.8)
            .frame(width: size * 1.5, height: size)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var mark: some View {
        switch kind {
        case "bank_card":
            CardNetworkMark(network: network)
        case "apple_pay":
            ZStack {
                cardShape.fill(Color.black)
                HStack(spacing: 1) {
                    Image(systemName: "apple.logo")
                    Text("Pay")
                }
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(.white)
            }
            .overlay { edge }
        case "alipay", "paypal":
            walletCard(fill: Color.white, art: 0.66)
        case "wechat_pay":
            walletCard(fill: Color(red: 7 / 255, green: 193 / 255, blue: 96 / 255), art: 0.68)
        case "gift_card":
            symbolCard("gift.fill", fill: Color(red: 0.85, green: 0.28, blue: 0.36))
        default:
            symbolCard("creditcard.fill", fill: Color(red: 0.42, green: 0.45, blue: 0.52))
        }
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size * 0.8 * 0.16, style: .continuous)
    }

    private var edge: some View {
        cardShape.strokeBorder(scheme == .dark ? Color.white.opacity(0.32) : Color.black.opacity(0.14),
                               lineWidth: max(0.5, size * 0.8 / 40))
    }

    @ViewBuilder private func walletCard(fill: Color, art: CGFloat) -> some View {
        ZStack {
            cardShape.fill(fill)
            if let image = WalletArt.images[kind] {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(height: size * 0.8 * art)
            } else {
                Text(PaymentKinds.info(kind).glyph)
                    .font(.system(size: size * 0.32, weight: .bold, design: .rounded))
                    .foregroundStyle(kind == "wechat_pay" ? Color.white : Color.primary)
            }
        }
        .overlay(edge)
    }

    private func symbolCard(_ symbol: String, fill: Color) -> some View {
        ZStack {
            cardShape.fill(fill)
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(.white)
        }
        .overlay(edge)
    }
}

/// Network chips: an adaptive grid on macOS (2 columns at 440 pt, 3 at 600 pt, each wide enough for a full
/// "Mastercard" at 13 pt, never scaled down); iOS keeps the scrolling chip row.
fileprivate struct PaymentChipGrid<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        #if os(macOS)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], spacing: 10) { content }
        #else
        EditorChipRow { content }
        #endif
    }
}

fileprivate struct PaymentFormTarget: Identifiable {
    let id = UUID()
    let method: Payment?
}

// MARK: - Manager list

struct PaymentManager: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.locale) private var locale // observed so list, rows, footer and alerts re-render on a language switch
    @Environment(\.dismiss) private var dismiss
    @State private var formTarget: PaymentFormTarget?
    @State private var pendingDelete: Payment?
    @State private var notice: EditorMessage?
    @State private var noticeIsError = false
    @State private var busy = false

    var body: some View {
        let _ = locale
        NavigationStack {
            List { managerRows }
                .navigationTitle(L10n.text("Payment Methods", "付款方式"))
                .inlineTitleBar()
                .paymentListFrame(rows: store.dashboard?.payment_methods.count ?? 0)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.text("Done", "完成")) { dismiss() }.macDialogButton(primary: false).macShortcut(.cancelAction).accessibilityIdentifier("payment.done")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button { formTarget = PaymentFormTarget(method: nil) } label: {
                            #if os(macOS)
                            Text(L10n.text("Add Payment Method", "新建付款方式"))
                            #else
                            Label(L10n.text("Add Payment Method", "新建付款方式"), systemImage: "plus")
                            #endif
                        }
                        .macDialogButton(primary: true)
                        .disabled(store.demo || busy)
                        .accessibilityIdentifier("payment.add")
                    }
                }
                .sheet(item: $formTarget) { target in
                    PaymentMethodForm(method: target.method) { _ in
                        notice = EditorMessage(target.method == nil ? "Payment method added." : "Payment method updated.", target.method == nil ? "已新建付款方式。" : "已更新付款方式。")
                        noticeIsError = false
                    }
                    .environmentObject(store)
                }
                .alert(L10n.text("Delete Payment Method?", "删除付款方式？"),
                       isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                       presenting: pendingDelete) { method in
                    Button(L10n.text("Cancel", "保留"), role: .cancel) { }
                    Button(L10n.text("Delete", "确认删除"), role: .destructive) { Task { await delete(method) } }
                } message: { method in
                    Text(L10n.text("This will delete “\(PaymentText.title(method))”. No subscriptions use it, and this can’t be undone.", "将删除「\(PaymentText.title(method))」。目前没有订阅使用它，删除后无法撤销。"))
                }
        }
    }

    @ViewBuilder private var managerRows: some View {
        if let notice {
            Section {
                Label(notice.text, systemImage: noticeIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(PanelFont.detail)
                    .foregroundStyle(noticeIsError ? Color.editorError : Color.secondary)
                    .accessibilityIdentifier("payment.notice")
            }
        }
        if store.demo {
            Section {
                Label(L10n.text("The sample ledger is read-only, so payment methods can’t be changed.", "示例账本为只读，无法修改付款方式。"), systemImage: "lock.fill")
                    .font(PanelFont.detail).foregroundStyle(.secondary)
            }
        }
        let methods = store.dashboard?.payment_methods ?? []
        if methods.isEmpty {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "creditcard").font(.largeTitle).foregroundStyle(.secondary)
                    Text(L10n.text("No Payment Methods Yet", "还没有付款方式")).font(.headline)
                    Text(L10n.text("Add a bank card, Alipay, or PayPal to pick it straight from the subscription form.", "新建一张银行卡、支付宝或 PayPal，订阅表单里就能直接选用。"))
                        .font(PanelFont.detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button { formTarget = PaymentFormTarget(method: nil) } label: {
                        Text(L10n.text("Add Payment Method", "新建付款方式"))
                    }
                    #if os(macOS)
                    .macDialogButton(primary: true)
                    #else
                    .buttonStyle(.borderedProminent)
                    #endif
                    .macControlSize(.large)
                    .disabled(store.demo)
                    .accessibilityIdentifier("payment.empty.add")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        } else {
            Section {
                ForEach(methods) { method in row(method) }
            } footer: {
                if !store.demo { Text(EditorText.rowHint) }
            }
        }
    }

    private func row(_ method: Payment) -> some View {
        let used = usage(method)
        let title = PaymentText.title(method)
        let details = PaymentText.details(method).filter { $0 != title }
        let detailsRow =
            HStack(alignment: .center, spacing: 12) {
                PaymentIconView(kind: method.kind, network: method.network)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(PanelFont.rowTitle).foregroundStyle(.primary)
                    if !details.isEmpty {
                        Text(details.joined(separator: " · ")).font(PanelFont.rowDetail).foregroundStyle(.secondary)
                    }
                    Text(L10n.text(used > 0 ? (used == 1 ? "Used by 1 subscription" : "Used by \(used) subscriptions") : "Not used by any subscription", used > 0 ? "正被 \(used) 个订阅使用" : "暂未被订阅使用"))
                        .font(PanelFont.usageFont)
                        .foregroundStyle(PanelFont.usageColor(used))
                    if !method.notes.isEmpty {
                        Text(L10n.text("Notes: ", "备注：") + method.notes).font(PanelFont.usageFont).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if !store.demo { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
            }
            .macRowPadding()
            .contentShape(Rectangle())
        return Group {
            if store.demo {
                detailsRow
            } else {
                Button { formTarget = PaymentFormTarget(method: method) } label: { detailsRow }
                    #if os(macOS)
                    .buttonStyle(MacTargetFeedback(shape: RoundedRectangle(cornerRadius: 8)))
                    #else
                    .buttonStyle(.plain)
                    #endif
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { askDelete(method) } label: { Label(L10n.text("Delete", "删除"), systemImage: "trash") }
                    }
                    .contextMenu {
                        Button { formTarget = PaymentFormTarget(method: method) } label: { Label(L10n.text("Edit Payment Method…", "修改付款方式…"), systemImage: "pencil") }
                        Button(role: .destructive) { askDelete(method) } label: { Label(L10n.text("Delete Payment Method…", "删除付款方式…"), systemImage: "trash") }
                    }
                    .accessibilityAction(named: L10n.text("Delete", "删除")) { askDelete(method) }
            }
        }
        .accessibilityIdentifier("payment.row.\(method.id)")
    }

    private func usage(_ method: Payment) -> Int {
        let all = (store.dashboard?.subscriptions ?? []) + (store.dashboard?.archived_prepaid ?? [])
        return all.filter { ($0.payment_method_id ?? $0.payment_method?.id) == method.id }.count
    }

    private func askDelete(_ method: Payment) {
        guard !store.demo, !busy else { return }
        let used = usage(method)
        if used > 0 {
            notice = EditorMessage(used == 1 ? "“\(PaymentText.title(method))” is used by 1 subscription. Switch it to another payment method first, then delete." : "“\(PaymentText.title(method))” is used by \(used) subscriptions. Switch them to another payment method first, then delete.", "「\(PaymentText.title(method))」正被 \(used) 个订阅使用。先在这些订阅里改用其他付款方式，才能删除。")
            noticeIsError = true
            return
        }
        pendingDelete = method
    }

    private func delete(_ method: Payment) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await store.mutate("DELETE", "/api/payment-methods/\(method.id)", ["version": method.version])
            notice = EditorMessage("Deleted “\(PaymentText.title(method))”.", "已删除「\(PaymentText.title(method))」。")
            noticeIsError = false
        } catch {
            notice = EditorMessage.failure(error, " The data was reloaded, so you can try again.", " 数据已重新载入，可再试一次。")
            noticeIsError = true
            await store.refresh()
        }
    }
}

// MARK: - Create / edit form

fileprivate enum PaymentField: Hashable { case label, network, last4, notes }

struct PaymentMethodForm: View {
    let method: Payment?
    let onSaved: (Int) -> Void

    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var kind: String
    @State private var label: String
    @State private var network: String
    @State private var last4: String
    @State private var notes: String
    @State private var errors: [PaymentField: EditorMessage] = [:]
    @State private var banner: EditorMessage?
    @State private var scrollRequest: PaymentField?
    @State private var submitting = false
    @State private var version: Int
    @FocusState private var focus: PaymentField?
    @Environment(\.locale) private var locale // observed so form, chips, banner and footer re-render on a language switch; draft state is untouched

    init(method: Payment?, onSaved: @escaping (Int) -> Void = { _ in }) {
        self.method = method
        self.onSaved = onSaved
        let known = method.map { item in PaymentKinds.all.contains { $0.id == item.kind } } ?? false
        _kind = State(initialValue: known ? (method?.kind ?? "bank_card") : "bank_card")
        _label = State(initialValue: method?.label ?? "")
        _network = State(initialValue: method?.network ?? "")
        _last4 = State(initialValue: method?.last4 ?? "")
        _notes = State(initialValue: method?.notes ?? "")
        _version = State(initialValue: method?.version ?? 0)
    }

    var body: some View {
        let _ = locale
        NavigationStack {
            ScrollViewReader { proxy in
                Form { formFields }
                    .editorFormStyle()
                    .keyboardDismissal()
                    .navigationTitle(method == nil ? L10n.text("Add Payment Method", "新建付款方式") : L10n.text("Edit Payment Method", "修改付款方式"))
                    .inlineTitleBar()
                    .toolbar { formToolbar }
                    .interactiveDismissDisabled(submitting)
                    .background { returnSaveButton }
                    .onChange(of: scrollRequest) { _, target in
                        guard let target else { return }
                        scrollRequest = nil
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 80_000_000)
                            withAnimation { proxy.scrollTo(target, anchor: .center) }
                        }
                    }
            }
        }
    }

    private var isCard: Bool { kind == "bank_card" }
    private let networks = ["银联", "VISA", "Mastercard", "Amex", "JCB", "其他"] // raw keys stay as stored (ids payment.network.银联 / .其他); visible titles are English
    private var networkField: Binding<String> {
        Binding(get: { network == "银联" ? L10n.text("UnionPay", "银联") : (network == "其他" ? L10n.text("Other", "其他") : network) }, set: { network = $0 })
    }
    private func chipTitle(_ key: String) -> String {
        key == "银联" ? L10n.text("UnionPay", "银联") : (key == "其他" ? L10n.text("Other", "其他") : key)
    }

    private var chipMark: CGSize {
        return CGSize(width: 30, height: 20)
    }

    private var chipFillWidth: CGFloat? {
        #if os(macOS)
        return .infinity
        #else
        return nil
        #endif
    }

    private var chipPadding: CGFloat {
        #if os(macOS)
        return 8
        #else
        return 10
        #endif
    }

    /// iOS: a list of rows with a checkmark. macOS: a grid of labelled payment cards that fits a desktop sheet.
    @ViewBuilder private var kindPicker: some View {
        #if os(macOS)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8), count: 3), spacing: 8) {
            ForEach(PaymentKinds.all) { item in
                let selected = kind == item.id
                Button {
                    kind = item.id
                    focus = nil
                    recheck(.network)
                } label: {
                    HStack(spacing: 6) {
                        PaymentIconView(kind: item.id, network: network, size: 22)
                        Text(item.label)
                            .font(.system(size: 13, weight: selected ? .semibold : .medium))
                            .foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .padding(.horizontal, 8)
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(Color.white, Color.editorCheckFill)
                                .font(.system(size: 14))
                                .offset(x: 4, y: -4)
                        }
                    }
                }
                .buttonStyle(MacChoiceTileStyle(shape: RoundedRectangle(cornerRadius: 10, style: .continuous), selected: selected))
                .accessibilityLabel(item.label)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("payment.kind.\(item.id)")
            }
        }
        .padding(.vertical, 6).padding(.horizontal, 2)
        #else
        ForEach(PaymentKinds.all) { item in
            Button {
                kind = item.id
                errors[.network] = nil
            } label: {
                HStack(spacing: 12) {
                    PaymentIconView(kind: item.id, network: network, size: 28)
                    Text(item.label).foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    if kind == item.id { Image(systemName: "checkmark").foregroundStyle(Color.indigo) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(kind == item.id ? [.isSelected] : [])
            .accessibilityIdentifier("payment.kind.\(item.id)")
        }
        #endif
    }

    private func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func length(_ text: String) -> Int { text.unicodeScalars.count }

    /// Current local validation result for a single field; shared by submit and post-edit rechecks so both agree.
    private func problem(_ field: PaymentField) -> EditorMessage? {
        switch field {
        case .label:
            return length(clean(label)) > 60 ? EditorMessage("Name can be up to 60 characters.", "名称最多 60 字。") : nil
        case .network:
            let net = clean(network)
            if isCard && net.isEmpty { return EditorMessage("Enter the card network for a bank card, for example UnionPay or VISA.", "银行卡请填写卡组织，例如 银联 或 VISA。") }
            return length(net) > 40 ? EditorMessage("Card network can be up to 40 characters.", "卡组织最多 40 字。") : nil
        case .last4:
            let tail = asciiDigits(clean(last4))
            if tail.isEmpty { return nil }
            let valid = tail.count == 4 && tail.allSatisfy { $0 >= "0" && $0 <= "9" }
            return valid ? nil : EditorMessage("Enter exactly 4 digits, or leave this blank.", "尾号需为 4 位数字，或留空。")
        case .notes:
            return length(clean(notes)) > 300 ? EditorMessage("Notes can be up to 300 characters.", "备注最多 300 字。") : nil
        }
    }

    /// After an edit, recheck only fields already flagged: keep the flag while still invalid and clear it only once fixed; fields that never errored are not flagged early.
    private func recheck(_ field: PaymentField) {
        guard errors[field] != nil else { return }
        errors[field] = problem(field)
    }

    private func asciiDigits(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if (0xFF10...0xFF19).contains(scalar.value), let ascii = Unicode.Scalar(scalar.value - 0xFEE0) {
                scalars.append(ascii)
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    /// Form notes: 13 pt on macOS so the helper text is readable; iOS keeps its footnote size.
    private func formNote(_ text: String) -> some View {
        #if os(macOS)
        return Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
        #else
        return Text(text)
        #endif
    }

    @ViewBuilder private func fieldError(_ field: PaymentField) -> some View {
        if let text = errors[field] {
            Label(text.text, systemImage: "exclamationmark.circle.fill")
                .font(PanelFont.detail).foregroundStyle(Color.editorError)
                .accessibilityIdentifier("payment.error.\(String(describing: field))")
        }
    }

    @ViewBuilder private var formFields: some View {
        if !errors.isEmpty {
            Section {
                Label(L10n.text(errors.count == 1 ? "1 field needs attention. Check the highlighted field." : "\(errors.count) fields need attention. Check the highlighted fields.", "有 \(errors.count) 处需要修改，请查看标红的字段。"), systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline).macFont(13, .medium)
                    .foregroundStyle(Color.editorError)
                    .accessibilityIdentifier("payment.validation")
            }
        }
        if let banner {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Label(banner.text, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline).macFont(13, .medium)
                        .foregroundStyle(Color.editorError)
                        .accessibilityIdentifier("payment.error")
                    HStack(spacing: 10) {
                        Button(method == nil ? L10n.text("Retry Saving", "重试保存") : L10n.text("Retry with Latest Version", "按最新版本再试")) { Task { await submit() } }
                            #if os(macOS)
                            .macDialogButton(primary: true)
                            #else
                            .buttonStyle(.borderedProminent)
                            #endif
                            .disabled(submitting)
                            .accessibilityIdentifier("payment.error.retry")
                        Button(L10n.text("Dismiss", "关闭提示")) { self.banner = nil }
                            #if os(macOS)
                            .macDialogButton(primary: false)
                            #else
                            .buttonStyle(.bordered)
                            #endif
                            .accessibilityIdentifier("payment.error.close")
                    }
                }
            }
        }
        Section {
            kindPicker
        } header: {
            Text(L10n.text("Type", "类型"))
        }

        Section {
            EditorTextField(L10n.text("e.g. Everyday Visa, Family Apple Gift Card", "如：招行信用卡、家庭 Apple 礼品卡"), text: $label)
                .focused($focus, equals: .label)
                .submitLabel(.done)
                .onSubmit { focus = nil }
                .onChange(of: label) { _, _ in recheck(.label) }
                .accessibilityIdentifier("payment.label")
                .id(PaymentField.label)
            fieldError(.label)
        } header: {
            Text(L10n.text("Custom Name (Optional)", "自定义名称（可选）"))
        } footer: {
            formNote(L10n.text("Leave blank to show the type name.", "留空时显示类型名称。"))
        }

        Section {
            HStack(spacing: 10) {
                if isCard { CardNetworkMark(network: network).frame(width: 48, height: 30) }
                EditorTextField(isCard ? L10n.text("e.g. UnionPay, VISA", "如：银联、VISA") : L10n.text("e.g. VISA, Balance", "如：VISA、余额"), text: networkField)
                    .focused($focus, equals: .network)
                    .autocorrectionDisabled()
                    .onChange(of: network) { _, _ in recheck(.network) }
                    .accessibilityIdentifier("payment.network")
            }
            PaymentChipGrid {
                    ForEach(networks, id: \.self) { name in
                        let selected = clean(network) == name || clean(network) == chipTitle(name) || (name == "银联" && clean(network) == "UnionPay")
                        Button {
                            network = selected ? "" : name
                            recheck(.network)
                            focus = nil
                        } label: {
                            HStack(spacing: 6) {
                                if name == "其他" {
                                    Image(systemName: "ellipsis.circle")
                                        .font(.system(size: 17, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .frame(width: chipMark.width, height: chipMark.height)
                                } else {
                                    CardNetworkMark(network: name).frame(width: chipMark.width, height: chipMark.height)
                                }
                                Text(chipTitle(name)).font(PanelFont.chip.weight(selected ? .semibold : .medium)).foregroundStyle(.primary).lineLimit(1)
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(Color.white, Color.editorCheckFill)
                                        .font(.system(size: 14))
                                }
                            }
                            .frame(maxWidth: chipFillWidth)
                            .padding(.horizontal, chipPadding).padding(.vertical, 7)
                            #if !os(macOS)
                            .background(selected ? Color.indigo.opacity(0.22) : Color.secondary.opacity(0.10), in: Capsule())
                            .overlay(Capsule().strokeBorder(selected ? Color.indigo : Color.secondary.opacity(0.28), lineWidth: selected ? 2 : 1))
                            #endif
                        }
                        #if os(macOS)
                        .buttonStyle(MacChoiceTileStyle(shape: Capsule(), selected: selected))
                        #else
                        .buttonStyle(.plain)
                        #endif
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                        .accessibilityIdentifier("payment.network.\(name)")
                    }
            }
            .id(PaymentField.network)
            fieldError(.network)
        } header: {
            Text(isCard ? L10n.text("Card Network", "卡组织") : (kind == "apple_pay" ? L10n.text("Apple Pay Card (Optional)", "Apple Pay 付款卡（可选）") : L10n.text("Card Network or Channel (Optional)", "卡组织或渠道（可选）")))
        } footer: {
            formNote(isCard ? L10n.text("Required for bank cards. Pick one or type your own.", "银行卡必填，可直接点选或自行填写。") : L10n.text("Optional. You can enter the network of the linked card.", "可选，可填绑定卡的卡组织。"))
        }

        Section {
            EditorTextField(L10n.text("e.g. 1234", "如 1234"), text: $last4)
                .editorKeyboard(.number)
                .focused($focus, equals: .last4)
                .onChange(of: last4) { _, value in
                    let cleaned = String(asciiDigits(value).filter { $0 >= "0" && $0 <= "9" }.prefix(4))
                    if cleaned != value { last4 = cleaned }
                    recheck(.last4)
                }
                .accessibilityIdentifier("payment.last4")
                .id(PaymentField.last4)
            fieldError(.last4)
        } header: {
            Text(L10n.text("Last 4 Digits (Optional)", "卡号尾号（可选）"))
        } footer: {
            formNote(L10n.text("4 digits.", "4 位数字。"))
        }

        Section {
            EditorTextField(L10n.text("The card actually charged, e.g. PayPal linked to VISA ending 8812", "实际扣款的卡种及尾号，如：PayPal 绑定 VISA 尾号 8812"), text: $notes, axis: .vertical)
                .lineLimit(3...6)
                .focused($focus, equals: .notes)
                .onChange(of: notes) { _, _ in recheck(.notes) }
                .accessibilityIdentifier("payment.notes")
                .id(PaymentField.notes)
            fieldError(.notes)
        } header: {
            Text(L10n.text("Notes (Optional)", "备注（可选）"))
        } footer: {
            formNote(L10n.text("For wallets or PayPal, note which card is actually charged.", "钱包或 PayPal 可在这里记下实际扣款的卡。"))
        }
    }

    /// macOS: after picking a type or card network, focus is outside any text field and Return may not reach the default Save button, so a hidden Return entry point is added here.
    /// Disabled while a text field is focused, so Return keeps its standard behavior in inputs and multi-line notes; Esc is still handled by the Cancel button’s cancelAction.
    @ViewBuilder private var returnSaveButton: some View {
        #if os(macOS)
        Button("") { Task { await submit() } }
            .keyboardShortcut(.return, modifiers: [])
            .disabled(focus != nil || submitting || store.demo)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        #else
        EmptyView()
        #endif
    }

    @ToolbarContentBuilder private var formToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L10n.text("Cancel", "取消")) { dismiss() }
                .macDialogButton(primary: false)
                .disabled(submitting)
                .accessibilityIdentifier("payment.form.cancel")
                .macShortcut(.cancelAction)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button {
                Task { await submit() }
            } label: {
                if submitting { EditorSpinner().macOnPrimary() } else { Text(L10n.text("Save", "保存")).fontWeight(.semibold) }
            }
            .macDialogButton(primary: true)
            .disabled(submitting || store.demo)
            .accessibilityLabel(L10n.text("Save", "保存"))
            .accessibilityIdentifier("payment.form.save")
            .macShortcut(.defaultAction)
        }
        #if os(iOS)
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button(L10n.text("Done", "完成")) { focus = nil }.accessibilityIdentifier("payment.keyboard.done")
        }
        #endif
    }

    private func submit() async {
        guard !submitting else { return }
        focus = nil
        banner = nil
        errors = [:]
        let name = clean(label)
        let net = clean(network)
        let tail = asciiDigits(clean(last4))
        let note = clean(notes)
        for field in [PaymentField.label, .network, .last4, .notes] {
            if let text = problem(field) { errors[field] = text }
        }
        if !errors.isEmpty {
            #if os(macOS)
            scrollRequest = [PaymentField.label, .network, .last4, .notes].first { errors[$0] != nil }
            #endif
            return
        }
        var payload: [String: Any] = ["kind": kind, "label": name, "network": net, "last4": tail, "notes": note]
        submitting = true
        defer { submitting = false }
        do {
            let result: [String: Any]
            if let method {
                payload["version"] = version
                result = try await store.mutate("PUT", "/api/payment-methods/\(method.id)", payload)
            } else {
                result = try await store.mutate("POST", "/api/payment-methods", payload)
            }
            let matched = store.dashboard?.payment_methods.first {
                $0.kind == kind && $0.label == name && $0.network == net && $0.last4 == tail && $0.notes == note
            }
            if let savedID = (result["id"] as? NSNumber)?.intValue ?? method?.id ?? matched?.id { onSaved(savedID) }
            dismiss()
        } catch {
            banner = EditorMessage.failure(error)
            if let method {
                await store.refresh()
                if let latest = store.dashboard?.payment_methods.first(where: { $0.id == method.id }) {
                    version = latest.version
                } else {
                    banner = EditorMessage.failure(error, " This payment method may have been deleted elsewhere. Close this form and check the list.", " 该付款方式可能已在别处删除，请关闭后查看列表。")
                }
            }
        }
    }
}
