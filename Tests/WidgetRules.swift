// Standalone widget rule checks. See README.md for the build command.
import Foundation

@main
enum WidgetRulesTests {
    static let english = WidgetText(language: .english)
    static var failures = 0
    static var checks = 0

    static func check(_ ok: Bool, _ message: String, line: Int = #line) {
        checks += 1
        if !ok { failures += 1; print("FAIL line \(line): \(message)") }
    }

    static func d(_ s: String) -> CivilDate { CivilDate(s)! }

    static func event(_ id: Int, _ date: String, renews: Bool = true, ends: Bool = false) -> UpcomingEvent {
        UpcomingEvent(subscriptionID: id, name: "S\(id)", date: d(date), renews: renews, ends: ends)
    }

    static func rule(_ id: Int, _ cycle: String, _ anchor: String, every: Int? = nil, end: String? = nil,
                     prepaid: Bool = false) -> WidgetRule {
        WidgetRule(id: id, name: "S\(id)", cycle: cycle, renewal_date: anchor, interval_days: every,
                   end_date: end, prepaid: prepaid)
    }

    static func ids(_ events: [UpcomingEvent]) -> [Int] { events.map { $0.subscriptionID } }
    static func flat(_ groups: [DayGroup]) -> [Int] { groups.flatMap { ids($0.events) } }
    static func cost(_ groups: [DayGroup]) -> Int { groups.reduce(0) { $0 + 1 + $1.events.count } }

    static func main() throws {
        wording()
        englishWording()
        weekdays()
        groupingFromRules()
        soonWindow()
        overflowInvariants()
        overflowConcrete()
        dailyRuleOverflow()
        try snapshotPrivacy()
        folderNames()
        try removeOnlyOurs()
        try widgetLanguagePreference()
        try symlinkedChildren()
        print(failures == 0 ? "OK (\(checks) checks)" : "\(failures) failure(s)")
        exit(failures == 0 ? 0 : 1)
    }

    static func weekdays() {
        let expected = [("1970-01-01", 4), ("2000-01-01", 6), ("2024-02-29", 4), ("2026-11-27", 5), ("2026-11-29", 0)]
        for (day, weekday) in expected { check(d(day).weekday == weekday, "weekday of " + day) }
        check(english.weekdayLabel(d("2026-11-29")) == "Sun" && english.weekdayLabel(d("2026-11-28")) == "Sat", "weekday labels")
        check(english.groupTitle(d("2026-12-01")) == "Tue, Dec 1", "group title")
    }

    static func wording() {
        let charge = event(1, "2026-11-27")
        let expiry = event(2, "2026-11-27", renews: false, ends: true)
        let both = event(3, "2026-11-27", ends: true)
        let today = d("2026-11-27")
        check(english.kindLabel(charge) == "Charges due" && english.kindLabel(expiry) == "Expiring", "single kinds")
        check(english.kindLabel(both) == "Charges due · Expiring", "same-day label")
        check(english.spokenKind(both) == "Charges due and expiring the same day", "same-day spoken form")
        check(english.spokenKind(charge) == "Charges due" && english.spokenKind(expiry) == "Expiring", "spoken single kinds")
        check(english.title(month: 11) == "November charges and expirations", "title")
        check(english.emptyText == "No charges due or expirations this month", "empty text")
        check(english.spokenEvent(charge, today: today) == "S1, Charges due, November 27, today", "spoken row")
        check(english.spokenEvent(event(9, "2026-11-29", renews: false, ends: true), today: today) == "S9, Expiring, November 29, in 2 days", "spoken expiry")
        check(Upcoming.nearest([event(4, "2026-11-30"), event(6, "2026-11-28"), event(5, "2026-11-28")])?.subscriptionID == 5, "nearest: date, name, id")
        check(Upcoming.nearest([]) == nil, "no nearest")
        check(english.spokenHeader(month: 11, events: nil, today: today) == "November charges and expirations", "status: not synced")
        check(english.spokenHeader(month: 11, events: [], today: today) == "November charges and expirations", "status: empty")
        check(english.spokenHeader(month: 11, events: [both, charge], today: today, hidden: 1)
              == "November charges and expirations, 2 items, Nearest: S1, Charges due, November 27, today, 1 more not shown", "header: nearest and hidden")
        // Prepaid rules only expire, and the same-day merge keeps both words.
        let events = Upcoming.events(for: [rule(1, "monthly", "2026-01-30", end: "2026-11-30"),
                                           rule(2, "monthly", "2026-11-01", end: "2026-11-29", prepaid: true)], today: d("2026-11-27"))
        check(events.map { english.kindLabel($0) } == ["Expiring", "Charges due · Expiring"], "labels from rules")
        check(events.allSatisfy { ["Charges due", "Expiring", "Charges due · Expiring"].contains(english.kindLabel($0)) }, "every label uses the English kind words")
    }

