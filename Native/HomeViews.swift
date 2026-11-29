import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Formatting
extension Font {
    /// iOS 保留文本样式以跟随动态字体；macOS 的文本样式偏小（说明文字约 10pt），改用明确字号。
    static func scaled(_ style: Font.TextStyle, mac size: CGFloat, weight: Font.Weight? = nil,
                       design: Font.Design? = nil) -> Font {
        #if os(macOS)
        return .system(size: size, weight: weight ?? .regular, design: design ?? .default)
        #else
        return .system(style, design: design, weight: weight)
        #endif
    }
}

extension Color {
    /// 与根视图 `.tint(.indigo)` 一致的品牌色。`Color.accentColor` 不读取 tint，会退回系统蓝。
    static let brand = Color.indigo

    /// 浅色主题用较深的色值保证浅底上的对比度，深色主题用较亮的色值。
    static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        #if canImport(UIKit)
        return Color(UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: value.0, green: value.1, blue: value.2, alpha: 1)
        })
        #else
        return Color(nsColor: NSColor(name: nil, dynamicProvider: { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: value.0, green: value.1, blue: value.2, alpha: 1)
        }))
        #endif
    }

    /// 页面底色、卡片底色、浅填充和分隔线：iOS 用系统分组色，macOS 用窗口与控件色，两端深浅主题观感一致。
    static var pageBackground: Color {
        #if canImport(UIKit)
        return Color(.systemGroupedBackground)
        #else
        return Color(nsColor: .windowBackgroundColor)
        #endif
    }
    static var cardBackground: Color {
        #if canImport(UIKit)
        return Color(.secondarySystemGroupedBackground)
        #else
        return Color.adaptive(light: (1, 1, 1), dark: (0.18, 0.185, 0.225))
        #endif
    }
    /// Mac 卡片描边：浅色用中灰线，深色用明显提亮的线，卡片与窗口底色不会混在一起。
    static var cardStroke: Color {
        #if canImport(UIKit)
        return Color(.separator)
        #else
        return Color.adaptive(light: (0.80, 0.81, 0.85), dark: (0.46, 0.47, 0.54))
        #endif
    }
    static var fillTertiary: Color {
        #if canImport(UIKit)
        return Color(.tertiarySystemFill)
        #else
        return Color.primary.opacity(0.08)
        #endif
    }
    static var hairline: Color {
        #if canImport(UIKit)
        return Color(.separator)
        #else
        return Color(nsColor: .separatorColor)
        #endif
    }
    /// 与页面底色同色，用于月历「今天」实心圆里的数字。
    static var pageInverse: Color {
        #if canImport(UIKit)
        return Color(.systemBackground)
        #else
        return Color(nsColor: .windowBackgroundColor)
        #endif
    }
}

extension View {
    /// Mac 订阅卡信息区的悬停提示；只挂在信息区，按钮不会继承。
    @ViewBuilder func cardHint(_ readonly: Bool) -> some View {
        #if os(macOS)
        self.help(readonly ? L10n.text("Sample ledger is read-only", "示例账本为只读") : L10n.text("Double-click to edit", "双击编辑"))
        #else
        self
        #endif
    }

    /// 只在 Mac 设置字号，iPhone 保持原样（用于原先没有显式字体的按钮）。
    @ViewBuilder func macFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        #if os(macOS)
        self.font(.system(size: size, weight: weight))
        #else
        self
        #endif
    }

    /// 搜索框：iOS 关闭自动大写并使用「搜索」回车键；macOS 没有这些修饰符。
    @ViewBuilder func searchFieldTraits() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
        #else
        self.autocorrectionDisabled()
        #endif
    }

    /// 触摸滚动时收起键盘，只在 iOS 有意义。
    @ViewBuilder func dismissKeyboardOnScroll() -> some View {
        #if os(iOS)
        self.scrollDismissesKeyboard(.immediately)
        #else
        self
        #endif
    }

    @ViewBuilder func inlineNavigationTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

enum Tone {
    case active, paid, pending, ended, past, today, upcoming
    var color: Color {
        switch self {
        case .active: return .adaptive(light: (0.09, 0.45, 0.22), dark: (0.42, 0.85, 0.55))
        case .paid: return .adaptive(light: (0.04, 0.43, 0.47), dark: (0.40, 0.82, 0.86))
        case .pending: return .adaptive(light: (0.66, 0.33, 0.00), dark: (1.00, 0.70, 0.35))
        case .ended, .past: return .adaptive(light: (0.40, 0.42, 0.46), dark: (0.66, 0.68, 0.72))
        case .today: return .brand
        case .upcoming: return .adaptive(light: (0.10, 0.36, 0.72), dark: (0.50, 0.72, 1.00))
        }
    }
}

struct StatusInfo {
    let tone: Tone
    let label: String
    let rank: Int
}

enum Fmt {
    /// 同一尺寸在 iPhone 与 Mac 上的取值。
    static func metric(_ ios: CGFloat, mac: CGFloat) -> CGFloat {
        #if os(macOS)
        return mac
        #else
        return ios
        #endif
    }

    /// 卡片内小按钮：iPhone 保持 small，Mac 用 regular 便于鼠标点按。
    #if os(macOS)
    static let buttonSize: ControlSize = .regular
    #else
    static let buttonSize: ControlSize = .small
    #endif

    private static let calendar = Calendar(identifier: .gregorian)
    private static var weekdayNames: [String] {
        L10n.language == .chinese
            ? ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    }
    private static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private static let monthAbbreviations = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    /// 分类配色：汇总卡是固定的紫色渐变，深浅主题都用同一组浅亮色，避开紫与靛蓝。
    /// 条形段与图例圆点按同一序号取色，一一对应。
    static let palette: [Color] = [
        Color(red: 1.00, green: 0.82, blue: 0.30),   // 金黄
        Color(red: 0.55, green: 0.93, blue: 0.78),   // 薄荷
        Color(red: 1.00, green: 0.70, blue: 0.65),   // 浅珊瑚
        Color(red: 0.53, green: 0.81, blue: 0.98),   // 天蓝
        Color(red: 0.78, green: 0.93, blue: 0.40),   // 黄绿
        Color(red: 1.00, green: 0.74, blue: 0.88),   // 浅粉
        Color(red: 1.00, green: 0.76, blue: 0.52),   // 杏橙
        Color(red: 0.72, green: 0.96, blue: 0.98)    // 浅青
    ]

    static func parts(_ text: String) -> [Int] { text.split(separator: "-").compactMap { Int($0) } }

    /// Month name in the effective interface language (English names, or "N 月" in Chinese).
    static func monthName(_ number: Int, short: Bool = false) -> String {
        guard (1...12).contains(number) else { return String(number) }
        if L10n.language == .chinese { return "\(number) 月" }
        return (short ? monthAbbreviations : monthNames)[number - 1]
    }

    /// Chinese counters for the English nouns passed to `plural`.
    private static let chineseUnits = [
        "subscription": "个订阅", "charge": "笔", "foreign-currency charge": "笔跨币种扣款",
        "day": "天", "filter": "个筛选条件", "paid charge": "笔已付清", "scheduled charge": "笔计划扣款"
    ]

    /// "1 subscription" / "3 subscriptions" in English, "3 个订阅" in Chinese; pass `many` for irregular English nouns.
    static func plural(_ count: Int, _ one: String, _ many: String? = nil) -> String {
        if L10n.language == .chinese { return "\(count) " + (chineseUnits[one] ?? one) }
        return "\(count) " + (count == 1 ? one : (many ?? one + "s"))
    }

    static func monthTitle(_ month: String) -> String {
        let p = parts(month)
        return p.count >= 2 ? L10n.text("\(monthName(p[1])) \(p[0])", "\(p[0]) 年 \(p[1]) 月") : month
    }
    static func monthCompact(_ month: String) -> String {
        let p = parts(month)
        return p.count >= 2 ? L10n.text("\(monthName(p[1], short: true)) \(p[0])", "\(p[0])年\(p[1])月") : month
    }
    static func dayShort(_ day: String) -> String {
        let p = parts(day)
        return p.count == 3 ? L10n.text("\(monthName(p[1], short: true)) \(p[2])", "\(p[1])月\(p[2])日") : day
    }
    static func dayFull(_ day: String) -> String {
        let p = parts(day)
        return p.count == 3 ? L10n.text("\(monthName(p[1], short: true)) \(p[2]), \(p[0])", "\(p[0])年\(p[1])月\(p[2])日") : day
    }
    static func dayNumber(_ day: String) -> Int { parts(day).last ?? 0 }
    static func weekday(_ day: String) -> String {
        guard let date = LedgerDate.parse(day) else { return "" }
        return weekdayNames[calendar.component(.weekday, from: date) - 1]
    }
    static func shift(_ month: String, by delta: Int) -> String {
        let p = parts(month)
        guard p.count >= 2 else { return month }
        let index = p[0] * 12 + (p[1] - 1) + delta
        return String(format: "%04d-%02d", index / 12, index % 12 + 1)
    }
    static func daysIn(_ month: String) -> Int {
        guard let date = LedgerDate.parse(month + "-01") else { return 30 }
        return calendar.range(of: .day, in: .month, for: date)?.count ?? 30
    }
    /// 周一为第一列时，当月 1 号前的空格数。
    static func leadingBlanks(_ month: String) -> Int {
        guard let date = LedgerDate.parse(month + "-01") else { return 0 }
        return (calendar.component(.weekday, from: date) + 5) % 7
    }

    /// 按币种位数四舍五入并加千分位，只做字符串运算，不经过浮点数。
    static func amount(_ text: String, _ code: String, _ currencies: [CurrencyOption]) -> String {
        let digits = max(0, currencies.first { $0.code == code }?.digits ?? 2)
        var body = Substring(text.trimmingCharacters(in: .whitespaces))
        let negative = body.hasPrefix("-")
        if negative { body = body.dropFirst() }
        let pieces = body.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard let whole = pieces.first, !whole.isEmpty, whole.allSatisfy({ $0.isASCII && $0.isNumber }),
              pieces.count == 1 || pieces[1].allSatisfy({ $0.isASCII && $0.isNumber }) else { return text }
        let fraction = pieces.count > 1 ? String(pieces[1]) : ""
        let padded = String(fraction.prefix(digits)).padding(toLength: digits, withPad: "0", startingAt: 0)
        var scaled = (String(whole) + padded).compactMap { $0.wholeNumberValue }
        if fraction.count > digits,
           let next = fraction[fraction.index(fraction.startIndex, offsetBy: digits)].wholeNumberValue, next >= 5 {
            var index = scaled.count - 1
            while index >= 0, scaled[index] == 9 { scaled[index] = 0; index -= 1 }
            if index >= 0 { scaled[index] += 1 } else { scaled.insert(1, at: 0) }
        }
        while scaled.count < digits + 1 { scaled.insert(0, at: 0) }
        let all = scaled.map { String($0) }.joined()
        var integer = String(String(all.dropLast(digits)).drop(while: { $0 == "0" }))
        if integer.isEmpty { integer = "0" }
        var grouped = ""
        for (offset, character) in integer.reversed().enumerated() {
            if offset > 0, offset % 3 == 0 { grouped.append(",") }
            grouped.append(character)
        }
        let tail = digits > 0 ? "." + String(all.suffix(digits)) : ""
        return (negative ? "-" : "") + String(grouped.reversed()) + tail
    }

    static func cycle(_ s: Subscription) -> String {
        if s.prepaid { return L10n.text("One-time payment", "一次性付清") }
        switch s.cycle {
        case "monthly": return L10n.text("Monthly", "每月")
        case "quarterly": return L10n.text("Quarterly", "每季度")
        case "yearly": return L10n.text("Yearly", "每年")
        case "custom_days":
            return s.interval_days.map { days in L10n.text(days == 1 ? "Daily" : "Every \(days) days", "每 \(days) 天") }
                ?? L10n.text("Custom interval", "自定义天数")
        default: return s.cycle
        }
    }
    static func cycleShort(_ s: Subscription) -> String {
        if s.prepaid { return L10n.text("Paid", "已付清") }
        switch s.cycle {
        case "monthly": return L10n.text("Monthly", "每月")
        case "quarterly": return L10n.text("Quarterly", "每季")
        case "yearly": return L10n.text("Yearly", "每年")
        case "custom_days":
            return s.interval_days.map { days in L10n.text(days == 1 ? "Daily" : "Every \(days)d", "每\(days)天") }
                ?? L10n.text("Custom", "自定义")
        default: return s.cycle
        }
    }

