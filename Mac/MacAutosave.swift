import AppKit
import Combine
import Foundation

/// A single writer per editor. A change received during a commit becomes the next revision of the same row.
@MainActor
final class MacAutosave: ObservableObject {
    enum State: Equatable { case initial, incomplete, pending, writing, saved, failed(String) }

    @Published private(set) var state: State = .initial
    private(set) var id: Int?
    private(set) var version: Int
    private var committed: Data?
    private var desired: Data?
    private var firstCreate: Data?
    private let createToken = "mac-" + UUID().uuidString
    private var debounce: Task<Void, Never>?
    private var writer: Task<Bool, Never>?
    private var stoppedOnError = false
    private var needsReload = false
    static var readyToQuit: (() -> Bool)?
    static var beforeQuit: (() async -> Bool)?

    func hasCommitted(_ payload: Data?) -> Bool {
        writer == nil && !stoppedOnError && payload != nil && payload == committed
    }

    init(subscription: Subscription?) {
        id = subscription?.id
        version = subscription?.version ?? 0
    }

    func acceptBaseline(_ payload: Data?, version: Int) {
        committed = payload
        desired = payload
        self.version = version
        stoppedOnError = false
        needsReload = false
        state = id == nil ? .initial : .saved
    }

    func updateRelatedVersion(from old: Int, to new: Int) {
        if version == old { version = new }
    }

    func stage(_ payload: Data?, using store: LedgerStore) {
        debounce?.cancel()
        if !needsReload, payload != desired { stoppedOnError = false }
        desired = payload
        guard writer == nil, !stoppedOnError else { return }
        guard let payload else { state = .incomplete; return }
        guard committed != payload else { state = .saved; return }
        state = .pending
        debounce = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            _ = await self?.flush(using: store)
        }
    }

    @discardableResult
    func flush(using store: LedgerStore, retry: Bool = false) async -> Bool {
        // Don't cancel the task that is about to await an in-flight database commit.
        if retry { stoppedOnError = false }
        if let writer { return await writer.value }
        guard !stoppedOnError else { return false }
        guard desired != nil else { return false }
        if desired == committed { return true }
        let task = Task { @MainActor in
            defer { writer = nil }
            do {
                while let latest = desired, latest != committed {
                    state = .writing
                    // A lost response after INSERT must replay the identical request before applying later edits.
                    let writing = id == nil ? firstCreate ?? latest : latest
                    guard var body = try JSONSerialization.jsonObject(with: writing) as? [String: Any] else {
                        throw LocalIssue(L10n.text("Couldn’t read the form contents. Reopen this subscription and try again.",
                                                   "无法读取表单内容，请重新打开此订阅。"))
                    }
                    let response: [String: Any]
                    if let id {
                        body["version"] = version
                        response = try await store.mutate("PUT", "/api/subscriptions/\(id)", body)
                    } else {
                        firstCreate = writing
                        body["request_id"] = createToken
                        response = try await store.mutate("POST", "/api/subscriptions", body)
                    }
                    guard let rowID = response["id"] as? Int, let revision = response["version"] as? Int else {
                        throw LocalIssue(L10n.text("The save wasn’t confirmed. Try again.", "未收到写入确认，请重试。"))
                    }
                    id = rowID
                    version = revision
                    committed = writing
                    firstCreate = nil
                }
                state = desired == nil ? .incomplete : .saved
                return desired != nil
            } catch {
                if let rejection = error as? LedgerAPIError {
                    needsReload = rejection.status == 409 || (id != nil && rejection.status == 404)
                    if (400..<409).contains(rejection.status) { firstCreate = nil }
                }
                stoppedOnError = true
                state = .failed(error.localizedDescription)
                return false
            }
        }
        writer = task
        return await task.value
    }

    func discardPending() async {
        desired = nil
        debounce?.cancel()
        if let writer { _ = await writer.value }
    }

    static func requestTermination(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard let beforeQuit, readyToQuit?() != true else { return .terminateNow }
        Task { @MainActor in app.reply(toApplicationShouldTerminate: await beforeQuit()) }
        return .terminateLater
    }
}