    static func hasHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x2E80...0x9FFF).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) }
    }

    /// English edition: fixed wording whatever the system language, plural forms, month and weekday names.
    static func englishWording() {
        let today = d("2026-11-27")
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        for (index, name) in months.enumerated() {
            check(english.monthName(index + 1) == name, "month name " + name)
            check(english.shortMonthName(index + 1) == String(name.prefix(3)), "short month name " + name)
            check(english.title(month: index + 1) == name + " charges and expirations", "title for " + name)
        }
        check(english.monthName(0) == "" && english.monthName(13) == "" && english.shortMonthName(0) == "", "month out of range")
        check(english.relative(-3) == "Today" && english.relative(0) == "Today" && english.relative(1) == "Tomorrow", "relative: today and tomorrow")
        check(english.relative(2) == "In 2 days" && english.relative(30) == "In 30 days", "relative: later days are plural")
        check(english.itemCount(0) == "0 items" && english.itemCount(1) == "1 item" && english.itemCount(2) == "2 items" && english.itemCount(11) == "11 items", "item plurals")
        check(english.moreCount(1) == "1 more" && english.moreCount(12) == "12 more", "more count")
        check(english.dateLabel(d("2028-02-29")) == "Feb 29" && english.dateLabel(d("2026-12-01")) == "Dec 1", "short dates have no zero padding")
        check(english.spokenDate(d("2026-09-05")) == "September 5", "spoken date")
        let week = (0..<7).map { english.weekdayLabel(d("2026-11-29").adding(days: $0)!) }
        check(week == ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], "weekday labels run Sunday to Saturday")
        let one = event(1, "2026-11-27")
        check(english.spokenHeader(month: 11, events: [one], today: today) == "November charges and expirations, 1 item, Nearest: S1, Charges due, November 27, today", "header: singular")
        check(english.spokenHeader(month: 11, events: [one, event(2, "2026-11-28")], today: today, hidden: 2)
              == "November charges and expirations, 2 items, Nearest: S1, Charges due, November 27, today, 2 more not shown", "header: plural")
        let long = UpcomingEvent(subscriptionID: 7, name: String(repeating: "Very long name ", count: 6) + "End", date: d("2026-11-30"), renews: true, ends: true)
        check(english.spokenEvent(long, today: today) == long.name + ", Charges due and expiring the same day, November 30, in 3 days", "long names are spoken in full")
        let personal = UpcomingEvent(subscriptionID: 8, name: "视频会员 Café", date: d("2026-11-28"), renews: true, ends: false)
        check(english.spokenEvent(personal, today: today) == "视频会员 Café, Charges due, November 28, tomorrow", "personal names are kept as written")
        let wording = [english.chargeWord, english.expiryWord, english.emptyText, english.title(month: 11), english.relative(2),
                       english.itemCount(3), english.moreCount(3), english.groupTitle(today),
                       english.spokenEvent(one, today: today), english.spokenHeader(month: 11, events: [one], today: today, hidden: 1)] + week
        check(wording.allSatisfy { !hasHan($0) }, "no Chinese wording remains")
    }

    static func groupingFromRules() {
        let rules = [rule(1, "monthly", "2026-01-28"), rule(2, "monthly", "2026-02-28"),
                     rule(3, "monthly", "2026-01-30", end: "2026-11-30"),
                     rule(4, "monthly", "2026-11-01", end: "2026-11-28", prepaid: true),
                     rule(5, "custom_days", "2026-11-01", every: 10), rule(6, "monthly", "2026-01-15")]
        let events = Upcoming.events(for: rules, today: d("2026-11-20"))
        let groups = Upcoming.groups(events)
        check(groups.map { $0.date.iso } == ["2026-11-21", "2026-11-28", "2026-11-30"], "one group per day, earliest first")
        check(groups.map { ids($0.events) } == [[5], [1, 2, 4], [3]], "same-day order: name then id")
        check(groups[1].events.map { english.kindLabel($0) } == ["Charges due", "Charges due", "Expiring"], "prepaid is expiry only")
        check(groups[2].events.count == 1 && english.kindLabel(groups[2].events[0]) == "Charges due · Expiring", "same-day charge and expiry is one row")
        check(!flat(groups).contains(6), "passed this month is dropped")
        check(Upcoming.summary(events, today: d("2026-11-20")) == UpcomingSummary(total: 5, renewals: 4, expiries: 2, soon: 1),
              "merged row counts once in total, in both kinds")
        let shuffled = Upcoming.groups([event(5, "2026-11-30"), event(6, "2026-11-28"), event(7, "2026-11-30")])
        check(shuffled.map { ids($0.events) } == [[6], [5, 7]], "unsorted input still groups by day")
    }

    static func soonWindow() {
        let today = d("2026-11-20")
        func soon(_ days: [String]) -> Int {
            Upcoming.summary(days.enumerated().map { event($0.offset, $0.element) }, today: today).soon
        }
        check(Upcoming.soonDays == 7, "window is 7 days")
        check(soon(["2026-11-20", "2026-11-26"]) == 2, "today and today+6 count")
        check(soon(["2026-11-27", "2026-11-30"]) == 0, "today+7 and later do not count")
        check(soon([]) == 0, "empty")
        let late = d("2026-11-25")
        check(Upcoming.summary([event(1, "2026-11-25"), event(2, "2026-11-30")], today: late).soon == 2, "window may cover the rest of the month")
        check(Upcoming.events(for: [rule(1, "monthly", "2025-12-01")], today: late).isEmpty, "window never reaches next month")
        check(Upcoming.events(for: [rule(1, "monthly", "2026-12-01")], today: late).isEmpty, "future anchor next month not shown")
    }

    static func overflowInvariants() {
        let all = [event(1, "2026-11-20"), event(2, "2026-11-20"), event(3, "2026-11-20"), event(4, "2026-11-21"),
                   event(5, "2026-11-22"), event(6, "2026-11-22"), event(7, "2026-11-25"),
                   event(8, "2026-11-30"), event(9, "2026-11-30"), event(10, "2026-11-30"), event(11, "2026-11-30")]
        let groups = Upcoming.groups(all)
        let order = flat(groups)
        var lastHidden = Int.max
        for lines in 0...30 {
            let page = Upcoming.pageGroups(groups, lines: lines)
            let shown = flat(page.groups)
            let label = "lines \(lines)"
            check(cost(page.groups) <= lines, label + ": within budget")
            check(page.shown == shown.count && page.shown + page.hidden == all.count, label + ": counts add up")
            check(page.groups.allSatisfy { !$0.events.isEmpty }, label + ": no heading without an event")
            check(shown == Array(order.prefix(shown.count)), label + ": order kept")
            check(page.hidden <= lastHidden, label + ": more room never hides more")
            lastHidden = page.hidden
            check((lines >= 2) == (page.shown >= 1), label + ": shows something once a day fits")
            if page.hidden > 0 && lines >= 2 { check(cost(page.groups) >= lines - 1, label + ": no avoidable gap") }
            if lines >= all.count + groups.count { check(page.hidden == 0, label + ": everything fits") }
            for (index, group) in page.groups.enumerated() where index < page.groups.count - 1 {
                let original = groups.first { $0.date == group.date }
                check(original?.events.count == group.events.count, label + ": only the last day is partial")
            }
        }
    }

    static func overflowConcrete() {
        let groups = Upcoming.groups([event(1, "2026-11-20"), event(2, "2026-11-20"), event(3, "2026-11-20"),
                                      event(4, "2026-11-21"), event(5, "2026-11-22"), event(6, "2026-11-22"),
                                      event(7, "2026-11-25")])
        let ten = Upcoming.pageGroups(groups, lines: 10)
        check(ten.groups.map { $0.date.iso } == ["2026-11-20", "2026-11-21", "2026-11-22"] && ten.shown == 6 && ten.hidden == 1,
              "10 lines: three whole days, 1 hidden")
        let eight = Upcoming.pageGroups(groups, lines: 8)
        check(eight.shown == 5 && eight.hidden == 2 && ids(eight.groups[2].events) == [5], "8 lines: last shown day is partial")
    }

    static func dailyRuleOverflow() {
        let today = d("2026-11-20")
        let events = Upcoming.events(for: [rule(1, "custom_days", "2026-11-01", every: 1)], today: today)
        let groups = Upcoming.groups(events)
        check(events.count == 11 && groups.count == 11, "daily rule: one row per remaining day")
        let page = Upcoming.pageGroups(groups, lines: 10)
        check(page.groups.count == 5 && page.shown == 5 && page.hidden == 6, "daily rule overflow count")
        check(Upcoming.pageGroups(groups, lines: 22) == GroupPage(groups: groups, shown: 11, hidden: 0), "daily rule fits in 22 lines")
        check(Upcoming.summary(events, today: today) == UpcomingSummary(total: 11, renewals: 11, expiries: 0, soon: 7), "daily rule summary")
    }

    static func snapshotPrivacy() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("checksub-rules-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let rules = [rule(1, "monthly", "2026-01-28", end: "2026-12-31"), rule(2, "custom_days", "2026-11-01", every: 7)]
        check(try WidgetSnapshot.write(rules, in: folder), "snapshot written")
        let data = try Data(contentsOf: folder.appendingPathComponent(WidgetSnapshot.fileName))
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let list = root?["rules"] as? [[String: Any]] ?? []
        let allowed: Set<String> = ["id", "name", "cycle", "renewal_date", "interval_days", "end_date", "prepaid"]
        check(list.count == 2 && list.allSatisfy { Set($0.keys).isSubset(of: allowed) }, "snapshot carries rule fields only")
        check(Set((root ?? [:]).keys) == ["version", "rules"], "snapshot top level")
    }

    static func folderNames() {
        check(WidgetSnapshot.downloadsFolderName(from: "CheckSub Widget") == "CheckSub Widget", "plain folder name")
        check(WidgetSnapshot.downloadsFolderName(from: "  CheckSub Widget \u{0A}") == "CheckSub Widget", "trimmed")
        let bad: [String?] = [nil, "", "   ", ".", "..", ".hidden", "a/b", "../x", "/etc", "a:b", "a\u{5C}b", "a\u{0A}b",
                              String(repeating: "x", count: 81)]
        for value in bad {
            check(WidgetSnapshot.downloadsFolderName(from: value) == nil, "reject \(String(describing: value))")
        }
        check(WidgetSnapshot.downloadsFolderName(bundle: .main) == nil, "no folder key in test bundle")
        check(!WidgetSnapshot.usesDownloadsFolder, "Downloads mode is off without the Info key")
    }

    static func removeOnlyOurs() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("checksub-remove-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        check(try !WidgetSnapshot.removeSnapshot(in: folder), "nothing to remove")
        try Data("keep".utf8).write(to: folder.appendingPathComponent("notes.txt"))
        check(try WidgetSnapshot.write([rule(1, "monthly", "2026-01-28")], in: folder), "snapshot written")
        check(try WidgetSnapshot.removeSnapshot(in: folder), "our snapshot removed")
        check(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["notes.txt"], "other files untouched")
        check(WidgetSnapshot.read(in: folder) == nil, "reads as not enabled after removal")
        let file = folder.appendingPathComponent(WidgetSnapshot.fileName)
        try Data(#"{"hello":1}"#.utf8).write(to: file)
        check(try !WidgetSnapshot.removeSnapshot(in: folder), "foreign content under our name is left alone")
        check(FileManager.default.fileExists(atPath: file.path), "foreign file still exists")
        try Data(#"{"version":99,"rules":[]}"#.utf8).write(to: file)
        check(try WidgetSnapshot.removeSnapshot(in: folder), "a newer-version snapshot of ours is removed")
        check(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["notes.txt"], "folder kept")
    }

    static func widgetLanguagePreference() throws {
        check(LedgerLanguage.system.resolved(preferredLanguages: ["de", "zh-Hant-TW", "en"]) == .chinese,
              "first supported system language is used")
        check(LedgerLanguage.system.resolved(preferredLanguages: ["en-GB", "zh"]) == .english, "English first")
        check(LedgerLanguage.system.resolved(preferredLanguages: ["fr"]) == .english, "English fallback")
        check(LedgerLanguage.chinese.resolved(preferredLanguages: ["en"]) == .chinese, "manual override")

        let chinese = WidgetText(language: .chinese)
        check(chinese.title(month: 11) == "11月扣费与到期", "Chinese widget month heading")
        check(chinese.chargeWord == "即将扣费" && chinese.expiryWord == "即将到期", "Chinese status legend")
        check(chinese.totalCount(2) == "共 2 项" && chinese.moreCount(1) == "还有 1 项", "Chinese counts")
        check(chinese.soonTitle == "7 天内事项", "Chinese seven-day summary")
        check(chinese.dayColumn(d("2026-11-28"), today: d("2026-11-25")) == "28日", "Chinese short day")
        check(chinese.spokenKind(event(1, "2026-11-28", ends: true)) == "即将扣费，同日即将到期", "Chinese combined event")
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: folder) }
        let file = folder.appendingPathComponent(WidgetSnapshot.languageFileName)
        check(WidgetSnapshot.language(in: folder) == .system, "first widget launch follows the system")
        check(try !WidgetSnapshot.setLanguage(.system, in: folder), "system default is already active")
        check(!fm.fileExists(atPath: folder.path), "first launch creates no folder")
        check(try WidgetSnapshot.setLanguage(.chinese, in: folder), "save Chinese for a cold widget")
        check(try !WidgetSnapshot.setLanguage(.chinese, in: folder), "same selection is idempotent")
        check(try String(contentsOf: file, encoding: .utf8) == "zh-Hans", "language file contains only the code")
        try Data("zh-Hans\n".utf8).write(to: file)
        check(WidgetSnapshot.language(in: folder) == .chinese, "a trailing newline still resolves the preference")
        check(WidgetSnapshot.language(in: folder) == .chinese && WidgetSnapshot.read(in: folder) == nil,
              "widget can choose Chinese without sharing a schedule")
        let sample = [rule(1, "monthly", "2026-11-28")]
        _ = try WidgetSnapshot.write(sample, in: folder)
        check(try WidgetSnapshot.setLanguage(.english, in: folder), "widget can switch back to English")
        check(WidgetSnapshot.read(in: folder) == sample, "language switch preserves the calendar")
        _ = try WidgetSnapshot.removeSnapshot(in: folder)
        check(WidgetSnapshot.language(in: folder) == .english, "withdrawing sharing preserves the language")
        check(try WidgetSnapshot.setLanguage(.system, in: folder), "system setting removes the override")
        check(!fm.fileExists(atPath: file.path), "no stale language marker after reset")
        try fm.createDirectory(at: file, withIntermediateDirectories: false)
        do {
            _ = try WidgetSnapshot.setLanguage(.system, in: folder)
            check(false, "refuse a directory at the marker path")
        } catch WidgetSnapshot.Failure.unsafeItem {}
        check(fm.fileExists(atPath: file.path), "unrelated items are preserved")
    }

    static func symlinkedChildren() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("checksub-links-" + UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let real = base.appendingPathComponent("real")
        let root = base.appendingPathComponent("root")
        try fm.createDirectory(at: real, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: root, withDestinationURL: real)
        let one = [rule(1, "monthly", "2026-01-28")]
        check(WidgetSnapshot.isSymlink(root) && !WidgetSnapshot.isSymlink(real), "isSymlink tests the item itself")
        check(!WidgetSnapshot.isSymlink(base.appendingPathComponent("missing")), "a missing item is not a link")
        // A symlinked root (like the system Downloads folder) is fine; only our own children are checked.
        check(try WidgetSnapshot.write(one, in: root), "symlinked root accepted for writing")
        check(WidgetSnapshot.read(in: root)?.count == 1, "symlinked root accepted for reading")
        check(try WidgetSnapshot.removeSnapshot(in: root), "symlinked root accepted for removing")
        // Our own snapshot file as a link, even to valid content, is refused everywhere.
        let other = base.appendingPathComponent("other")
        try fm.createDirectory(at: other, withIntermediateDirectories: true)
        check(try WidgetSnapshot.write(one, in: other), "link target snapshot written")
        let target = other.appendingPathComponent(WidgetSnapshot.fileName)
        let link = real.appendingPathComponent(WidgetSnapshot.fileName)
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        do {
            _ = try WidgetSnapshot.write([], in: real)
            check(false, "write must refuse a symlinked snapshot file")
        } catch let error as WidgetSnapshot.Failure {
            check(error == .unsafeItem, "refusal is unsafeItem")
        } catch {
            check(false, "unexpected error type")
        }
        check(WidgetSnapshot.read(in: real) == nil, "a symlinked snapshot reads as not enabled")
        check(try !WidgetSnapshot.removeSnapshot(in: real), "a symlinked snapshot is not removed")
        check(WidgetSnapshot.isSymlink(link) && WidgetSnapshot.read(in: other)?.count == 1, "link and target untouched")
    }
}
