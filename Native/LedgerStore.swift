#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Foundation
import Combine

struct CurrencyOption: Decodable, Hashable { let code, name: String; let digits: Int }
struct CategoryShare: Decodable, Hashable {
    let name, amount, percent: String
    /// Computed before currency and percentage display rounding.
    let fraction: Double?
    var category: String { name }
}
struct ReminderItem: Decodable, Hashable { let id: Int; let name, date: String }
struct FX: Decodable { let source, status: String; let date: String?; let refreshing: Bool? }
struct Payment: Decodable, Identifiable, Hashable {
    let id, version: Int
    let kind, label, network, last4, notes: String
}
struct Subscription: Decodable, Identifiable, Hashable {
    let id, version: Int
    let name, amount, currency, cycle, renewal_date, category, notes: String
    let interval_days, payment_method_id: Int?
    let end_date, next_date, logo_id, logo_plate: String?
    let prepaid, include_in_bill: Bool
    let reminder_dates: [String]
    let payment_method: Payment?
}
struct Charge: Decodable, Hashable {
    let id: Int
    let name, date, amount, currency: String
    let converted_amount, logo_id, logo_plate: String?
    let prepaid: Bool
    let payment_method: Payment?
}
struct Brand: Decodable, Hashable, Identifiable {
    let id, en, zh: String
    let aliases: [String]
    let dark_plate: String?
    let custom: Bool?
}
struct Dashboard: Decodable {
    let month, today, display_currency, total, remaining_total: String
    let subscriptions, archived_prepaid: [Subscription]
    let charges: [Charge]
    let currencies: [CurrencyOption]
    let categories: [String]
    let payment_methods: [Payment]
    let today_reminders: [ReminderItem]
    let fx: FX
    let unconverted_count: Int
    let category_breakdown: [CategoryShare]
}

enum LedgerDate {
    static func string(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year,.month,.day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
    static func parse(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }
}

struct LocalIssue: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

private struct Envelope<T: Decodable>: Decodable { let payload: T }
private struct APIStatus: Decodable { let status: Int }
struct LedgerAPIError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { message }
}
private struct APIErrorBody: Decodable { let error: String }
private struct Catalog: Decodable { let brands: [Brand] }

enum NativeLedger {
    static func bytes(_ operation: String, _ args: [String]) async throws -> Data {
        try await Task.detached(priority: .userInitiated) { try LedgerEngine.call(operation, arguments: args) }.value
    }
    static func request(_ method: String, _ path: String, _ json: String = "{}") async throws -> Data {
        let data = try await bytes("api", [method, path, json])
        let decoder = JSONDecoder()
        let status = try decoder.decode(APIStatus.self, from: data).status
        guard status < 400 else {
            throw LedgerAPIError(status: status, message: try decoder.decode(Envelope<APIErrorBody>.self, from: data).payload.error)
        }
        return data
    }
}

@MainActor final class LedgerStore: ObservableObject {
    @Published private(set) var dashboard: Dashboard?
    @Published private(set) var demo = false
    @Published var issue: String?
    @Published private(set) var preference: String?
    @Published private(set) var importGeneration = 0
    #if os(macOS)
    @Published private(set) var localWidgetEnabled = false
    #endif
    private var month: String?
    private var loadingMonth = false
    private var monthNeedsLoad = false
    private var version = 0
    private var opened = false
    private var opening = false
    private var rateCheck: Task<Void, Never>?
    private var catalog: [Brand]?
    private let preferences: UserDefaults
    private let testID: String?

    init() {
        #if DEBUG
        let id = UserDefaults.standard.string(forKey: "CheckSubUITest").flatMap(UUID.init(uuidString:))?.uuidString
        #else
        let id: String? = nil
        #endif
        testID = id
        preferences = id.flatMap { UserDefaults(suiteName: "checksub.tests." + $0) } ?? .standard
        preference = preferences.string(forKey: "theme")
        #if os(macOS)
        localWidgetEnabled = preferences.bool(forKey: "publishLocalWidget")
        #endif
    }

    func start() async {
        if opened { await refresh(); return }
        guard !opening else { return }
        opening = true
        defer { opening = false }
        do {
            var directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("CheckSub", isDirectory: true)
            if let testID { directory.appendPathComponent(testID, isDirectory: true) }
            _ = try await NativeLedger.bytes("start", [directory.path])
            opened = true
            await refresh()
        } catch { issue = error.localizedDescription }
    }

