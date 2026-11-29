import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

// Shared by the app and the widget extension (one source file, two targets).
// Foundation only: no Python, WebKit or SwiftUI is linked into the extension.
// The snapshot carries names and dates only; amounts never leave the app.

// MARK: - Snapshot rule

struct WidgetRule: Codable, Equatable, Hashable, Sendable {
    var id: Int
    var name: String
    var cycle: String
    var renewal_date: String
    var interval_days: Int?
    var end_date: String?
    var prepaid: Bool

    init(id: Int, name: String, cycle: String, renewal_date: String,
         interval_days: Int? = nil, end_date: String? = nil, prepaid: Bool = false) {
        self.id = id
        self.name = name
        self.cycle = cycle
        self.renewal_date = renewal_date
        self.interval_days = interval_days
        self.end_date = end_date
        self.prepaid = prepaid
    }
}

// MARK: - App Group snapshot

enum WidgetSnapshot {
    static let kind = "app.checksub.ledger.upcoming"
    static let groupInfoKey = "CheckSubAppGroup"
    static let fileName = "upcoming-v1.json"
    static let formatVersion = 1
    /// Widget tap target; the app routes it to the "All" tab.
    static let allURL = URL(string: "checksub://all")!

    /// macOS only: Info.plist names a sub-folder of the system Downloads folder. The app uses it for language overrides and opted-in schedules.
    /// The widget only reads it. A non-empty CheckSubAppGroup always wins over this.
    static let downloadsFolderInfoKey = "CheckSubWidgetDownloadsFolder"

    enum Failure: Error, Equatable { case missingGroup, containerUnavailable, downloadsUnavailable, readOnly, unsafeItem }

    private struct Payload: Codable {
        var version: Int
        var rules: [WidgetRule]
    }

    static func groupIdentifier(bundle: Bundle = .main) -> String? {
        guard let raw = bundle.object(forInfoDictionaryKey: groupInfoKey) as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func containerURL() throws -> URL {
        guard let id = groupIdentifier() else {
            // No App Group: macOS may use the Downloads sub-folder named in Info.plist.
            #if os(macOS)
            if downloadsFolderName() != nil {
                guard let folder = localFolderURL() else { throw Failure.downloadsUnavailable }
                return folder
            }
            #endif
            throw Failure.missingGroup
        }
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) else {
            throw Failure.containerUnavailable
        }
        return url
    }

    /// App side. Writes atomically only when the encoded content differs; returns false when nothing changed.
    /// A changed snapshot also asks WidgetKit to reload this widget kind.
    @discardableResult
    static func write(_ rules: [WidgetRule]) throws -> Bool {
        let container = try containerURL()
        #if os(macOS)
        // Reached only when the caller has opted in. The folder is created here, never by the widget.
        if usesDownloadsFolder { try prepareLocalFolder(container) }
        #endif
        let changed = try write(rules, in: container)
        if changed { reload() }
        return changed
    }

    // WidgetKit runs in a separate process. Share only the language code here so
    // switching language works independently of consent to share subscription dates.
    static let languageFileName = "interface-language.txt"

    static func language() -> LedgerLanguage {
        guard let folder = try? containerURL() else { return .system }
        return language(in: folder)
    }

