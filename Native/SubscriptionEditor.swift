import SwiftUI

fileprivate enum EditorField: Hashable {
    case name, amount, currency, interval, renewal, end, payment, category, notes, reminders, done
}

fileprivate struct CategoryDeletion: Equatable {
    let name: String
    let count: Int
}

/// Everything the person can edit. Dates stay as Date until the request body is built.
fileprivate struct SubscriptionDraft: Equatable {
    var name = ""
    var logoID: String?
    var logoPlate: String?
    var prepaid = false
    var includeInBill = true
    var amount = ""
    var currency = "CNY"
    var cycle = "monthly"
    var intervalText = ""
    var renewal = Date()
    var hasEnd = false
    var end = Date()
    var paymentID: Int?
    var category = ""
    var notes = ""
    var reminders: [String] = []

    init(_ item: Subscription?) {
        guard let item else { return }
        name = item.name
        logoID = item.logo_id
        logoPlate = item.logo_plate
        prepaid = item.prepaid
        includeInBill = item.prepaid ? item.include_in_bill : true
        amount = item.amount
        currency = item.currency
        cycle = ["monthly", "quarterly", "yearly", "custom_days"].contains(item.cycle) ? item.cycle : "monthly"
        intervalText = item.interval_days.map { String($0) } ?? ""
        renewal = LedgerDate.parse(item.renewal_date) ?? Date()
        if let day = item.end_date, let parsed = LedgerDate.parse(day) {
            hasEnd = true
            end = parsed
        }
        paymentID = item.payment_method_id ?? item.payment_method?.id
        category = item.category
        notes = item.notes
        reminders = Array(Set(item.reminder_dates)).sorted()
    }
}

/// Native subscription form (create and edit). Opening it never focuses a field,
/// so the keyboard only appears after the person taps a text field.
struct SubscriptionEditor: View {
    let subscription: Subscription?

    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: EditorField?
    @State private var draft: SubscriptionDraft
    @State private var errors: [EditorField: EditorMessage] = [:]
    @State private var banner: EditorMessage?
    @StateObject private var autosave: MacAutosave
    @State private var baselineLoaded = false
    @State private var quitRequested = false
    @State private var confirmReload = false
    @State private var closing = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale // observed so every section, dialog and footer re-renders on a language switch; the draft is never reset
    @State private var reminderPick = Date()
    @State private var amountRevert: String?
    @State private var endRemembered: Bool
    @State private var endPopover = false
    @State private var paymentNotice: EditorMessage?
    @State private var endPick = Date()
    @State private var logoName: String?
    @State private var showBrandPicker = false
    @State private var showPaymentForm = false
    @State private var showPaymentManager = false
    @State private var confirmDiscard = false
    @State private var categoryBusy = false
    @State private var categoryNote: EditorMessage?
    @State private var pendingCategoryDelete: CategoryDeletion?
    @State private var original: SubscriptionDraft

    init(subscription: Subscription?) {
        self.subscription = subscription
        let initial = SubscriptionDraft(subscription)
        _draft = State(initialValue: initial)
        _autosave = StateObject(wrappedValue: MacAutosave(subscription: subscription))
        _original = State(initialValue: initial)
        _endRemembered = State(initialValue: initial.hasEnd)
    }

    var body: some View {
        let _ = locale
        NavigationStack {
            Form {
                bannerSection
                identitySection
                billingSection
                paymentSection
                categorySection
                notesSection
                reminderSection
            }
            .editorFormStyle()
            .font(.system(size: 15))
            .controlSize(.large)
            .keyboardDismissal()
            .navigationTitle(subscription == nil ? L10n.text("Add Subscription", "新增订阅") : L10n.text("Edit Subscription", "编辑订阅"))
            .inlineTitleBar()
            .toolbar { toolbarContent }
            .defaultFocus($focus, .done)
            .background { escapeCloseButton }
            .interactiveDismissDisabled(draft != original || autosave.state == .writing)
            .onAppear {
                if !baselineLoaded {
                    if let subscription { autosave.acceptBaseline(encodedDraft(), version: subscription.version) }
                    baselineLoaded = true
                }
                MacAutosave.readyToQuit = {
                    !categoryBusy && (store.demo || autosave.hasCommitted(encodedDraft()) ||
                                      (autosave.id == nil && draft == original && autosave.state != .writing))
                }
                MacAutosave.beforeQuit = { await closeOrFlush(quitting: true) }
            }
            .onChange(of: draft) { _, _ in
                guard baselineLoaded, !store.demo else { return }
                banner = nil
                autosave.stage(encodedDraft(), using: store)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .inactive, case .pending = autosave.state {
                    Task { await autosave.flush(using: store) }
                }
            }
            .onDisappear {
                MacAutosave.readyToQuit = nil
                MacAutosave.beforeQuit = nil
            }
            .confirmationDialog(discardTitle, isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(autosave.id == nil ? L10n.text("Discard Without Creating", "放弃，不创建订阅") : L10n.text("Discard Unsaved Changes", "放弃未保存部分"), role: .destructive) {
                    Task {
                        await autosave.discardPending()
                        MacAutosave.readyToQuit = nil
                        MacAutosave.beforeQuit = nil
                        dismiss()
                        if quitRequested { NSApp.terminate(nil) }
                    }
                }
                .accessibilityIdentifier("subscription.discard.confirm")
                Button(L10n.text("Keep Editing", "继续编辑"), role: .cancel) { quitRequested = false }
                    .accessibilityIdentifier("subscription.discard.keep")
            } message: {
                Text(discardMessage).accessibilityIdentifier("subscription.discard.message")
            }
            .confirmationDialog(L10n.text("Replace Unsaved Input with the Latest Record?", "用最新的记录替换未保存的输入？"), isPresented: $confirmReload) {
                Button(L10n.text("Load Latest Record", "载入最新记录"), role: .destructive) { Task { await reloadRecord() } }
                Button(L10n.text("Keep Editing", "继续编辑"), role: .cancel) { }
            }
            .sheet(isPresented: $showBrandPicker) {
                BrandPicker(selectedID: draft.logoID) { brand in
                    draft.logoID = brand?.id
                    draft.logoPlate = brand?.dark_plate
                    logoName = brand.map { $0.zh.isEmpty || $0.zh == $0.en ? $0.en : "\($0.en) · \($0.zh)" }
                    showBrandPicker = false
                }
                .environmentObject(store)
            }
            .sheet(isPresented: $showPaymentForm) {
                PaymentMethodForm(method: nil) { id in
                    draft.paymentID = id
                    errors[.payment] = nil
                    paymentNotice = nil
                }
                .environmentObject(store)
            }
            .sheet(isPresented: $showPaymentManager) {
                PaymentManager().environmentObject(store)
            }
            .onChange(of: store.dashboard?.payment_methods ?? []) { old, new in paymentListChanged(from: old, to: new) }
            .alert(L10n.text("Delete Category?", "删除分类？"),
                   isPresented: Binding(get: { pendingCategoryDelete != nil }, set: { if !$0 { pendingCategoryDelete = nil } }),
                   presenting: pendingCategoryDelete) { item in
                Button(L10n.text("Cancel", "取消"), role: .cancel) { }
                Button(L10n.text("Delete", "确认删除"), role: .destructive) { Task { await confirmDeleteCategory(item) } }
            } message: { item in
                Text(L10n.text(item.count > 0
                     ? (item.count == 1 ? "1 subscription uses “\(item.name)”. Deleting the category will make it uncategorized. The subscription itself won’t be deleted." : "\(item.count) subscriptions use “\(item.name)”. Deleting the category will make them uncategorized. The subscriptions themselves won’t be deleted.")
                     : "No subscriptions use “\(item.name)”.", item.count > 0 ? "目前有 \(item.count) 个订阅使用「\(item.name)」，删除后这些订阅将变为未分类。订阅本身不会被删除。" : "目前没有订阅使用「\(item.name)」。"))
            }
        }
    }

