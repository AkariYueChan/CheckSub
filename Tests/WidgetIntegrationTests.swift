import AppKit
import SwiftUI
import Vision
import WidgetKit
import XCTest

final class WidgetIntegrationTests: XCTestCase {
    private func instant(_ iso: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: iso))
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
            }, timeZone: zone)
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
            UpcomingProvider(clock: { date }, readRules: { WidgetSnapshot.read(in: dir) }, timeZone: .gmt).snapshot(preview: false)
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
        let timeline = UpcomingProvider(clock: { start }, readRules: { rules }, timeZone: zone).timeline(preview: false)
        XCTAssertEqual(timeline.policy, .atEnd)
        XCTAssertEqual(timeline.entries.map(\.date), [start, try instant("2027-12-31T16:00:00Z")])
        XCTAssertEqual(timeline.entries.map { $0.events?.map(\.name) }, [["Today"], ["Tomorrow"]])
        XCTAssertEqual(timeline.entries.map { $0.today.iso }, ["2027-12-31", "2028-01-01"])
    }

    func testTimelineAcrossDSTUsesEveryLocalDateExactlyOnce() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        for (iso, hours, end) in [("2026-03-08T08:00:00Z", 23, "2026-04-01"),
                                  ("2026-11-01T07:00:00Z", 25, "2026-12-01")] {
            let start = try instant(iso)
            let timeline = UpcomingProvider(clock: { start }, readRules: { nil }, timeZone: zone).timeline(preview: false)
            XCTAssertEqual(timeline.policy, .after(start.addingTimeInterval(30 * 60)))
            let entries = timeline.entries
            let first = try XCTUnwrap(entries.first)
            let second = try XCTUnwrap(entries.dropFirst().first)
            let lastDay = try XCTUnwrap(CivilDate(end))
            XCTAssertEqual(first.date, start)
            XCTAssertEqual(entries.map { $0.today.epochDay }, Array(first.today.epochDay...lastDay.epochDay))
            XCTAssertTrue(entries.allSatisfy { $0.source == .live && $0.events == nil })
            XCTAssertEqual(second.date.timeIntervalSince(first.date), Double(hours * 3600))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            XCTAssertTrue(entries.allSatisfy { calendar.startOfDay(for: $0.date) == $0.date })
        }
    }

    func testTimelineAfterSkippedMidnightResetsAtMidnightTheFollowingDay() throws {
        let start = try instant("2026-03-07T20:00:00Z")
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Havana"))
        let timeline = UpcomingProvider(clock: { start }, readRules: { [] }, timeZone: zone).timeline(preview: false)
        XCTAssertEqual(Array(timeline.entries.prefix(3).map(\.date)),
                       [start, try instant("2026-03-08T05:00:00Z"), try instant("2026-03-09T04:00:00Z")])
    }

    @MainActor
    private func render(_ entry: UpcomingEntry, family: WidgetFamily, scheme: ColorScheme,
                        fullColor: Bool, label: String, size customSize: CGSize? = nil,
                        missingMessage: String = UpcomingCopy.notSynced()) throws -> CGImage {
        let size = customSize ?? CGSize(width: 344, height: family == .systemLarge ? 344 : 164)
        let view = UpcomingContent(entry: entry, family: family, fullColor: fullColor, missingMessage: missingMessage)
            .environment(\.locale, Locale(identifier: "zh-Hans"))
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

    private func recognizedLines(_ image: CGImage) throws -> [(text: String, box: CGRect)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        return try XCTUnwrap(request.results).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return (text.lowercased().filter { !$0.isWhitespace }, observation.boundingBox)
        }
    }

    private func visibleText(_ image: CGImage) throws -> String {
        try recognizedLines(image).map(\.text).joined()
    }

    @MainActor
    func testBothWidgetSizesRenderRealRowsAndOverflow() throws {
        let date = try instant("2027-06-10T12:00:00Z")
        let names = ["ALPHA", "BRAVO", "CHARLIE", "DELTA", "ECHO", "FOXTROT", "GOLF", "HOTEL", "INDIA", "JULIET",
                     "KILO", "LIMA", "MANGO", "NOVA", "OSCAR", "PIANO", "QUEEN", "ROMEO", "SIERRA", "TANGO"]
        let days = [10, 10, 11, 11, 11, 12, 13, 14, 16, 17, 18, 18, 19, 20, 21, 22, 23, 24, 25, 26]
        let rules = zip(names, days).enumerated().map { index, pair in
            let day = "2027-06-\(pair.1)"
            return WidgetRule(id: index + 1, name: pair.0, cycle: "monthly", renewal_date: day,
                              end_date: index % 4 <= 1 ? day : nil, prepaid: index % 4 == 1)
        }
        let entry = UpcomingProvider.live(at: date, rules: rules, timeZone: .gmt)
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
                XCTAssertTrue(words.contains("还有\(names.count - visible.count)项"), words)
                XCTAssertFalse(visible.contains("TANGO"))
                if family == .systemMedium {
                    XCTAssertEqual(visible, Array(names.prefix(5)), words)
                    XCTAssertTrue(words.contains("今天") && words.contains("明天"), words)
                } else {
                    XCTAssertEqual(visible, Array(names.prefix(7)), words)
                    let labels = ["6月10日", "alpha", "bravo", "6月11日", "charlie", "delta", "echo", "6月12日", "foxtrot"]
                    // Vision can return different columns out of reading order. Check the actual vertical positions.
                    let positions = try labels.map { label in
                        try XCTUnwrap(lines.first { $0.text.contains(label) }, "\(label): \(words)").box.midY
                    }
                    XCTAssertEqual(positions, positions.sorted(by: >), words)
                    // Read each value from the corresponding column of the rendered summary strip.
                    for (column, expected) in [15, 10, 9].enumerated() {
                        let w = Double(image.width) / 3
                        let region = CGRect(x: w * Double(column), y: 32 * 3, width: w, height: 41 * 3)
                        let tile = try visibleText(XCTUnwrap(image.cropping(to: region)))
                        XCTAssertTrue(tile.hasSuffix(String(expected)), "column \(column): \(tile)")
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
        let names = ["ALPHA", "BRAVO", "CHARLIE", "DELTA", "ECHO"]
        let date = try instant("2027-06-10T12:00:00Z")
        let rules = names.enumerated().map { index, name in
            WidgetRule(id: index, name: name, cycle: "monthly", renewal_date: "2027-06-10")
        }
        let entry = UpcomingProvider.live(at: date, rules: rules, timeZone: .gmt)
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
        }, timeZone: .gmt)
        let entry = provider.snapshot(preview: true)
        for family in [WidgetFamily.systemMedium, .systemLarge] {
            for scheme in [ColorScheme.light, .dark] {
                let words = try visibleText(render(entry, family: family, scheme: scheme, fullColor: true,
                                                   label: "\(family)-\(scheme)-gallery"))
                XCTAssertTrue(words.contains("视频会员"), words)
                XCTAssertTrue(words.contains("2tb"), words)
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
            let empty = UpcomingProvider.live(at: date, rules: [])
            let missing = UpcomingProvider.live(at: date, rules: nil)
            let words = try visibleText(render(empty, family: family, scheme: .light, fullColor: false, label: "\(family)-empty"))
            XCTAssertTrue(words.contains(Upcoming.emptyText), words)
            XCTAssertFalse(words.contains("7天") || words.contains("还有"), words)
            for downloads in [false, true] {
                let message = UpcomingCopy.notSynced(downloads: downloads)
                let info = try visibleText(render(missing, family: family, scheme: .dark, fullColor: false,
                                                  label: "\(family)-unsynced-\(downloads)", missingMessage: message))
                XCTAssertTrue(info.contains("checksub"), info)
                XCTAssertTrue(info.contains(downloads ? "桌面小组件" : "打开"), info)
                XCTAssertFalse(info.contains("本月没有") || info.contains("7天") || info.contains("还有"), info)
            }
        }
    }
}