    static func language(in folder: URL) -> LedgerLanguage {
        let file = folder.appendingPathComponent(languageFileName)
        guard !isSymlink(file),
              let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, size <= 16,
              let code = try? String(contentsOf: file, encoding: .utf8)
        else { return .system }
        return LedgerLanguage(rawValue: code.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .system
    }

    static func setLanguage(_ preference: LedgerLanguage) throws {
        guard Bundle.main.bundleURL.pathExtension != "appex" else { throw Failure.readOnly }
        let folder: URL
        do { folder = try containerURL() }
        catch Failure.missingGroup where preference == .system { return }
        if try setLanguage(preference, in: folder) { reload() }
    }

    @discardableResult
    static func setLanguage(_ preference: LedgerLanguage, in folder: URL) throws -> Bool {
        let file = folder.appendingPathComponent(languageFileName)
        guard !isSymlink(folder), !isSymlink(file) else { throw Failure.unsafeItem }
        if preference == .system {
            // No override is the default. Never create a Downloads folder on first launch.
            do { try FileManager.default.removeItem(at: try existingLanguageFile(file)) }
            catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
                return false
            }
        } else {
            if language(in: folder) == preference { return false }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: file.path) { _ = try existingLanguageFile(file) }
            try Data(preference.rawValue.utf8).write(to: file, options: writingOptions)
        }
        return true
    }

    private static func existingLanguageFile(_ file: URL) throws -> URL {
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let bytes = attributes[.size] as? NSNumber, bytes.intValue <= 16,
              let known = try? String(contentsOf: file, encoding: .utf8),
              LedgerLanguage(rawValue: known.trimmingCharacters(in: .whitespacesAndNewlines)) != nil else { throw Failure.unsafeItem }
        return file
    }

    // MARK: macOS Downloads-folder snapshot

    /// True on macOS when Info.plist has no CheckSubAppGroup but names a Downloads sub-folder.
    /// Always false on iOS. A non-empty CheckSubAppGroup keeps the App Group.
    static var usesDownloadsFolder: Bool {
        #if os(macOS)
        return groupIdentifier() == nil && downloadsFolderName() != nil
        #else
        return false
        #endif
    }

    /// One plain folder name. Anything that could point elsewhere (separators, colon, control characters,
    /// a leading dot) is rejected.
    static func downloadsFolderName(from raw: String?) -> String? {
        guard let raw else { return nil }
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80, !name.hasPrefix("."),
              !name.unicodeScalars.contains(where: { $0 == "/" || $0 == ":" || $0.value == 92 || $0.value < 32 })
        else { return nil }
        return name
    }

    static func downloadsFolderName(bundle: Bundle = .main) -> String? {
        downloadsFolderName(from: bundle.object(forInfoDictionaryKey: downloadsFolderInfoKey) as? String)
    }

    /// True when `url` itself is a symbolic link (the target is not followed). Missing items are not links.
    /// Only our own sub-folder and snapshot file are checked: the system Downloads folder is itself a symlink
    /// into ~/Downloads inside the sandbox, and that root is accepted.
    static func isSymlink(_ url: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.type] as? FileAttributeType) == .typeSymbolicLink
    }

    #if os(macOS)
    /// The system Downloads folder plus the Info.plist folder name. The widget reads here and never creates it.
    static func localFolderURL(bundle: Bundle = .main) -> URL? {
        guard let name = downloadsFolderName(bundle: bundle),
              let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        else { return nil }
        let folder = downloads.appendingPathComponent(name, isDirectory: true)
        // A sub-folder that is itself a link is treated as unavailable (not enabled).
        return isSymlink(folder) ? nil : folder
    }

    /// App side only: creates the folder. The widget extension refuses.
    private static func prepareLocalFolder(_ folder: URL) throws {
        guard Bundle.main.bundleURL.pathExtension != "appex" else { throw Failure.readOnly }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    #endif

    /// Deletes our snapshot file from the Downloads folder (nothing else, and not the folder) and reloads the
    /// widget timelines. A no-op when the folder name is not configured and on iOS.
    static func removeLocalSnapshot() throws {
        #if os(macOS)
        guard Bundle.main.bundleURL.pathExtension != "appex" else { throw Failure.readOnly }
        guard let folder = localFolderURL() else { return }
        _ = try removeSnapshot(in: folder)
        reload()
        #endif
    }

    /// Testable core: removes upcoming-v1.json only when it is one of our snapshots (same shape, any version).
    /// Returns false when there is nothing of ours to remove. No other file is touched.
    static func removeSnapshot(in container: URL) throws -> Bool {
        let file = container.appendingPathComponent(fileName, isDirectory: false)
        guard !isSymlink(file) else { return false }
        let data: Data
        do { data = try Data(contentsOf: file) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return false }
        guard (try? JSONDecoder().decode(Payload.self, from: data)) != nil else { return false }
        try FileManager.default.removeItem(at: file)
        return true
    }

    /// Testable core: no App Group, no WidgetKit.
    static func write(_ rules: [WidgetRule], in container: URL) throws -> Bool {
        let data = try encode(rules)
        let file = container.appendingPathComponent(fileName, isDirectory: false)
        // Our own file must be a regular file: never write through a link placed there.
        if isSymlink(file) { throw Failure.unsafeItem }
        if let existing = try? Data(contentsOf: file), existing == data { return false }
        try data.write(to: file, options: writingOptions)
        return true
    }

    /// Widget side. nil = never synced or unreadable (app not opened yet); [] = synced, nothing to track.
    static func read() -> [WidgetRule]? {
        guard let container = try? containerURL() else { return nil }
        return read(in: container)
    }

    static func read(in container: URL) -> [WidgetRule]? {
        let file = container.appendingPathComponent(fileName, isDirectory: false)
        guard !isSymlink(file), let data = try? Data(contentsOf: file),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.version == formatVersion else { return nil }
        return payload.rules
    }

    static func reload() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
        #endif
    }

    private static func encode(_ rules: [WidgetRule]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let ordered = rules.sorted { ($0.id, $0.name, $0.renewal_date) < ($1.id, $1.name, $1.renewal_date) }
        return try encoder.encode(Payload(version: formatVersion, rules: ordered))
    }

    private static var writingOptions: Data.WritingOptions {
        #if os(iOS)
        return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        return [.atomic]
        #endif
    }
}

