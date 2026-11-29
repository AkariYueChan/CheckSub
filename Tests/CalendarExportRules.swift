import Foundation
import EventKit

private final class MemoryCalendar: MonthCalendarDestination {
    let name = "测试"
    var saved = [URL: DateInterval]()
    var pending = [URL: DateInterval]()
    var reads = 0
    var commits = 0
    var denied = false
    var failCommit = false

    func existing(in month: DateInterval) async throws -> Set<URL> {
        reads += 1
        if denied { throw CocoaError(.fileReadNoPermission) }
        return Set(saved.filter { month.contains($0.value.start) }.keys)
    }
    func insert(_ item: SubscriptionCalendarDay, day: DateInterval) throws { pending[item.marker] = day }
    func commit() throws {
        defer { pending.removeAll() }
        if failCommit { throw CocoaError(.fileWriteUnknown) }
        saved.merge(pending) { _, new in new }
        commits += 1
    }
}

@main
struct CalendarExportRules {
    static func main() async throws {
        L10n.language = .english
        let exporter = MonthCalendarExporter()
        let target = MemoryCalendar()
        let zone = TimeZone(identifier: "America/Los_Angeles")!
        let march = SubscriptionCalendarDay(uid: String(repeating: "a", count: 32), day: "2027-03-14", title: "测试订阅 · 扣款")
        func add(_ days: [SubscriptionCalendarDay]) async throws -> String {
            try await exporter.add(days, month: "2027-03", zone: zone) { target }.message
        }
        let empty = try await add([])
        precondition(empty.contains("No subscription events") && target.reads == 0)
        for day in ["2027-02-28", "2027-02-31", "2027-03-32", "2027-03--14"] {
            do {
                _ = try await add([march, .init(uid: march.uid, day: day, title: "无效日期")])
                fatalError("接受了无效日期")
            } catch { precondition(target.reads == 0) }
        }
        target.denied = true
        do { _ = try await add([march]); fatalError("忽略了权限错误") }
        catch { precondition(target.saved.isEmpty) }
        target.denied = false
        target.failCommit = true
        do { _ = try await add([march]); fatalError("忽略了写入错误") }
        catch { precondition(target.saved.isEmpty) }
        target.failCommit = false
        let result = try await add([march, march])
        precondition(result.contains("Added 1 event") && result.contains("skipped 1") && target.commits == 1)
        precondition(target.saved[march.marker]?.duration == 23 * 3600)
        let systemDay = Calendar.current.dateInterval(of: .day, for: target.saved[march.marker]!.start)!
        let eventStore = EKEventStore()
        let calendar = EKCalendar(for: .event, eventStore: eventStore)
        let event = march.event(in: eventStore, calendar: calendar, day: systemDay)
        precondition(event.isAllDay && event.title == march.title && event.url == march.marker)
        precondition(CivilDate.today(now: event.startDate) == CivilDate.today(now: systemDay.start))
        precondition(CivilDate.today(now: event.endDate) == CivilDate.today(now: systemDay.start))
        let renamed = SubscriptionCalendarDay(uid: march.uid, day: march.day, title: "新名称")
        let repeatResult = try await add([renamed])
        precondition(repeatResult.contains("already") && target.commits == 1)
        L10n.language = .chinese
        let receipt = try await exporter.add([renamed], month: "2027-03", zone: zone) { target }
        let chineseResult = receipt.message
        precondition(chineseResult.contains("已") && target.commits == 1)
        let chineseEmpty = try await add([])
        precondition(chineseEmpty != empty && chineseEmpty.range(of: "[\\p{Han}]", options: .regularExpression) != nil)
        L10n.language = .english
        precondition(receipt.message == repeatResult && target.commits == 1)
        print("Calendar export rules passed in English and Chinese")
    }
}