    // MARK: SECTIONS
    @ViewBuilder private var bannerSection: some View {
        if store.demo {
            Section {
                Label(L10n.text("You’re viewing read-only sample data, so changes can’t be saved.", "正在查看只读示例数据，无法保存。"), systemImage: "lock.fill")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
        if case .failed(let message) = autosave.state {
            Section {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                HStack {
                    Button(L10n.text("Retry Autosave", "重试自动保存")) { Task { await autosave.flush(using: store, retry: true) } }
                    if autosave.id != nil {
                        Button(L10n.text("Load Latest Record…", "载入最新记录…")) { confirmReload = true }
                    }
                }
            }
        }
        if let banner {
            Section { Text(banner.text).foregroundStyle(.red) }
        }
    }

    @ViewBuilder private func fieldError(_ field: EditorField) -> some View {
        if let text = errors[field] {
            Label(text.text, systemImage: "exclamationmark.circle.fill")
                .font(.system(size: 13)).foregroundStyle(.red)
                .accessibilityIdentifier("subscription.error.\(String(describing: field))")
        }
    }

    private func helper(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
    }

    private func requiredTag(_ key: String) -> some View {
        let invalid = statusIssues.invalid.contains(key)
        return Text(L10n.text("Required", "必填"))
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(invalid ? Color.orange : Color.secondary)
    }

    private func sectionTitle(_ text: String, required key: String? = nil) -> some View {
        HStack(spacing: 6) {
            Text(text).font(.system(size: 14, weight: .semibold))
            if let key { requiredTag(key) }
        }
    }

    private var trimmedName: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var logoSummary: String {
        if draft.logoID == nil { return L10n.text("Default: name initial", "默认：名称首字") }
        return logoName ?? L10n.text("Icon selected", "已选图标")
    }

    @ViewBuilder private var logoThumbnail: some View {
        if draft.logoID == nil && trimmedName.isEmpty {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.editorPlaceholderFill)
                .frame(width: 32, height: 32)
                .overlay(Image(systemName: "photo").font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary))
        } else {
            BrandMark(id: draft.logoID, plate: draft.logoPlate, name: trimmedName, size: 32)
        }
    }