// MARK: - SECTION B: civil dates

/// Proleptic Gregorian year-month-day with no time zone. Pure integer arithmetic, so results never depend on
/// Calendar state. Years 1...9999 only, matching the ledger's Python date range.
struct CivilDate: Hashable, Comparable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    static let epoch = CivilDate(year: 1970, month: 1, day: 1)!

    init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month),
              day >= 1, day <= CivilDate.daysInMonth(year: year, month: month) else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Strict yyyy-MM-dd; anything else (spaces, timestamps, 2026-2-3, 2026-02-30) is nil.
    init?(_ text: String) {
        let b = Array(text.utf8)
        guard b.count == 10, b[4] == 45, b[7] == 45 else { return nil }
        func number(_ r: Range<Int>) -> Int? {
            var v = 0
            for i in r {
                guard b[i] >= 48, b[i] <= 57 else { return nil }
                v = v * 10 + Int(b[i] - 48)
            }
            return v
        }
        guard let y = number(0..<4), let m = number(5..<7), let d = number(8..<10) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    /// Days since 1970-01-01 (negative before).
    init?(epochDay: Int) {
        let z = epochDay + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        self.init(year: y, month: m, day: d)
    }

    var epochDay: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    /// Months since year 0; difference of two values is the whole-month distance.
    var monthIndex: Int { year * 12 + month - 1 }

    var iso: String { CivilDate.pad(year, 4) + "-" + CivilDate.pad(month, 2) + "-" + CivilDate.pad(day, 2) }

    func adding(days: Int) -> CivilDate? { CivilDate(epochDay: epochDay + days) }

    var lastDayOfMonth: CivilDate {
        CivilDate(year: year, month: month, day: CivilDate.daysInMonth(year: year, month: month))!
    }

    static func < (a: CivilDate, b: CivilDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    static func isLeap(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    static func daysInMonth(year: Int, month: Int) -> Int {
        let table = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return month == 2 && isLeap(year) ? 29 : table[month - 1]
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let s = String(value)
        return String(repeating: "0", count: max(0, width - s.count)) + s
    }

    // MARK: device-local clock

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    /// Today's Gregorian date on this device's local clock.
    static func today(now: Date = Date(), timeZone: TimeZone = .current) -> CivilDate {
        let c = calendar(timeZone).dateComponents([.year, .month, .day], from: now)
        return CivilDate(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1) ?? epoch
    }

    /// The next local midnight after `now` (DST-safe); the date on screen changes exactly then.
    static func nextMidnight(after now: Date, timeZone: TimeZone = .current) -> Date {
        let c = calendar(timeZone)
        return c.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86400)
    }
}

// MARK: - SECTION C: upcoming expansion, merge and sort

/// One row on the widget: a subscription on one day. Renewal and expiry on the same day are one event.
struct UpcomingEvent: Hashable, Sendable, Identifiable {
    let subscriptionID: Int
    let name: String
    let date: CivilDate
    var renews: Bool
    var ends: Bool
    var id: String { "\(subscriptionID)@\(date.iso)" }
}

/// Pure functions only: the app, the widget and the scratch tests run exactly this code.
/// Date rules mirror App/ledger.py (charge_date, charge_dates, next_custom_ordinal).
enum Upcoming {
    static let maxInterval = 36500

    /// Remaining renewal and expiry events of today's month (today included), earliest first.
    /// Prepaid rules only expire; a rule with an unparsable or inverted end date is ignored, as is a prepaid
    /// rule without one. Dates are plain civil dates, so nothing here depends on the time zone.
    static func events(for rules: [WidgetRule], today: CivilDate) -> [UpcomingEvent] {
        let monthEnd = today.lastDayOfMonth
        var merged: [String: UpcomingEvent] = [:]
        func add(_ rule: WidgetRule, _ date: CivilDate, renews: Bool, ends: Bool) {
            var event = UpcomingEvent(subscriptionID: rule.id, name: rule.name, date: date, renews: renews, ends: ends)
            if let old = merged[event.id] {
                event.renews = event.renews || old.renews
                event.ends = event.ends || old.ends
            }
            merged[event.id] = event
        }
        for rule in rules {
            guard let anchor = CivilDate(rule.renewal_date) else { continue }
            var end: CivilDate?
            if let raw = rule.end_date, !raw.isEmpty {
                guard let parsed = CivilDate(raw), parsed >= anchor else { continue }
                end = parsed
            }
            if rule.prepaid && end == nil { continue }
            if !rule.prepaid {
                for due in renewalDates(rule, anchor: anchor, end: end, from: today, through: monthEnd) {
                    add(rule, due, renews: true, ends: false)
                }
            }
            if let end, end >= today, end <= monthEnd { add(rule, end, renews: false, ends: true) }
        }
        return merged.values.sorted { a, b in
            if a.date != b.date { return a.date < b.date }
            let l = a.name.lowercased(), r = b.name.lowercased()
            if l != r { return l < r }
            return a.subscriptionID < b.subscriptionID
        }
    }

    /// Renewal dates in [today, min(last, end)]. Monthly, quarterly and yearly rules clip the anchor day to the
    /// month's length (31st -> 30th/28th/29th). custom_days steps from the anchor in whole days.
    static func renewalDates(_ rule: WidgetRule, anchor: CivilDate, end: CivilDate?,
                             from today: CivilDate, through last: CivilDate) -> [CivilDate] {
        let limit = min(last, end ?? last)
        guard today <= limit else { return [] }
        if rule.cycle == "custom_days" {
            guard let days = rule.interval_days, (1...maxInterval).contains(days) else { return [] }
            let origin = anchor.epochDay
            let elapsed = max(0, today.epochDay - origin)
            var day = origin + (elapsed + days - 1) / days * days
            var result: [CivilDate] = []
            while day <= limit.epochDay, let date = CivilDate(epochDay: day) {
                result.append(date)
                day += days
            }
            return result
        }
        let step: Int
        switch rule.cycle {
        case "monthly": step = 1
        case "quarterly": step = 3
        case "yearly": step = 12
        default: return []
        }
        let elapsed = today.monthIndex - anchor.monthIndex
        guard elapsed >= 0, elapsed % step == 0 else { return [] }
        let clipped = min(anchor.day, CivilDate.daysInMonth(year: today.year, month: today.month))
        guard let due = CivilDate(year: today.year, month: today.month, day: clipped),
              due >= today, due <= limit else { return [] }
        return [due]
    }

    // MARK: relative wording

    static func days(from today: CivilDate, to date: CivilDate) -> Int { date.epochDay - today.epochDay }

    /// The earliest event: date, then name (case-insensitive), then id, the same order as the lists.
    static func nearest(_ events: [UpcomingEvent]) -> UpcomingEvent? {
        events.min { a, b in
            (a.date, a.name.lowercased(), a.subscriptionID) < (b.date, b.name.lowercased(), b.subscriptionID)
        }
    }

    // MARK: timeline

    /// `now` followed by the next `count` local midnights. One timeline entry per element keeps the relative
    /// wording and the month boundary correct without the app running.
    static func entryDates(from now: Date, count: Int, timeZone: TimeZone = .current) -> [Date] {
        var result = [now]
        var cursor = now
        for _ in 0..<max(0, count) {
            cursor = CivilDate.nextMidnight(after: cursor, timeZone: timeZone)
            result.append(cursor)
        }
        return result
    }
}

// MARK: - SECTION D: day groups, summary and page layout (large widget)

/// All events that fall on one day, in list order.
struct DayGroup: Hashable, Sendable, Identifiable {
    let date: CivilDate
    var events: [UpcomingEvent]
    var id: String { date.iso }
}

/// Counts for the large widget strip. A same-day renewal-and-expiry event counts once in `total` and in both
/// `renewals` and `expiries`, so those two can add up to more than `total`.
struct UpcomingSummary: Equatable, Sendable {
    var total: Int
    var renewals: Int
    var expiries: Int
    /// Events in the next `Upcoming.soonDays` days, today included.
    var soon: Int
}

/// Days that fit a line budget. `hidden` counts events left out, not days.
struct GroupPage: Equatable, Sendable {
    var groups: [DayGroup]
    var shown: Int
    var hidden: Int
}

extension CivilDate {
    /// 0 = Sunday ... 6 = Saturday (1970-01-01 was a Thursday).
    var weekday: Int { ((epochDay + 4) % 7 + 7) % 7 }
}

extension Upcoming {
    static let soonDays = 7

    /// Events on the same date become one group, ordered by date; order within a day is kept.
    static func groups(_ events: [UpcomingEvent]) -> [DayGroup] {
        let ordered = events.enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }
        var result: [DayGroup] = []
        for (_, event) in ordered {
            if let last = result.last, last.date == event.date {
                result[result.count - 1].events.append(event)
            } else {
                result.append(DayGroup(date: event.date, events: [event]))
            }
        }
        return result
    }

    static func summary(_ events: [UpcomingEvent], today: CivilDate) -> UpcomingSummary {
        UpcomingSummary(total: events.count,
                        renewals: events.filter { $0.renews }.count,
                        expiries: events.filter { $0.ends }.count,
                        soon: events.filter { days(from: today, to: $0.date) < soonDays }.count)
    }

    /// Fits whole days into `lines` text lines: a day costs one heading line plus one line per event.
    /// A day that does not fully fit keeps its first events and ends the page. A day needs room for its heading
    /// and at least one event, so fewer than 2 lines show nothing.
    static func pageGroups(_ groups: [DayGroup], lines: Int) -> GroupPage {
        var left = max(0, lines)
        var shown: [DayGroup] = []
        var count = 0
        for group in groups {
            guard left >= 2 else { break }
            let take = min(group.events.count, left - 1)
            shown.append(DayGroup(date: group.date, events: Array(group.events.prefix(take))))
            count += take
            left -= take + 1
            if take < group.events.count { break }
        }
        let total = groups.reduce(0) { $0 + $1.events.count }
        return GroupPage(groups: shown, shown: count, hidden: total - count)
    }
}

