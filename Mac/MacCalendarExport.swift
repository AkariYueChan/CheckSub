import EventKit
import Foundation

private enum CalendarExportError: LocalizedError {
    case accessDenied, noDestination, busy, invalidMonth, invalidDate

    var errorDescription: String? {
        switch self {
        case .accessDenied: return "请在系统设置的「隐私与安全性 → 日历」中允许 CheckSub 完全访问日历，然后重试。"
        case .noDestination: return "请在系统日历中设置一个可写的默认日历，然后重试。"
        case .busy: return "正在添加日程，请稍候。"
        case .invalidMonth: return "无法识别所选月份。"
        case .invalidDate: return "订阅日期无效或不在所选月份内。"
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
    var name: String { calendar?.title ?? "系统日历" }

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

actor MonthCalendarExporter {
    static let shared = MonthCalendarExporter()
    private var exporting = false

    func add(_ entries: [SubscriptionCalendarDay], month: String, zone: TimeZone = .current,
             destination: () -> MonthCalendarDestination = { SystemCalendarDestination() }) async throws -> String {
        guard !entries.isEmpty else { return "\(month) 没有需要添加的订阅日程。" }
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
        if added == 0 { return "\(month) 的 \(skipped) 条日程已在系统日历中。" }
        let suffix = skipped > 0 ? "，跳过已有的 \(skipped) 条" : ""
        return "\(month) 已添加 \(added) 条到「\(target.name)」\(suffix)。"
    }
}
