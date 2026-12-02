import AppKit
import SwiftUI
import Vision
import WidgetKit
import XCTest

final class WidgetIntegrationTests: XCTestCase {
    private let english = WidgetText(language: .english)
    private func instant(_ iso: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: iso))
    }

    func testReplacingInstalledBundleRetiresOnlyOldWidgetProcess() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = dir.appendingPathComponent("Installed.app")
        let update = dir.appendingPathComponent("Update.app")
        for url in [app, update] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false) }
        let retired = expectation(description: "existing widget worker observes atomic replacement")
        let watch = try XCTUnwrap(WidgetInstallationWatch.watchReplacement(of: app) { retired.fulfill() })
        defer { watch.cancel() }
        XCTAssertEqual(renameatx_np(AT_FDCWD, update.path, AT_FDCWD, app.path, UInt32(RENAME_SWAP)), 0)
        wait(for: [retired], timeout: 3)
    }

    func testGallerySnapshotNeverReadsTheLedger() throws {
        let date = try instant("2028-02-29T12:00:00Z")
        for zoneID in ["Pacific/Kiritimati", "Etc/GMT+12"] {
            let zone = try XCTUnwrap(TimeZone(identifier: zoneID))
            let name = "REAL-SECRET"
            var reads = 0
            let provider = UpcomingProvider(clock: { date }, readRules: {
                reads += 1
                return [WidgetRule(id: 1, name: name, cycle: "custom_days", renewal_date: "2028-02-01", interval_days: 1)]
            }, timeZone: zone, readLanguage: { .english })
            let expectedDate = zoneID == "Pacific/Kiritimati" ? "2028-03-01" : "2028-02-29"
            for entry in [provider.sample(), provider.snapshot(preview: true)] + provider.timeline(preview: true).entries {
                XCTAssertEqual(entry.source, .sample)
                XCTAssertEqual(entry.date, date)
                XCTAssertEqual(entry.today.iso, expectedDate)
                let events = try XCTUnwrap(entry.events)
                XCTAssertFalse(events.isEmpty)
                XCTAssertTrue(events.allSatisfy { $0.name != name && $0.subscriptionID < 0 && $0.date >= entry.today && $0.date <= entry.today.lastDayOfMonth })
            }
            XCTAssertEqual(reads, 0)
            XCTAssertEqual(provider.snapshot(preview: false).events?.first?.name, name)
            XCTAssertEqual(reads, 1)
            XCTAssertEqual(provider.timeline(preview: false).entries.first?.events?.first?.name, name)
            XCTAssertEqual(reads, 2, "The timeline must read the snapshot only once.")
        }
    }

    func testLiveSnapshotDistinguishesMissingEmptyAndPopulatedFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let date = try instant("2028-02-28T12:00:00Z")
        func read() -> UpcomingEntry {
            UpcomingProvider(clock: { date }, readRules: { WidgetSnapshot.read(in: dir) }, timeZone: .gmt, readLanguage: { .english }).snapshot(preview: false)
        }
        XCTAssertNil(read().events)
        _ = try WidgetSnapshot.write([], in: dir)
        XCTAssertEqual(read().events, [])
        let rule = WidgetRule(id: 41, name: "Orbit", cycle: "monthly", renewal_date: "2024-01-31", end_date: "2028-02-29")
        _ = try WidgetSnapshot.write([rule], in: dir)
        let live = read()
        XCTAssertEqual(live.source, .live)
        let events = try XCTUnwrap(live.events)
        XCTAssertEqual(events.map(\.name), ["Orbit"])
        XCTAssertEqual(events.first?.date.iso, "2028-02-29")
        XCTAssertEqual(events.first?.renews, true)
        XCTAssertEqual(events.first?.ends, true)
        try Data("invalid".utf8).write(to: dir.appendingPathComponent(WidgetSnapshot.fileName))
        XCTAssertNil(read().events)
    }

    func testTimelineSwitchesMonthAtLocalMidnight() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Singapore"))
        let start = try instant("2027-12-31T15:59:00Z")
        let rules = [WidgetRule(id: 1, name: "Today", cycle: "monthly", renewal_date: "2027-12-31", end_date: "2027-12-31"),
                     WidgetRule(id: 2, name: "Tomorrow", cycle: "monthly", renewal_date: "2028-01-01")]
        let timeline = UpcomingProvider(clock: { start }, readRules: { rules }, timeZone: zone, readLanguage: { .english }).timeline(preview: false)
        XCTAssertEqual(timeline.policy, .after(start.addingTimeInterval(24 * 3600)))
        XCTAssertEqual(timeline.entries.prefix(2).map(\.date), [start, try instant("2027-12-31T16:00:00Z")])
        XCTAssertEqual(timeline.entries.prefix(2).map { $0.events?.map(\.name) }, [["Today"], ["Tomorrow"]])
        XCTAssertEqual(timeline.entries.prefix(2).map { $0.today.iso }, ["2027-12-31", "2028-01-01"])
    }

    func testMonthEndTimelineStillHasDecemberThirdWithoutAnotherReload() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Singapore"))
        let start = try instant("2026-11-30T12:00:00Z")
        let rules = [WidgetRule(id: 1, name: "First", cycle: "monthly", renewal_date: "2026-12-01"),
                     WidgetRule(id: 2, name: "Fourth", cycle: "monthly", renewal_date: "2026-12-04")]
        let provider = UpcomingProvider(clock: { start }, readRules: { rules }, timeZone: zone)
        let timeline = provider.timeline(preview: false)
        let wake = try instant("2026-12-02T17:00:00Z")
        let entry = try XCTUnwrap(timeline.entries.last { $0.date <= wake })
        XCTAssertEqual(entry.today.iso, "2026-12-03")
        XCTAssertEqual(entry.events?.map(\.name), ["Fourth"])
        XCTAssertEqual(timeline.entries.last?.today.iso, "2026-12-07")
    }

    func testUnreadableScheduleRetriesWithoutShowingOldSubscriptions() throws {
        let start = try instant("2026-11-30T12:00:00Z")
        let timeline = UpcomingProvider(clock: { start }, readRules: { nil }).timeline(preview: false)
        XCTAssertEqual(timeline.entries.count, 1)
        XCTAssertNil(timeline.entries.first?.events)
        XCTAssertEqual(timeline.policy, .after(start.addingTimeInterval(30 * 60)))
    }

    func testTimelineAcrossDSTUsesEveryLocalDateExactlyOnce() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        for (iso, hours) in [("2026-03-08T08:00:00Z", 23),
                                  ("2026-11-01T07:00:00Z", 25)] {
            let start = try instant(iso)
            let timeline = UpcomingProvider(clock: { start }, readRules: { [] }, timeZone: zone, readLanguage: { .english }).timeline(preview: false)
            XCTAssertEqual(timeline.policy, .after(start.addingTimeInterval(24 * 3600)))
            let entries = timeline.entries
            let first = try XCTUnwrap(entries.first)
            let second = try XCTUnwrap(entries.dropFirst().first)
            XCTAssertEqual(first.date, start)
            XCTAssertEqual(entries.map { $0.today.epochDay }, Array(first.today.epochDay...(first.today.epochDay + 7)))
            XCTAssertTrue(entries.allSatisfy { $0.source == .live && $0.events == [] })
            XCTAssertEqual(second.date.timeIntervalSince(first.date), Double(hours * 3600))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            XCTAssertTrue(entries.allSatisfy { calendar.startOfDay(for: $0.date) == $0.date })
        }
    }

    func testTimelineAfterSkippedMidnightResetsAtMidnightTheFollowingDay() throws {
        let start = try instant("2026-03-07T20:00:00Z")
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Havana"))
        let timeline = UpcomingProvider(clock: { start }, readRules: { [] }, timeZone: zone, readLanguage: { .english }).timeline(preview: false)
        XCTAssertEqual(Array(timeline.entries.prefix(3).map(\.date)),
                       [start, try instant("2026-03-08T05:00:00Z"), try instant("2026-03-09T04:00:00Z")])
    }

    @MainActor
    private func render(_ entry: UpcomingEntry, family: WidgetFamily, scheme: ColorScheme,
                        fullColor: Bool, label: String, size customSize: CGSize? = nil,
                        missingMessage: String? = nil) throws -> CGImage {
        let size = customSize ?? CGSize(width: 344, height: family == .systemLarge ? 344 : 164)
        let view = UpcomingContent(entry: entry, family: family, fullColor: fullColor, missingMessage: missingMessage)
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.colorScheme, scheme)
            .frame(width: size.width, height: size.height)
            .background(Palette(scheme: scheme).background)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, Int(size.width * 3))
        XCTAssertEqual(image.height, Int(size.height * 3))
        let attachment = XCTAttachment(image: NSImage(cgImage: image, size: size))
        attachment.name = label
        attachment.lifetime = .keepAlways
        add(attachment)
        return image
    }

    /// Vision sometimes returns Cyrillic or Greek look-alikes inside Latin words (ECHO came back as "еcho").
    /// Fold them to Latin per observation so matching depends on the rendered word, not on the OCR script guess.
    private static func latinized(_ text: String) -> String {
        let fold: [UInt32: Character] = [0x430: "a", 0x435: "e", 0x43E: "o", 0x440: "p", 0x441: "c", 0x445: "x", 0x443: "y",
                                         0x456: "i", 0x43A: "k", 0x455: "s", 0x458: "j", 0x501: "d", 0x4BB: "h", 0x3BF: "o"]
        var result = ""
        for scalar in text.lowercased().unicodeScalars where !scalar.properties.isWhitespace {
            result.append(fold[scalar.value] ?? Character(scalar))
        }
        return result
    }

    private func recognizedLines(_ image: CGImage, languages: [String] = ["en-US"]) throws -> [(text: String, box: CGRect)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = languages
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        return try XCTUnwrap(request.results).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return (WidgetIntegrationTests.latinized(text), observation.boundingBox)
        }
    }

    private func visibleText(_ image: CGImage) throws -> String {
        try recognizedLines(image).map(\.text).joined()
    }

    @MainActor
    func testBothWidgetSizesRenderRealRowsAndOverflow() throws {
        let date = try instant("2027-06-10T12:00:00Z")
        let names = ["ALPHA", "BRAVO", "CHARLIE", "DELTA", "RIVER", "FOXTROT", "GOLF", "HOTEL", "INDIA", "JULIET",
                     "KILO", "LIMA", "MANGO", "NOVA", "OSCAR", "PIANO", "QUEEN", "ROMEO", "SIERRA", "TANGO"]
        let days = [10, 10, 11, 11, 11, 12, 13, 14, 16, 17, 18, 18, 19, 20, 21, 22, 23, 24, 25, 26]
        let rules = zip(names, days).enumerated().map { index, pair in
            let day = "2027-06-\(pair.1)"
            return WidgetRule(id: index + 1, name: pair.0, cycle: "monthly", renewal_date: day,
                              end_date: index % 4 <= 1 ? day : nil, prepaid: index % 4 == 1)
        }
        let entry = UpcomingProvider.live(at: date, rules: rules, timeZone: .gmt, language: .english)
        let layouts: [(WidgetFamily, CGSize)] = [(.systemMedium, .init(width: 344, height: 164)),
                                                  (.systemMedium, .init(width: 364, height: 170)),
                                                  (.systemLarge, .init(width: 344, height: 344)),
                                                  (.systemLarge, .init(width: 364, height: 382))]
        for (family, size) in layouts {
            for scheme in [ColorScheme.light, .dark] {
                let image = try render(entry, family: family, scheme: scheme, fullColor: true,
                                       label: "\(family)-\(scheme)-\(Int(size.height))-overflow", size: size)
                let lines = try recognizedLines(image)
                let words = lines.map(\.text).joined()
                let visible = names.filter { words.contains($0.lowercased()) }
                XCTAssertEqual(visible, Array(names.prefix(visible.count)), words)
                XCTAssertTrue(words.contains("\(names.count - visible.count)more"), words)
                XCTAssertFalse(visible.contains("TANGO"))
                if family == .systemMedium {
                    XCTAssertEqual(visible, Array(names.prefix(5)), words)
                    XCTAssertTrue(words.contains("today") && words.contains("tomorrow"), words)
                } else {
                    XCTAssertEqual(visible, Array(names.prefix(7)), words)
                    let labels = ["jun10", "alpha", "bravo", "jun11", "charlie", "delta", "river", "jun12", "foxtrot"]
                    // Vision can return different columns out of reading order. Check the actual vertical positions.
                    let positions = try labels.map { label in
                        try XCTUnwrap(lines.first { $0.text.contains(label) }, "\(label): \(words)").box.midY
                    }
                    XCTAssertEqual(positions, positions.sorted(by: >), words)
                    // Read each count from its own tile. Vision may return a tile's value above or below its label,
                    // so find the numeric token by its bounding box inside the real column, not by OCR order.
                    let stripTop = 34.0 * 3, stripBottom = 84.0 * 3
                    let columnWidth = Double(image.width) / 3
                    for (column, expected) in [15, 10, 9].enumerated() {
                        let numbers = lines.filter { line in
                            let x = Double(line.box.midX) * Double(image.width)
                            let y = (1 - Double(line.box.midY)) * Double(image.height)
                            return Int(line.text) != nil
                                && x >= columnWidth * Double(column) && x < columnWidth * Double(column + 1)
                                && y >= stripTop && y <= stripBottom
                        }.compactMap { Int($0.text) }
                        XCTAssertEqual(numbers, [expected], "summary tile \(column): \(words)")
                    }
                }
            }
        }
    }

    /// Sample in the clear space between the subscription name and its status icons.
    /// A reference at the same height outside the list accounts for the widget's gradient.
    private func rowToneDifference(in image: CGImage, x: Int, y: Int) throws -> Double {
        let scan = try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: y, width: image.width, height: 1)))
        let pixels = NSBitmapImageRep(cgImage: scan)
        func tone(_ column: Int) throws -> Double {
            let color = try XCTUnwrap(pixels.colorAt(x: column, y: 0)?.usingColorSpace(.sRGB))
            return 0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent
        }
        return try tone(x) - tone(4)
    }

    @MainActor
    func testEachEventHasItsOwnVisibleRowBackground() throws {
        let names = ["ALPHA", "BRAVO", "CHARLIE", "DELTA", "RIVER"]
        let date = try instant("2027-06-10T12:00:00Z")
        let rules = names.enumerated().map { index, name in
            WidgetRule(id: index, name: name, cycle: "monthly", renewal_date: "2027-06-10")
        }
        let entry = UpcomingProvider.live(at: date, rules: rules, timeZone: .gmt, language: .english)
        for family in [WidgetFamily.systemMedium, .systemLarge] {
            for scheme in [ColorScheme.light, .dark] {
                for fullColor in [true, false] {
                    let mode = "\(family)-\(scheme)-\(fullColor ? "color" : "mono")"
                    let image = try render(entry, family: family, scheme: scheme, fullColor: fullColor,
                                           label: "event-rows-\(mode)")
                    let lines = try recognizedLines(image)
                    let centers = try names.map { name in
                        let line = try XCTUnwrap(lines.first { $0.text.contains(name.lowercased()) }, "\(mode) \(name)")
                        return Int((1 - line.box.midY) * CGFloat(image.height))
                    }
                    XCTAssertEqual(centers, centers.sorted())
                    for center in centers {
                        for fraction in [0.55, 0.78] {
                            let x = Int(Double(image.width) * fraction)
                            let delta = try rowToneDifference(in: image, x: x, y: center)
                            XCTAssertGreaterThan(abs(delta), 0.016, "\(mode) row center \(center)")
                            if scheme == .light || fullColor {
                                XCTAssertLessThan(delta, 0, "\(mode) row fill should be darker than the widget")
                            }
                        }
                    }
                    let x = image.width * 2 / 3
                    for (first, second) in zip(centers, centers.dropFirst()) {
                        let hasGap = try (first..<second).contains { y in
                            try abs(rowToneDifference(in: image, x: x, y: y)) < 0.009
                        }
                        XCTAssertTrue(hasGap, "\(mode) adjacent events need a visible gap")
                    }
                }
            }
        }
    }

    @MainActor
    func testGalleryRendersSampleRowsInBothSizes() throws {
        let date = try instant("2027-06-10T12:00:00Z")
        let provider = UpcomingProvider(clock: { date }, readRules: {
            XCTFail("The gallery must never read the live ledger.")
            return nil
        }, timeZone: .gmt, readLanguage: { .english })
        let entry = provider.snapshot(preview: true)
        for family in [WidgetFamily.systemMedium, .systemLarge] {
            for scheme in [ColorScheme.light, .dark] {
                let words = try visibleText(render(entry, family: family, scheme: scheme, fullColor: true,
                                                   label: "\(family)-\(scheme)-gallery"))
                XCTAssertTrue(words.contains("videoplus"), words)
                XCTAssertTrue(words.contains("2tb"), words)
            }
        }
    }

    func testSamplesAndStatusTextAreEnglish() throws {
        func hasHan(_ text: String) -> Bool {
            text.unicodeScalars.contains { (0x2E80...0x9FFF).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) }
        }
        let date = try instant("2027-06-10T12:00:00Z")
        let entry = UpcomingProvider(clock: { date }, readRules: { nil }, timeZone: .gmt, readLanguage: { .english }).sample()
        let events = try XCTUnwrap(entry.events)
        XCTAssertEqual(events.count, 7)
        XCTAssertTrue(events.allSatisfy { !hasHan($0.name) }, events.map(\.name).joined(separator: " | "))
        XCTAssertTrue(events.contains { $0.renews && $0.ends }, "samples show the same-day charge and expiry row")
        XCTAssertTrue(events.contains { $0.ends && !$0.renews }, "samples show an expiry-only row")
        let copy = [english.emptyText, english.title(month: 6), english.notSynced(downloads: false),
                    english.notSynced(downloads: true)]
            + events.map { english.spokenEvent($0, today: entry.today) }
        XCTAssertTrue(copy.allSatisfy { !hasHan($0) }, copy.joined(separator: " | "))
        XCTAssertEqual(english.notSynced(downloads: false), "Open CheckSub to load your subscriptions")
        XCTAssertEqual(english.notSynced(downloads: true), "Check sharing in CheckSub: Ledger → Desktop Widget")
    }

    @MainActor
    func testSingleLongNamedEventStaysInsideCompactWidgets() throws {
        let date = try instant("2027-09-10T12:00:00Z")
        let name = "An extraordinarily long subscription name that cannot fit in a compact widget"
        let rules = [WidgetRule(id: 1, name: name, cycle: "monthly", renewal_date: "2027-09-10")]
        let entry = UpcomingProvider.live(at: date, rules: rules, timeZone: .gmt, language: .english)
        for family in [WidgetFamily.systemMedium, .systemLarge] {
            for width in [320.0, 344.0] {
                let size = CGSize(width: width, height: family == .systemLarge ? 344 : 164)
                let image = try render(entry, family: family, scheme: .light, fullColor: true,
                                       label: "\(family)-\(Int(width))-long-name", size: size)
                let words = try visibleText(image)
                XCTAssertTrue(words.contains("extraordinarily"), words)
                XCTAssertFalse(words.contains("compactwidget"), "the long name must truncate: \(words)")
                if family == .systemMedium {
                    // Month, both kind words and the singular count all fit beside each other.
                    XCTAssertTrue(words.contains("september") && words.contains("chargesdue") && words.contains("expiring"), words)
                    XCTAssertTrue(words.contains("1item") && !words.contains("1items"), words)
                } else {
                    XCTAssertTrue(words.contains("chargesandexpirations"), words)
                    XCTAssertTrue(words.contains("1total"), words)
                }
            }
        }
    }

    func testAColdWidgetReadsTheCurrentLanguageEvenWithoutCalendarSharing() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let date = try instant("2027-09-10T12:00:00Z")
        func provider() -> UpcomingProvider {
            UpcomingProvider(clock: { date }, readRules: { WidgetSnapshot.read(in: folder) }, timeZone: .gmt,
                             readLanguage: { WidgetSnapshot.language(in: folder) })
        }
        try WidgetSnapshot.setLanguage(.chinese, in: folder)
        let missing = provider().snapshot(preview: false)
        XCTAssertEqual(missing.language, .chinese)
        XCTAssertNil(missing.events)
        XCTAssertTrue(missing.copy.notSynced(downloads: true).contains("桌面小组件"))
        XCTAssertEqual(provider().sample().events?.first?.name, "视频会员")
        XCTAssertTrue(try WidgetSnapshot.write([WidgetRule(id: 4, name: "My 云盘", cycle: "monthly", renewal_date: "2027-09-10")], in: folder))
        let olderEntries = provider().timeline(preview: false).entries
        try WidgetSnapshot.setLanguage(.english, in: folder)
        let refreshedEntries = provider().timeline(preview: false).entries
        XCTAssertTrue(olderEntries.allSatisfy { $0.copy.chargeWord == "即将扣费" })
        XCTAssertTrue(refreshedEntries.allSatisfy { $0.copy.chargeWord == "Charges due" })
        XCTAssertEqual(olderEntries.first?.events, refreshedEntries.first?.events)
        XCTAssertEqual(refreshedEntries.first?.events?.first?.name, "My 云盘")
        try WidgetSnapshot.setLanguage(.system, in: folder)
        let systemEntry = provider().snapshot(preview: false)
        XCTAssertEqual(systemEntry.language, .system)
        XCTAssertEqual(systemEntry.copy.language, LedgerLanguage.system.resolved())
    }

    @MainActor
    func testBilingualLabelsFitInCompactWidgetsInBothAppearances() throws {
        let date = try instant("2027-09-10T12:00:00Z")
        let rules = (0..<20).map { index in
            let day = "2027-09-" + String(10 + index / 2)
            return WidgetRule(id: index + 1, name: "ALPHA 云端订阅 Library with a very long title " + String(index),
                              cycle: "monthly", renewal_date: day, end_date: day)
        }
        for language in [LedgerLanguage.chinese, .english] {
            let entry = UpcomingProvider.live(at: date, rules: rules, timeZone: .gmt, language: language)
            for family in [WidgetFamily.systemMedium, .systemLarge] {
                let size = CGSize(width: 320, height: family == .systemLarge ? 344 : 164)
                for scheme in [ColorScheme.light, .dark] {
                    let label = "compact-\(family)-\(language.rawValue)-\(scheme)"
                    let image = try render(entry, family: family, scheme: scheme, fullColor: true, label: label, size: size)
                    let lines = try recognizedLines(image, languages: language == .chinese ? ["zh-Hans", "en-US"] : ["en-US"])
                    let words = lines.map(\.text).joined()
                    let expected = language == .chinese ? ["扣费", "到期", "还有"] : ["charges", "expir", "more"]
                    for word in expected { XCTAssertTrue(words.contains(word), "\(label) · \(words)") }
                    // The title can truncate; header, day groups and counts need to stay inside the content margins.
                    for line in lines {
                        XCTAssertGreaterThan(line.box.minX, 0.015, label)
                        XCTAssertLessThan(line.box.maxX, 0.99, label)
                        XCTAssertGreaterThan(line.box.minY, 0.008, label)
                    }
                }
            }
        }
    }

    func testEmbeddedWidgetAndAppAgreeOnSnapshotLocation() throws {
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let app = try XCTUnwrap(Bundle(url: products.appendingPathComponent("CheckSub.app")))
        let widget = try XCTUnwrap(Bundle(url: app.bundleURL.appendingPathComponent("Contents/PlugIns/CheckSubMacWidget.appex")))
        let configuration = try XCTUnwrap(widget.infoDictionary?["NSExtension"] as? [String: Any])
        XCTAssertEqual(configuration["NSExtensionPointIdentifier"] as? String, "com.apple.widgetkit-extension")
        let group = WidgetSnapshot.groupIdentifier(bundle: app)
        let folder = WidgetSnapshot.downloadsFolderName(bundle: app)
        XCTAssertTrue(group != nil || folder != nil)
        XCTAssertEqual(group, WidgetSnapshot.groupIdentifier(bundle: widget))
        XCTAssertEqual(folder, WidgetSnapshot.downloadsFolderName(bundle: widget))
    }

    @MainActor
    func testEmptyAndMissingUseDifferentNotices() throws {
        let date = try instant("2027-06-10T12:00:00Z")
        for family in [WidgetFamily.systemMedium, .systemLarge] {
            let empty = UpcomingProvider.live(at: date, rules: [], language: .english)
            let missing = UpcomingProvider.live(at: date, rules: nil, language: .english)
            let words = try visibleText(render(empty, family: family, scheme: .light, fullColor: false, label: "\(family)-empty"))
            XCTAssertTrue(words.contains(english.emptyText.lowercased().filter { !$0.isWhitespace }), words)
            XCTAssertFalse(words.contains("next7days") || words.contains("more"), words)
            for downloads in [false, true] {
                let message = english.notSynced(downloads: downloads)
                let info = try visibleText(render(missing, family: family, scheme: .dark, fullColor: false,
                                                  label: "\(family)-unsynced-\(downloads)", missingMessage: message))
                XCTAssertTrue(info.contains("checksub"), info)
                XCTAssertTrue(info.contains(downloads ? "sharing" : "open"), info)
                XCTAssertFalse(info.contains("nocharges") || info.contains("next7days") || info.contains("more"), info)
            }
        }
    }
}