/// Wording for one WidgetKit entry; past and future entries can be rendered concurrently.
struct WidgetText {
    let language: LedgerLanguage

    private static let months = ["January", "February", "March", "April", "May", "June", "July",
                                 "August", "September", "October", "November", "December"]

    func monthName(_ month: Int) -> String {
        guard (1...12).contains(month) else { return "" }
        return language.text(Self.months[month - 1], "\(month)月")
    }

    func shortMonthName(_ month: Int) -> String {
        language.text(String(monthName(month).prefix(3)), monthName(month))
    }

    func relative(_ days: Int) -> String {
        switch days {
        case ...0: return language.text("Today", "今天")
        case 1: return language.text("Tomorrow", "明天")
        case 2: return language.text("In 2 days", "后天")
        default: return language.text("In \(days) days", "\(days) 天后")
        }
    }

    func weekdayLabel(_ date: CivilDate) -> String {
        language.text(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][date.weekday],
                      ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][date.weekday])
    }

    func dateLabel(_ date: CivilDate) -> String {
        language.text(shortMonthName(date.month) + " " + String(date.day), "\(date.month)月\(date.day)日")
    }

    func spokenDate(_ date: CivilDate) -> String {
        language.text(monthName(date.month) + " " + String(date.day), dateLabel(date))
    }

    func groupTitle(_ date: CivilDate) -> String {
        language.text(weekdayLabel(date) + ", " + dateLabel(date), dateLabel(date) + " " + weekdayLabel(date))
    }

    func itemCount(_ count: Int) -> String { language.text(count == 1 ? "1 item" : "\(count) items", "\(count) 项") }
    func moreCount(_ count: Int) -> String { language.text("\(count) more", "还有 \(count) 项") }
    func totalCount(_ count: Int) -> String { language.text("\(count) total", "共 \(count) 项") }
    var soonTitle: String { language.text("Next \(Upcoming.soonDays) days", "\(Upcoming.soonDays) 天内事项") }

    func dayColumn(_ date: CivilDate, today: CivilDate) -> String {
        let distance = Upcoming.days(from: today, to: date)
        if distance <= 1 { return relative(distance) }
        return language.text(weekdayLabel(date) + " " + String(date.day), "\(date.day)日")
    }

    var chargeWord: String { language.text("Charges due", "即将扣费") }
    var expiryWord: String { language.text("Expiring", "即将到期") }
    var emptyText: String { language.text("No charges due or expirations this month", "本月没有即将扣费或即将到期的订阅") }

    func kindLabel(_ event: UpcomingEvent) -> String {
        if event.renews && event.ends { return chargeWord + " · " + expiryWord }
        return event.ends ? expiryWord : chargeWord
    }

    func spokenKind(_ event: UpcomingEvent) -> String {
        if event.renews && event.ends {
            return language.text("Charges due and expiring the same day", "即将扣费，同日即将到期")
        }
        return kindLabel(event)
    }

    func title(month: Int) -> String {
        monthName(month) + language.text(" charges and expirations", "扣费与到期")
    }

    func spokenEvent(_ event: UpcomingEvent, today: CivilDate) -> String {
        let when = relative(Upcoming.days(from: today, to: event.date))
        return [event.name, spokenKind(event), spokenDate(event.date), when.lowercased()]
            .joined(separator: language.text(", ", "，"))
    }

    func spokenHeader(month: Int, events: [UpcomingEvent]?, today: CivilDate, hidden: Int = 0) -> String {
        guard let events, let nearest = Upcoming.nearest(events) else { return title(month: month) }
        var parts = [title(month: month), itemCount(events.count),
                     language.text("Nearest: ", "最近：") + spokenEvent(nearest, today: today)]
        if hidden > 0 { parts.append(moreCount(hidden) + language.text(" not shown", "未显示")) }
        return parts.joined(separator: language.text(", ", "，"))
    }

    func notSynced(downloads: Bool = WidgetSnapshot.usesDownloadsFolder) -> String {
        if downloads {
            return language.text("Check sharing in CheckSub: Ledger → Desktop Widget", "请在 CheckSub 的「账本 → 桌面小组件」检查共享设置")
        }
        return language.text("Open CheckSub to load your subscriptions", "打开 CheckSub 以载入订阅")
    }
}