    static func paymentName(_ p: Payment) -> String {
        if !p.label.isEmpty { return p.label }
        switch p.kind {
        case "bank_card": return p.network.isEmpty ? L10n.text("Bank Card", "银行卡") : p.network
        case "alipay": return L10n.text("Alipay", "支付宝")
        case "wechat_pay": return L10n.text("WeChat Pay", "微信支付")
        case "gift_card": return L10n.text("Gift Card", "礼品卡")
        case "apple_pay": return "Apple Pay"
        case "paypal": return "PayPal"
        default: return p.kind
        }
    }
    static func paymentLine(_ p: Payment) -> String {
        let title = paymentName(p)
        var parts = [title]
        if (p.kind == "bank_card" || p.kind == "apple_pay"), !p.network.isEmpty, !title.localizedCaseInsensitiveContains(p.network) {
            parts.append(p.network)
        }
        if !p.last4.isEmpty { parts.append(L10n.text("Ending in ", "尾号 ") + p.last4) }
        return parts.joined(separator: " · ")
    }

    /// 搜索范围：名称、分类、付款方式、尾号、备注、币种与周期。
    static func haystack(_ s: Subscription) -> String {
        var items = [s.name, s.category, s.notes, s.currency, cycle(s), cycleShort(s)]
        if let p = s.payment_method { items += [p.label, p.kind, p.network, p.last4, p.notes, paymentLine(p)] }
        return items.joined(separator: "\n").lowercased()
    }

    static func isCurrentMonth(_ d: Dashboard) -> Bool { d.month == String(d.today.prefix(7)) }

    #if os(macOS)
    static let hidesScrollIndicators = false
    #else
    static let hidesScrollIndicators = true
    #endif

    #if os(macOS)
    static var addHint: String {
        L10n.text("No subscriptions yet. Click + in the toolbar or press ⌘N to add one.", "还没有订阅，点工具栏的加号或按 ⌘N 新增。")
    }
    #else
    static var addHint: String {
        L10n.text("No subscriptions yet. Tap + at the bottom right to add one.", "还没有订阅，点右下角加号新增。")
    }
    #endif

    static func status(of sub: Subscription, in d: Dashboard) -> StatusInfo {
        let today = d.today
        if sub.prepaid {
            let current = isCurrentMonth(d)
            let low = current ? today : d.month + "-01"
            let high = current ? today : d.month + String(format: "-%02d", daysIn(d.month))
            if let end = sub.end_date, end < low { return StatusInfo(tone: .ended, label: L10n.text("Expired", "已到期"), rank: 2) }
            if sub.renewal_date > high { return StatusInfo(tone: .pending, label: L10n.text("Not yet active", "未生效"), rank: 1) }
            return StatusInfo(tone: .paid, label: L10n.text("Paid · Active", "已付清 · 有效"), rank: 0)
        }
        if let end = sub.end_date, end < today { return StatusInfo(tone: .ended, label: L10n.text("Expired", "已到期"), rank: 2) }
        if sub.next_date == nil { return StatusInfo(tone: .ended, label: L10n.text("Ended", "已结束"), rank: 2) }
        if sub.renewal_date > today { return StatusInfo(tone: .pending, label: L10n.text("Not started", "未开始"), rank: 1) }
        return StatusInfo(tone: .active, label: L10n.text("Active", "生效中"), rank: 0)
    }

    static func status(of charge: Charge, today: String) -> StatusInfo {
        if charge.prepaid { return StatusInfo(tone: .paid, label: L10n.text("Paid", "已付清"), rank: 0) }
        if charge.date < today { return StatusInfo(tone: .past, label: L10n.text("Date passed", "计划日已过"), rank: 1) }
        if charge.date == today { return StatusInfo(tone: .today, label: L10n.text("Today", "今天"), rank: 0) }
        return StatusInfo(tone: .upcoming, label: L10n.text("Scheduled", "计划中"), rank: 0)
    }
}

private struct DemoBanner: View {
    @EnvironmentObject private var store: LedgerStore
    /// Read so SwiftUI re-evaluates this banner when the interface language changes.
    @Environment(\.locale) private var locale
    var body: some View {
        let _ = locale
        let title = HStack(spacing: 8) {
            Text(L10n.text("Sample", "示例")).font(.scaled(.caption, mac: 13, weight: .bold)).foregroundStyle(.orange)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Color.orange.opacity(0.2), in: .capsule)
            Text(L10n.text("Read-only sample data", "只读演示数据")).font(.scaled(.subheadline, mac: 15, weight: .semibold))
        }
        let note = Text(L10n.text("Adding, editing, deleting and settings are turned off.", "新增、编辑、删除和设置已停用。")).font(.scaled(.footnote, mac: 13)).foregroundStyle(.secondary)
        let back = Button(L10n.text("Back to My Ledger", "返回我的账本")) { Task { await store.setDemo(false) } }
            .accessibilityIdentifier("sample.exit")
            .macFont(14, .medium)
            .buttonStyle(.glass).controlSize(Fmt.buttonSize)
        return ViewThatFits(in: .horizontal) {
            #if os(macOS)
            // 容得下时一行：左为标识与说明，右为返回；放不下再换行。
            HStack(spacing: 12) {
                title.fixedSize()
                note.lineLimit(1).fixedSize()
                Spacer(minLength: 12)
                back.fixedSize()
            }
            #endif
            VStack(alignment: .leading, spacing: 10) {
                title
                note
                back
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 18))
    }

}

// MARK: - Overview
struct OverviewScreen: View {
    #if os(macOS)
    let width: CGFloat
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var addingToCalendar = false
    @State private var calendarNotice: (() -> String)?
    #endif
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Read so SwiftUI re-evaluates this screen when the interface language changes.
    @Environment(\.locale) private var locale
    let onManagePayments: () -> Void

    var body: some View {
        let _ = locale
        ScrollView {
            if let d = store.dashboard {
                overviewContent(d)
            } else if store.issue == nil {
                ProgressView(L10n.text("Opening ledger…", "正在打开账本…")).padding(.top, 160).frame(maxWidth: .infinity)
            }
        }
        .scrollIndicators(Fmt.hidesScrollIndicators ? .hidden : .automatic)
        .refreshable { await store.refresh() }
        .sheet(isPresented: $showMonths) {
            if let d = store.dashboard {
                MonthPicker(month: d.month, today: d.today) { pick($0) }
                    #if os(macOS)
                    .frame(width: 360, height: 400)
                    #endif
            }
        }
        .onChange(of: store.dashboard?.month) { _, _ in selectedDay = nil }
        #if os(macOS)
        .scrollPosition($scrollPosition)
        .onChange(of: store.demo) {
            selectedDay = nil
            rateFeedback = nil
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: store.dashboard?.month) { calendarNotice = nil }
        .onChange(of: store.importGeneration) { selectedDay = nil; calendarNotice = nil }
        .onReceive(NotificationCenter.default.publisher(for: .macShiftMonth)) { note in shiftMonth(note.object as? Int) }
        .onReceive(NotificationCenter.default.publisher(for: .macSaveNow)) { _ in if !store.demo { saveNow() } }
        #endif
    }

    @Environment(\.colorScheme) private var scheme
    @State private var selectedDay: String?
    @State private var showMonths = false
    @State private var saving = false
    @State private var savedFlash = false
    @State private var refreshingRates = false
    @State private var rateFeedback: RateNote?

    /// Stored as a value and formatted when drawn, so an open message follows a language change.
    private enum RateNote {
        case unchanged(Date)
        case latest(Date)
        case failed(String)
    }

    private func rateText(_ note: RateNote) -> String {
        func stamp(_ date: Date) -> String {
            date.formatted(Date.FormatStyle(date: .omitted, time: .standard).locale(L10n.language.locale))
        }
        switch note {
        case .unchanged(let date):
            let time = stamp(date)
            return L10n.text("\(time) Rates checked. Quote date unchanged.", "\(time) 已核对，报价日期未变。")
        case .latest(let date):
            let time = stamp(date)
            return L10n.text("\(time) Rates checked. Latest quotes loaded.", "\(time) 已核对最新报价。")
        case .failed(let message):
            return L10n.text("Refresh did not finish. \(message)", "刷新未完成。\(message)")
        }
    }

    // MARK: Actions
    private func pick(_ month: String) {
        selectedDay = nil
        store.selectMonth(month)
    }

    private func setCurrency(_ code: String) {
        Task {
            do { _ = try await store.mutate("PUT", "/api/settings", ["display_currency": code]) }
            catch { store.issue = error.localizedDescription }
        }
    }

    private func saveNow() {
        guard !saving else { return }
        saving = true
        Task {
            do {
                _ = try await store.mutate("POST", "/api/save", [:])
                savedFlash = true
                try? await Task.sleep(for: .seconds(2))
                savedFlash = false
            } catch { store.issue = error.localizedDescription }
            saving = false
        }
    }

