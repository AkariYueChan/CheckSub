import EventKit
import Foundation

private enum CalendarExportError: LocalizedError {
    case accessDenied, noDestination, busy, invalidMonth, invalidDate

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return L10n.text("Allow CheckSub full access to Calendar in System Settings → Privacy & Security → Calendars, then try again.",
                             "请在系统设置的「隐私与安全性 → 日历」中允许 CheckSub 完全访问日历，然后重试。")
        case .noDestination:
            return L10n.text("Choose a default calendar that allows changes in the Calendar app, then try again.",
                             "请在系统日历中设置一个可写的默认日历，然后重试。")
        case .busy: return L10n.text("Events are already being added. Please wait.", "正在添加日程，请稍候。")
        case .invalidMonth: return L10n.text("Couldn’t recognize the selected month.", "无法识别所选月份。")
        case .invalidDate: return L10n.text("A subscription date is invalid or falls outside the selected month.", "订阅日期无效或不在所选月份内。")
        }
    }
}

struct SubscriptionCalendarDay: Decodable {
    let uid: String
    let day: String
    let title: String

    var marker: URL {
        URL(string: "checksub://calendar")!.appendingPathComponent(uid).appendingPathComponent(day)
    }

    func event(in store: EKEventStore, calendar: EKCalendar, day interval: DateInterval) -> EKEvent {
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        event.url = marker
        event.isAllDay = true
        event.startDate = interval.start
        // macOS EventKit represents the last day of an all-day event through 23:59:59 (TN3130).
        event.endDate = interval.end.addingTimeInterval(-1)
        return event
    }
}

protocol MonthCalendarDestination: AnyObject {
    var name: String { get }
    func existing(in month: DateInterval) async throws -> Set<URL>
    func insert(_ item: SubscriptionCalendarDay, day: DateInterval) throws
    func commit() throws
}

private final class SystemCalendarDestination: MonthCalendarDestination {
    private let store = EKEventStore()
    private var calendar: EKCalendar?
    var name: String { calendar?.title ?? L10n.text("Calendar", "系统日历") }

    func existing(in month: DateInterval) async throws -> Set<URL> {
        guard try await store.requestFullAccessToEvents() else {
            throw CalendarExportError.accessDenied
        }
        guard let calendar = store.defaultCalendarForNewEvents, calendar.allowsContentModifications else {
            throw CalendarExportError.noDestination
        }
        self.calendar = calendar
        let query = store.predicateForEvents(withStart: month.start, end: month.end, calendars: nil)
        return Set(store.events(matching: query).compactMap { event in
            guard let url = event.url, url.scheme == "checksub", url.host == "calendar" else { return nil }
            return url
        })
    }

    func insert(_ item: SubscriptionCalendarDay, day: DateInterval) throws {
        guard let calendar else { throw CalendarExportError.noDestination }
        let event = item.event(in: store, calendar: calendar, day: day)
        try store.save(event, span: .thisEvent, commit: false)
    }

    func commit() throws { try store.commit() }
}

struct CalendarExportReceipt: Sendable {
    let month: String
    let zone: TimeZone
    var added = 0
    var skipped = 0
    var calendarName = ""

    /// "2026-11" becomes "November 2026" or "2026年11月", following the app language rather than the system region.
    private static func monthLabel(_ month: String, zone: TimeZone) -> String {
        let parts = month.split(separator: "-").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard parts.count == 2,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1, hour: 12)) else { return month }
        let formatter = DateFormatter()
        formatter.locale = L10n.language.locale
        formatter.calendar = calendar
        formatter.timeZone = zone
        formatter.dateFormat = L10n.text("LLLL yyyy", "yyyy年M月")
        return formatter.string(from: date)
    }

    var message: String {
        let label = Self.monthLabel(month, zone: zone)
        if added == 0 && skipped == 0 {
            return L10n.text("No subscription events to add for \(label).", "\(label)没有需要添加的订阅日程。")
        }
        if added == 0 {
            return L10n.text(skipped == 1 ? "The event for \(label) is already in Calendar."
                                           : "All \(skipped) events for \(label) are already in Calendar.",
                             "\(label)的 \(skipped) 条日程已在系统日历中。")
        }
        let noun = added == 1 ? "event" : "events"
        let suffix = L10n.text(skipped > 0 ? ", skipped \(skipped) already there" : "",
                               skipped > 0 ? "，跳过已有的 \(skipped) 条" : "")
        return L10n.text("Added \(added) \(noun) for \(label) to “\(calendarName)”\(suffix).",
                         "\(label)已添加 \(added) 条到「\(calendarName)」\(suffix)。")
    }
}

actor MonthCalendarExporter {
    static let shared = MonthCalendarExporter()
    private var exporting = false

    func add(_ entries: [SubscriptionCalendarDay], month: String, zone: TimeZone = .current,
             destination: () -> MonthCalendarDestination = { SystemCalendarDestination() }) async throws -> CalendarExportReceipt {
        guard !entries.isEmpty else {
            return CalendarExportReceipt(month: month, zone: zone)
        }
        guard !exporting else { throw CalendarExportError.busy }
        exporting = true
        defer { exporting = false }

        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = zone
        func date(_ iso: String) -> Date? {
            guard let civil = CivilDate(iso),
                  let noon = clock.date(from: DateComponents(year: civil.year, month: civil.month, day: civil.day, hour: 12)),
                  CivilDate.today(now: noon, timeZone: zone) == civil else { return nil }
            return noon
        }
        guard let first = date(month + "-01"), let interval = clock.dateInterval(of: .month, for: first) else {
            throw CalendarExportError.invalidMonth
        }
        let scheduled = try entries.map { item in
            guard let noon = date(item.day), noon >= interval.start, noon < interval.end,
                  let day = clock.dateInterval(of: .day, for: noon) else { throw CalendarExportError.invalidDate }
            return (item, day)
        }
        let target = destination()
        var known = try await target.existing(in: interval)
        var added = 0
        for (item, day) in scheduled {
            if known.insert(item.marker).inserted {
                try target.insert(item, day: day)
                added += 1
            }
        }
        if added > 0 { try target.commit() }
        let skipped = entries.count - added
        return CalendarExportReceipt(month: month, zone: zone, added: added, skipped: skipped, calendarName: target.name)
    }
}