    @ViewBuilder private var identitySection: some View {
        Section {
            EditorTextField(L10n.text("Name, e.g. Netflix, iCloud+", "名称，如 Netflix、iCloud+"), text: $draft.name)
                .font(.system(size: 17, weight: .medium))
                .focused($focus, equals: .name)
                .submitLabel(.done)
                .onSubmit { focus = nil }
                .autocorrectionDisabled()
                .onChange(of: draft.name) { _, _ in errors[.name] = nil }
                .accessibilityIdentifier("subscription.name")
            fieldError(.name)
            Button {
                focus = nil
                showBrandPicker = true
            } label: {
                HStack(spacing: 12) {
                    logoThumbnail
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("Icon", "图标")).foregroundStyle(.primary)
                        Text(logoSummary).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(MacRowChoiceStyle())
            .help(L10n.text("Choose a company icon", "选择公司图标"))
            .accessibilityLabel(L10n.text("Icon", "图标"))
            .accessibilityValue(logoSummary)
            .accessibilityHint(L10n.text("Choose a company icon", "选择公司图标"))
            .accessibilityIdentifier("subscription.logo.pick")
            if draft.logoID != nil {
                Button(L10n.text("Reset to Name Initial", "恢复默认首字")) {
                    draft.logoID = nil
                    draft.logoPlate = nil
                    logoName = nil
                }
                .accessibilityIdentifier("subscription.logo.reset")
            }
        } header: {
            sectionTitle(L10n.text("Name & Icon", "名称与图标"), required: L10n.text("Name", "名称"))
        }
    }
    private var digits: Int {
        if let option = store.dashboard?.currencies.first(where: { $0.code == draft.currency }) { return option.digits }
        return ["JPY", "KRW"].contains(draft.currency) ? 0 : 2
    }

    /// Decimal places the amount may have. -1 means the decimal point itself is not allowed.
    private var placesLimit: Int { min(digits, 2) == 0 ? -1 : min(digits, 2) }

    private func fractionLength(_ text: String) -> Int? {
        guard let dot = text.firstIndex(of: ".") else { return nil }
        return text[text.index(after: dot)...].count
    }

    private func decimalLimitText() -> EditorMessage {
        EditorMessage(placesLimit < 0 ? "\(draft.currency) allows whole numbers only." : (placesLimit == 1 ? "\(draft.currency) allows up to 1 decimal place." : "\(draft.currency) allows up to \(placesLimit) decimal places."), placesLimit < 0 ? "\(draft.currency) 只能填整数。" : "\(draft.currency) 最多 \(placesLimit) 位小数。")
    }

    /// Reported when the amount already has more places than the selected currency allows, e.g. after switching currency.
    private func currencyMismatch() -> EditorMessage? {
        guard let places = fractionLength(draft.amount), places > placesLimit else { return nil }
        return decimalLimitText().decorated(prefix: ("", "已选 "), suffix: (" Your amount \(draft.amount) wasn’t changed. Please edit it manually.", "原金额 \(draft.amount) 未改动，请手动修改。"))
    }

    private func amountChanged(from old: String, to new: String) {
        if new == amountRevert {
            amountRevert = nil
            return
        }
        if let places = fractionLength(new), places > placesLimit, places > (fractionLength(old) ?? -1) {
            amountRevert = old
            draft.amount = old
            errors[.amount] = decimalLimitText().decorated(suffix: (" Extra digits weren’t entered.", "多出的位数没有输入。"))
            return
        }
        errors[.amount] = currencyMismatch()
    }

    private var currencyChoices: [(code: String, name: String)] {
        var list = (store.dashboard?.currencies ?? []).map { (code: $0.code, name: $0.name) }
        if !list.contains(where: { $0.code == draft.currency }) { list.append((code: draft.currency, name: draft.currency)) }
        return list
    }

    private func length(_ text: String) -> Int { text.unicodeScalars.count }

    @ViewBuilder private var billingSection: some View {
        Section {
            Picker(L10n.text("Payment Type", "付款类型"), selection: $draft.prepaid) {
                Text(L10n.text("Recurring", "常规续费")).tag(false)
                Text(L10n.text("Prepaid", "已一次性付清")).tag(true)
            }
            .billingModePickerStyle()
            .labelsHidden()
            .onChange(of: draft.prepaid) { _, paid in
                errors[.end] = nil
                errors[.interval] = nil
            }
            .accessibilityIdentifier("subscription.billing.mode")
        }

        Section {
            HStack(spacing: 10) {
                Picker(L10n.text("Currency", "支付币种"), selection: $draft.currency) {
                    ForEach(currencyChoices, id: \.code) { item in
                        Text("\(item.code) · \(item.name)").tag(item.code)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .onChange(of: draft.currency) { _, _ in errors[.amount] = currencyMismatch() }
                .accessibilityLabel(L10n.text("Currency", "支付币种"))
                .accessibilityIdentifier("subscription.currency")
                EditorTextField(digits == 0 ? "0" : "0.00", text: $draft.amount)
                    .editorKeyboard(digits == 0 ? .number : .decimal)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                    .focused($focus, equals: .amount)
                    .onChange(of: draft.amount) { old, new in amountChanged(from: old, to: new) }
                    .accessibilityIdentifier("subscription.amount")
                Text(L10n.text(digits == 0 ? "No decimals" : (digits == 1 ? "1 decimal" : "\(digits) decimals"), digits == 0 ? "仅整数" : "最多 \(digits) 位小数"))
                    .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    .accessibilityLabel(L10n.text(digits == 0 ? "\(draft.currency) supports whole numbers only" : (digits == 1 ? "\(draft.currency) supports up to 1 decimal place" : "\(draft.currency) supports up to \(digits) decimal places"), digits == 0 ? "\(draft.currency) 仅支持整数" : "\(draft.currency) 最多 \(digits) 位小数"))
            }
            fieldError(.amount)
        } header: {
            sectionTitle(draft.prepaid ? L10n.text("Total Paid", "实付总额") : L10n.text("Amount per Period", "每期实付金额"), required: L10n.text("Amount", "金额"))
        }

        Section {
            if !draft.prepaid {
                Picker(L10n.text("Billing Cycle", "周期"), selection: $draft.cycle) {
                    Text(L10n.text("Monthly", "每月")).tag("monthly")
                    Text(L10n.text("Quarterly", "每季度")).tag("quarterly")
                    Text(L10n.text("Yearly", "每年")).tag("yearly")
                    Text(L10n.text("Custom Days", "自定义天数")).tag("custom_days")
                }
                .accessibilityIdentifier("subscription.cycle")
                if draft.cycle == "custom_days" {
                    HStack {
                        Text(L10n.text("Every", "每"))
                        EditorTextField("30", text: $draft.intervalText)
                            .editorKeyboard(.number)
                            .multilineTextAlignment(.trailing)
                            .focused($focus, equals: .interval)
                            .onChange(of: draft.intervalText) { _, _ in errors[.interval] = nil }
                            .accessibilityIdentifier("subscription.interval")
                        Text(L10n.text(draft.intervalText.trimmingCharacters(in: .whitespacesAndNewlines) == "1" ? "day" : "days", "天"))
                    }
                    fieldError(.interval)
                }
            }
            DatePicker(L10n.text(draft.prepaid ? "Payment Date" : "First Charge Date", draft.prepaid ? "付款日" : "首次扣款日"), selection: $draft.renewal, displayedComponents: .date)
                .environment(\.locale, L10n.language.locale)
                .onChange(of: draft.renewal) { _, _ in errors[.renewal] = nil; errors[.end] = nil }
                .accessibilityHint(draft.prepaid ? L10n.text("Date of the one-time payment", "一次性付款的日期") : L10n.text("Start date used to calculate each charge", "按周期推算每次扣款的起点"))
                .accessibilityIdentifier("subscription.renewal")
            fieldError(.renewal)
            if draft.prepaid {
                Toggle(L10n.text("Include in Payment Month’s Bill", "计入付款当月账单"), isOn: $draft.includeInBill)
                    .accessibilityIdentifier("subscription.includeInBill")
            }
        } header: {
            sectionTitle(L10n.text(draft.prepaid ? "Payment Date" : "Billing Cycle & First Charge", draft.prepaid ? "付款日期" : "周期与首次扣款"))
        } footer: {
            helper(draft.prepaid ? L10n.text("Paid once; no further charges.", "一次付清，不再扣款。") : L10n.text("Charges are calculated each cycle from the first charge date.", "从首次扣款日起，按周期推算每次扣款。"))
        }

        Section {
            endRows
        } header: {
            if draft.prepaid {
                sectionTitle(L10n.text("End Date", "到期日"), required: L10n.text("End Date", "到期日"))
            } else {
                sectionTitle(L10n.text("End Date (Optional)", "到期日（可选）"))
            }
        } footer: {
            helper(draft.prepaid ? L10n.text("A prepaid subscription needs an end date (inclusive), no earlier than the payment date.", "一次付清必须设置到期日，含当天，不早于付款日。") : L10n.text("Without an end date, charges continue each cycle. With one, the schedule runs through that day (inclusive); the end date itself doesn’t add an extra charge.", "不设置则按周期持续扣款；设置后扣款计划截至该日（含当天），截止日本身不会额外产生一次扣款。"))
        }
    }

    // MARK: END DATE
    // End date, first charge date and reminder dates are three different things. The empty-value entry is a bordered button that opens a calendar popover anchored beside it:
    // Picking a day in the calendar takes effect; when the pick equals the initial day, confirm with the “Use …” button. Cancel or Esc keeps the original value; nothing is written silently.
    private var suggestedEnd: Date { max(draft.renewal, Date()) }

    private var endLowerBound: Date { Calendar.current.startOfDay(for: draft.renewal) }

    private func shortDay(_ date: Date) -> String {
        let sameYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
        return sameYear ? date.formatted(.dateTime.month().day().locale(L10n.language.locale)) : date.formatted(.dateTime.year().month().day().locale(L10n.language.locale))
    }

    /// Decide the initial value before opening: use the existing date; use the removed value if it was removed; use the suggested day only if it was never set.
    private func openEndPopover() {
        focus = nil
        let start = (draft.hasEnd || endRemembered) ? draft.end : suggestedEnd
        endPick = max(start, endLowerBound)
        endPopover = true
    }

    private func commitEnd(_ day: Date) {
        draft.end = day
        draft.hasEnd = true
        endRemembered = true
        errors[.end] = nil
        endPopover = false
    }

    private func removeEnd() {
        draft.hasEnd = false
        errors[.end] = nil
    }

    private var endCalendar: some View {
        VStack(spacing: 10) {
            DatePicker(L10n.text("End Date", "到期日"), selection: $endPick, in: endLowerBound..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.locale, L10n.language.locale)
                .labelsHidden()
                .onChange(of: endPick) { _, day in commitEnd(day) }
                .accessibilityIdentifier("subscription.end.calendar")
            HStack {
                Button(L10n.text("Cancel", "取消")) { endPopover = false }
                    .buttonStyle(MacActionButtonStyle(tone: .neutral, bordered: true, rank: .secondary))
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("subscription.end.cancel")
                Spacer(minLength: 8)
                Button(L10n.text("Use ", "使用 ") + shortDay(endPick)) { commitEnd(endPick) }
                    .buttonStyle(MacActionButtonStyle(tone: .accent, bordered: true, rank: .primary))
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("subscription.end.confirm")
            }
        }
        .padding(14)
        .frame(width: 280)
        .environment(\.locale, L10n.language.locale)
    }

    /// Show end-date problems live (for example the first charge date moved past the end date) so they are not discovered only when the form closes.
    @ViewBuilder private var endIssue: some View {
        if errors[.end] == nil, draft.hasEnd, let text = evaluate().errors[.end] {
            Label(text.text, systemImage: "exclamationmark.circle.fill")
                .font(.system(size: 13)).foregroundStyle(.red)
                .accessibilityIdentifier("subscription.end.issue")
        }
        fieldError(.end)
    }

    private var endButton: some View {
        let day = draft.end.formatted(.dateTime.year().month().day().locale(L10n.language.locale))
        return Button { openEndPopover() } label: {
            Label(draft.hasEnd ? day : L10n.text("Set End Date…", "设置到期日…"), systemImage: "calendar")
        }
        .buttonStyle(MacActionButtonStyle(tone: draft.hasEnd ? .neutral : .accent, bordered: true, rank: draft.hasEnd ? .secondary : .primary))
        .focused($focus, equals: .end)
        .accessibilityLabel(draft.hasEnd ? L10n.text("End Date", "到期日") : L10n.text("Set End Date", "设置到期日"))
        .accessibilityValue(draft.hasEnd ? day : L10n.text("Not set", "未设置"))
        .accessibilityHint(L10n.text("Opens a calendar. The date applies only once selected; press Esc to cancel.", "打开日历；选定日期后才会生效，按 Esc 取消"))
        .accessibilityIdentifier(draft.hasEnd ? "subscription.end" : "subscription.end.choose")
    }

    @ViewBuilder private var endRows: some View {
        HStack(spacing: 8) {
            Text(draft.hasEnd ? L10n.text("Ends On", "截止日期") : (draft.prepaid ? L10n.text("Not set yet", "尚未设置") : L10n.text("No end date", "未设截止日")))
                .foregroundStyle(draft.hasEnd ? Color.primary : Color.secondary)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                endButton
                if draft.hasEnd && !draft.prepaid {
                    Button(L10n.text("Remove", "移除"), role: .destructive) { removeEnd() }
                        .buttonStyle(MacActionButtonStyle(tone: .danger, bordered: true, rank: .secondary))
                        .accessibilityLabel(L10n.text("Remove End Date", "移除到期日"))
                        .accessibilityIdentifier("subscription.end.clear")
                }
            }
            .fixedSize()
            .popover(isPresented: $endPopover, arrowEdge: .bottom) { endCalendar }
        }
        endIssue
    }

    private func choiceRow(_ method: Payment?) -> some View {
        let selected = draft.paymentID == method?.id
        let details = method.map { PaymentText.details($0) } ?? []
        return Button {
            focus = nil
            draft.paymentID = method?.id
            errors[.payment] = nil
            paymentNotice = nil
        } label: {
            HStack(spacing: 12) {
                if let method {
                    PaymentIconView(kind: method.kind, network: method.network, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PaymentText.title(method)).foregroundStyle(.primary)
                        if !details.isEmpty {
                            Text(details.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Image(systemName: "minus.circle").font(.title3).foregroundStyle(.secondary).frame(width: 45, height: 30)
                    Text(L10n.text("None", "不指定")).foregroundStyle(.primary)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, Color.editorCheckFill)
                        .font(.system(size: 17))
                }
            }
        }
        .buttonStyle(MacRowChoiceStyle(selected: selected))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("subscription.payment." + (method.map { String($0.id) } ?? "none"))
    }

    @ViewBuilder private var paymentSection: some View {
        Section {
            choiceRow(nil).focused($focus, equals: .payment)
            ForEach(store.dashboard?.payment_methods ?? []) { method in choiceRow(method) }
            HStack(spacing: 10) {
                Button {
                    focus = nil
                    showPaymentForm = true
                } label: {
                    Text(L10n.text("Add Payment Method", "新建付款方式"))
                }
                .buttonStyle(MacActionButtonStyle(tone: .accent, bordered: true, rank: .primary))
                .disabled(store.demo)
                .accessibilityIdentifier("subscription.payment.new")
                Button {
                    focus = nil
                    showPaymentManager = true
                } label: {
                    Label(L10n.text("Manage Payment Methods", "管理付款方式"), systemImage: "creditcard")
                }
                .buttonStyle(MacActionButtonStyle(tone: .accent, bordered: true, rank: .secondary))
                .accessibilityIdentifier("subscription.payment.manage")
                Spacer(minLength: 0)
            }
            fieldError(.payment)
            if let paymentNotice {
                Label(paymentNotice.text, systemImage: "info.circle.fill")
                    .font(.system(size: 13)).foregroundStyle(.orange)
                    .accessibilityIdentifier("subscription.payment.notice")
            }
        } header: {
            sectionTitle(L10n.text("Payment Method (Optional)", "付款方式（可选）"))
        } footer: {
            helper(L10n.text("A new method is selected automatically.", "新建后自动选中。"))
        }
    }

    private func fold(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
            if scalar.value >= 65 && scalar.value <= 90, let lower = Unicode.Scalar(scalar.value + 32) {
                out.append(lower)
            } else {
                out.append(scalar)
            }
        }
        return String(out)
    }

    private func categoryUsage(_ name: String) -> Int {
        let all = (store.dashboard?.subscriptions ?? []) + (store.dashboard?.archived_prepaid ?? [])
        return all.filter { fold($0.category) == fold(name) }.count
    }

    @ViewBuilder private var categorySection: some View {
        Section {
            let names = store.dashboard?.categories ?? []
            if !names.isEmpty {
                EditorChipRow {
                        ForEach(names, id: \.self) { name in
                            let selected = fold(draft.category) == fold(name)
                            Button {
                                draft.category = selected ? "" : name
                                errors[.category] = nil
                                categoryNote = nil
                                focus = nil
                            } label: {
                                HStack(spacing: 5) {
                                    Text(name).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(Color.white, Color.editorCheckFill)
                                            .font(.system(size: 14))
                                    }
                                }
                                .padding(.horizontal, 12).padding(.vertical, 7)
                            }
                            .buttonStyle(MacChoiceTileStyle(shape: Capsule(), selected: selected))
                            .disabled(categoryBusy)
                            .accessibilityAddTraits(selected ? [.isSelected] : [])
                            .accessibilityIdentifier("subscription.category.chip.\(name)")
                        }
                }
            }
            EditorTextField(L10n.text("Pick a category above, or type a new one", "点选上方分类，或输入新分类"), text: $draft.category)
                .focused($focus, equals: .category)
                .submitLabel(.done)
                .onSubmit { focus = nil }
                .disabled(categoryBusy)
                .onChange(of: draft.category) { _, _ in errors[.category] = nil }
                .accessibilityIdentifier("subscription.category")
            HStack(spacing: 10) {
                Button { Task { await createCategory() } } label: { Label(L10n.text("Add Category", "新增分类"), systemImage: "plus") }
                    .buttonStyle(MacActionButtonStyle(tone: .neutral, bordered: true, rank: .secondary))
                    .disabled(categoryBusy || store.demo)
                    .accessibilityIdentifier("subscription.category.create")
                Button(role: .destructive) { askDeleteCategory() } label: { Label(L10n.text("Delete Category", "删除分类"), systemImage: "trash") }
                    .buttonStyle(MacActionButtonStyle(tone: .danger, bordered: true, rank: .secondary))
                    .disabled(categoryBusy || store.demo || !deleteTargetExists)
                    .help(deleteTargetExists ? L10n.text("Delete the selected category", "删除所选分类") : L10n.text("Select an existing category first", "先选已有分类"))
                    .accessibilityIdentifier("subscription.category.delete")
                if categoryBusy { EditorSpinner() }
            }
            if let categoryNote {
                Text(categoryNote.text).font(.system(size: 13)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("subscription.category.note")
            }
            fieldError(.category)
        } header: {
            Text(L10n.text("Category (Optional)", "分类（可选）"))
        } footer: {
            helper(L10n.text("Categories are saved separately. Deleting a category leaves its subscriptions uncategorized.", "分类单独保存；删除分类后，使用它的订阅变为未分类。"))
        }
    }

    /// Whether the text field matches a saved category; uses the same fold matching as askDeleteCategory and only decides whether the button is enabled.
    private var deleteTargetExists: Bool {
        let typed = draft.category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return false }
        return (store.dashboard?.categories ?? []).contains { fold($0) == fold(typed) }
    }

    private func createCategory() async {
        guard !categoryBusy, !store.demo else { return }
        let name = draft.category.trimmingCharacters(in: .whitespacesAndNewlines)
        errors[.category] = nil
        categoryNote = nil
        focus = nil
        if name.isEmpty { errors[.category] = EditorMessage("Enter a category name above first, then click “Add Category”.", "请先在上方输入分类名称，再点「新增分类」。"); return }
        if length(name) > 40 { errors[.category] = EditorMessage("Category can be up to 40 characters.", "分类最多 40 个字。"); return }
        categoryBusy = true
        defer { categoryBusy = false }
        do {
            let result = try await store.mutate("POST", "/api/categories", ["name": name])
            let saved = (result["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? name
            let created = result["created"] as? Bool ?? false
            draft.category = saved
            categoryNote = EditorMessage(created ? "Added and selected “\(saved)”. The category is saved." : "“\(saved)” already exists and is selected.", created ? "已新增并选中「\(saved)」。分类已保存。" : "「\(saved)」已存在，已选中。")
        } catch {
            errors[.category] = EditorMessage.failure(error)
        }
    }

    private func askDeleteCategory() {
        guard !categoryBusy, !store.demo else { return }
        errors[.category] = nil
        categoryNote = nil
        focus = nil
        let typed = draft.category.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty { errors[.category] = EditorMessage("Select a category to delete first, or type the name of an existing category.", "请先点选要删除的分类，或在输入框里填入已有分类的名称。"); return }
        guard let name = (store.dashboard?.categories ?? []).first(where: { fold($0) == fold(typed) }) else {
            errors[.category] = EditorMessage("“\(typed)” isn’t a saved category, so there’s nothing to delete.", "「\(typed)」不是已保存的分类，没有可删除的内容。")
            return
        }
        pendingCategoryDelete = CategoryDeletion(name: name, count: categoryUsage(name))
    }

    private func confirmDeleteCategory(_ item: CategoryDeletion) async {
        guard !categoryBusy else { return }
        categoryBusy = true
        defer { categoryBusy = false }
        do {
            let result = try await store.mutate("DELETE", "/api/categories", ["name": item.name, "expected_count": item.count])
            let updated = result["updated_subscriptions"] as? [[String: Any]] ?? []
            let affected = (result["affected_count"] as? NSNumber)?.intValue ?? updated.count
            var note: (en: String, zh: String) = ("", "")
            if let id = autosave.id,
               let hit = updated.first(where: { ($0["id"] as? NSNumber)?.intValue == id }) {
                if let previous = (hit["previous_version"] as? NSNumber)?.intValue, previous == autosave.version,
                   let next = (hit["version"] as? NSNumber)?.intValue {
                    autosave.updateRelatedVersion(from: previous, to: next)
                } else {
                    note = ("The subscription you’re editing was changed elsewhere, so saving may report a version conflict.", "正在编辑的订阅已在别处修改过，保存时可能提示版本冲突。")
                }
            }
            if fold(draft.category) == fold(item.name) { draft.category = "" }
            categoryNote = EditorMessage((affected == 1 ? "Deleted category “\(item.name)”. 1 subscription is now uncategorized; the subscription itself remains." : "Deleted category “\(item.name)”. \(affected) subscriptions are now uncategorized; the subscriptions themselves remain.") + note.en, "已删除分类「\(item.name)」，\(affected) 个订阅已变为未分类，订阅本身仍在。" + note.zh)
        } catch {
            await store.refresh()
            errors[.category] = EditorMessage.failure(error, " The latest data was reloaded. Please review it, then confirm the deletion again.", " 已重新载入最新数据，请核对后再确认删除。")
        }
    }
    private func readable(_ day: String) -> String {
        guard let date = LedgerDate.parse(day) else { return day }
        return date.formatted(.dateTime.year().month().day().weekday(.abbreviated).locale(L10n.language.locale))
    }

    @ViewBuilder private var reminderSection: some View {
        Section {
            ForEach(draft.reminders, id: \.self) { day in
                HStack {
                    Image(systemName: "bell.fill").foregroundStyle(Color.orange)
                    Text(readable(day))
                    Spacer(minLength: 0)
                    Button {
                        draft.reminders.removeAll { $0 == day }
                        errors[.reminders] = nil
                    } label: {
                        Label(L10n.text("Remove", "移除"), systemImage: "trash")
                            .font(.system(size: 13, weight: .medium))
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(MacActionButtonStyle(tone: .danger, bordered: true, rank: .secondary))
                    .help(L10n.text("Remove this reminder date", "移除这个提醒日"))
                    .accessibilityLabel(L10n.text("Remove reminder date \(day)", "移除提醒日 \(day)"))
                    .accessibilityIdentifier("subscription.reminder.remove.\(day)")
                }
                .accessibilityIdentifier("subscription.reminder.\(day)")
            }
            HStack {
                DatePicker(L10n.text("Reminder Date", "提醒日期"), selection: $reminderPick, displayedComponents: .date)
                    .environment(\.locale, L10n.language.locale)
                    .accessibilityIdentifier("subscription.reminder.date")
                Button {
                    addReminder()
                } label: {
                    Label(L10n.text("Add", "添加"), systemImage: "plus")
                }
                .buttonStyle(MacActionButtonStyle(tone: .accent, bordered: true, rank: .secondary))
                .accessibilityIdentifier("subscription.reminder.add")
            }
            fieldError(.reminders)
        } header: {
            sectionTitle(L10n.text("Reminder Dates (Optional)", "提醒日（可选）"))
        } footer: {
            helper(L10n.text("Add as many as you like. A reminder shows on Home that day and doesn’t affect amounts.", "可添加多个；提醒日当天在首页显示「今日提醒」，不影响金额。"))
        }
    }

    private func addReminder() {
        focus = nil
        let day = LedgerDate.string(reminderPick)
        if draft.reminders.contains(day) {
            errors[.reminders] = EditorMessage("\(readable(day)) has already been added.", "\(readable(day)) 已经添加过了。")
            return
        }
        errors[.reminders] = nil
        draft.reminders = (draft.reminders + [day]).sorted()
    }
    @ViewBuilder private var notesSection: some View {
        Section {
            EditorTextField(L10n.text("Account, cancellation reminders, etc.", "账号、取消提醒等"), text: $draft.notes, axis: .vertical)
                .lineLimit(3...8)
                .focused($focus, equals: .notes)
                .onChange(of: draft.notes) { _, _ in errors[.notes] = nil }
                .accessibilityIdentifier("subscription.notes")
            fieldError(.notes)
        } header: {
            sectionTitle(L10n.text("Notes", "备注"))
        } footer: {
            helper(L10n.text("Optional. Up to 1,000 characters.", "可选，最多 1000 字。"))
        }
    }

    /// Esc runs the same closeOrFlush path as Done (including its discard confirmation) without a second visible button.
    private var escapeCloseButton: some View {
        Button("") { Task { _ = await closeOrFlush() } }
            .keyboardShortcut(.cancelAction)
            .disabled(closing || categoryBusy)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .automatic) {
            Group {
                if let field = statusTarget {
                    Button { locateIssue(field) } label: {
                        HStack(spacing: 6) {
                            statusLabel
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(MacActionButtonStyle(tone: .neutral, bordered: true, rank: .secondary))
                    .help(L10n.text("Jump to the field that needs attention", "定位到需要填写或检查的位置"))
                } else {
                    statusLabel
                }
            }
            .accessibilityIdentifier("subscription.autosave")
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(L10n.text("Done", "完成")) { Task { _ = await closeOrFlush() } }
                .buttonStyle(MacActionButtonStyle(tone: .accent, bordered: true, rank: .primary))
                .disabled(closing || categoryBusy)
                .keyboardShortcut(.defaultAction)
                .focused($focus, equals: .done)
                .accessibilityIdentifier("subscription.done")
        }
    }

    private var statusLabel: some View {
        Label(saveStatus.text, systemImage: saveStatus.symbol)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(statusNeedsAttention ? Color.orange : Color.secondary)
    }

    private var statusTarget: EditorField? {
        switch autosave.state {
        case .initial, .incomplete: return statusIssues.target
        default: return nil
        }
    }

    private func locateIssue(_ field: EditorField) {
        focus = field
    }

    /// Fields blocking autosave, read from the same evaluate() that buildPayload uses.
    /// blank = not filled yet; invalid = filled but rejected by validation.
    private var statusIssues: (blank: [String], invalid: [String], target: EditorField?) {
        let found = evaluate().errors
        let rows: [(EditorField, String, Bool)] = [
            (.name, L10n.text("Name", "名称"), trimmedName.isEmpty),
            (.amount, L10n.text("Amount", "金额"), draft.amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty),
            (.interval, L10n.text("Days", "天数"), draft.intervalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty),
            (.end, L10n.text("End Date", "到期日"), draft.prepaid && !draft.hasEnd),
            (.payment, L10n.text("Payment Method", "付款方式"), false),
            (.category, L10n.text("Category", "分类"), false),
            (.notes, L10n.text("Notes", "备注"), false),
        ]
        var blank: [String] = []
        var invalid: [String] = []
        for (field, label, isBlank) in rows where found[field] != nil {
            if isBlank { blank.append(label) } else { invalid.append(label) }
        }
        let target = rows.first { found[$0.0] != nil && !$0.2 } ?? rows.first { found[$0.0] != nil }
        return (blank, invalid, target?.0)
    }

    /// Neutral while fields are merely empty; accent only for rejected input or a failed save.
    private var statusNeedsAttention: Bool {
        switch autosave.state {
        case .failed: return true
        case .initial, .incomplete: return !statusIssues.invalid.isEmpty
        default: return false
        }
    }

    private var saveStatus: (text: String, symbol: String) {
        switch autosave.state {
        case .initial, .incomplete:
            let issues = statusIssues
            if !issues.invalid.isEmpty { return (L10n.text("Check: ", "请检查：") + issues.invalid.joined(separator: L10n.text(", ", "、")), "exclamationmark.circle") }
            if !issues.blank.isEmpty { return (L10n.text("Still needed: ", "还需填写：") + issues.blank.joined(separator: L10n.text(", ", "、")), "pencil") }
            return (L10n.text("Autosaves as you type", "填写后自动保存"), "pencil")
        case .pending, .writing: return (L10n.text("Autosaving…", "正在自动保存"), "arrow.triangle.2.circlepath")
        case .saved: return (L10n.text("Autosaved", "已自动保存"), "checkmark.circle")
        case .failed: return (L10n.text("Autosave failed", "自动保存失败"), "exclamationmark.circle")
        }
    }

    private func encodedDraft(reportErrors: Bool = false) -> Data? {
        guard let payload = buildPayload(reportErrors: reportErrors) else { return nil }
        return try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    }

    // MARK: DISCARD CONFIRMATION
    // The confirmation must say what is discarded: a new record is not created at all; a saved record only loses changes since the last autosave.
    private var discardTitle: String {
        autosave.id == nil ? L10n.text("Discard This New Subscription?", "放弃这条新订阅？") : L10n.text("Discard Unsaved Changes?", "放弃未保存的修改？")
    }

    /// Current reasons saving is blocked: first the save-failure message, then validation problems in form order.
    private var discardReasons: [String] {
        var lines: [String] = []
        if case .failed(let message) = autosave.state { lines.append(L10n.text("Save failed: ", "保存失败：") + message) }
        let found = evaluate().errors
        let order: [EditorField] = [.name, .amount, .interval, .end, .payment, .category, .notes]
        for field in order {
            if let text = found[field] { lines.append(text.text) }
        }
        return lines
    }

    private var discardMessage: String {
        var text = autosave.id == nil
            ? L10n.text("This new subscription hasn’t been saved. If you discard it, it won’t be created.", "这条新订阅还没有保存，放弃后不会创建。")
            : L10n.text("What’s already saved stays as is; only changes since the last autosave are discarded.", "已保存的内容保持不变，只丢弃上次自动保存之后的修改。")
        let reasons = discardReasons
        if !reasons.isEmpty { text += L10n.text("\nWhy it couldn’t be saved: ", "\n未能保存的原因：") + reasons.joined(separator: L10n.text("; ", "；")) }
        return text
    }

    /// The payment method was deleted (for example in “Manage Payment Methods”): only clear the invalid selection, keep all other input, and tell the user.
    private func paymentListChanged(from old: [Payment], to new: [Payment]) {
        guard store.dashboard != nil, let id = draft.paymentID,
              old.contains(where: { $0.id == id }), !new.contains(where: { $0.id == id }) else { return }
        let removed = old.first(where: { $0.id == id })
        draft.paymentID = nil
        errors[.payment] = nil
        paymentNotice = EditorMessage("The selected payment method" + (removed.map { " “" + PaymentText.title($0) + "”" } ?? "") + " was deleted and has been set to “None”. Other input is unchanged; you can choose another.", "所选付款方式" + (removed.map { "「" + PaymentText.title($0) + "」" } ?? "") + "已被删除，已改为「不指定」。其他输入没有改动，可重新选择。")
    }

    private func closeOrFlush(quitting: Bool = false) async -> Bool {
        guard !closing, !categoryBusy else { return false }
        closing = true
        defer { closing = false }
        if store.demo || (autosave.id == nil && draft == original && autosave.state != .writing) {
            if !quitting { dismiss() }
            return true
        }
        let payload = encodedDraft(reportErrors: true)
        autosave.stage(payload, using: store)
        if payload == nil {
            quitRequested = quitting
            confirmDiscard = true
            return false
        }
        guard await autosave.flush(using: store) else {
            quitRequested = quitting
            confirmDiscard = true
            return false
        }
        if !quitting { dismiss() }
        return true
    }

    private func reloadRecord() async {
        guard let id = autosave.id else { return }
        await store.refresh()
        let items = (store.dashboard?.subscriptions ?? []) + (store.dashboard?.archived_prepaid ?? [])
        guard let latest = items.first(where: { $0.id == id }) else {
            banner = EditorMessage("The subscription was deleted. Close this form to add it again.", "订阅已删除。关闭表单后可重新添加。")
            return
        }
        draft = SubscriptionDraft(latest)
        endRemembered = latest.end_date != nil
        logoName = nil
        autosave.acceptBaseline(encodedDraft(), version: latest.version)
        banner = nil
        errors = [:]
    }

    /// Mirrors ledger.validate_subscription so most mistakes are caught before the request.
    private func validatedAmount(errors: inout [EditorField: EditorMessage]) -> String? {
        let entered = draft.amount.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "，", with: ",")
        let grouped = entered.range(of: #"^\d{1,3}(,\d{3})+(\.\d+)?$"#, options: .regularExpression) != nil
        let raw = grouped ? entered.replacingOccurrences(of: ",", with: "") : entered
        if raw.isEmpty {
            errors[.amount] = EditorMessage(draft.prepaid ? "Enter the total amount paid." : "Enter the amount paid each period.", draft.prepaid ? "请填写实付总额。" : "请填写每期实付金额。")
            return nil
        }
        guard raw.range(of: #"^[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil else {
            errors[.amount] = EditorMessage(digits == 0 ? "Enter a whole number, such as 1200." : "Use a period for decimals, e.g. 19.99. Thousands may be written as 1,234.56.", digits == 0 ? "请输入整数，例如 1200。" : "小数请用点号，如 19.99。千位可写作 1,234.56。")
            return nil
        }
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        var integer = String(parts[0].drop { $0 == "0" })
        if integer.isEmpty { integer = "0" }
        let fraction = parts.count > 1 ? String(parts[1]) : ""
        if integer.count > 10 {
            errors[.amount] = EditorMessage("The whole-number part can have up to 10 digits.", "整数部分最多 10 位。")
            return nil
        }
        if fraction.count > min(digits, 2) {
            errors[.amount] = EditorMessage(digits == 0 ? "\(draft.currency) allows whole numbers only." : (min(digits, 2) == 1 ? "\(draft.currency) allows up to 1 decimal place." : "\(draft.currency) allows up to \(min(digits, 2)) decimal places."), digits == 0 ? "\(draft.currency) 只能填整数。" : "\(draft.currency) 最多 \(min(digits, 2)) 位小数。")
            return nil
        }
        return fraction.isEmpty ? integer : integer + "." + fraction
    }

    private func buildPayload(reportErrors: Bool) -> [String: Any]? {
        let result = evaluate()
        if result.payload == nil, reportErrors {
            let order: [EditorField] = [.name, .amount, .interval, .end, .payment, .category, .notes]
            errors = result.errors
            if let first = order.first(where: { result.errors[$0] != nil }) { banner = result.errors[first] }
        }
        return result.payload
    }

    /// Side-effect-free validation shared by autosave, close and the status line.
    private func evaluate() -> (payload: [String: Any]?, errors: [EditorField: EditorMessage]) {
        var errors: [EditorField: EditorMessage] = [:]
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let category = draft.category.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let renewal = LedgerDate.string(draft.renewal)
        let end: String? = draft.hasEnd ? LedgerDate.string(draft.end) : nil
        let cycle = draft.prepaid ? "monthly" : draft.cycle
        var interval: Int?

        if name.isEmpty { errors[.name] = EditorMessage("Enter a name.", "请填写名称。") }
        else if length(name) > 80 { errors[.name] = EditorMessage("Name can be up to 80 characters.", "名称最多 80 个字。") }
        let amount = validatedAmount(errors: &errors)
        if !draft.prepaid && cycle == "custom_days" {
            let text = draft.intervalText.trimmingCharacters(in: .whitespacesAndNewlines)
            if let days = Int(text), (1...36500).contains(days), text.allSatisfy({ $0 >= "0" && $0 <= "9" }) {
                interval = days
            } else {
                errors[.interval] = EditorMessage("Enter a whole number of days from 1 to 36,500.", "请填写 1 至 36500 之间的整数天数。")
            }
        }
        if draft.prepaid && end == nil {
            errors[.end] = EditorMessage("A prepaid subscription needs an end date.", "一次性付清须设置到期日。")
        } else if let end, end < renewal {
            errors[.end] = EditorMessage(draft.prepaid ? "The end date can’t be earlier than the payment date." : "The end date can’t be earlier than the first charge date.", draft.prepaid ? "到期日不能早于付款日。" : "到期日不能早于首次扣款日。")
        }
        if let id = draft.paymentID, store.dashboard?.payment_methods.contains(where: { $0.id == id }) == false {
            errors[.payment] = EditorMessage("The selected payment method no longer exists. Choose another.", "所选付款方式已不存在，请重新选择。")
        }
        if length(category) > 40 { errors[.category] = EditorMessage("Category can be up to 40 characters.", "分类最多 40 个字。") }
        if length(notes) > 1000 { errors[.notes] = EditorMessage("Notes can be up to 1,000 characters.", "备注最多 1000 个字。") }

        if !errors.isEmpty { return (nil, errors) }
        let payload: [String: Any] = [
            "name": name,
            "cycle": cycle,
            "interval_days": interval.map { $0 as Any } ?? NSNull(),
            "amount": amount ?? "",
            "currency": draft.currency,
            "renewal_date": renewal,
            "end_date": end.map { $0 as Any } ?? NSNull(),
            "prepaid": draft.prepaid,
            "include_in_bill": draft.prepaid ? draft.includeInBill : true,
            "category": category,
            "notes": notes,
            "payment_method_id": draft.paymentID.map { $0 as Any } ?? NSNull(),
            "logo_id": draft.logoID.map { $0 as Any } ?? NSNull(),
            "reminder_dates": draft.reminders,
        ]
        return (payload, errors)
    }

}