// MARK: - Interface language

enum LedgerLanguage: String, CaseIterable, Codable, Sendable {
    case system
    case english = "en"
    case chinese = "zh-Hans"

    func resolved() -> Self {
        self == .system ? resolved(preferredLanguages: Locale.preferredLanguages) : self
    }

    func resolved(preferredLanguages: [String]) -> Self {
        guard self == .system else { return self }
        for identifier in preferredLanguages {
            switch Locale(identifier: identifier).language.languageCode?.identifier {
            case "zh": return .chinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    var locale: Locale {
        Locale(identifier: resolved() == .chinese ? "zh_CN" : "en_US")
    }

    func text(_ english: @autoclosure () -> String, _ chinese: @autoclosure () -> String) -> String {
        resolved() == .chinese ? chinese() : english()
    }
}

/// The app updates this value before publishing a change to its observed preferences.
/// Widgets resolve their own language for each timeline entry, including in previews.
enum L10n {
    private static let lock = NSLock()
    private static var current = LedgerLanguage.system.resolved()

    static var language: LedgerLanguage {
        get { lock.withLock { current } }
        set {
            let selection = newValue.resolved()
            lock.withLock { current = selection }
        }
    }

    static func text(_ english: @autoclosure () -> String, _ chinese: @autoclosure () -> String) -> String {
        language == .chinese ? chinese() : english()
    }
}