    private func refreshRates() {
        guard !refreshingRates else { return }
        let previous = store.dashboard?.fx
        rateFeedback = nil
        refreshingRates = true
        Task {
            defer { refreshingRates = false }
            do {
                _ = try await store.mutate("POST", "/api/rates/refresh", [:])
                let now = Date.now
                if let previous, let current = store.dashboard?.fx,
                   previous.date != nil, previous.date == current.date, previous.source == current.source {
                    rateFeedback = .unchanged(now)
                } else {
                    rateFeedback = .latest(now)
                }
            }
            catch {
                // 一个来源仍可能成功，先将已写入的报价和换算金额显示出来。
                await store.refresh()
                rateFeedback = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: Layout
    /// iPhone 保持单列；Mac 宽窗口为左右两列：左列汇总与月历，右列扣款明细。
    @ViewBuilder private func overviewContent(_ d: Dashboard) -> some View {
        #if os(macOS)
        VStack(spacing: 18) {
            macHeader(d)
            if store.demo { DemoBanner() }
            if !store.demo && !d.today_reminders.isEmpty { reminders(d) }
            if width >= 880 {
                macSummary(d, wide: true)
                let calendarWidth = min(460, max(390, width * 0.38))
                HStack(alignment: .top, spacing: 20) {
                    calendarCard(d).frame(width: calendarWidth)
                    chargesCard(d).frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 18) { macSummary(d); calendarCard(d); chargesCard(d) }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 28)
        .frame(minWidth: 0, maxWidth: 1400)
        .frame(minWidth: 0, maxWidth: .infinity)
        #else
        VStack(spacing: 16) {
            header(d)
            if store.demo { DemoBanner() }
            if !store.demo && !d.today_reminders.isEmpty { reminders(d) }
            summary(d)
            calendarCard(d)
            chargesCard(d)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 24)
        #endif
    }

    #if os(macOS)
    /// Mac 顶部：左侧以当前月份作页面标题（点按打开月份面板），旁边是相邻的上/下月方向键；右侧操作与内容右缘对齐。
    private func macHeader(_ d: Dashboard) -> some View {
        // Choose the first arrangement whose natural width fits the available width.
        // Nothing depends on a fixed window-width threshold, so long month names,
        // the This Month chip and English labels can never be clipped.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                macMonthNavigation(d)
                Spacer(minLength: 12)
                macControls(d).fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                macMonthNavigation(d)
                macControls(d).fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                macMonthNavigation(d, compact: true)
                macControls(d).fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                macMonthNavigation(d, compact: true)
                macControls(d, stacked: true).fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Month title plus stepper and This Month chip. `compact` moves the stepper and chip
    /// below the title for very narrow windows.
    private func macMonthNavigation(_ d: Dashboard, compact: Bool = false) -> some View {
        let title = Button { showMonths = true } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Fmt.monthTitle(d.month))
                    .font(.system(size: 28, weight: .bold))
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(Color.primary)
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(MacTargetFeedback(shape: Capsule()))
        .help(L10n.text("Choose month", "选择月份"))
        .accessibilityLabel(L10n.text("Choose month, currently " + Fmt.monthTitle(d.month), "选择月份，当前 " + Fmt.monthTitle(d.month)))
        .accessibilityIdentifier("overview.month")
        let stepper = HStack(alignment: .center, spacing: 12) {
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 4) {
                    macRoundButton("chevron.left", L10n.text("Previous Month", "上个月"), help: L10n.text("Previous month (⌘[)", "上个月（⌘[）")) {
                        shiftMonth(-1)
                    }
                    macRoundButton("chevron.right", L10n.text("Next Month", "下个月"), help: L10n.text("Next month (⌘])", "下个月（⌘]）")) {
                        shiftMonth(1)
                    }
                }
            }
            if !Fmt.isCurrentMonth(d) {
                Button { pick(String(d.today.prefix(7))) } label: { macChip(L10n.text("This Month", "回到本月"), "arrow.uturn.backward") }
                    .buttonStyle(MacTargetFeedback(shape: Capsule()))
                    .help(L10n.text("Go to the current month (⌘T)", "回到本月（⌘T）"))
                    .accessibilityIdentifier("overview.month.current")
            }
        }
        let layout = compact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            title
            stepper
        }
    }

    /// 菜单快捷键：delta 为 -1 / 1 切月，0 回到本月。
    private func shiftMonth(_ delta: Int?) {
        guard let d = store.dashboard, let delta else { return }
        pick(delta == 0 ? String(d.today.prefix(7)) : Fmt.shift(store.navigationMonth, by: delta))
    }
    #endif

    // MARK: Header
    private func header(_ d: Dashboard) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.checkmark")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(LinearGradient(colors: [.indigo, .purple], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 1) {
                    Text("CheckSub").font(.title2.bold())
                    Text(L10n.text("Subscriptions and charges · Stored on this device", "订阅与扣款 · 数据保存在本机")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button { store.toggleTheme() } label: {
                    Image(systemName: scheme == .dark ? "sun.max" : "moon").frame(width: 40, height: 40)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(scheme == .dark ? L10n.text("Switch to light theme", "切换到浅色主题") : L10n.text("Switch to dark theme", "切换到深色主题"))
            }
            monthBar(d)
            if !Fmt.isCurrentMonth(d) {
                Button(L10n.text("This Month", "回到本月")) { pick(String(d.today.prefix(7))) }
                    .accessibilityIdentifier("overview.month.current")
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            controls(d)
        }
    }

    private func monthBar(_ d: Dashboard) -> some View {
        HStack(spacing: 4) {
            Button { pick(Fmt.shift(d.month, by: -1)) } label: {
                Image(systemName: "chevron.left").font(.scaled(.body, mac: 15, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("Previous Month", "上个月"))
            Button { showMonths = true } label: {
                HStack(spacing: 4) {
                    Text(Fmt.monthTitle(d.month)).font(.scaled(.headline, mac: 17, weight: .semibold))
                    Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("Choose month, currently " + Fmt.monthTitle(d.month), "选择月份，当前 " + Fmt.monthTitle(d.month)))
            .accessibilityIdentifier("overview.month")
            Button { pick(Fmt.shift(d.month, by: 1)) } label: {
                Image(systemName: "chevron.right").font(.scaled(.body, mac: 15, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("Next Month", "下个月"))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .glassEffect(.regular, in: .capsule)
    }

    private func controls(_ d: Dashboard) -> some View {
        #if os(macOS)
        return macControls(d)
        #else
        return iosControls(d)
        #endif
    }

    #if os(macOS)
    /// Mac 顶栏操作：币种菜单与付款方式为同高的玻璃胶囊（可见标签即热区），低频的立即保存为圆形玻璃图标。
    private func macControls(_ d: Dashboard, stacked: Bool = false) -> some View {
        GlassEffectContainer(spacing: 8) {
            let row = stacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            row {
                Menu {
                    ForEach(d.currencies, id: \.code) { option in
                        Button {
                            if option.code != d.display_currency { setCurrency(option.code) }
                        } label: {
                            if option.code == d.display_currency {
                                Label("\(option.code) · \(option.name)", systemImage: "checkmark")
                            } else {
                                Text("\(option.code) · \(option.name)")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "dollarsign.circle").font(.system(size: 14, weight: .medium))
                            .accessibilityHidden(true)
                        Text(L10n.text("Currency " + d.display_currency, "币种 " + d.display_currency)).lineLimit(1).fixedSize()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .contentShape(.capsule)
                    .accessibilityElement(children: .ignore)
                }
                .menuStyle(.button)
                .buttonStyle(MacTargetFeedback(shape: Capsule()))
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(store.demo)
                .help(L10n.text("Display currency", "显示币种"))
                .accessibilityLabel(L10n.text("Display Currency", "显示币种"))
                .accessibilityIdentifier("overview.currency")
                .accessibilityValue(d.display_currency)
                Button(action: onManagePayments) { macChip(L10n.text("Payment Methods", "付款方式"), "creditcard") }
                    .buttonStyle(MacTargetFeedback(shape: Capsule()))
                    .help(L10n.text("Payment methods (⌥⌘P)", "付款方式（⌥⌘P）"))
                macRoundButton(savedFlash ? "checkmark" : "square.and.arrow.down",
                               savedFlash ? L10n.text("Saved", "已保存") : L10n.text("Save Now", "立即保存"),
                               help: savedFlash ? L10n.text("Saved", "已保存") : L10n.text("Save now (⌘S)", "立即保存（⌘S）"),
                               action: saveNow)
                    .disabled(store.demo || saving)
            }
        }
    }

    /// 统一的玻璃胶囊：36pt 高，中性前景色，图标和文字都保留。
    private func macChip(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
            Text(title).lineLimit(1).fixedSize()
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 14)
        .frame(height: 36)
        .glassEffect(.regular.interactive(), in: .capsule)
        .contentShape(.capsule)
    }

    /// 36pt 圆形玻璃图标按钮：可见部分即热区，带悬停提示与 AX 名称。
    private func macRoundButton(_ symbol: String, _ label: String, help: String,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.primary)
                .frame(width: 36, height: 36)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(MacTargetFeedback(shape: Capsule()))
        .help(help)
        .accessibilityLabel(label)
    }
    #endif

    private func iosControls(_ d: Dashboard) -> some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(d.currencies, id: \.code) { option in
                    Button {
                        if option.code != d.display_currency { setCurrency(option.code) }
                    } label: {
                        if option.code == d.display_currency {
                            Label("\(option.code) · \(option.name)", systemImage: "checkmark")
                        } else {
                            Text("\(option.code) · \(option.name)")
                        }
                    }
                }
            } label: {
                chip(L10n.text("Currency " + d.display_currency, "币种 " + d.display_currency), "dollarsign.circle", chevron: true)
            }
            .menuStyle(.button)
            .disabled(store.demo)
            .accessibilityLabel(L10n.text("Display Currency", "显示币种"))
            .accessibilityValue(d.display_currency)
            Button(action: onManagePayments) { chip(L10n.text("Payment Methods", "付款方式"), "creditcard") }
            Button(action: saveNow) {
                chip(savedFlash ? L10n.text("Saved", "已保存") : L10n.text("Save Now", "立即保存"), savedFlash ? "checkmark" : "square.and.arrow.down")
            }
            .disabled(store.demo || saving)
        }
        .buttonStyle(.glass)
    }

    private func chip(_ title: String, _ symbol: String, chevron: Bool = false) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).imageScale(.small)
            Text(title).lineLimit(1).minimumScaleFactor(0.75)
            if chevron { Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }
        }
        #if os(macOS)
        .font(.system(size: 15, weight: .medium))
        .frame(maxWidth: .infinity, minHeight: 30)
        #else
        .font(.subheadline.weight(.medium))
        .frame(maxWidth: .infinity, minHeight: 32)
        #endif
    }

    // MARK: Banners
    private func reminders(_ d: Dashboard) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bell.badge.fill").font(.scaled(.title3, mac: 20)).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text("Today’s Reminders · " + Fmt.dayFull(d.today), "今日提醒 · " + Fmt.dayFull(d.today))).font(.scaled(.subheadline, mac: 15, weight: .semibold))
                ForEach(Array(d.today_reminders.enumerated()), id: \.offset) { _, item in
                    Text(item.name).font(.scaled(.subheadline, mac: 15)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    // MARK: Summary
    private func summary(_ d: Dashboard, wide: Bool = false) -> some View {
        let display = d.display_currency
        let charges = d.charges
        let planned = charges.filter { !$0.prepaid }
        let paidCount = charges.count - planned.count
        let subscriptionCount = Set(charges.map(\.id)).count
        let estimated = charges.filter { $0.currency != display && $0.converted_amount != nil }.count
        let current = Fmt.isCurrentMonth(d)
        let label = L10n.text((current ? "This month’s " : Fmt.monthTitle(d.month) + " ") + (paidCount > 0 ? "bill" : "scheduled charges"),
                              (current ? "本月" : Fmt.monthCompact(d.month)) + (paidCount > 0 ? "账单" : "计划扣款"))
        let passed = planned.filter { $0.date < d.today }.count
        let remaining = planned.filter { $0.date >= d.today }
        let remainingApprox = remaining.contains { $0.currency != display && $0.converted_amount != nil }
        let totalText = Fmt.amount(d.total, display, d.currencies)

        return VStack(alignment: .leading, spacing: 14) {
            SummarySplit(wide: wide && d.category_breakdown.count >= 2) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(label).font(.scaled(.subheadline, mac: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        if store.demo {
                            Text(L10n.text("Sample", "示例")).font(.scaled(.caption, mac: 13, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 3)
                                .background(.white.opacity(0.2), in: .capsule)
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if estimated > 0 { Text("≈").font(.scaled(.title, mac: 26, weight: .semibold)) }
                        Text(display).font(.scaled(.headline, mac: 17, weight: .semibold, design: .monospaced)).foregroundStyle(.white.opacity(0.8))
                        Text(totalText)
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .contentTransition(.numericText())
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(label + " " + (estimated > 0 ? L10n.text("about ", "约 ") : "") + display + " " + totalText)
                    .accessibilityIdentifier("overview.total")

                    VStack(alignment: .leading, spacing: 4) {
                        if charges.isEmpty {
                            Text(L10n.text("No charges scheduled this month", "这个月没有计划扣款"))
                        } else {
                            let more = planned.count > Set(planned.map(\.id)).count
                            let split = paidCount > 0 ? L10n.text(" (\(planned.count) regular, \(paidCount) paid)", "（常规扣款 \(planned.count) 笔，已付清 \(paidCount) 笔）") : ""
                            let repeated = more ? L10n.text("; some subscriptions charge more than once this month", "，部分订阅本月扣款不止一次") : ""
                            Text(L10n.text("\(Fmt.plural(charges.count, "charge"))\(split) from \(Fmt.plural(subscriptionCount, "subscription"))\(repeated)",
                                           "共 \(charges.count) 笔\(split)，来自 \(subscriptionCount) 个订阅\(repeated)"))
                        }
                        if current && !planned.isEmpty {
                            let amountText = Fmt.amount(d.remaining_total, display, d.currencies)
                            let tail = remaining.isEmpty ? "" : L10n.text(", \(remainingApprox ? "about" : "totaling") \(display) \(amountText)", "，\(remainingApprox ? "约" : "共") \(display) \(amountText)")
                            Text(L10n.text("\(Fmt.plural(passed, "charge")) already passed · \(Fmt.plural(remaining.count, "charge")) today or later\(tail)",
                                           "计划日已过 \(passed) 笔 · 今日及以后 \(remaining.count) 笔\(tail)"))
                        }
                        if paidCount > 0 { Text(L10n.text("Paid items are already settled and aren’t pending charges.", "已付清的款项已付，不属于待扣。")) }
                    }
                    .font(.scaled(.subheadline, mac: 15))
                    .foregroundStyle(.white.opacity(0.85))
                }
            } right: {
                if d.category_breakdown.count >= 2 { breakdown(d) }
            }

            VStack(alignment: .leading, spacing: 4) {
                if estimated > 0 { Text(L10n.text("Includes \(Fmt.plural(estimated, "foreign-currency charge")), converted to \(display) at full-precision rates and rounded once at the end.", "含 \(estimated) 笔跨币种扣款，合计按完整汇率换算为 \(display)，最后四舍五入。")) }
                if d.unconverted_count > 0 {
                    Label(L10n.text("\(Fmt.plural(d.unconverted_count, "charge")) couldn’t be converted because no rate is available, so \(d.unconverted_count == 1 ? "it is" : "they are") not in the total.", "另有 \(d.unconverted_count) 笔因缺少汇率未能换算，未计入合计。"), systemImage: "exclamationmark.triangle.fill")
                }
                if !current && d.month < d.today && !charges.isEmpty {
                    Text(L10n.text("All scheduled dates this month have passed. Amounts are projected from subscription rules and are not payment records.", "该月计划日均已经过。金额按订阅规则推算，不代表实际付款记录。"))
                }
            }
            .font(.scaled(.footnote, mac: 13))
            .foregroundStyle(.white.opacity(0.88))

            Divider().overlay(.white.opacity(0.25))
            fxRow(d.fx)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(
            LinearGradient(colors: [Color(red: 0.27, green: 0.29, blue: 0.80), Color(red: 0.44, green: 0.30, blue: 0.80)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: .rect(cornerRadius: 24)
        )
        .animation(.snappy, value: d.total)
    }

    private func breakdown(_ d: Dashboard) -> some View {
        let values: [Double] = d.category_breakdown.map { Double($0.amount) ?? 0 }
        return VStack(alignment: .leading, spacing: 10) {
            BreakdownBar(values: values)
                .frame(height: 10)
                .padding(3)
                .background(.black.opacity(0.22), in: .capsule)
                .accessibilityHidden(true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 18, alignment: .top)], alignment: .leading, spacing: 6) {
                ForEach(Array(d.category_breakdown.enumerated()), id: \.offset) { index, share in
                    HStack(spacing: 8) {
                        Circle().fill(Fmt.palette[index % Fmt.palette.count])
                            .frame(width: Fmt.metric(10, mac: 12), height: Fmt.metric(10, mac: 12))
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.28), lineWidth: 1))
                        Text(share.category.isEmpty ? L10n.text("Uncategorized", "未分类") : share.category).lineLimit(1)
                            .help(share.category.isEmpty ? L10n.text("Uncategorized", "未分类") : share.category)
                        Spacer(minLength: 8)
                        Text(Fmt.amount(share.amount, d.display_currency, d.currencies))
                            .monospacedDigit().fontWeight(.semibold)
                            .lineLimit(1).layoutPriority(1)
                    }
                    .font(.scaled(.footnote, mac: 14))
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.text("By category (\(d.display_currency))", "按分类（\(d.display_currency)）"))
    }

    #if os(macOS)
    /// Mac 汇总卡：深靛/墨蓝底（亮暗主题各一套），一个大额主视觉，其下分「共计 / 今日及以后待扣 / 计划日已过」，右侧为分类金额。计算与 `summary` 相同。
    private func macSummary(_ d: Dashboard, wide: Bool = false) -> some View {
        let display = d.display_currency
        let charges = d.charges
        let planned = charges.filter { !$0.prepaid }
        let paidCount = charges.count - planned.count
        let subscriptionCount = Set(charges.map(\.id)).count
        let estimated = charges.filter { $0.currency != display && $0.converted_amount != nil }.count
        let current = Fmt.isCurrentMonth(d)
        let label = L10n.text((current ? "This month’s " : Fmt.monthTitle(d.month) + " ") + (paidCount > 0 ? "bill" : "scheduled charges"),
                              (current ? "本月" : Fmt.monthCompact(d.month)) + (paidCount > 0 ? "账单" : "计划扣款"))
        let passed = planned.filter { $0.date < d.today }.count
        let remaining = planned.filter { $0.date >= d.today }
        let remainingApprox = remaining.contains { $0.currency != display && $0.converted_amount != nil }
        let totalText = Fmt.amount(d.total, display, d.currencies)
        let ratioItems = MacRatio.items(d.category_breakdown, currency: display, currencies: d.currencies)
        let repeated = planned.count > Set(planned.map(\.id)).count

        return VStack(alignment: .leading, spacing: 16) {
            MacSummarySplit(wide: wide) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white.opacity(0.84))
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if estimated > 0 { Text("≈").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white.opacity(0.78)) }
                        Text(display).font(.system(size: 18, weight: .semibold, design: .monospaced)).foregroundStyle(.white.opacity(0.78))
                        Text(totalText)
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .contentTransition(reduceMotion ? .identity : .numericText())
                            .animation(reduceMotion ? nil : .snappy, value: totalText)
                            .id(d.month)
                    }
                    .padding(.top, 12)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(label + " " + (estimated > 0 ? L10n.text("about ", "约 ") : "") + display + " " + totalText)
                    .accessibilityIdentifier("overview.total")

                    Spacer(minLength: 24)
                    if charges.isEmpty {
                        Text(L10n.text("No charges scheduled this month", "这个月没有计划扣款")).font(.system(size: 16)).foregroundStyle(.white.opacity(0.82))
                    } else {
                        let composition = paidCount > 0
                            ? L10n.text("\(planned.count) regular, \(paidCount) paid", "常规 \(planned.count) 笔，已付清 \(paidCount) 笔")
                            : Fmt.plural(subscriptionCount, "subscription")
                        let elapsed = current && passed > 0 ? L10n.text(" · \(passed) passed", " · 已过 \(passed) 笔") : ""
                        let showRemaining = current && !planned.isEmpty
                        let remainingValue = remaining.isEmpty ? L10n.text("None", "无") : (remainingApprox ? L10n.text("about ", "约 ") : "") + display + " " + Fmt.amount(d.remaining_total, display, d.currencies)
                        // 横排时数值保持正常字号并以真实宽度参与判断，两项并排放不下就整体改为分行；
                        // 只有分行后单列仍放不下，数值才会缩小。
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 28) {
                                macStat(L10n.text("Month Total", "本月共计"), Fmt.plural(charges.count, "charge"), composition + elapsed, scales: false)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if showRemaining {
                                    macStat(L10n.text("Due Today or Later", "今日及以后待扣"), remainingValue, Fmt.plural(remaining.count, "charge"), scales: false)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            VStack(alignment: .leading, spacing: 14) {
                                macStat(L10n.text("Month Total", "本月共计"), Fmt.plural(charges.count, "charge"), composition + elapsed)
                                if showRemaining {
                                    macStat(L10n.text("Due Today or Later", "今日及以后待扣"), remainingValue, Fmt.plural(remaining.count, "charge"))
                                }
                            }
                        }
                    }
                    Spacer(minLength: 8)
                    let hasNotes = repeated || paidCount > 0 || estimated > 0 || d.unconverted_count > 0
                        || (!current && d.month < d.today && !charges.isEmpty)
                    if hasNotes {
                        Spacer(minLength: 16)
                        VStack(alignment: .leading, spacing: 4) {
                            if repeated { Text(L10n.text("Some subscriptions charge more than once this month.", "部分订阅本月扣款不止一次。")) }
                            if paidCount > 0 { Text(L10n.text("Paid items are already settled and aren’t pending charges.", "已付清的款项已付，不属于待扣。")) }
                            if estimated > 0 { Text(L10n.text("Includes \(Fmt.plural(estimated, "foreign-currency charge")), converted to \(display) at full-precision rates and rounded once at the end.", "含 \(estimated) 笔跨币种扣款，合计按完整汇率换算为 \(display)，最后四舍五入。")) }
                            if d.unconverted_count > 0 {
                                Label(L10n.text("\(Fmt.plural(d.unconverted_count, "charge")) couldn’t be converted because no rate is available, so \(d.unconverted_count == 1 ? "it is" : "they are") not in the total.", "另有 \(d.unconverted_count) 笔因缺少汇率未能换算，未计入合计。"), systemImage: "exclamationmark.triangle.fill")
                            }
                            if !current && d.month < d.today && !charges.isEmpty {
                                Text(L10n.text("All scheduled dates this month have passed. Amounts are projected from subscription rules and are not payment records.", "该月计划日均已经过。金额按订阅规则推算，不代表实际付款记录。"))
                            }
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    // 汇率出处位于左栏最底层，分隔线只到左栏宽度。
                    Spacer(minLength: 16)
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 1).padding(.bottom, 12)
                    fxRow(d.fx)
                }
            } right: {
                MacRatioDonut(items: ratioItems, currency: display)
                    .frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(
            LinearGradient(colors: [Color.adaptive(light: (0.16, 0.20, 0.44), dark: (0.09, 0.11, 0.26)),
                                    Color.adaptive(light: (0.09, 0.13, 0.31), dark: (0.04, 0.06, 0.15))],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: .rect(cornerRadius: 24)
        )
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.10), lineWidth: 1))
    }

    /// Mac 汇总卡的统计块：标题、单行数值、说明。`scales` 为 false 时数值不缩小，用于横排判断真实宽度。
    private func macStat(_ title: String, _ value: String, _ detail: String, scales: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(scales ? 0.6 : 1)
                .fixedSize(horizontal: !scales, vertical: false)
                .padding(.bottom, 2)
            Text(detail).font(.system(size: 13)).foregroundStyle(.white.opacity(0.76)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
    #endif

    private func fxRow(_ fx: FX) -> some View {
        let labels = ["current": L10n.text("Latest", "最新"), "cached": L10n.text("Cached", "缓存"), "missing": L10n.text("Missing", "缺失")]
        let status = labels[fx.status] ?? L10n.text("Missing", "缺失")
        let busy = refreshingRates || fx.refreshing == true
        return VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { fxText(fx, status); Spacer(minLength: 4); fxAction(busy) }
                VStack(alignment: .leading, spacing: 8) { fxText(fx, status); fxAction(busy) }
            }
            if let rateFeedback, !store.demo {
                Text(rateText(rateFeedback))
                    .font(.scaled(.caption, mac: 13)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("overview.fx.result")
            }
        }
    }

    private func fxText(_ fx: FX, _ status: String) -> some View {
        let unknown = L10n.text("Unknown source", "来源未知")
        let full = L10n.text("Rates: ", "汇率 ") + (fx.source.isEmpty ? unknown : fx.source) + (fx.date.map { " · " + Fmt.dayFull($0) } ?? "") + " · " + status
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(L10n.text("Quote date", "报价日期") + (fx.date.map { " · " + Fmt.dayFull($0) } ?? ""))
                    .lineLimit(1)
                Text(status).font(.scaled(.caption2, mac: 13, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.white.opacity(0.2), in: .capsule)
            }
            Text(fx.source.isEmpty ? unknown : fx.source)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(full)
        .font(.scaled(.caption, mac: 13))
        .foregroundStyle(.white.opacity(0.85))
        .help(full)
    }

    @ViewBuilder private func fxAction(_ busy: Bool) -> some View {
        if store.demo {
            Text(L10n.text("Sample rates", "示例汇率")).font(.scaled(.caption, mac: 13)).foregroundStyle(.white.opacity(0.75))
        } else {
            Button(action: refreshRates) {
                HStack(spacing: 6) {
                    if busy { ProgressView().controlSize(.mini).tint(.white) }
                    Text(busy ? L10n.text("Refreshing…", "刷新中…") : L10n.text("Refresh Rates", "刷新汇率"))
                }
                .font(.scaled(.footnote, mac: 14, weight: .semibold))
                .foregroundStyle(.white)
            }
            .buttonStyle(.glass)
            .controlSize(Fmt.buttonSize)
            .accessibilityIdentifier("overview.fx.refresh")
            .disabled(busy)
        }
    }

    // MARK: Calendar
    private func calendarCard(_ d: Dashboard) -> some View {
        let groups = Dictionary(grouping: d.charges, by: \.date)
        let headings = L10n.language == .chinese
            ? ["一", "二", "三", "四", "五", "六", "日"]
            : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        let blanks = Fmt.leadingBlanks(d.month)
        let days = (1...Fmt.daysIn(d.month)).map { d.month + String(format: "-%02d", $0) }
        let next = d.charges.first { !$0.prepaid && $0.date >= d.today }

        return SurfaceCard {
            HStack {
                Text(L10n.text("Calendar", "月历")).font(.scaled(.headline, mac: 18, weight: .semibold))
                Spacer()
                #if os(macOS)
                if !store.demo {
                    Button {
                        guard !addingToCalendar else { return }
                        addingToCalendar = true
                        calendarNotice = nil
                        let generation = store.importGeneration
                        Task {
                            defer { addingToCalendar = false }
                            let message: () -> String
                            do {
                                let receipt = try await store.addCalendarMonth(d.month)
                                message = { receipt.message }
                            } catch { message = { error.localizedDescription } }
                            if store.navigationMonth == d.month, store.importGeneration == generation, !store.demo {
                                calendarNotice = message
                            }
                        }
                    } label: {
                        Label(addingToCalendar ? L10n.text("Adding…", "添加中…") : L10n.text("Add to Calendar", "添加到日历"), systemImage: "calendar.badge.plus")
                    }
                    .buttonStyle(.glass)
                    .disabled(addingToCalendar || store.navigationMonth != d.month)
                    .help(L10n.text("Add this month’s charges, end dates and reminders to the default calendar", "把整月的扣款、到期和提醒日期添加到系统默认日历"))
                    .accessibilityIdentifier("overview.calendar.add")
                }
                #endif
                if selectedDay != nil {
                    Button(L10n.text("Show Full Month", "显示整月")) { selectedDay = nil }
                        .macFont(14, .medium)
                        .buttonStyle(.glass)
                        .controlSize(Fmt.buttonSize)
                }
            }
            #if os(macOS)
            if let calendarNotice, !store.demo {
                Text(calendarNotice()).font(.callout).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("overview.calendar.result")
            }
            #endif
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(headings.enumerated()), id: \.offset) { index, name in
                    Text(name).font(.scaled(.caption, mac: 13, weight: .semibold))
                        .foregroundStyle(index >= 5 ? Color.red.opacity(0.8) : .secondary)
                        .frame(height: 20)
                        .accessibilityHidden(true)
                }
                ForEach(0..<(blanks + days.count), id: \.self) { slot in
                    if slot < blanks {
                        Color.clear.frame(height: Fmt.metric(46, mac: 44)).accessibilityHidden(true)
                    } else {
                        let day = days[slot - blanks]
                        #if os(macOS)
                        macDayCell(day, groups[day] ?? [], today: d.today)
                        #else
                        dayCell(day, groups[day] ?? [], today: d.today)
                        #endif
                    }
                }
            }
            #if os(macOS)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 6) {
                legend(Color.brand, L10n.text("Scheduled", "计划扣款"))
                legend(.gray, L10n.text("Date passed", "计划日已过"))
                legend(.teal, L10n.text("Paid", "已付清"))
                HStack(spacing: 5) {
                    Text("2").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(minWidth: 16, minHeight: 14).background(Color.secondary, in: .capsule)
                    Text(L10n.text("Multiple that day", "当天多笔")).lineLimit(1)
                }
            }
            .font(.scaled(.caption, mac: 13))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
            #else
            HStack(spacing: 14) {
                legend(Color.brand, L10n.text("Scheduled", "计划扣款"))
                legend(.gray, L10n.text("Date passed", "计划日已过"))
                legend(.teal, L10n.text("Paid", "已付清"))
            }
            .font(.scaled(.caption, mac: 13))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
            #endif
            if !d.charges.isEmpty {
                HStack(spacing: 0) {
                    stat(L10n.text("Charge Days", "扣款日"), Fmt.plural(groups.count, "day"))
                    Divider().frame(height: Fmt.metric(28, mac: 36))
                    stat(L10n.text("Busiest Day", "单日最多"), Fmt.plural(groups.values.map(\.count).max() ?? 0, "charge"))
                    Divider().frame(height: Fmt.metric(28, mac: 36))
                    stat(L10n.text("Next Charge", "下一笔"), next.map { Fmt.dayShort($0.date) } ?? "—")
                }
                .padding(.vertical, 8)
                .background(Color.fillTertiary, in: .rect(cornerRadius: 12))
            }
        }
    }

    private func dayCell(_ day: String, _ list: [Charge], today: String) -> some View {
        let selected = selectedDay == day
        let isToday = day == today
        let past = day < today
        let paidOnly = !list.isEmpty && list.allSatisfy(\.prepaid)
        let names = list.map(\.name).joined(separator: L10n.text(", ", "、"))
        let description = list.isEmpty ? L10n.text("No scheduled charges", "无计划扣款")
            : L10n.text("\(Fmt.plural(list.count, paidOnly ? "paid charge" : "scheduled charge")): \(names)\(!paidOnly && past ? " (date passed)" : "")",
                        "\(list.count) 笔\(paidOnly ? "已付清" : "计划扣款")：\(names)\(!paidOnly && past ? "（计划日已过）" : "")")
        return Button {
            selectedDay = selected ? nil : day
        } label: {
            VStack(spacing: 3) {
                Text("\(Fmt.dayNumber(day))")
                    .font(.scaled(.callout, mac: 16, weight: isToday || !list.isEmpty ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color.pageInverse : past && list.isEmpty ? Color.secondary : Color.primary)
                    .frame(width: Fmt.metric(30, mac: 30), height: Fmt.metric(30, mac: 30))
                    .background { if isToday { Circle().fill(Color.primary) } }
                HStack(spacing: 2) {
                    ForEach(Array(list.prefix(3).enumerated()), id: \.offset) { _, charge in
                        Circle().fill(charge.prepaid ? Color.teal : past ? Color.gray : Color.brand).frame(width: Fmt.metric(5, mac: 6), height: Fmt.metric(5, mac: 6))
                    }
                }
                .frame(height: Fmt.metric(5, mac: 6))
            }
            .frame(maxWidth: .infinity, minHeight: Fmt.metric(46, mac: 44))
            .background {
                if selected { RoundedRectangle(cornerRadius: 10).fill(Color.brand.opacity(0.16)) }
            }
            .overlay(alignment: .topTrailing) {
                if list.count > 1 {
                    Text("\(list.count)").font(.system(size: Fmt.metric(9, mac: 13), weight: .bold)).foregroundStyle(.white)
                        .frame(minWidth: Fmt.metric(14, mac: 20), minHeight: Fmt.metric(14, mac: 20)).background(Color.brand, in: .circle)
                        .padding(2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text("\(Fmt.dayShort(day)) \(Fmt.weekday(day))\(isToday ? ", today" : ""), \(description)",
                                      "\(Fmt.dayShort(day)) \(Fmt.weekday(day))\(isToday ? "，今天" : "")，\(description)"))
        .accessibilityHint(selected ? L10n.text("Tap again to show the full month", "再点一次显示整月") : L10n.text("Filter to this day’s charges", "筛选当天扣款"))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    #if os(macOS)
    /// Mac 日历格：今天=实心圆底；选中=清晰描边的圆角框；单笔=状态点；多笔=一个数量胶囊（同状态用状态色，混合状态用中性色）。
    private func macDayCell(_ day: String, _ list: [Charge], today: String) -> some View {
        let selected = selectedDay == day
        let isToday = day == today
        let past = day < today
        let paidCount = list.filter(\.prepaid).count
        let pastCount = list.filter { !$0.prepaid && past }.count
        let upcomingCount = list.count - paidCount - pastCount
        let mixed = [paidCount, pastCount, upcomingCount].filter { $0 > 0 }.count > 1
        let tone: Color = paidCount > 0 && !mixed ? .teal : pastCount > 0 && !mixed ? .gray : Color.brand
        var parts: [String] = []
        if upcomingCount > 0 { parts.append(L10n.text("\(upcomingCount) scheduled", "\(upcomingCount) 笔计划扣款")) }
        if pastCount > 0 { parts.append(L10n.text("\(pastCount) date passed", "\(pastCount) 笔计划日已过")) }
        if paidCount > 0 { parts.append(L10n.text("\(paidCount) paid", "\(paidCount) 笔已付清")) }
        let names = list.map(\.name).joined(separator: L10n.text(", ", "、"))
        let description = list.isEmpty ? L10n.text("No scheduled charges", "无计划扣款")
            : L10n.text(Fmt.plural(list.count, "charge") + " (" + parts.joined(separator: ", ") + "): " + names,
                        "共 \(list.count) 笔（" + parts.joined(separator: "，") + "）：" + names)
        return Button {
            selectedDay = selected ? nil : day
        } label: {
            VStack(spacing: 2) {
                Text("\(Fmt.dayNumber(day))")
                    .font(.system(size: 16, weight: isToday || !list.isEmpty ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color.pageInverse : past && list.isEmpty ? Color.secondary : Color.primary)
                    .frame(width: 28, height: 28)
                    .background { if isToday { Circle().fill(Color.primary) } }
                Group {
                    if list.count > 1 {
                        Text("\(list.count)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(minWidth: 16, minHeight: 14)
                            .background(mixed ? Color.secondary : tone, in: .capsule)
                    } else if list.count == 1 {
                        Circle().fill(tone).frame(width: 6, height: 6)
                    } else {
                        Color.clear.frame(width: 6, height: 6)
                    }
                }
                .frame(height: 14)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .background {
                if selected { RoundedRectangle(cornerRadius: 10).fill(Color.brand.opacity(0.10)) }
            }
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.brand, lineWidth: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MacTargetFeedback(shape: RoundedRectangle(cornerRadius: 10)))
        .help(list.isEmpty ? Fmt.dayShort(day) : Fmt.dayShort(day) + L10n.text(": ", "：") + description)
        .accessibilityLabel(L10n.text("\(Fmt.dayShort(day)) \(Fmt.weekday(day))\(isToday ? ", today" : "")\(selected ? ", selected" : ""), \(description)",
                                      "\(Fmt.dayShort(day)) \(Fmt.weekday(day))\(isToday ? "，今天" : "")\(selected ? "，已选中" : "")，\(description)"))
        .accessibilityHint(selected ? L10n.text("Tap again to show the full month", "再点一次显示整月") : L10n.text("Filter to this day’s charges", "筛选当天扣款"))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
    #endif

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: Fmt.metric(6, mac: 8), height: Fmt.metric(6, mac: 8))
            Text(text)
        }
    }

    private func stat(_ term: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(term).font(.scaled(.caption2, mac: 13)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.scaled(.subheadline, mac: 16, weight: .semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Charges
    private func chargesCard(_ d: Dashboard) -> some View {
        let shown = d.charges.filter { selectedDay == nil || $0.date == selectedDay }
        var totals: [Int: Int] = [:]
        for charge in d.charges { totals[charge.id, default: 0] += 1 }
        var seen: [Int: Int] = [:]
        let sequenced = d.charges.map { charge -> (Charge, Int, Int) in
            seen[charge.id, default: 0] += 1
            return (charge, seen[charge.id]!, totals[charge.id]!)
        }
        .filter { selectedDay == nil || $0.0.date == selectedDay }
        let subsByID = Dictionary(d.subscriptions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        return SurfaceCard {
            #if os(macOS)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L10n.text("Charges", "扣款明细")).font(.system(size: 18, weight: .semibold)).lineLimit(1).fixedSize()
                if let day = selectedDay {
                    Text(Fmt.dayShort(day) + " " + Fmt.weekday(day))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.tabSelectedText)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color.brand.opacity(0.12), in: .capsule)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 8)
                Text(selectedDay == nil ? Fmt.plural(shown.count, "charge") : L10n.text("\(Fmt.plural(shown.count, "charge")) that day", "当天 \(shown.count) 笔"))
                    .font(.system(size: 15)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).fixedSize()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(selectedDay.map { day in
                L10n.text("Charges, " + Fmt.dayShort(day) + " " + Fmt.weekday(day) + ", \(Fmt.plural(shown.count, "charge")) that day",
                          "扣款明细，" + Fmt.dayShort(day) + " " + Fmt.weekday(day) + "，当天 \(shown.count) 笔")
            } ?? L10n.text("Charges, \(Fmt.plural(shown.count, "charge")) this month", "扣款明细，全月 \(shown.count) 笔"))
            #else
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.text("Charges", "扣款明细")).font(.scaled(.headline, mac: 18, weight: .semibold))
                if let day = selectedDay {
                    Text(Fmt.dayShort(day) + " " + Fmt.weekday(day)).font(.scaled(.subheadline, mac: 15)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(Fmt.plural(shown.count, "charge")).font(.scaled(.subheadline, mac: 15)).foregroundStyle(.secondary).monospacedDigit()
            }
            #endif
            if shown.isEmpty {
                emptyCharges(d)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(sequenced.enumerated()), id: \.offset) { index, item in
                        #if os(macOS)
                        let firstOfDay = index == 0 || sequenced[index - 1].0.date != item.0.date
                        if index > 0 { Divider().padding(.leading, firstOfDay ? 0 : 64).opacity(firstOfDay ? 1 : 0.45) }
                        ChargeRow(charge: item.0, subscription: subsByID[item.0.id], index: item.1, total: item.2, dashboard: d, showDate: firstOfDay)
                        #else
                        if index > 0 { Divider().padding(.leading, Fmt.metric(56, mac: 64)) }
                        ChargeRow(charge: item.0, subscription: subsByID[item.0.id], index: item.1, total: item.2, dashboard: d)
                        #endif
                    }
                }
            }
        }
    }

    @ViewBuilder private func emptyCharges(_ d: Dashboard) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar").font(.title2).foregroundStyle(.tertiary)
            if selectedDay != nil {
                Text(L10n.text("No charges scheduled for this day", "这一天没有计划扣款")).font(.scaled(.subheadline, mac: 15)).foregroundStyle(.secondary)
            } else if d.subscriptions.isEmpty && d.archived_prepaid.isEmpty && !store.demo {
                Text(Fmt.addHint).font(.scaled(.subheadline, mac: 15)).foregroundStyle(.secondary)
                Button(L10n.text("View Sample", "查看示例")) { Task { await store.setDemo(true) } }
                    .accessibilityIdentifier("overview.sample.open")
                    .macFont(14, .semibold)
                    #if os(macOS)
                    .buttonStyle(MacActionButtonStyle(tone: .accent, rank: .primary))
                    #else
                    .buttonStyle(.glass)
                    #endif
            } else if d.subscriptions.isEmpty && store.demo {
                Text(L10n.text("The sample ledger has no data", "示例账本暂无数据")).font(.scaled(.subheadline, mac: 15)).foregroundStyle(.secondary)
            } else {
                Text(d.subscriptions.isEmpty && !d.archived_prepaid.isEmpty
                     ? L10n.text("Only paid-up subscriptions are here. View or manage them in All Subscriptions.", "这里只有已付清的订阅，可在「全部」中查看或管理。")
                     : L10n.text("No charges scheduled this month.", "这个月没有计划扣款。"))
                    .font(.scaled(.subheadline, mac: 15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }
}

// MARK: - All
struct AllScreen: View {
    #if os(macOS)
    let width: CGFloat
    #endif
    @EnvironmentObject private var store: LedgerStore
    let onEdit: (Subscription) -> Void

    var body: some View {
        let _ = locale
        ScrollView {
            if let d = store.dashboard {
                VStack(alignment: .leading, spacing: 16) {
                    header(d)
                    #if os(macOS)
                    if store.demo { DemoBanner() }
                    #endif
                    searchAndFilters(d)
                    list(d)
                    if !d.archived_prepaid.isEmpty, !(narrowed && matches(d.archived_prepaid, d).isEmpty) { archived(d) }
                }
                #if os(macOS)
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 28)
                .frame(minWidth: 0, maxWidth: 1400)
                .frame(minWidth: 0, maxWidth: .infinity)
                #else
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
                #endif
            }
        }
        .scrollIndicators(Fmt.hidesScrollIndicators ? .hidden : .automatic)
        .dismissKeyboardOnScroll()
        .refreshable { await store.refresh() }
        .confirmationDialog(L10n.text("Delete Subscription", "删除订阅"), isPresented: deleteShown, titleVisibility: .visible, presenting: pendingDelete) { sub in
            Button(L10n.text("Delete", "确认删除"), role: .destructive) { delete(sub) }
            Button(L10n.text("Keep", "保留"), role: .cancel) {}
        } message: { sub in
            Text(L10n.text("Delete “\(sub.name)”? \(sub.prepaid ? "This one-time payment record, with its validity period and bill entry, will be removed from every month." : "Its charge schedule will be removed from every month.") This can’t be undone.",
                           "删除「\(sub.name)」？\(sub.prepaid ? "这笔已付清记录及其有效期、入账展示会在所有月份一并移除" : "它在所有月份的扣款计划都会一并移除")，删除后无法撤销。"))
        }
        #if os(macOS)
        .onChange(of: demoCategories) { previous, current in
            guard let selected = filters.category, !current.values.contains(selected),
                  let id = previous.first(where: { $0.value == selected })?.key,
                  let translated = current[id] else { return }
            filters.category = translated
        }
        .onChange(of: store.demo) { clearNarrowing() }
        .onChange(of: store.importGeneration) { clearNarrowing() }
        .onReceive(NotificationCenter.default.publisher(for: .macFocusSearch)) { _ in searchFocused = true }
        #endif
    }

    @Environment(\.colorScheme) private var scheme
    /// Read so SwiftUI re-evaluates this screen when the interface language changes.
    @Environment(\.locale) private var locale
    @State private var query = ""
    @State private var pendingDelete: Subscription?
    @FocusState private var searchFocused: Bool
    #if os(macOS)
    // The demo translates its own categories. Its stable subscription IDs link both labels.
    private var demoCategories: [Int: String] {
        guard store.demo, let dashboard = store.dashboard else { return [:] }
        return Dictionary(uniqueKeysWithValues: dashboard.subscriptions.map { ($0.id, $0.category) })
    }
    @State private var filters = MacLedgerFilter()
    #endif

    private var deleteShown: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private func delete(_ sub: Subscription) {
        Task {
            do { _ = try await store.mutate("DELETE", "/api/subscriptions/\(sub.id)", ["version": sub.version]) }
            catch { store.issue = error.localizedDescription }
        }
    }

    /// 搜索文字与（Mac）筛选条件同时作用于订阅列表和「未展示的已付清订阅」。
    private func matches(_ items: [Subscription], _ d: Dashboard) -> [Subscription] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let searched = needle.isEmpty ? items : items.filter { Fmt.haystack($0).contains(needle) }
        #if os(macOS)
        guard filters.activeCount > 0 else { return searched }
        return searched.filter { filters.accepts($0, dashboard: d) }
        #else
        return searched
        #endif
    }

    private var filterCount: Int {
        #if os(macOS)
        return filters.activeCount
        #else
        return 0
        #endif
    }

    /// 有搜索文字或筛选条件时为 true。
    private var narrowed: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || filterCount > 0
    }

    private func totalCount(_ d: Dashboard) -> Int { d.subscriptions.count + d.archived_prepaid.count }

    private func resultCount(_ d: Dashboard) -> Int {
        matches(d.subscriptions, d).count + matches(d.archived_prepaid, d).count
    }

    private func clearNarrowing() {
        query = ""
        #if os(macOS)
        filters = MacLedgerFilter()
        #endif
    }

    private func emptyMessage(_ d: Dashboard) -> String {
        let hasQuery = !query.isEmpty
        if !hasQuery && filterCount == 0 { return store.demo ? L10n.text("The sample ledger has no data", "示例账本暂无数据") : Fmt.addHint }
        let archivedHits = matches(d.archived_prepaid, d).count
        let elsewhere = archivedHits > 0
            ? L10n.text(" \(Fmt.plural(archivedHits, "subscription")) in “Paid Subscriptions Not Shown” below \(archivedHits == 1 ? "matches" : "match").", "下方「未展示的已付清订阅」中有 \(archivedHits) 个符合。")
            : ""
        if filterCount == 0 {
            return L10n.text("No subscriptions match “\(query)”. Try a name, category, payment method name or card ending.", "没有匹配「\(query)」的订阅。可以试试名称、分类、付款方式名称或卡片尾号。") + elsewhere
        }
        let lead = hasQuery
            ? L10n.text("No subscriptions match “\(query)” and the current \(Fmt.plural(filterCount, "filter")).", "没有同时匹配「\(query)」和当前 \(filterCount) 个筛选条件的订阅。")
            : L10n.text("No subscriptions match the current \(Fmt.plural(filterCount, "filter")).", "没有符合当前 \(filterCount) 个筛选条件的订阅。")
        return lead + (elsewhere.isEmpty ? L10n.text(" Try loosening or clearing some conditions.", "可以放宽或清除部分条件。") : elsewhere)
    }

    private func header(_ d: Dashboard) -> some View {
        // 同一个 AnyLayout 在行/列之间切换，TransferControls 不会因窗口缩放被重建。
        // 并排时按首行文字基线对齐：收起时标题与导入导出按钮齐平，展开后面板只向下长。
        let inline = headerInline
        let layout = inline
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        return layout {
            HStack(alignment: .center, spacing: 10) {
                Text(L10n.text("All Subscriptions", "全部订阅")).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.6)
                Text(L10n.text("\(d.subscriptions.count)", "\(d.subscriptions.count) 个")).accessibilityLabel(Fmt.plural(d.subscriptions.count, "subscription"))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.fillTertiary, in: .capsule)
                Spacer(minLength: 8)
                #if os(iOS)
                Button { store.toggleTheme() } label: {
                    Image(systemName: scheme == .dark ? "sun.max" : "moon").frame(width: 40, height: 40)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(scheme == .dark ? L10n.text("Switch to light theme", "切换到浅色主题") : L10n.text("Switch to dark theme", "切换到深色主题"))
                #endif
            }
            TransferControls()
                .disabled(store.demo)
                // 并排时给固定宽度：导出后的文件名、说明和错误提示在面板内换行，只增加高度，不会把窗口撑宽。
                .frame(width: inline ? transferWidth : nil)
                .frame(maxWidth: inline ? nil : transferMaxWidth, alignment: .leading)
        }
    }

    /// iPhone 始终把导入导出放在标题下方；Mac 窗口够宽时放到标题右侧。
    private var headerInline: Bool {
        #if os(macOS)
        return width >= 760
        #else
        return false
        #endif
    }

    /// 并排时的面板宽度：按钮与说明文字同一行，960pt 窗口约 480pt，宽窗口最多 520pt，标题区仍留出约 400pt。
    private var transferWidth: CGFloat { min(520, max(420, width * 0.5)) }

    /// 在标题下方时：Mac 与搜索框同宽上限，iPhone 占满整行。
    private var transferMaxWidth: CGFloat {
        #if os(macOS)
        return 560
        #else
        return .infinity
        #endif
    }

    /// Mac：搜索与筛选放进同一张分组卡片；iPhone 只有搜索框。
    @ViewBuilder private func searchAndFilters(_ d: Dashboard) -> some View {
        #if os(macOS)
        MacFilterBar(filters: $filters, d: d, matched: resultCount(d), total: totalCount(d)) {
            searchField
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.cardBackground, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.cardStroke, lineWidth: 1))
        #else
        searchField
        #endif
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L10n.text("Search name, category, payment method, card ending or notes", "搜索名称、分类、付款方式、尾号或备注"), text: $query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .searchFieldTraits()
                .accessibilityIdentifier("all.search")
                #if os(macOS)
                .onExitCommand { query = "" }
                #endif
            if !query.isEmpty {
                #if os(macOS)
                MacIconAction(kind: .clear, label: L10n.text("Clear Search", "清空搜索"), help: L10n.text("Clear search (Esc)", "清空搜索（Esc）")) { query = "" }
                #else
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text("Clear Search", "清空搜索"))
                #endif
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        #if os(macOS)
        .background(Color.pageBackground, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.cardStroke, lineWidth: 1))
        #else
        .glassEffect(.regular, in: .capsule)
        #endif
        #if os(macOS)
        .frame(maxWidth: 560, alignment: .leading)
        .help(L10n.text("Search subscriptions (⌘F). Press Esc to clear.", "搜索订阅（⌘F），Esc 清空"))
        #endif
    }

    @ViewBuilder private func list(_ d: Dashboard) -> some View {
        let items = matches(d.subscriptions, d).sorted {
            let left = Fmt.status(of: $0, in: d), right = Fmt.status(of: $1, in: d)
            if left.rank != right.rank { return left.rank < right.rank }
            return ($0.next_date ?? "9999") < ($1.next_date ?? "9999")
        }
        if items.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: filterCount > 0 ? "line.3.horizontal.decrease.circle" : query.isEmpty ? "tray" : "magnifyingglass")
                    .font(.title2).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Text(emptyMessage(d))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if narrowed && !d.subscriptions.isEmpty {
                    #if os(macOS)
                    MacLabeledAction(kind: .clear,
                                     title: filterCount > 0 && !query.isEmpty ? L10n.text("Clear Search and Filters", "清除搜索和筛选") : filterCount > 0 ? L10n.text("Clear Filters", "清除筛选") : L10n.text("Clear Search", "清空搜索"),
                                     action: clearNarrowing)
                        .accessibilityIdentifier("all.clearNarrowing")
                    #else
                    Button(filterCount > 0 && !query.isEmpty ? L10n.text("Clear Search and Filters", "清除搜索和筛选") : filterCount > 0 ? L10n.text("Clear Filters", "清除筛选") : L10n.text("Clear Search", "清空搜索"),
                           action: clearNarrowing)
                        .accessibilityIdentifier("all.clearNarrowing")
                    #endif
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("all.empty")
        } else {
            cards(items, d)
        }
    }

    /// iPhone 单列；Mac 按窗口宽度自适应列数，每张卡至少 340pt 宽。
    private func cards(_ items: [Subscription], _ d: Dashboard) -> some View {
        #if os(macOS)
        let columns = [GridItem(.adaptive(minimum: 340, maximum: 560), spacing: 16, alignment: .top)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
            ForEach(items) { sub in
                SubscriptionCard(sub: sub, dashboard: d, readonly: store.demo,
                                 onEdit: { onEdit(sub) }, onDelete: { pendingDelete = sub })
            }
        }
        #else
        return LazyVStack(spacing: 12) {
            ForEach(items) { sub in
                SubscriptionCard(sub: sub, dashboard: d, readonly: store.demo,
                                 onEdit: { onEdit(sub) }, onDelete: { pendingDelete = sub })
            }
        }
        #endif
    }

    @ViewBuilder private func archived(_ d: Dashboard) -> some View {
        let items = matches(d.archived_prepaid, d)
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.text("Paid Subscriptions Not Shown for " + Fmt.monthTitle(d.month), Fmt.monthCompact(d.month) + "未展示的已付清订阅")).font(.headline)
            Text(narrowed ? L10n.text("\(items.count) of \(d.archived_prepaid.count) paid subscriptions outside the selected month’s validity period match the current search and filters.",
                                      "不在所选月份有效期内的已付清订阅中，有 \(items.count) / \(d.archived_prepaid.count) 个符合当前搜索与筛选。")
                          : L10n.text("Paid subscriptions outside the selected month’s validity period (expired or not yet active) can be edited or deleted here.",
                                      "不在所选月份有效期内（已过期或尚未生效）的已付清订阅，可在这里编辑、删除。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.top, 8)
        if items.isEmpty {
            Text(L10n.text("No matching paid subscriptions.", "没有匹配的已付清订阅。")).font(.subheadline).foregroundStyle(.secondary)
        } else {
            cards(items, d)
        }
    }
}

// MARK: - Components
/// 分类分布条的段宽计算，独立于视图以便单测。
enum BreakdownLayout {
    struct Segment: Equatable {
        let index: Int
        let width: CGFloat
    }

    /// 按比例分配段宽。零、负数和非数值的分类不画；
    /// 极小的正值至少占 `minimum` 宽，多出的宽度从其余分类按比例扣除，总宽不超过 `width`。
    static func segments(values: [Double], width: CGFloat, spacing: CGFloat, minimum: CGFloat) -> [Segment] {
        let positive: [(index: Int, value: Double)] = values.enumerated()
            .filter { $0.element.isFinite && $0.element > 0 }
            .map { (index: $0.offset, value: $0.element) }
        guard !positive.isEmpty, width > 0 else { return [] }

        let gaps = spacing * CGFloat(positive.count - 1)
        let available = max(0, width - gaps)
        let floor = max(0, minimum)

        // 空间不够每段都保底时，平均分配。
        if floor * CGFloat(positive.count) >= available {
            let even = available / CGFloat(positive.count)
            return positive.map { Segment(index: $0.index, width: even) }
        }

        // 反复把按比例分到不足保底宽的段固定为保底宽，剩余宽度在其余段间按比例分配。
        var pinned = Set<Int>()
        while true {
            let free = positive.filter { !pinned.contains($0.index) }
            let freeTotal = free.reduce(0.0) { $0 + $1.value }
            let freeWidth = available - floor * CGFloat(pinned.count)
            let newlyPinned = free.filter { CGFloat($0.value / freeTotal) * freeWidth < floor }.map(\.index)
            if newlyPinned.isEmpty {
                return positive.map { item in
                    let share = pinned.contains(item.index) ? floor : CGFloat(item.value / freeTotal) * freeWidth
                    return Segment(index: item.index, width: share)
                }
            }
            pinned.formUnion(newlyPinned)
        }
    }
}

/// 分布条中的一段：带白色描边的胶囊，深浅主题下相邻段都能分清。
struct BreakdownSegmentShape: View {
    let color: Color
    let width: CGFloat

    var body: some View {
        Capsule()
            .fill(color)
            .overlay(Capsule().strokeBorder(Color.black.opacity(0.28), lineWidth: 1))
            .frame(width: width)
    }
}

struct BreakdownBar: View {
    let values: [Double]
    private let spacing: CGFloat = 3
    private let minimum: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let segments = BreakdownLayout.segments(values: values, width: proxy.size.width,
                                                    spacing: spacing, minimum: minimum)
            HStack(spacing: spacing) {
                ForEach(segments, id: \.index) { segment in
                    BreakdownSegmentShape(color: Fmt.palette[segment.index % Fmt.palette.count], width: segment.width)
                }
            }
        }
    }
}

