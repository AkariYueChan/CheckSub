import XCTest
import AppKit

/// Mac regression paths on a separate ledger (Debug builds read `-CheckSubUITest <UUID>` and open
/// Application Support/CheckSub/<UUID>; the user's ledger is never opened).
final class MacRegressionTests: XCTestCase {
    private let ledgerID = UUID().uuidString
    private let subscriptionName = "回归测试订阅"

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(theme: String, preferredLanguage: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        // 测试账本的主题偏好存放在独立 suite，读不到启动参数；这里用系统外观让 App 以浅色或深色启动。
        app.launchArguments = ["-CheckSubUITest", ledgerID, "-AppleInterfaceStyle", theme == "dark" ? "Dark" : "Light"]
        app.launchArguments += ["-AppleLanguages", "(\(preferredLanguage))"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["overview.total"].waitForExistence(timeout: 30), "账本未打开")
        return app
    }

    private func resize(_ window: XCUIElement, to size: CGSize) {
        let old = window.frame
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
            .withOffset(CGVector(dx: -3, dy: -3))
        corner.click(forDuration: 0.2, thenDragTo: corner.withOffset(
            CGVector(dx: size.width - old.width, dy: size.height - old.height)))
        XCTAssertEqual(window.frame.width, size.width, accuracy: 4)
        XCTAssertEqual(window.frame.height, size.height, accuracy: 4)
    }

    private func attach(_ app: XCUIApplication, _ title: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = title
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func waitForLabel(_ element: XCUIElement, _ text: String, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text), object: element)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func replaceText(_ field: XCUIElement, _ text: String) {
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(text)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, towardsBottom: Bool) {
        guard !element.isHittable else { return }
        let scroll = app.scrollViews.firstMatch
        let bar = scroll.scrollBars.firstMatch
        if bar.exists {
            let from = CGVector(dx: 0.5, dy: towardsBottom ? 0.12 : 0.88)
            let to = CGVector(dx: 0.5, dy: towardsBottom ? 0.98 : 0.02)
            bar.coordinate(withNormalizedOffset: from)
                .click(forDuration: 0.2, thenDragTo: bar.coordinate(withNormalizedOffset: to))
        } else {
            scroll.scroll(byDeltaX: 0, deltaY: towardsBottom ? -1100 : 1100)
        }
    }

    private func showDemo(_ app: XCUIApplication) {
        let demo = app.buttons["overview.sample.open"].firstMatch
        XCTAssertTrue(demo.waitForExistence(timeout: 10))
        reveal(demo, in: app, towardsBottom: true)
        demo.click()
    }

    private func waitForInputIndicator(_ app: XCUIApplication) {
        let indicator = app.dialogs.containing(.button, identifier: "InputSource").firstMatch
        if indicator.exists { XCTAssertTrue(indicator.waitForNonExistence(timeout: 8)) }
    }

