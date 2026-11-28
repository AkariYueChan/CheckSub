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

    var body: some View {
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
        .accessibilityLabel("Filter subscriptions")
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
        MacMenuPicker(title: "Category", valueText: categoryText, selection: $filters.category) {
            Text("All").tag(String?.none)
            Text("Uncategorized").tag(String?.some(""))
            Divider()
            ForEach(categories, id: \.self) { Text($0).tag(String?.some($0)) }
        }
        .frame(maxWidth: 300, alignment: .leading)
        .fixedSize()
        .help("Filter by category. “Uncategorized” shows subscriptions without a category.")
        .accessibilityIdentifier("filter.category")
    }

    private var categoryText: String {
        guard let current = filters.category else { return "All" }
        return current.isEmpty ? "Uncategorized" : current
    }

    // MARK: 月份与年份

    /// 纵览当前所选月份所在的年度；单选月份时按这一年计算。
    private var overviewYear: Int { Int(d.month.prefix(4)) ?? Calendar.current.component(.year, from: Date()) }

    private var monthPicker: some View {
        MacMenuPicker(title: "Billing Month", valueText: filters.month.map { Fmt.monthName($0) } ?? "Any", selection: $filters.month) {
            Text("Any").tag(Int?.none)
            Divider()
            ForEach(1...12, id: \.self) { Text(Fmt.monthName($0)).tag(Int?.some($0)) }
        }
        .fixedSize()
        .help(monthHelp)
        .accessibilityIdentifier("filter.month")
    }

    private var monthHelp: String {
        let year = filters.year.map(String.init) ?? "\(overviewYear), the year selected in Overview"
        return "Shows subscriptions with a scheduled charge in the chosen month of \(year). One-time paid subscriptions match only on a payment date that counts toward the bill."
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
        MacMenuPicker(title: "Billing Year", valueText: filters.year.map(String.init) ?? "Any", selection: yearSelection) {
            Text("Any").tag(Int?.none)
            Divider()
            ForEach(yearChoices, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
            Divider()
            Text("Other Year…").tag(Int?.some(Self.otherYearTag))
        }
        .fixedSize()
        .help("Shows subscriptions with a scheduled charge on any day of that year. One-time paid subscriptions match only on a payment date that counts toward the bill. For open-ended subscriptions, use “Other Year…” to enter a more distant year.")
        .accessibilityIdentifier("filter.year")
        .popover(isPresented: $askingYear, arrowEdge: .bottom) { yearEntry }
    }

    private var typedYear: Int? {
        guard let value = Int(yearText.trimmingCharacters(in: .whitespaces)), (1...9999).contains(value) else { return nil }
        return value
    }

    private var yearEntry: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Other Year").font(.headline)
            TextField("e.g. 2035", text: $yearText)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 160)
                .onSubmit(applyTypedYear)
                .accessibilityLabel("Billing year")
                .accessibilityIdentifier("filter.yearInput")
            Text(yearText.isEmpty || typedYear != nil ? "Enter a year from 1 to 9999 to filter by that year’s charge schedule." : "Enter a whole-number year from 1 to 9999.")
                .font(.system(size: 13))
                .foregroundStyle(yearText.isEmpty || typedYear != nil ? Color.secondary : Color.red)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(role: .cancel) { askingYear = false } label: { Text("Cancel").font(.system(size: 14, weight: .medium)) }
                    .buttonStyle(MacActionButtonStyle(tone: .neutral, bordered: true, rank: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button(action: applyTypedYear) { Text("Apply").font(.system(size: 14, weight: .medium)) }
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
            Toggle("Expires by", isOn: expiryOn)
                .toggleStyle(MacChipToggleStyle())
                .accessibilityIdentifier("filter.expires")
            if filters.expiresBy != nil {
                DatePicker("Expiry date (inclusive)", selection: expiryDate, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .modifier(MacMenuSurface())
                    .accessibilityLabel("Expiry date, inclusive")
                    .accessibilityIdentifier("filter.expiresDate")
                Text("Inclusive").foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .help("Shows only subscriptions with an explicit end date on or before the selected date, including expired ones and one-time paid subscriptions not listed this month. Subscriptions without an end date do not appear.")
    }

    // MARK: 付款方式

    private var paymentPicker: some View {
        MacMenuPicker(title: "Payment Method", valueText: paymentText, selection: $filters.paymentID, maxValueWidth: 240) {
            Text("All").tag(Int?.none)
            Text("Not Set").tag(Int?.some(0))
            Divider()
            ForEach(d.payment_methods) { Text(paymentTitle($0)).tag(Int?.some($0.id)) }
            if let id = filters.paymentID, id != 0, !d.payment_methods.contains(where: { $0.id == id }) {
                Text("Deleted payment method").tag(Int?.some(id))
            }
        }
        .frame(maxWidth: 320, alignment: .leading)
        .fixedSize()
        .help(d.payment_methods.first(where: { $0.id == filters.paymentID }).map(Fmt.paymentLine)
              ?? "Filter by payment method. “Not Set” shows subscriptions with no payment method.")
        .accessibilityIdentifier("filter.payment")
    }

    private var paymentText: String {
        guard let id = filters.paymentID else { return "All" }
        if id == 0 { return "Not Set" }
        return d.payment_methods.first(where: { $0.id == id }).map(paymentTitle) ?? "Deleted payment method"
    }

    private func paymentTitle(_ method: Payment) -> String {
        let kind = method.kind == "bank_card" && !method.network.isEmpty
            ? PaymentText.network(method.network) : PaymentKinds.info(method.kind).label
        var parts = [kind]
        if !method.last4.isEmpty { parts.append("Ending in " + method.last4) }
        if !method.label.isEmpty && method.label.localizedCaseInsensitiveCompare(kind) != .orderedSame {
            parts.append(method.label)
        }
        return parts.joined(separator: " · ")
    }

    // MARK: 结果数与清除

    private var countText: String {
        matched == total ? Fmt.plural(total, "subscription") : "Showing \(matched) of \(total)"
    }

    /// 结果数与清除：由「全部」页放在搜索框同一行。
    private var summary: some View {
        FilterFlow(spacing: 8) {
            Text(countText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel(matched == total ? Fmt.plural(total, "subscription") : "\(matched) of \(Fmt.plural(total, "subscription")) match")
                .accessibilityIdentifier("filter.count")
            if filters.month != nil && filters.year == nil {
                Text(verbatim: "Month uses \(overviewYear)")
                    .foregroundStyle(.secondary)
                    .help("With no year selected, the month applies to the year chosen in Overview.")
            }
            if filters.activeCount > 0 {
                Button { filters = MacLedgerFilter() } label: {
                    HStack(spacing: 6) {
                        MacGlyph(kind: .clear, size: 15)
                        Text("Clear Filters (\(filters.activeCount))").font(.system(size: 14, weight: .medium))
                    }
                }
                .buttonStyle(MacActionButtonStyle(tone: .neutral, bordered: true, rank: .secondary))
                .help("Clear all filters and keep the search text")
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