/// 主卡宽屏分栏：左侧汇总、右侧分类；窄屏或无分类时退回纵向。仅改排布。
struct SummarySplit<Left: View, Right: View>: View {
    let wide: Bool
    @ViewBuilder let left: Left
    @ViewBuilder let right: Right
    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: 32) {
                left.frame(maxWidth: .infinity, alignment: .leading)
                right.frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 14) { left; right }
        }
    }
}

struct SurfaceCard<Content: View>: View {
    var fillHeight = false
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
            .background(Color.cardBackground, in: .rect(cornerRadius: 22))
            #if os(macOS)
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.cardStroke, lineWidth: 1))
            #else
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.hairline.opacity(0.35), lineWidth: 0.5))
            #endif
    }
}

struct StatusTag: View {
    let info: StatusInfo
    var body: some View {
        Text(info.label)
            .font(.scaled(.caption, mac: 13, weight: .semibold))
            .foregroundStyle(info.tone.color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(info.tone.color.opacity(0.12), in: .capsule)
    }
}

struct MetaPill: View {
    let text: String
    var symbol: String?
    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(text).lineLimit(1)
        }
        .font(.scaled(.caption, mac: 13))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Color.fillTertiary, in: .capsule)
    }
}

/// 付款方式：付款 logo 加名称和尾号，扣款行与订阅卡共用。
struct PaymentBadge: View {
    let method: Payment
    var size: CGFloat = 16
    /// Lets the payment name and card ending wrap onto up to three lines (Mac subscription cards).
    var wraps = false
    /// Read so the payment line is rebuilt when the interface language changes.
    @Environment(\.locale) private var locale
    var body: some View {
        let _ = locale
        HStack(alignment: wraps ? .top : .center, spacing: 6) {
            PaymentIconView(kind: method.kind, network: method.network, size: size)
                .frame(width: size * 1.5, height: size)
            #if os(macOS)
            // 过长时从中间省略，保留开头的卡名与结尾的组织、尾号；全称见悬停与读屏。
            Text(Fmt.paymentLine(method))
                .lineLimit(wraps ? 3 : 1)
                .truncationMode(.middle)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: wraps)
                .help(Fmt.paymentLine(method))
            #else
            Text(Fmt.paymentLine(method)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            #endif
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Fmt.paymentLine(method))
    }
}

