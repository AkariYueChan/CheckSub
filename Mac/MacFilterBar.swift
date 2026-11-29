#if os(macOS)
import SwiftUI

/// 「全部」页的多维筛选栏。只读写 MacLedgerFilter，匹配规则由 MacLedgerFilter.accepts 负责。
struct MacFilterBar<Search: View>: View {
    @Binding var filters: MacLedgerFilter
    let d: Dashboard
    /// 当前搜索与筛选下，订阅列表与「未展示的已付清订阅」两部分合计的结果数。
    let matched: Int
    let total: Int
    @ViewBuilder let search: Search

    @ScaledMetric(relativeTo: .body) private var spacing: CGFloat = 10
    @State private var askingYear = false
    @State private var yearText = ""
    @State private var lastExpiry: Date?

    private static var otherYearTag: Int { -1 }

    /// Read so the filter bar is rebuilt when the interface language changes.
    @Environment(\.locale) private var locale

    private func yearLabel(_ year: Int) -> String { L10n.text(String(year), "\(year) 年") }

    var body: some View {
        let _ = locale
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    search.frame(minWidth: 220)
                    summary.fixedSize()
                }
                VStack(alignment: .leading, spacing: 10) {
                    search
                    summary
                }
            }
            controls
        }
    }

    private var controls: some View {
        FilterFlow(spacing: spacing + 8) {
            HStack(spacing: 8) { categoryPicker; paymentPicker }
            HStack(spacing: 8) { monthPicker; yearPicker }
            expiryControl
        }
        .font(.system(size: 14))
        .controlSize(.large)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.text("Filter subscriptions", "筛选订阅"))
    }

    // MARK: 分类

    private var categories: [String] {
        var names: [String] = []
        for name in d.categories where !name.isEmpty && !names.contains(name) { names.append(name) }
        for sub in d.subscriptions + d.archived_prepaid where !sub.category.isEmpty && !names.contains(sub.category) {
            names.append(sub.category)
        }
        if let current = filters.category, !current.isEmpty, !names.contains(current) { names.append(current) }
        return names
    }

    private var categoryPicker: some View {
        MacMenuPicker(title: L10n.text("Category", "分类"), valueText: categoryText, selection: $filters.category) {
            Text(L10n.text("All", "全部")).tag(String?.none)
            Text(L10n.text("Uncategorized", "未分类")).tag(String?.some(""))
            Divider()
            ForEach(categories, id: \.self) { Text($0).tag(String?.some($0)) }
        }
        .frame(maxWidth: 300, alignment: .leading)
        .fixedSize()
        .help(L10n.text("Filter by category. “Uncategorized” shows subscriptions without a category.", "按订阅分类筛选；「未分类」显示没有填写分类的订阅。"))
        .accessibilityIdentifier("filter.category")
    }

    private var categoryText: String {
        guard let current = filters.category else { return L10n.text("All", "全部") }
        return current.isEmpty ? L10n.text("Uncategorized", "未分类") : current
    }

    // MARK: 月份与年份

    /// 纵览当前所选月份所在的年度；单选月份时按这一年计算。
    private var overviewYear: Int { Int(d.month.prefix(4)) ?? Calendar.current.component(.year, from: Date()) }

    private var monthPicker: some View {
        MacMenuPicker(title: L10n.text("Billing Month", "扣款月份"), valueText: filters.month.map { Fmt.monthName($0) } ?? L10n.text("Any", "不限"), selection: $filters.month) {
            Text(L10n.text("Any", "不限")).tag(Int?.none)
            Divider()
            ForEach(1...12, id: \.self) { Text(Fmt.monthName($0)).tag(Int?.some($0)) }
        }
        .fixedSize()
        .help(monthHelp)
        .accessibilityIdentifier("filter.month")
    }

    private var monthHelp: String {
        let year = L10n.text(filters.year.map(String.init) ?? "\(overviewYear), the year selected in Overview",
                             filters.year.map { "\($0) 年" } ?? "纵览所选的 \(overviewYear) 年")
        return L10n.text("Shows subscriptions with a scheduled charge in the chosen month of \(year). One-time paid subscriptions match only on a payment date that counts toward the bill.",
                         "显示在\(year)该月有计划扣款的订阅。一次性付清的订阅只在计入账单的付款日匹配。")
    }

    /// 沿用 MacLedgerFilter.yearOptions 的顺序（由近及远的降序）；手动输入的年份也并入列表。
    private var yearChoices: [Int] {
        var years = MacLedgerFilter.yearOptions(d)
        if let current = filters.year, !years.contains(current) { years.append(current) }
        return years.sorted(by: >)
    }

    private var yearSelection: Binding<Int?> {
        Binding(get: { filters.year }, set: { value in
            if value == Self.otherYearTag {
                yearText = filters.year.map(String.init) ?? ""
                askingYear = true
            } else {
                filters.year = value
            }
        })
    }

    private var yearPicker: some View {
        MacMenuPicker(title: L10n.text("Billing Year", "扣款年份"), valueText: filters.year.map { yearLabel($0) } ?? L10n.text("Any", "不限"), selection: yearSelection) {
            Text(L10n.text("Any", "不限")).tag(Int?.none)
            Divider()
            ForEach(yearChoices, id: \.self) { Text(verbatim: yearLabel($0)).tag(Int?.some($0)) }
            Divider()
            Text(L10n.text("Other Year…", "其他年份…")).tag(Int?.some(Self.otherYearTag))
        }
        .fixedSize()
        .help(L10n.text("Shows subscriptions with a scheduled charge on any day of that year. One-time paid subscriptions match only on a payment date that counts toward the bill. For open-ended subscriptions, use “Other Year…” to enter a more distant year.",
                        "显示在该年任意一天有计划扣款的订阅；一次性付清的订阅只在计入账单的付款日匹配。长期无截止的订阅可用「其他年份…」输入更远的年份。"))
        .accessibilityIdentifier("filter.year")
        .popover(isPresented: $askingYear, arrowEdge: .bottom) { yearEntry }
    }

    private var typedYear: Int? {
        guard let value = Int(yearText.trimmingCharacters(in: .whitespaces)), (1...9999).contains(value) else { return nil }
        return value
    }

    private var yearEntry: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("Other Year", "其他年份")).font(.headline)
            TextField(L10n.text("e.g. 2035", "例如 2035"), text: $yearText)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 160)
                .onSubmit(applyTypedYear)
                .accessibilityLabel(L10n.text("Billing year", "扣款年份"))
                .accessibilityIdentifier("filter.yearInput")
            Text(yearText.isEmpty || typedYear != nil
                 ? L10n.text("Enter a year from 1 to 9999 to filter by that year’s charge schedule.", "输入 1–9999 之间的年份，按该年的扣款计划筛选。")
                 : L10n.text("Enter a whole-number year from 1 to 9999.", "请输入 1–9999 之间的整数年份。"))
                .font(.system(size: 13))
                .foregroundStyle(yearText.isEmpty || typedYear != nil ? Color.secondary : Color.red)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(role: .cancel) { askingYear = false } label: { Text(L10n.text("Cancel", "取消")).font(.system(size: 14, weight: .medium)) }
                    .buttonStyle(MacActionButtonStyle(tone: .neutral, bordered: true, rank: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button(action: applyTypedYear) { Text(L10n.text("Apply", "应用")).font(.system(size: 14, weight: .medium)) }
                    .buttonStyle(MacActionButtonStyle(tone: .accent, bordered: true, rank: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(typedYear == nil)
                    .accessibilityIdentifier("filter.yearApply")
            }
        }
        .padding(16)
        .frame(width: 280)
    }

    private func applyTypedYear() {
        guard let value = typedYear else { return }
        filters.year = value
        askingYear = false
    }

    // MARK: 截止日期

    private var today: Date { LedgerDate.parse(d.today) ?? Date() }

    private var expiryOn: Binding<Bool> {
        Binding(get: { filters.expiresBy != nil }, set: { on in
            if on {
                filters.expiresBy = lastExpiry ?? today
            } else {
                lastExpiry = filters.expiresBy
                filters.expiresBy = nil
            }
        })
    }

    /// 统一成当天中午，与 LedgerDate 的日期表示一致，避免时区把日期推到前后一天。
    private var expiryDate: Binding<Date> {
        Binding(get: { filters.expiresBy ?? lastExpiry ?? today }, set: { picked in
            let day = LedgerDate.parse(LedgerDate.string(picked)) ?? picked
            lastExpiry = day
            filters.expiresBy = day
        })
    }

    private var expiryControl: some View {
        HStack(spacing: 8) {
            Toggle(L10n.text("Expires by", "到期不晚于"), isOn: expiryOn)
                .toggleStyle(MacChipToggleStyle())
                .accessibilityIdentifier("filter.expires")
            if filters.expiresBy != nil {
                DatePicker(L10n.text("Expiry date (inclusive)", "到期日期（含当日）"), selection: expiryDate, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .environment(\.locale, L10n.language.locale)
                    .modifier(MacMenuSurface())
                    .accessibilityLabel(L10n.text("Expiry date, inclusive", "到期日期，含当日"))
                    .accessibilityIdentifier("filter.expiresDate")
                Text(L10n.text("Inclusive", "含当日")).foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .help(L10n.text("Shows only subscriptions with an explicit end date on or before the selected date, including expired ones and one-time paid subscriptions not listed this month. Subscriptions without an end date do not appear.",
                        "只显示设有明确到期日、且在所选日期当天或之前到期的订阅，包括已过期和未在本月展示的已付清订阅；没有截止日期的订阅不会出现。"))
    }

    // MARK: 付款方式

    private var paymentPicker: some View {
        MacMenuPicker(title: L10n.text("Payment Method", "付款方式"), valueText: paymentText, selection: $filters.paymentID, maxValueWidth: 240) {
            Text(L10n.text("All", "全部")).tag(Int?.none)
            Text(L10n.text("Not Set", "未设置")).tag(Int?.some(0))
            Divider()
            ForEach(d.payment_methods) { Text(paymentTitle($0)).tag(Int?.some($0.id)) }
            if let id = filters.paymentID, id != 0, !d.payment_methods.contains(where: { $0.id == id }) {
                Text(L10n.text("Deleted payment method", "已删除的付款方式")).tag(Int?.some(id))
            }
        }
        .frame(maxWidth: 320, alignment: .leading)
        .fixedSize()
        .help(d.payment_methods.first(where: { $0.id == filters.paymentID }).map(Fmt.paymentLine)
              ?? L10n.text("Filter by payment method. “Not Set” shows subscriptions with no payment method.", "按付款方式筛选。「未设置」显示没有选择付款方式的订阅。"))
        .accessibilityIdentifier("filter.payment")
    }

    private var paymentText: String {
        guard let id = filters.paymentID else { return L10n.text("All", "全部") }
        if id == 0 { return L10n.text("Not Set", "未设置") }
        return d.payment_methods.first(where: { $0.id == id }).map(paymentTitle) ?? L10n.text("Deleted payment method", "已删除的付款方式")
    }

    private func paymentTitle(_ method: Payment) -> String {
        let kind = method.kind == "bank_card" && !method.network.isEmpty
            ? PaymentText.network(method.network) : PaymentKinds.info(method.kind).label
        var parts = [kind]
        if !method.last4.isEmpty { parts.append(L10n.text("Ending in ", "尾号 ") + method.last4) }
        if !method.label.isEmpty && method.label.localizedCaseInsensitiveCompare(kind) != .orderedSame {
            parts.append(method.label)
        }
        return parts.joined(separator: " · ")
    }

    // MARK: 结果数与清除

    private var countText: String {
        matched == total
            ? L10n.text(Fmt.plural(total, "subscription"), "共 \(total) 个")
            : L10n.text("Showing \(matched) of \(total)", "显示 \(matched) / \(total) 个")
    }

    /// 结果数与清除：由「全部」页放在搜索框同一行。
    private var summary: some View {
        FilterFlow(spacing: 8) {
            Text(countText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel(matched == total
                                    ? L10n.text(Fmt.plural(total, "subscription"), "共 \(total) 个订阅")
                                    : L10n.text("\(matched) of \(Fmt.plural(total, "subscription")) match", "符合条件 \(matched) 个，共 \(total) 个"))
                .accessibilityIdentifier("filter.count")
            if filters.month != nil && filters.year == nil {
                Text(verbatim: L10n.text("Month uses \(overviewYear)", "月份按 \(overviewYear) 年"))
                    .foregroundStyle(.secondary)
                    .help(L10n.text("With no year selected, the month applies to the year chosen in Overview.", "未选年份时，月份按纵览所选年度计算。"))
            }
            if filters.activeCount > 0 {
                Button { filters = MacLedgerFilter() } label: {
                    HStack(spacing: 6) {
                        MacGlyph(kind: .clear, size: 15)
                        Text(L10n.text("Clear Filters (\(filters.activeCount))", "清除筛选（\(filters.activeCount)）")).font(.system(size: 14, weight: .medium))
                    }
                }
                .buttonStyle(MacActionButtonStyle(tone: .neutral, bordered: true, rank: .secondary))
                .help(L10n.text("Clear all filters and keep the search text", "清除全部筛选条件，保留搜索文字"))
                .accessibilityIdentifier("filter.clear")
            }
        }
    }
}

/// 从左到右排列，宽度不够时换行；每行内垂直居中。窗口变窄或字号变大时筛选项自动折到下一行。
private struct FilterFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(width: bounds.width, subviews).frames
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var rows: [[(index: Int, size: CGSize)]] = [[]]
        var x: CGFloat = 0
        for (index, view) in subviews.enumerated() {
            let ideal = view.sizeThatFits(.unspecified)
            let size = CGSize(width: min(ideal.width, width), height: ideal.height)
            if x > 0, x + size.width > width {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append((index, size))
            x += size.width + spacing
        }

        var frames = Array(repeating: CGRect.zero, count: subviews.count)
        var y: CGFloat = 0
        var widest: CGFloat = 0
        for row in rows where !row.isEmpty {
            let height = row.map(\.size.height).max() ?? 0
            var rowX: CGFloat = 0
            for item in row {
                frames[item.index] = CGRect(x: rowX, y: y + (height - item.size.height) / 2,
                                            width: item.size.width, height: item.size.height)
                rowX += item.size.width + spacing
            }
            widest = max(widest, rowX - spacing)
            y += height + spacing
        }
        return (frames, CGSize(width: widest, height: max(0, y - spacing)))
    }
}
#endif
