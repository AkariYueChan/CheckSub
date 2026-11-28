import Foundation

struct MacLedgerFilter: Equatable {
    var category: String?
    var month: Int?
    var year: Int?
    var expiresBy: Date?
    /// Zero selects subscriptions without a payment method.
    var paymentID: Int?

    var activeCount: Int {
        [category != nil, month != nil, year != nil, expiresBy != nil, paymentID != nil].filter { $0 }.count
    }

    func accepts(_ item: Subscription, dashboard: Dashboard) -> Bool {
        if let category, item.category.caseInsensitiveCompare(category) != .orderedSame { return false }
        if let paymentID, (item.payment_method_id ?? item.payment_method?.id ?? 0) != paymentID { return false }
        if let expiresBy {
            guard let end = item.end_date, end <= LedgerDate.string(expiresBy) else { return false }
        }
        guard month != nil || year != nil else { return true }
        guard let selectedYear = year ?? Int(dashboard.month.prefix(4)),
              let anchor = CivilDate(item.renewal_date) else { return false }
        if item.prepaid {
            return item.include_in_bill && anchor.year == selectedYear && (month == nil || anchor.month == month)
        }

        let rule = WidgetRule(id: item.id, name: item.name, cycle: item.cycle,
                              renewal_date: item.renewal_date, interval_days: item.interval_days,
                              end_date: item.end_date, prepaid: item.prepaid)
        let end = item.end_date.flatMap(CivilDate.init)
        let months = (month ?? 1)...(month ?? 12)
        return months.contains { number in
            guard let start = CivilDate(year: selectedYear, month: number, day: 1) else { return false }
            return !Upcoming.renewalDates(rule, anchor: anchor, end: end, from: start, through: start.lastDayOfMonth).isEmpty
        }
    }

    static func yearOptions(_ dashboard: Dashboard) -> [Int] {
        let current = Int(dashboard.month.prefix(4)) ?? CivilDate.today().year
        var years = Set(max(1, current - 5)...min(9999, current + 5))
        for item in dashboard.subscriptions + dashboard.archived_prepaid {
            for date in [item.renewal_date, item.end_date, item.next_date].compactMap({ $0 }) {
                if let year = Int(date.prefix(4)) { years.insert(year) }
            }
        }
        return years.sorted(by: >)
    }
}