#if os(macOS)
/// Measure each badge once at its natural width. Keep the status at the leading edge
/// and the payment and conversion at the trailing edge when they fit beside it.
private struct ChargeDetailsLayout: Layout {
    private let gap: CGFloat = 12
    private let lineGap: CGFloat = 4

    private func naturalSizes(of subviews: Subviews) -> [CGSize] {
        subviews.map { $0.sizeThatFits(.unspecified) }
    }

    private func frames(width: CGFloat, subviews: Subviews, ideals: [CGSize]) -> [CGRect] {
        var frames: [CGRect] = []
        var first = 0
        var x: CGFloat = 0
        var y: CGFloat = 0
        var height: CGFloat = 0

        func finishLine() {
            guard first < frames.count else { return }
            let free = max(0, width - frames[frames.count - 1].maxX)
            for index in first..<frames.count {
                frames[index].origin.y = y + (height - frames[index].height) / 2
                if first == 0 && index > 0 { frames[index].origin.x += free }
            }
        }

        for index in subviews.indices {
            let ideal = ideals[index]
            if x > 0 && x + gap + ideal.width > width {
                finishLine()
                y += height + lineGap
                first = index
                x = 0
                height = 0
            }
            let size = ideal.width <= width ? ideal : subviews[index].sizeThatFits(.init(width: width, height: nil))
            if x > 0 { x += gap }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width
            height = max(height, size.height)
        }
        finishLine()
        return frames
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = naturalSizes(of: subviews)
        let ideal = sizes.reduce(0) { $0 + $1.width } + gap * CGFloat(max(0, sizes.count - 1))
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? ideal
        let items = frames(width: width, subviews: subviews, ideals: sizes)
        return CGSize(width: width, height: items.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = naturalSizes(of: subviews)
        let items = frames(width: bounds.width, subviews: subviews, ideals: sizes)
        for index in subviews.indices {
            let frame = items[index]
            let childProposal: ProposedViewSize = sizes[index].width <= bounds.width
                ? .unspecified : .init(width: bounds.width, height: nil)
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       anchor: .topLeading, proposal: childProposal)
        }
    }
}
#endif