    func testCalendarEmptyMonthAndApplePayOptionalCard() {
        let app = launch(theme: "dark")
        func item(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        let calendar = item("overview.calendar.add")
        if !calendar.isHittable {
            let scroll = app.scrollViews.containing(.button, identifier: "overview.calendar.add").firstMatch
            let bar = scroll.scrollBars.firstMatch
            if bar.exists {
                bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.10))
                    .click(forDuration: 0.2, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.36)))
            } else {
                app.typeKey(.pageDown, modifierFlags: [])
            }
        }
        XCTAssertTrue(calendar.isHittable, app.windows.firstMatch.debugDescription)
        calendar.click()
        let receipt = item("overview.calendar.result")
        XCTAssertTrue(waitForLabel(receipt, "No subscription events"))
        chooseLanguage("zh-Hans", in: app)
        XCTAssertTrue(waitForLabel(receipt, "没有需要添加的订阅日程"))
        chooseLanguage("en", in: app)
        XCTAssertTrue(waitForLabel(receipt, "No subscription events"))
        app.typeKey("p", modifierFlags: [.command, .option])
        item("payment.empty.add").click()
        item("payment.kind.apple_pay").click()
        item("payment.form.save").click()
        let row = app.windows["main"].buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "payment.row.")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
        XCTAssertEqual(item("payment.network").value as? String ?? "", "")
        item("payment.network.VISA").click()
        let tail = item("payment.last4")
        if !tail.isHittable {
            let bar = app.scrollViews.containing(.textField, identifier: "payment.last4").firstMatch.scrollBars.firstMatch
            if bar.exists {
                bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
                    .click(forDuration: 0.2, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
            } else {
                app.typeKey(.pageDown, modifierFlags: [])
            }
        }
        replaceText(tail, "1234")
        item("payment.form.save").click()
        XCTAssertTrue(item("payment.form.save").waitForNonExistence(timeout: 5))
        row.click()
        XCTAssertEqual(item("payment.network").value as? String, "VISA")
        XCTAssertEqual(item("payment.last4").value as? String, "1234")
    }

    func testEnglishCurrencyMenuUsesLedgerNames() {
        let app = launch(theme: "light")
        let selectors = app.menuButtons.matching(NSPredicate(format: "value == %@", "CNY"))
        XCTAssertTrue(selectors.firstMatch.waitForExistence(timeout: 8))
        guard let selector = selectors.allElementsBoundByIndex.first(where: { $0.isHittable }) else {
            XCTFail("The display currency menu must be reachable")
            return
        }
        selector.click()
        let pataca = app.menuItems.matching(NSPredicate(format: "title == %@", "MOP · Macanese pataca")).firstMatch
        XCTAssertTrue(pataca.waitForExistence(timeout: 5))
        XCTAssertTrue(app.menuItems.matching(NSPredicate(format: "title == %@", "TWD · New Taiwan dollar")).firstMatch.exists)
        pataca.click()
        XCTAssertTrue(waitForLabel(app.descendants(matching: .any)["overview.total"].firstMatch, "MOP"))
    }

    func testSelectedSampleCategorySurvivesLanguageSwitch() {
        let app = launch(theme: "light")
        showDemo(app)
        app.buttons["bottom.all"].click()
        let category = app.descendants(matching: .any)["filter.category"].firstMatch
        XCTAssertTrue(category.waitForExistence(timeout: 6))
        reveal(category, in: app, towardsBottom: false)
        category.click()
        app.menuItems["Music"].click()
        XCTAssertTrue(waitForLabel(category, "Music"))
        chooseLanguage("zh-Hans", in: app)
        XCTAssertTrue(waitForLabel(category, "音乐"))
        XCTAssertFalse(app.descendants(matching: .any)["all.empty"].exists)
    }

    func testSystemChineseNavigation() {
        let app = launch(theme: "light", preferredLanguage: "zh-Hans")
        let monthLabel = app.buttons["overview.month"].firstMatch.label
        XCTAssertTrue(monthLabel.contains("月"), monthLabel)
        let menu = app.menuBarItems["账本"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        menu.click()
        XCTAssertTrue(app.menuItems["全部"].firstMatch.exists)
        XCTAssertTrue(app.menuItems["下个月"].firstMatch.exists)
        app.typeKey(.escape, modifierFlags: [])
        let add = app.buttons["bottom.add"].firstMatch
        XCTAssertEqual(add.label, "新增订阅")
        XCTAssertTrue(add.isHittable)
        add.click()
        XCTAssertTrue(app.textFields["subscription.name"].firstMatch.waitForExistence(timeout: 8))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.textFields["subscription.name"].firstMatch.waitForNonExistence(timeout: 8))
    }

    @discardableResult
    private func chooseLanguage(_ code: String, in app: XCUIApplication) -> XCUIElement {
        app.typeKey(",", modifierFlags: .command)
        let option = app.descendants(matching: .any)["settings.language." + code].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 8), "Language settings should be accessible with Command-comma")
        let window = app.windows.containing(.any, identifier: "settings.language." + code).firstMatch
        XCTAssertTrue(option.isHittable)
        option.click()
        let capture = XCTAttachment(screenshot: window.screenshot())
        capture.name = "settings-" + code
        capture.lifetime = .keepAlways
        add(capture)
        window.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(window.waitForNonExistence(timeout: 6))
        return app.windows["main"].firstMatch
    }

    func testLanguageOverridePersistsAndSystemResumes() {
        var app = launch(theme: "light", preferredLanguage: "zh-Hans")
        let addButton = { app.buttons["bottom.add"].firstMatch }
        XCTAssertTrue(waitForLabel(addButton(), "新增订阅"))
        chooseLanguage("en", in: app)
        XCTAssertTrue(waitForLabel(addButton(), "Add Subscription"))
        XCTAssertTrue(waitForLabel(app.descendants(matching: .any)["overview.share.empty"].firstMatch, "No category data"))
        app.terminate()
        app = launch(theme: "dark", preferredLanguage: "zh-Hans")
        XCTAssertTrue(waitForLabel(addButton(), "Add Subscription"))
        chooseLanguage("system", in: app)
        XCTAssertTrue(waitForLabel(addButton(), "新增订阅"))
        XCTAssertTrue(waitForLabel(app.descendants(matching: .any)["overview.share.empty"].firstMatch, "暂无占比"))
        app.terminate()
        app = launch(theme: "light", preferredLanguage: "en")
        XCTAssertTrue(waitForLabel(addButton(), "Add Subscription"))
    }

    func testCurrencyNamesSwitchWhileTheLedgerKeepsItsCurrency() throws {
        let app = launch(theme: "dark", preferredLanguage: "zh-Hans")
        func currencyMenu(_ code: String) throws -> XCUIElement {
            let candidates = app.menuButtons.matching(NSPredicate(format: "value == %@", code))
            return try XCTUnwrap(candidates.allElementsBoundByIndex.first { $0.isHittable })
        }
        try currencyMenu("CNY").click()
        let chinese = app.menuItems["MOP · 澳门币"].firstMatch
        XCTAssertTrue(chinese.waitForExistence(timeout: 5))
        XCTAssertTrue(app.menuItems["TWD · 新台币"].firstMatch.exists)
        chinese.click()
        let total = app.descendants(matching: .any)["overview.total"].firstMatch
        XCTAssertTrue(waitForLabel(total, "MOP"))
        chooseLanguage("en", in: app)
        XCTAssertTrue(waitForLabel(total, "MOP"))
        try currencyMenu("MOP").click()
        XCTAssertTrue(app.menuItems["MOP · Macanese pataca"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.menuItems["TWD · New Taiwan dollar"].firstMatch.exists)
        app.typeKey(.escape, modifierFlags: [])
    }

    private func assertInSheet(_ element: XCUIElement, sheet: XCUIElement) {
        XCTAssertTrue(element.exists)
        XCTAssertGreaterThanOrEqual(element.frame.minX, sheet.frame.minX - 1)
        XCTAssertLessThanOrEqual(element.frame.maxX, sheet.frame.maxX + 1)
    }

    func testWidgetSetupAndPendingExportFollowTheLanguage() {
        let app = launch(theme: "dark")
        let window = app.windows["main"].firstMatch
        resize(window, to: CGSize(width: 560, height: 470))
        app.menuBarItems["Ledger"].click()
        app.menuItems["Desktop Widget…"].click()
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.buttons["Turn On Local Widget"].waitForExistence(timeout: 6))
        chooseLanguage("zh-Hans", in: app)
        let enable = sheet.buttons["开启本地小组件"]
        XCTAssertTrue(enable.waitForExistence(timeout: 6))
        assertInSheet(enable, sheet: sheet)
        let image = XCTAttachment(screenshot: sheet.screenshot())
        image.name = "widget-setup-zh-Hans"
        image.lifetime = .keepAlways
        add(image)
        sheet.buttons["完成"].click()
        app.buttons["bottom.all"].click()
        app.buttons["transfer.export"].click()
        let save = app.buttons["transfer.save"].firstMatch
        XCTAssertTrue(waitForLabel(save, "保存"))
        chooseLanguage("en", in: app)
        XCTAssertTrue(waitForLabel(save, "Save"))
        let done = app.buttons["transfer.done"].firstMatch
        assertInSheet(done, sheet: window)
        XCTAssertTrue(done.isHittable)
        done.click()
        XCTAssertTrue(save.waitForNonExistence(timeout: 6))
    }

    func testOpenSubscriptionSheetSurvivesLanguageSwitch() {
        let app = launch(theme: "dark")
        let theme = app.buttons["toolbar.theme"].firstMatch
        if theme.value as? String != "Dark" { theme.click() }
        XCTAssertTrue(waitForLabel(theme, "Dark"))
        resize(app.windows["main"].firstMatch, to: CGSize(width: 560, height: 470))
        app.buttons["bottom.add"].click()
        let name = app.textFields["subscription.name"].firstMatch
        let amount = app.textFields["subscription.amount"].firstMatch
        let draft = "测试 · Annual Research Library"
        replaceText(name, draft)
        for (language, done) in [("zh-Hans", "完成"), ("en", "Done")] {
            chooseLanguage(language, in: app)
            let sheet = app.sheets.containing(.textField, identifier: "subscription.name").firstMatch
            let close = sheet.buttons["subscription.done"].firstMatch
            XCTAssertTrue(waitForLabel(close, done))
            XCTAssertEqual(name.value as? String, draft)
            for field in [name, amount, close] { assertInSheet(field, sheet: sheet) }
            let image = XCTAttachment(screenshot: sheet.screenshot())
            image.name = "open-subscription-" + language
            image.lifetime = .keepAlways
            add(image)
        }
        replaceText(amount, "19.95")
        XCTAssertTrue(waitForLabel(app.descendants(matching: .any)["subscription.autosave"].firstMatch, "Autosaved"))
        app.buttons["subscription.done"].firstMatch.click()
        app.buttons["bottom.all"].firstMatch.click()
        let edit = app.buttons["Edit " + draft].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        reveal(edit, in: app, towardsBottom: true)
        edit.click()
        chooseLanguage("zh-Hans", in: app)
        XCTAssertEqual(name.value as? String, draft)
        XCTAssertEqual(amount.value as? String, "19.95")
        let done = app.buttons["subscription.done"].firstMatch
        XCTAssertTrue(waitForLabel(done, "完成"))
        done.click()
        XCTAssertTrue(name.waitForNonExistence(timeout: 6))
    }

    func testOpenPaymentSheetSurvivesLanguageSwitch() {
        let app = launch(theme: "light", preferredLanguage: "zh-Hans")
        let theme = app.buttons["toolbar.theme"].firstMatch
        if theme.value as? String != "浅色" { theme.click() }
        XCTAssertTrue(waitForLabel(theme, "浅色"))
        resize(app.windows["main"].firstMatch, to: CGSize(width: 560, height: 470))
        app.typeKey("p", modifierFlags: [.command, .option])
        app.buttons["payment.empty.add"].firstMatch.click()
        let label = app.textFields["payment.label"].firstMatch
        replaceText(label, "差旅 Travel")
        for (language, saveTitle) in [("en", "Save"), ("zh-Hans", "保存")] {
            chooseLanguage(language, in: app)
            let sheets = app.sheets.containing(.any, identifier: "payment.form.save")
            let sheet = sheets.element(boundBy: max(sheets.count - 1, 0))
            let save = sheet.buttons["payment.form.save"].firstMatch
            XCTAssertTrue(waitForLabel(save, saveTitle))
            XCTAssertEqual(label.value as? String, "差旅 Travel")
            for kind in ["bank_card", "wechat_pay", "apple_pay", "gift_card", "paypal", "alipay"] {
                assertInSheet(sheet.buttons["payment.kind." + kind].firstMatch, sheet: sheet)
            }
            let image = XCTAttachment(screenshot: sheet.screenshot())
            image.name = "open-payment-" + language
            image.lifetime = .keepAlways
            add(image)
        }
        let save = app.buttons["payment.form.save"].firstMatch
        save.click()
        let error = app.descendants(matching: .any)["payment.error.network"].firstMatch
        XCTAssertTrue(waitForLabel(error, "卡组织"))
        chooseLanguage("en", in: app)
        XCTAssertTrue(waitForLabel(error, "card network"))
        app.buttons["payment.network.VISA"].firstMatch.click()
        app.buttons["payment.form.save"].firstMatch.click()
        XCTAssertTrue(app.buttons["payment.form.save"].firstMatch.waitForNonExistence(timeout: 6))
    }

    func testLongEnglishSubscriptionKeepsCardActionsReachableInNarrowWindow() {
        let app = launch(theme: "dark")
        let window = app.windows["main"].firstMatch
        let name = "Professional Photography and Illustration Archive — Extended Annual Membership"
        resize(window, to: CGSize(width: 560, height: 440))
        app.buttons["bottom.add"].click()
        let editor = app.sheets.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 6))
        if let screen = NSScreen.main {
            let bottom = screen.frame.maxY - screen.visibleFrame.minY
            XCTAssertLessThanOrEqual(editor.frame.maxY, bottom + 2)
        }
        XCTAssertTrue(app.buttons["subscription.done"].firstMatch.isHittable)
        replaceText(app.textFields["subscription.name"].firstMatch, name)
        replaceText(app.textFields["subscription.amount"].firstMatch, "19.95")
        XCTAssertTrue(waitForLabel(app.descendants(matching: .any)["subscription.autosave"].firstMatch, "Autosaved"))
        app.buttons["subscription.done"].firstMatch.click()
        app.buttons["bottom.all"].click()

        let edit = app.buttons["Edit " + name].firstMatch
        let delete = app.buttons["Delete " + name].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        reveal(edit, in: app, towardsBottom: true)
        for action in [edit, delete] {
            XCTAssertTrue(action.isHittable)
            XCTAssertGreaterThanOrEqual(action.frame.minX, window.frame.minX)
            XCTAssertLessThanOrEqual(action.frame.maxX, window.frame.maxX)
        }
        XCTAssertFalse(edit.frame.intersects(delete.frame))
        edit.click()
        XCTAssertEqual(app.textFields["subscription.name"].firstMatch.value as? String, name)
    }

    func testManualRateRefreshShowsAnOutcomeAndAllowsRetry() {
        let app = launch(theme: "dark")
        let button = app.buttons["overview.fx.refresh"].firstMatch
        let result = app.staticTexts["overview.fx.result"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 45))

        for _ in 0..<2 {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: button)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed)
            XCTAssertTrue(button.isHittable)
            button.click()
            XCTAssertTrue(result.waitForExistence(timeout: 45))
            let message = (result.value as? String) ?? result.label
            XCTAssertTrue(message.localizedCaseInsensitiveContains("checked") || message.localizedCaseInsensitiveContains("refresh"), message)
            XCTAssertTrue(button.isEnabled)
            let receipt = XCTAttachment(string: message)
            receipt.name = "手动刷新结果"
            receipt.lifetime = .keepAlways
            add(receipt)
        }
    }

    func testThemeSwitchAcrossBothToolbars() {
        let app = launch(theme: "light")
        let theme = app.buttons["toolbar.theme"].firstMatch
        func checkAndCapture(_ value: String, _ name: String) {
            XCTAssertTrue(waitForLabel(theme, value))
            XCTAssertEqual(theme.label, "Toggle Light/Dark Theme")
            let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
            XCTAssertTrue(app.buttons["bottom.add"].isHittable)
        }
        // Begin in a known appearance even when the host uses a different system theme.
        if theme.value as? String != "Dark" { theme.click() }
        checkAndCapture("Dark", "toolbar-dark-overview")
        let payment = app.buttons["Payment Methods"].firstMatch
        theme.hover()
        let normal = payment.screenshot()
        payment.hover()
        let hovered = payment.screenshot()
        XCTAssertNotEqual(normal.pngRepresentation, hovered.pngRepresentation, "付款方式悬停时应有可见反馈")
        payment.click()
        XCTAssertTrue(app.buttons["payment.done"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.buttons["payment.done"].waitForNonExistence(timeout: 5))
        app.buttons["bottom.all"].click()
        checkAndCapture("Dark", "toolbar-dark-all")
        theme.click()
        checkAndCapture("Light", "toolbar-light-all")
        app.typeKey("1", modifierFlags: .command)
        checkAndCapture("Light", "toolbar-light-overview")
        theme.click()
        app.terminate()
        let reopened = launch(theme: "light")
        XCTAssertTrue(waitForLabel(reopened.buttons["toolbar.theme"].firstMatch, "Dark"))
    }

    func testDemoSearchDoesNotHideLocalLedgerAndShortcutsRespectTheSheet() {
        let app = launch(theme: "light")
        let month = app.buttons["overview.month"]
        let initial = month.label
        showDemo(app)
        app.buttons["bottom.all"].click()
        let search = app.textFields["all.search"]
        replaceText(search, "nonexistent-example-name")
        XCTAssertTrue(app.descendants(matching: .any)["all.clearNarrowing"].waitForExistence(timeout: 5))
        app.typeKey("]", modifierFlags: .command)
        app.buttons["sample.exit"].firstMatch.click()
        XCTAssertEqual(search.value as? String, "")
        app.buttons["bottom.overview"].click()
        XCTAssertEqual(month.label, initial)
        app.buttons["bottom.add"].click()
        XCTAssertTrue(app.descendants(matching: .any)["subscription.name"].waitForExistence(timeout: 5))
        app.typeKey("2", modifierFlags: .command)
        app.typeKey("]", modifierFlags: .command)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        XCTAssertEqual(month.label, initial)
    }

    func testExpirySelectionCancellationAndPersistence() {
        let app = launch(theme: "dark")
        func item(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        let choose = item("subscription.end.choose")
        let selected = item("subscription.end")
        let confirm = item("subscription.end.confirm")
        let done = item("subscription.done")
        let edit = app.buttons["Edit 到期测试"].firstMatch
        app.buttons["bottom.add"].click()
        replaceText(item("subscription.name"), "到期测试")
        replaceText(item("subscription.amount"), "12")
        XCTAssertTrue(waitForLabel(item("subscription.autosave"), "Autosaved"))
        waitForInputIndicator(app)
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.click()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        let panel = app.popovers.firstMatch
        let calendarShot = XCTAttachment(screenshot: panel.screenshot())
        calendarShot.name = "expiry-calendar"
        calendarShot.lifetime = .keepAlways
        add(calendarShot)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(choose.exists, "取消选择应保留未设到期日")
        choose.click()
        // AppKit exposes the graphical calendar as one AXDatePicker. Browse next month,
        // then choose an interior day. Browsing alone must leave the popover open.
        let calendar = item("subscription.end.calendar")
        calendar.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.08)).click()
        XCTAssertTrue(confirm.isHittable)
        calendar.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.57)).click()
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        let savedDate = selected.value as? String
        XCTAssertFalse((savedDate ?? "").isEmpty)
        XCTAssertTrue(waitForLabel(item("subscription.autosave"), "Autosaved"))
        done.click()
        app.buttons["bottom.all"].click()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        reveal(edit, in: app, towardsBottom: true)
        edit.click()
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        XCTAssertEqual(selected.value as? String, savedDate)
        item("subscription.end.clear").click()
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForLabel(item("subscription.autosave"), "Autosaved"))
        done.click()
        edit.click()
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        let paid = app.radioButtons["Prepaid"].firstMatch
        paid.click()
        choose.click()
        item("subscription.end.cancel").click()
        XCTAssertTrue(choose.exists)
        choose.click()
        confirm.click()
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        XCTAssertFalse(item("subscription.end.clear").exists, "一次付清需要到期日")
        XCTAssertTrue(waitForLabel(item("subscription.autosave"), "Autosaved"))
        let editorShot = XCTAttachment(screenshot: app.sheets.firstMatch.screenshot())
        editorShot.name = "expiry-prepaid"
        editorShot.lifetime = .keepAlways
        add(editorShot)
        done.click()
    }

    func testDraftExplainsMissingAmountAndDeletedPayment() {
        let app = launch(theme: "light")
        func item(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        app.buttons["bottom.add"].click()
        let name = item("subscription.name")
        replaceText(name, "Draft")
        item("subscription.done").click()
        let reason = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", "hasn’t been saved", "hasn’t been saved")).firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(reason.waitForNonExistence(timeout: 5))
        let newPayment = item("subscription.payment.new")
        if !newPayment.isHittable {
            let bar = app.sheets.firstMatch.scrollViews.firstMatch.scrollBars.firstMatch
            let thumb = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
            thumb.click(forDuration: 0.2, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.46)))
        }
        newPayment.click()
        item("payment.kind.paypal").click()
        item("payment.form.save").click()
        XCTAssertTrue(item("payment.form.save").waitForNonExistence(timeout: 5))
        item("subscription.payment.manage").click()
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "payment.row.")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.rightClick()
        let remove = app.menuItems["Delete Payment Method…"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.click()
        app.windows["main"].buttons["Delete"].firstMatch.click()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        item("payment.done").click()
        XCTAssertTrue(item("subscription.payment.notice").waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Draft")
        item("subscription.done").click()
        app.windows.descendants(matching: .button).matching(NSPredicate(format: "title == %@ OR label == %@ OR identifier == %@", "Discard Without Creating", "Discard Without Creating", "subscription.discard.confirm")).firstMatch.click()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
    }

    func testDemoPreservesWindowAndAllowsResizing() {
        let app = launch(theme: "light")
        let window = app.windows.firstMatch
        let demo = app.buttons["overview.sample.open"].firstMatch
        let exitDemo = app.buttons["sample.exit"].firstMatch

        func assertInsideWindow(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(element.frame.minX, window.frame.minX)
            XCTAssertLessThanOrEqual(element.frame.maxX, window.frame.maxX)
        }

        resize(window, to: CGSize(width: 800, height: 595))
        let before = window.frame
        showDemo(app)
        assertInsideWindow(exitDemo)
        XCTAssertEqual(window.frame, before)
        app.typeKey("]", modifierFlags: .command)
        assertInsideWindow(app.buttons["overview.month.current"].firstMatch)
        assertInsideWindow(app.buttons["Save Now"].firstMatch)
        app.buttons["overview.month"].click()
        app.buttons["month.choice.9"].click()
        assertInsideWindow(app.buttons["Payment Methods"].firstMatch)
        assertInsideWindow(app.buttons["Save Now"].firstMatch)
        app.typeKey("t", modifierFlags: .command)

        resize(window, to: CGSize(width: 610, height: 505))
        assertInsideWindow(app.buttons["overview.month"])
        assertInsideWindow(app.buttons["Payment Methods"].firstMatch)
        assertInsideWindow(exitDemo)
        let snapshot = XCTAttachment(screenshot: window.screenshot())
        snapshot.name = "compact-demo"
        snapshot.lifetime = .keepAlways
        add(snapshot)

        resize(window, to: CGSize(width: 560, height: 440))
        let overviewTab = app.buttons["bottom.overview"].firstMatch
        let allTab = app.buttons["bottom.all"].firstMatch
        let addButton = app.buttons["bottom.add"].firstMatch
        for control in [overviewTab, allTab, addButton] { assertInsideWindow(control) }
        XCTAssertLessThanOrEqual(overviewTab.frame.maxX, allTab.frame.minX + 1)
        XCTAssertLessThanOrEqual(allTab.frame.maxX, addButton.frame.minX + 1)
        let narrow = XCTAttachment(screenshot: window.screenshot())
        narrow.name = "english-overview-560"
        narrow.lifetime = .keepAlways
        add(narrow)
        app.typeKey("]", modifierFlags: .command)
        assertInsideWindow(app.buttons["overview.month.current"].firstMatch)
        app.typeKey("2", modifierFlags: .command)
        assertInsideWindow(app.descendants(matching: .any)["filter.category"])
        app.typeKey("1", modifierFlags: .command)
        assertInsideWindow(exitDemo)
        resize(window, to: CGSize(width: 1040, height: 650))
        assertInsideWindow(exitDemo)
        resize(window, to: CGSize(width: 720, height: 565))
        let beforeExit = window.frame
        exitDemo.click()
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        XCTAssertEqual(window.frame, beforeExit)
    }

    func testDemoMonthNavigationAndRestoredTotals() throws {
        let app = launch(theme: "light")
        showDemo(app)
        let exitDemo = app.buttons["sample.exit"].firstMatch
        XCTAssertTrue(exitDemo.waitForExistence(timeout: 10))
        let month = app.buttons["overview.month"]
        let total = app.descendants(matching: .any)["overview.total"]
        let yearMonth = month.label
        let currentTotal = total.label

        app.buttons["Next Month"].firstMatch.click()
        XCTAssertTrue(app.buttons["overview.month.current"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertNotEqual(month.label, yearMonth)
        app.typeKey("[", modifierFlags: .command)
        XCTAssertTrue(waitForLabel(month, yearMonth))
        XCTAssertEqual(total.label, currentTotal)

        month.click()
        let calendar = Calendar(identifier: .gregorian)
        let year = calendar.component(.year, from: Date())
        let target = calendar.component(.month, from: Date()) == 2 ? 3 : 2
        let choice = app.buttons["month.choice.\(target)"]
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.click()
        let name = target == 2 ? "February" : "March"
        XCTAssertTrue(waitForLabel(month, "\(name) \(year)"))
        app.buttons["overview.month.current"].firstMatch.click()
        XCTAssertTrue(waitForLabel(month, yearMonth))
        XCTAssertEqual(total.label, currentTotal)
        attach(app, "示例账本切换月份后")
        exitDemo.click()
        XCTAssertTrue(app.descendants(matching: .any)["overview.share.empty"].waitForExistence(timeout: 5))
    }

    func testLedgerNavigationCurrencyAutosaveAndFilters() {
        attachLedgerID()
        var app = launch(theme: "light")

        let tabs = app.descendants(matching: .any)["bottom.tabs"]
        XCTAssertTrue(tabs.exists)
        XCTAssertTrue(tabs.descendants(matching: .any)["Overview"].exists, "导航缺少「纵览」文字")
        XCTAssertTrue(tabs.descendants(matching: .any)["bottom.all"].exists, "导航缺少「全部」文字")
        XCTAssertTrue(app.descendants(matching: .any)["overview.share.empty"].exists, "新账本应显示暂无支出占比")
        attach(app, "纵览 · 浅色")

        let currency = app.descendants(matching: .any)["overview.currency"].firstMatch
        XCTAssertTrue(currency.exists)
        currency.click()
        let usd = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", "USD")).firstMatch
        XCTAssertTrue(usd.waitForExistence(timeout: 5), "币种菜单没有直接列出币种")
        let options = app.menuItems.matching(NSPredicate(format: "title CONTAINS %@", " · "))
        XCTAssertGreaterThan(options.count, 3)
        for index in 0..<options.count {
            XCTAssertEqual(options.element(boundBy: index).menus.count, 0, "币种菜单出现子菜单")
        }
        attach(app, "币种菜单")
        app.typeKey(.escape, modifierFlags: [])

        app.descendants(matching: .any)["bottom.add"].firstMatch.click()
        let nameField = app.descendants(matching: .any)["subscription.name"].firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        replaceText(nameField, subscriptionName)
        replaceText(app.descendants(matching: .any)["subscription.amount"].firstMatch, "12")
        let status = app.descendants(matching: .any)["subscription.autosave"].firstMatch
        XCTAssertTrue(waitForLabel(status, "Autosaved"), "新订阅未自动保存")
        attach(app, "已自动保存 · 新增")
        waitForInputIndicator(app)

        replaceText(app.descendants(matching: .any)["subscription.amount"].firstMatch, "15")
        XCTAssertTrue(waitForLabel(status, "Autosaved"), "修改金额后未自动保存")
        attach(app, "已自动保存 · 修改金额")
        XCTAssertTrue(app.descendants(matching: .any)["subscription.done"].exists)
        app.terminate()

        app = launch(theme: "dark")
        let singleShare = app.descendants(matching: .any)["overview.share.row.0"].firstMatch
        XCTAssertTrue(singleShare.waitForExistence(timeout: 5), "单分类占比应直接显示在图下方")
        XCTAssertTrue(singleShare.label.contains("100") && singleShare.label.contains("15"), singleShare.debugDescription)
        app.buttons["bottom.all"].firstMatch.click()
        // SwiftUI 会把卡片文字合并进一个 AX 元素，所以不用 staticTexts；用卡片按钮（AX 描述「删除 名称」「编辑 名称」）定位订阅。
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", subscriptionName)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "未点「完成」的订阅在重启后丢失")
        attach(app, "全部 · 深色")

        // 打开编辑器，核对重启后读回的金额是 15，再关闭表单。
        let editButton = app.buttons["Edit " + subscriptionName].firstMatch
        XCTAssertTrue(editButton.waitForExistence(timeout: 5))
        reveal(editButton, in: app, towardsBottom: true)
        editButton.click()
        let amountField = app.descendants(matching: .any)["subscription.amount"].firstMatch
        XCTAssertTrue(amountField.waitForExistence(timeout: 10), "编辑器没有打开")
        let amountText = ((amountField.value as? String) ?? "").replacingOccurrences(of: ",", with: "")
        XCTAssertEqual(Double(amountText), 15, "修改后的金额未保存，读到的是 " + amountText)
        app.descendants(matching: .any)["subscription.done"].firstMatch.click()
        XCTAssertTrue(amountField.waitForNonExistence(timeout: 10), "点「完成」后编辑器没有关闭")

        let category = app.descendants(matching: .any)["filter.category"].firstMatch
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        reveal(category, in: app, towardsBottom: false)
        category.click()
        app.menuItems["Uncategorized"].firstMatch.click()
        XCTAssertTrue(app.descendants(matching: .any)["filter.clear"].waitForExistence(timeout: 5), "筛选条件未生效")
        XCTAssertTrue(row.exists, "未分类筛选没有显示新订阅")
        attach(app, "全部 · 深色 · 有筛选")
        app.terminate()
    }

    /// Homelable 的 SVG 含反方向路径。覆盖正常选取流程，防止图标库渲染时意外退出。
    func testPickSVGAndSearchByChineseName() throws {
        let app = launch(theme: "light")
        func control(_ id: String) -> XCUIElement {
            app.descendants(matching: .any)[id].firstMatch
        }
        app.descendants(matching: .any)["bottom.add"].firstMatch.click()
        for (query, key) in [("Homelable", "homelable"), ("深度求索", "deepseek")] {
            let picker = control("subscription.logo.pick")
            XCTAssertTrue(picker.waitForExistence(timeout: 8))
            picker.click()
            let search = control("brand.search")
            XCTAssertTrue(search.waitForExistence(timeout: 8))
            replaceText(search, query)
            let result = control("brand." + key)
            XCTAssertTrue(result.waitForExistence(timeout: 10))
            waitForInputIndicator(app)
            if key == "deepseek" {
                chooseLanguage("zh-Hans", in: app)
                XCTAssertEqual(search.value as? String, query)
                let clear = app.buttons["清空搜索"].firstMatch
                XCTAssertTrue(clear.waitForExistence(timeout: 6))
                let pickerSheet = app.sheets.containing(.textField, identifier: "brand.search").allElementsBoundByIndex.last
                let sheet = try XCTUnwrap(pickerSheet)
                for control in [search, clear, result] { assertInSheet(control, sheet: sheet) }
                let image = XCTAttachment(screenshot: sheet.screenshot())
                image.name = "open-icon-picker-zh-Hans"
                image.lifetime = .keepAlways
                add(image)
            }
            result.click()
            XCTAssertTrue(search.waitForNonExistence(timeout: 6))
            XCTAssertTrue(control("subscription.logo.reset").waitForExistence(timeout: 6))
        }
        app.terminate()
    }

    func testPaymentDialogFeedbackAndCancelledEditsInDarkMode() {
        let app = launch(theme: "dark")
        resize(app.windows["main"].firstMatch, to: CGSize(width: 560, height: 440))
        let theme = app.buttons["toolbar.theme"].firstMatch
        if theme.value as? String != "Dark" { theme.click() }
        XCTAssertTrue(waitForLabel(theme, "Dark"))
        func item(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

        app.buttons["Payment Methods"].firstMatch.click()
        item("payment.empty.add").click()
        let save = item("payment.form.save")
        let visa = item("payment.network.VISA")
        save.hover()
        let normal = visa.screenshot()
        visa.hover()
        XCTAssertNotEqual(normal.pngRepresentation, visa.screenshot().pngRepresentation)
        save.click()
        XCTAssertTrue(item("payment.error.network").waitForExistence(timeout: 5))
        XCTAssertTrue(waitForLabel(item("payment.validation"), "1 field"))
        XCTAssertFalse(item("payment.error.retry").exists)
        visa.click()
        XCTAssertEqual(item("payment.network").value as? String, "VISA")
        XCTAssertTrue(item("payment.error.network").waitForNonExistence(timeout: 5))
        XCTAssertFalse(item("payment.validation").exists)
        save.click()

        let row = app.windows["main"].buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "payment.row.")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
        let jcb = item("payment.network.JCB")
        jcb.click()
        XCTAssertEqual(item("payment.network").value as? String, "JCB")
        item("payment.form.cancel").click()
        XCTAssertTrue(jcb.waitForNonExistence(timeout: 5))
        row.click()
        XCTAssertEqual(item("payment.network").value as? String, "VISA")
    }

    private func attachLedgerID() {
        let note = XCTAttachment(string: ledgerID)
        note.name = "测试账本 UUID"
        note.lifetime = .keepAlways
        add(note)
    }
}