    func refresh() async {
        guard opened else { return }
        version += 1
        let generation = version
        let query = [month.map { "month=" + $0 }, demo ? "demo=1" : nil].compactMap { $0 }.joined(separator: "&")
        do {
            let data = try await NativeLedger.request("GET", "/api/dashboard?" + query)
            let snapshot = try JSONDecoder().decode(Envelope<Dashboard>.self, from: data).payload
            guard version == generation else { return }
            dashboard = snapshot
            if issue != nil { issue = nil }
            if !demo && testID == nil && canPublishWidget {
                do {
                    try WidgetSnapshot.write(widgetRules(snapshot))
                } catch { issue = "Couldn’t update widget data: " + error.localizedDescription }
            }
            rateCheck?.cancel()
            if snapshot.fx.refreshing == true {
                rateCheck = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(8))
                    guard !Task.isCancelled else { return }
                    await self?.refresh()
                }
            }
        } catch { if generation == version { issue = error.localizedDescription } }
    }

    private var canPublishWidget: Bool {
        #if os(macOS)
        return !WidgetSnapshot.usesDownloadsFolder || localWidgetEnabled
        #else
        return true
        #endif
    }

    private func widgetRules(_ snapshot: Dashboard) -> [WidgetRule] {
        (snapshot.subscriptions + snapshot.archived_prepaid).map {
            WidgetRule(id: $0.id, name: $0.name, cycle: $0.cycle, renewal_date: $0.renewal_date,
                       interval_days: $0.interval_days, end_date: $0.end_date, prepaid: $0.prepaid)
        }
    }

    #if os(macOS)
    func addCalendarMonth(_ month: String) async throws -> String {
        guard !demo, dashboard?.month == month, navigationMonth == month else { throw LocalIssue("Switch to your own ledger and open that month first.") }
        let data = try await NativeLedger.request("GET", "/api/calendar?month=" + month)
        let days = try JSONDecoder().decode(Envelope<[SubscriptionCalendarDay]>.self, from: data).payload
        return try await MonthCalendarExporter.shared.add(days, month: month)
    }

    func setLocalWidgetEnabled(_ enabled: Bool) throws {
        guard WidgetSnapshot.usesDownloadsFolder, let snapshot = dashboard, !demo, testID == nil else {
            throw LocalIssue("Set up the desktop widget from your own ledger.")
        }
        if enabled {
            if try !WidgetSnapshot.write(widgetRules(snapshot)) { WidgetSnapshot.reload() }
        } else {
            try WidgetSnapshot.removeLocalSnapshot()
        }
        localWidgetEnabled = enabled
        preferences.set(enabled, forKey: "publishLocalWidget")
    }
    #endif

    /// Record the destination during the input event so repeated arrows advance even while a request is pending.
    var navigationMonth: String { month ?? String(LedgerDate.string(Date()).prefix(7)) }

    func selectMonth(_ value: String) {
        if value == navigationMonth && (loadingMonth || dashboard?.month == value) { return }
        month = value == String(LedgerDate.string(Date()).prefix(7)) ? nil : value
        version += 1
        monthNeedsLoad = true
        guard !loadingMonth else { return }
        loadingMonth = true
        Task {
            // An in-flight native request cannot be interrupted. Fetch only the latest destination after it returns.
            repeat {
                monthNeedsLoad = false
                await refresh()
            } while monthNeedsLoad
            loadingMonth = false
        }
    }
    func setDemo(_ value: Bool) async {
        demo = value
        catalog = nil
        await refresh()
    }
    func toggleTheme() {
        #if os(macOS)
        let dark = preference.map { $0 == "dark" } ?? (NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        #else
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        let dark = preference.map { $0 == "dark" } ?? (scene?.keyWindow?.traitCollection.userInterfaceStyle == .dark)
        #endif
        preference = dark ? "light" : "dark"
        preferences.set(preference, forKey: "theme")
    }
    func mutate(_ method: String, _ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        guard !demo else { throw LocalIssue("The sample ledger is read-only.") }
        let json = try JSONSerialization.data(withJSONObject: body)
        let data = try await NativeLedger.request(method, path, String(decoding: json, as: UTF8.self))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if path.hasPrefix("/api/brands/custom") { catalog = nil }
        await refresh()
        return object?["payload"] as? [String: Any] ?? [:]
    }
    func exportSQL() async throws -> URL {
        guard opened, !demo else { throw LocalIssue("Open your own ledger first.") }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CheckSub-export-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("CheckSub-" + LedgerDate.string(Date()) + ".sql")
        do {
            _ = try await NativeLedger.bytes("export_sql", [file.path])
            return file
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func importSQL(from file: URL) async throws {
        guard opened, !demo else { throw LocalIssue("Open your own ledger first.") }
        _ = try await NativeLedger.bytes("import_sql", [file.path])
        catalog = nil
        importGeneration += 1
        await refresh()
    }

    func brands() async throws -> [Brand] {
        if let catalog { return catalog }
        let data = try await NativeLedger.request("GET", demo ? "/api/brands?demo=1" : "/api/brands")
        let brands = try await Task.detached { try JSONDecoder().decode(Envelope<Catalog>.self, from: data).payload.brands }.value
        catalog = brands
        return brands
    }
}