struct ChargeRow: View {
    let charge: Charge
    let subscription: Subscription?
    let index: Int
    let total: Int
    let dashboard: Dashboard
    var showDate = true
    /// Read so rows are rebuilt when the interface language changes.
    @Environment(\.locale) private var locale

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    /// Mac 明细行：名称与金额为主行；状态、周期、分类、第几笔收成次行；付款方式 logo 与末四位同行；窄时换行，转换金额和警告不丢。
    /// 同一天只在首笔显示日期，其余行保留空白列以对齐；读屏每笔都带完整日期。
    private var macBody: some View {
        let d = dashboard
        let _ = locale
        let display = d.display_currency
        let status = Fmt.status(of: charge, today: d.today)
        let note: String? = charge.currency != display
            ? (charge.converted_amount.map { L10n.text("≈ \(display) \(Fmt.amount($0, display, d.currencies)) · estimate", "≈ \(display) \(Fmt.amount($0, display, d.currencies)) · 估算") } ?? L10n.text("Not converted · excluded from total", "未换算 · 未计入合计"))
            : nil
        let noteColor: Color = charge.converted_amount == nil ? Color.orange : Color.secondary
        let meta = HStack(spacing: 8) {
            StatusTag(info: status).fixedSize()
            if let sub = subscription {
                Text(Fmt.cycleShort(sub) + (sub.category.isEmpty ? "" : " · " + sub.category))
                    .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
            }
            if total > 1 {
                Text(L10n.text("Charge \(index) of \(total)", "第 \(index)/\(total) 笔")).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        var spoken = [Fmt.dayShort(charge.date) + " " + Fmt.weekday(charge.date), charge.name,
                      charge.currency + " " + charge.amount, status.label]
        if let method = charge.payment_method { spoken.append(L10n.text("Payment method ", "付款方式 ") + Fmt.paymentLine(method)) }
        if total > 1 { spoken.append(L10n.text("Charge \(index) of \(total) this month", "本月第 \(index)/\(total) 笔")) }
        if let note { spoken.append(note) }
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                if showDate {
                    Text(String(format: "%02d", Fmt.dayNumber(charge.date))).font(.system(size: 20, weight: .bold)).monospacedDigit()
                    Text(Fmt.weekday(charge.date)).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 52)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 8) {
                    BrandMark(id: charge.logo_id, plate: charge.logo_plate, name: charge.name, size: 26)
                    Text(charge.name).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true).help(charge.name)
                    Spacer(minLength: 6)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(charge.currency).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                        Text(Fmt.amount(charge.amount, charge.currency, d.currencies))
                            .font(.system(size: 18, weight: .semibold)).monospacedDigit().lineLimit(1)
                    }
                    .fixedSize()
                }
                ChargeDetailsLayout {
                    meta
                    if let method = charge.payment_method { PaymentBadge(method: method, size: 18) }
                    if let note {
                        Text(note).font(.system(size: 13)).foregroundStyle(noteColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken.joined(separator: L10n.text(", ", "，")))
    }
    #endif

    private var iosBody: some View {
        let d = dashboard
        let _ = locale
        let display = d.display_currency
        let status = Fmt.status(of: charge, today: d.today)
        let note: String? = charge.currency != display
            ? (charge.converted_amount.map { L10n.text("≈ \(display) \(Fmt.amount($0, display, d.currencies)) · estimate", "≈ \(display) \(Fmt.amount($0, display, d.currencies)) · 估算") } ?? L10n.text("Not converted · excluded from total", "未换算 · 未计入合计"))
            : nil
        let pills = HStack(spacing: 6) {
            StatusTag(info: status)
            if let sub = subscription {
                MetaPill(text: Fmt.cycleShort(sub))
                if !sub.category.isEmpty { MetaPill(text: sub.category) }
            }
        }
        let noteView = Group {
            if let note {
                Text(note)
                    .font(.scaled(.caption, mac: 13))
                    .foregroundStyle(charge.converted_amount == nil ? Color.orange : Color.secondary)
                    .lineLimit(1).fixedSize()
            }
        }
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text(String(format: "%02d", Fmt.dayNumber(charge.date))).font(.scaled(.title3, mac: 20, weight: .bold)).monospacedDigit()
                Text(Fmt.weekday(charge.date)).font(.scaled(.caption2, mac: 13)).foregroundStyle(.secondary)
            }
            .frame(width: Fmt.metric(44, mac: 52))
            .opacity(status.tone == .past ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    BrandMark(id: charge.logo_id, plate: charge.logo_plate, name: charge.name, size: Fmt.metric(22, mac: 26))
                    Text(charge.name).font(.scaled(.body, mac: 16, weight: .semibold)).lineLimit(1).help(charge.name)
                    Spacer(minLength: 6)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(charge.currency).font(.scaled(.caption, mac: 13, weight: .medium)).foregroundStyle(.secondary)
                        Text(Fmt.amount(charge.amount, charge.currency, d.currencies))
                            .font(.scaled(.body, mac: 18, weight: .semibold)).monospacedDigit().lineLimit(1)
                    }
                    .fixedSize()
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { pills; Spacer(minLength: 8); noteView }
                    VStack(alignment: .leading, spacing: 4) { pills; noteView }
                }
                if charge.payment_method != nil || total > 1 {
                    HStack(spacing: 12) {
                        if let method = charge.payment_method {
                            PaymentBadge(method: method, size: Fmt.metric(16, mac: 18))
                        }
                        if total > 1 { Text(L10n.text("Charge \(index) of \(total) this month", "本月第 \(index)/\(total) 笔")) }
                        Spacer(minLength: 0)
                    }
                    .font(.scaled(.caption, mac: 13))
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.text("\(Fmt.dayShort(charge.date)) \(Fmt.weekday(charge.date)), \(charge.name), \(charge.currency) \(charge.amount), \(status.label)",
                                      "\(Fmt.dayShort(charge.date)) \(Fmt.weekday(charge.date))，\(charge.name)，\(charge.currency) \(charge.amount)，\(status.label)")
                            + (charge.payment_method.map { L10n.text(", payment method ", "，付款方式 ") + Fmt.paymentLine($0) } ?? ""))
    }
}

