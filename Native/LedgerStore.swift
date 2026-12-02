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
        try await response("api", [method, path, json])
    }
    static func response(_ operation: String, _ args: [String]) async throws -> Data {
        let data = try await bytes(operation, args)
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
    /// The selected preference (System, English or Simplified Chinese). L10n holds the resolved language.
    @Published private(set) var language = LedgerLanguage.system
    /// Bumped when the effective language moves while the selection stays on System.
    @Published private(set) var languageEpoch = 0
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
    private var pushedLanguage: String?
    private var syncingLanguage = false
    private var languageObservers: [NSObjectProtocol] = []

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
        let saved = preferences.string(forKey: "language").flatMap(LedgerLanguage.init(rawValue:)) ?? .system
        L10n.language = saved
        language = saved
        observeSystemLanguage()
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
            // The backend writes its messages in the effective language from the first dashboard on.
            // Follows selection changes made while the ledger is still opening, so the engine never keeps a stale locale.
            _ = try await syncLanguage()
            opened = true
            await refresh()
            publishWidgetLanguage()
            #if os(macOS)
            if testID == nil, !demo, localWidgetEnabled, WidgetSnapshot.usesDownloadsFolder,
               let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
               preferences.string(forKey: "widgetDownloadsApprovalBuild") != build {
                do {
                    try await confirmWidgetFolderAccess()
                    if localWidgetEnabled { WidgetSnapshot.reload() }
                } catch { issue = error.localizedDescription }
            }
            #endif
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
                    let changed = try WidgetSnapshot.write(widgetRules(snapshot))
                    #if os(macOS)
                    let day = CivilDate.today().iso
                    let key = "widgetLastRefreshDay"
                    if preferences.string(forKey: key) != day {
                        if !changed { WidgetSnapshot.reload() }
                        preferences.set(day, forKey: key)
                    }
                    #endif
                } catch { issue = L10n.text("Couldn’t update widget data: ", "无法更新小组件资料：") + error.localizedDescription }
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
    func addCalendarMonth(_ month: String) async throws -> CalendarExportReceipt {
        guard !demo, dashboard?.month == month, navigationMonth == month else {
            throw LocalIssue(L10n.text("Switch to your own ledger and open that month first.", "请先打开本机账本的目标月份。"))
        }
        let data = try await NativeLedger.request("GET", "/api/calendar?month=" + month)
        let days = try JSONDecoder().decode(Envelope<[SubscriptionCalendarDay]>.self, from: data).payload
        return try await MonthCalendarExporter.shared.add(days, month: month)
    }

    private func confirmWidgetFolderAccess() async throws {
        // An app-created file may be readable by its creator while TCC denies its widget.
        // Open the folder in the foreground app to request the shared TCC grant. Never list its files.
        let allowed = await Task.detached(priority: .userInitiated) {
            guard let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first,
                  let directory = opendir(url.path) else { return false }
            closedir(directory)
            return true
        }.value
        guard allowed else {
            throw LocalIssue(L10n.text("Allow CheckSub to access Downloads in Privacy & Security → Files and Folders, then choose Sync Again.",
                                       "请在「隐私与安全性 → 文件与文件夹」允许 CheckSub 访问下载文件夹，然后点击「重新同步」。"))
        }
        preferences.set(Bundle.main.infoDictionary?["CFBundleVersion"], forKey: "widgetDownloadsApprovalBuild")
    }

    func setLocalWidgetEnabled(_ enabled: Bool) async throws {
        guard WidgetSnapshot.usesDownloadsFolder, !demo, testID == nil, dashboard != nil else {
            throw LocalIssue(L10n.text("Set up the desktop widget from your own ledger.", "请在本机账本中设置桌面小组件。"))
        }
        if enabled {
            try await confirmWidgetFolderAccess()
            guard let snapshot = dashboard, !demo else { throw LocalIssue(L10n.text("Open your ledger first.", "请先打开本机账本。")) }
            MacWidgetRegistration.refresh(force: true)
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

    // MARK: - Language

    /// L10n changes before the published value, so a view that re-renders for the change already reads the new text.
    func setLanguage(_ value: LedgerLanguage) {
        preferences.set(value.rawValue, forKey: "language")
        guard value != language else { return }
        L10n.language = value
        language = value
        languageChanged()
    }

    private func systemLanguageMayHaveChanged() {
        guard language == .system, LedgerLanguage.system.resolved() != L10n.language else { return }
        L10n.language = .system
        languageEpoch &+= 1
        languageChanged(systemChange: true)
    }

    /// Tells the serial engine and the widget, then reloads. Open sheets keep their state because no view identity changes.
    /// The selection is already saved and applied to the UI, so a failed push only reports an issue and never reverts it.
    private func languageChanged(systemChange: Bool = false) {
        guard opened else { return }   // start() pushes the latest selection itself
        Task { [weak self] in
            guard let self else { return }
            do {
                guard try await syncLanguage() else { return }   // a sync already running picks up the newest value
            } catch {
                issue = L10n.text("Couldn’t switch the language: ", "无法切换语言：") + error.localizedDescription
                return
            }
            // Publish after the refresh: a successful refresh clears `issue`, which would hide a denied shared folder.
            await refresh()
            publishWidgetLanguage(systemChange: systemChange)
        }
    }

    /// Pushes the effective language to the serial engine until it matches the latest selection.
    /// Returns false when another sync is already looping; that loop keeps going until the engine is current.
    private func syncLanguage() async throws -> Bool {
        guard !syncingLanguage else { return false }
        syncingLanguage = true
        defer { syncingLanguage = false }
        while pushedLanguage != L10n.language.rawValue {
            let code = L10n.language.rawValue
            _ = try await NativeLedger.response("set_ui_language", [code])
            pushedLanguage = code
        }
        return true
    }

    /// The language marker holds no ledger data, so it is shared whether or not snapshot sharing is on.
    /// System writes nothing and creates no folder; only a manual choice is written. testID keeps tests isolated.
    private func publishWidgetLanguage(systemChange: Bool = false) {
        guard testID == nil else { return }
        do {
            try WidgetSnapshot.setLanguage(language)
            // While on System no marker changes, so ask WidgetKit for new entries after an OS language change.
            if systemChange, language == .system { WidgetSnapshot.reload() }
        } catch {
            issue = L10n.text("Couldn’t update the widget language: ", "无法更新小组件语言：") + error.localizedDescription
        }
    }

    private func observeSystemLanguage() {
        #if os(macOS)
        let activated = NSApplication.didBecomeActiveNotification
        #else
        let activated = UIApplication.didBecomeActiveNotification
        #endif
        for name in [NSLocale.currentLocaleDidChangeNotification, activated] {
            languageObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemLanguageMayHaveChanged() }
            })
        }
    }

    func mutate(_ method: String, _ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        guard !demo else { throw LocalIssue(L10n.text("The sample ledger is read-only.", "示例账本只读。")) }
        let json = try JSONSerialization.data(withJSONObject: body)
        let data = try await NativeLedger.request(method, path, String(decoding: json, as: UTF8.self))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if path.hasPrefix("/api/brands/custom") { catalog = nil }
        await refresh()
        return object?["payload"] as? [String: Any] ?? [:]
    }
    func exportSQL() async throws -> URL {
        guard opened, !demo else { throw LocalIssue(L10n.text("Open your own ledger first.", "请先打开本机账本。")) }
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
        guard opened, !demo else { throw LocalIssue(L10n.text("Open your own ledger first.", "请先打开本机账本。")) }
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