struct SubscriptionCard: View {
    let sub: Subscription
    let dashboard: Dashboard
    let readonly: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    /// Read so the card is rebuilt when the interface language changes.
    @Environment(\.locale) private var locale

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    /// Mac 卡片骨架：顶行=logo+名称（两行、悬停全名）+常显删除；金额独占一行；状态与分类在其下；
    /// 下面是按行对齐的 2×2 字段；底部是轻量文字「编辑」（也可双击卡片）。
    private var macBody: some View {
        let d = dashboard
        let status = Fmt.status(of: sub, in: d)
        let _ = locale
        return SurfaceCard(fillHeight: true) {
            HStack(alignment: .top, spacing: 12) {
                BrandMark(id: sub.logo_id, plate: sub.logo_plate, name: sub.name, size: 44)
                Text(sub.name)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .help(sub.name)
                Button(role: .destructive, action: onDelete) {
                    MacGlyph(kind: .trash, size: 19)
                }
                .buttonStyle(MacActionButtonStyle(tone: .danger, bordered: false, soft: true))
                .disabled(readonly)
                .help(L10n.text("Delete (asks for confirmation first)", "删除（会先确认）"))
                .accessibilityLabel(L10n.text("Delete ", "删除 ") + sub.name)
            }
            .cardHint(readonly)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(sub.currency).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
                    Text(Fmt.amount(sub.amount, sub.currency, d.currencies))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        StatusTag(info: status)
                        if !sub.category.isEmpty { MetaPill(text: sub.category) }
                        Spacer(minLength: 0)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        StatusTag(info: status)
                        if !sub.category.isEmpty { MetaPill(text: sub.category) }
                    }
                }
            }
            .cardHint(readonly)
            Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow(alignment: .top) {
                    field(L10n.text("Cycle", "周期"), Fmt.cycle(sub), sub.prepaid ? (sub.include_in_bill ? L10n.text("Counts toward the payment month’s bill", "计入付款当月账单") : L10n.text("Display only; not in the bill", "仅展示，不计入账单")) : nil)
                    if sub.prepaid {
                        field(L10n.text("Paid On", "付款日"), Fmt.dayFull(sub.renewal_date) + " " + Fmt.weekday(sub.renewal_date), L10n.text("No automatic charge", "无自动扣款"))
                    } else {
                        field(L10n.text("Next Charge", "下次扣款"), sub.next_date.map { Fmt.dayFull($0) + " " + Fmt.weekday($0) } ?? "—",
                              L10n.text("Starts ", "起算 ") + Fmt.dayFull(sub.renewal_date))
                    }
                }
                GridRow(alignment: .top) {
                    field(sub.prepaid ? L10n.text("Valid Until", "有效期至") : L10n.text("End Date", "到期日"), sub.end_date.map(Fmt.dayFull) ?? L10n.text("Ongoing", "持续"), nil)
                    paymentField
                }
            }
            .cardHint(readonly)
            if !sub.notes.isEmpty {
                Text(sub.notes).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(3)
            }
            if !sub.reminder_dates.isEmpty {
                Label(L10n.text("Reminders: ", "提醒 ") + sub.reminder_dates.map(Fmt.dayShort).joined(separator: L10n.text(", ", "、")), systemImage: "bell")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Button(action: onEdit) {
                    HStack(spacing: 6) {
                        MacGlyph(kind: .edit, size: 15)
                        Text(L10n.text("Edit", "编辑")).font(.system(size: 14, weight: .medium))
                    }
                }
                .buttonStyle(MacActionButtonStyle(tone: .accent, bordered: true, rank: .primary))
                .disabled(readonly)
                .help(L10n.text("Edit (or double-click the card)", "编辑（也可双击卡片）"))
                .accessibilityLabel(L10n.text("Edit ", "编辑 ") + sub.name)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(Color.brand.opacity(hovering && !readonly ? 0.45 : 0), lineWidth: 1)
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onTapGesture(count: 2) { if !readonly { onEdit() } }
        .contextMenu {
            if !readonly {
                Button(L10n.text("Edit", "编辑"), systemImage: "pencil", action: onEdit)
                Button(L10n.text("Delete", "删除"), systemImage: "trash", role: .destructive, action: onDelete)
            }
        }
    }
    #endif

    @ViewBuilder private var iosBody: some View {
        let d = dashboard
        let status = Fmt.status(of: sub, in: d)
        let _ = locale
        SurfaceCard(fillHeight: Self.fillsGridRow) {
            HStack(alignment: .top, spacing: 12) {
                BrandMark(id: sub.logo_id, plate: sub.logo_plate, name: sub.name, size: Fmt.metric(44, mac: 48))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(sub.name).font(.scaled(.headline, mac: 17, weight: .semibold)).lineLimit(2).help(sub.name)
                        Spacer(minLength: 6)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(sub.currency).font(.scaled(.caption, mac: 13, weight: .semibold)).foregroundStyle(.secondary)
                            Text(Fmt.amount(sub.amount, sub.currency, d.currencies)).font(.scaled(.headline, mac: 18, weight: .semibold)).monospacedDigit()
                        }
                        .lineLimit(1)
                        .fixedSize()
                        .accessibilityElement(children: .combine)
                    }
                    HStack(spacing: 6) {
                        StatusTag(info: status)
                        if !sub.category.isEmpty { MetaPill(text: sub.category) }
                    }
                }
            }
            .cardHint(readonly)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    field(L10n.text("Cycle", "周期"), Fmt.cycle(sub), sub.prepaid ? (sub.include_in_bill ? L10n.text("Counts toward the payment month’s bill", "计入付款当月账单") : L10n.text("Display only; not in the bill", "仅展示，不计入账单")) : nil)
                    if sub.prepaid {
                        field(L10n.text("Paid On", "付款日"), Fmt.dayFull(sub.renewal_date) + " " + Fmt.weekday(sub.renewal_date), L10n.text("No automatic charge", "无自动扣款"))
                    } else {
                        field(L10n.text("Next Charge", "下次扣款"), sub.next_date.map { Fmt.dayFull($0) + " " + Fmt.weekday($0) } ?? "—",
                              L10n.text("Starts ", "起算 ") + Fmt.dayFull(sub.renewal_date))
                    }
                }
                GridRow {
                    field(sub.prepaid ? L10n.text("Valid Until", "有效期至") : L10n.text("End Date", "到期日"), sub.end_date.map(Fmt.dayFull) ?? L10n.text("Ongoing", "持续"), nil)
                    paymentField
                }
            }
            .cardHint(readonly)
            if !sub.notes.isEmpty {
                Text(sub.notes).font(.scaled(.footnote, mac: 14)).foregroundStyle(.secondary).lineLimit(3)
            }
            if !sub.reminder_dates.isEmpty {
                Label(L10n.text("Reminders: ", "提醒 ") + sub.reminder_dates.map(Fmt.dayShort).joined(separator: L10n.text(", ", "、")), systemImage: "bell")
                    .font(.scaled(.footnote, mac: 14)).foregroundStyle(.secondary)
            }
            if Self.fillsGridRow { Spacer(minLength: 0) }
            actionRow
                .disabled(readonly)
        }
        #if os(macOS)
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(Color.brand.opacity(hovering && !readonly ? 0.45 : 0), lineWidth: 1)
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onTapGesture(count: 2) { if !readonly { onEdit() } }
        #endif
        .contextMenu {
            if !readonly {
                Button(L10n.text("Edit", "编辑"), systemImage: "pencil", action: onEdit)
                Button(L10n.text("Delete", "删除"), systemImage: "trash", role: .destructive, action: onDelete)
            }
        }
    }

    @State private var hovering = false

    /// iPhone 保持主次分明的整行按钮；Mac 用紧凑的编辑与删除按钮，删除点按后仍弹出确认。
    @ViewBuilder private var actionRow: some View {
        #if os(macOS)
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Button(action: onEdit) { Label(L10n.text("Edit", "编辑"), systemImage: "pencil") }
                .font(.system(size: 14, weight: .medium))
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .tint(.brand)
                .help(L10n.text("Edit (or double-click the card)", "编辑（也可双击卡片）"))
                .accessibilityLabel(L10n.text("Edit ", "编辑 ") + sub.name)
            Button(role: .destructive, action: onDelete) { Label(L10n.text("Delete", "删除"), systemImage: "trash") }
                .font(.system(size: 14))
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .tint(Color.adaptive(light: (0.65, 0.08, 0.14), dark: (1, 0.62, 0.61)))
                .help(L10n.text("Delete (asks for confirmation first)", "删除（会先确认）"))
                .accessibilityLabel(L10n.text("Delete ", "删除 ") + sub.name)
        }
        #else
        HStack(spacing: 10) {
            Button(action: onEdit) {
                Label(L10n.text("Edit", "编辑"), systemImage: "pencil").fontWeight(.semibold).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .tint(.brand)
            .accessibilityLabel(L10n.text("Edit ", "编辑 ") + sub.name)
            // 删除降为次要的图标按钮：仍可直接看见并点按，点按后照旧弹出确认。
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash").font(.body.weight(.medium)).frame(width: 24)
            }
            .buttonStyle(.glass)
            .tint(.red)
            .accessibilityLabel(L10n.text("Delete ", "删除 ") + sub.name)
        }
        .controlSize(.large)
        #endif
    }

    /// Mac 网格里同一行的卡片拉齐高度，编辑与删除按钮贴底对齐；iPhone 单列不需要。
    private static var fillsGridRow: Bool {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }

    /// 第四项：付款方式（带付款 logo），未设置时显示「未设置」。
    private var paymentField: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L10n.text("Payment Method", "付款方式")).font(.scaled(.caption, mac: 14)).foregroundStyle(.secondary)
            if let method = sub.payment_method {
                PaymentBadge(method: method, size: Fmt.metric(18, mac: 20), wraps: true).font(.scaled(.subheadline, mac: 16))
            } else {
                Text(L10n.text("Not Set", "未设置")).font(.scaled(.subheadline, mac: 15)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("Payment Method", "付款方式"))
        .accessibilityValue(sub.payment_method.map(Fmt.paymentLine) ?? L10n.text("Not Set", "未设置"))
    }

    private func field(_ title: String, _ value: String, _ note: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.scaled(.caption, mac: 14)).foregroundStyle(.secondary)
            Text(value).font(.scaled(.subheadline, mac: 16)).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            if let note {
                Text(note).font(.scaled(.caption, mac: 13)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct MonthPicker: View {
    let month: String
    let today: String
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var year = 0
    /// Read so an open month sheet is rebuilt when the interface language changes.
    @Environment(\.locale) private var locale

    var body: some View {
        let _ = locale
        NavigationStack {
            VStack(spacing: 16) {
                HStack {
                    Button { year -= 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                        .accessibilityLabel(L10n.text("Previous Year", "上一年"))
                    Spacer()
                    Text(verbatim: L10n.text(String(year), "\(year) 年")).font(.title3.bold()).monospacedDigit()
                    Spacer()
                    Button { year += 1 } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                        .accessibilityLabel(L10n.text("Next Year", "下一年"))
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(1...12, id: \.self) { number in
                        let value = String(format: "%04d-%02d", year, number)
                        let selected = value == month
                        let current = value == String(today.prefix(7))
                        Button {
                            onPick(value)
                            dismiss()
                        } label: {
                            Text(Fmt.monthName(number, short: true))
                                .font(.body.weight(selected || current ? .semibold : .regular))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(selected ? Color.white : current ? Color.brand : Color.primary)
                                .background(selected ? Color.brand : Color.fillTertiary, in: .rect(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("month.choice.\(number)")
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle(L10n.text("Choose Month", "选择月份"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.text("Close", "关闭"), systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(L10n.text("This Month", "本月")) {
                        onPick(String(today.prefix(7)))
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { year = Fmt.parts(month).first ?? 2026 }
    }
}
