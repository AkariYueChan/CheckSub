# CheckSub for Mac

**English** · [简体中文](README.zh-CN.md)

CheckSub is a local subscription ledger for macOS. See what is due each month, which card or wallet will be charged, and what it all costs in one display currency. The same Mac app includes English and Simplified Chinese.

**Version 1.3.1 · Build 16 · Apple Silicon · macOS 26 or later**

[Download the drag-to-install DMG](https://github.com/AkariYueChan/CheckSub/releases/download/v1.3.1/CheckSub-1.3.1-macOS-arm64.dmg) · [Download ZIP](https://github.com/AkariYueChan/CheckSub/releases/download/v1.3.1/CheckSub-1.3.1-macOS-arm64.zip) · [Try the interactive demo](https://akariyuechan.github.io/CheckSub/) · [Release notes](CHANGELOG.md)

**New in 1.3.1.** Desktop widgets now prepare entries for today and the next seven days, including across month boundaries. In-place updates allow macOS to refresh the widget in its existing position.

## Language · 界面语言

CheckSub starts in your preferred supported macOS language. Open **CheckSub → Settings…** (⌘,) and choose **Follow System**, **简体中文**, or **English**. This preference belongs to this Mac. Subscription names, categories, notes and payment details retain the text you entered.

## Install

Open the DMG, drag **CheckSub** onto **Applications**, eject the image, and launch the app from Applications. The ZIP contains the same app. This release is ad-hoc signed and has not been notarized with Apple Developer ID. To verify downloads, place the DMG, ZIP, and [SHA256SUMS](https://github.com/AkariYueChan/CheckSub/releases/download/v1.3.1/SHA256SUMS) in one directory and run:

```sh
shasum -a 256 -c SHA256SUMS
```

Upgrading from 1.1.0, 1.2.0, or 1.3.0 keeps the same application identifier and ledger format. If you still use 1.0.x and want the option to go back, export a SQL backup from your old version before upgrading.

## A month in CheckSub

The screenshots below show the native app running on a Mac with sample subscriptions.

![The English Overview shows planned charges, category shares, a calendar, and charge details](docs/images/demo-overview.png)

![All Subscriptions in dark mode, with English filters, payment methods, and subscription actions](docs/images/demo-subscriptions.png)

<details>
<summary>See the subscription and payment forms</summary>

![Adding Netflix at 68 CNY per month](docs/images/subscription.png)

![A custom 45-day coffee delivery with an end date](docs/images/demo-custom-cycle.png)

![A sample JCB payment method with the card ending in 2468](docs/images/payment.png)

</details>

Press **⌘N** to add a subscription. For recurring subscriptions, choose a monthly, quarterly, annual, or custom cycle such as every 45 days. Set the first charge date and an optional end date. For prepaid subscriptions, enter the payment date and end date. You can also add reminder dates, a category, an icon, and a payment method. The form saves automatically when the required fields are valid.

- **Monthly totals** reflect the dates charges fall due. A quarterly or annual charge appears in its scheduled month. A prepaid subscription can contribute its full price to the payment month or simply stay visible until it expires.
- **Payment methods** include bank cards, Apple Pay, Alipay, WeChat Pay, PayPal, and gift cards. Apple Pay can be saved on its own or with a funding card and its last four digits.
- **Display currency** converts charges into one total, rounding the final amount. The app supports currencies including USD, CNY, HKD, MOP, and TWD. Rate updates use the network. Cached rates remain available offline.
- **All Subscriptions** supports filtering by category, charge month or year, end date, and payment method. Search the icon catalog by English name or Chinese alias, or add your own icon.

## Add a month to Apple Calendar

In Overview, select a month and click **Add to Calendar** beside the calendar. On first use, grant full calendar access so CheckSub can find entries it has already added. Events go into your default writable calendar. You can change access in **System Settings → Privacy & Security → Calendars**.

CheckSub creates one all-day event per subscription per day, combining charges, expiration, and reminders that coincide. The event includes the subscription name, the type of event, and a link back to the month. Amounts, card digits, and notes stay in the ledger. Repeating the action skips matching events in the selected month. If you change a date in CheckSub or move an event to another month in Calendar, you can edit or remove the earlier event in Calendar.

## Backups and widgets

### SQL backups

Export SQL from All Subscriptions to keep a backup or share it through AirDrop. To import, choose a backup file and confirm the replacement. CheckSub validates the backup before replacing the local ledger. The app reads v1 and v2 backups and writes v2, including the calendar identifiers used across devices. Backups contain personal ledger details in plain text. A v1 backup edited in an older app before reimport may generate a different calendar identifier if a subscription name or first charge date changed.

### Desktop widgets

When upgrading, replace CheckSub in Applications in place, eject the DMG, then open the installed app. Moving the old app to the Trash first can break the link to its desktop widgets. Starting in 1.3.1, CheckSub renews its registration after an upgrade and requests fresh content. If a widget still shows an old date, choose **Ledger → Desktop Widget… → Sync Again**. If macOS already removed the widget, add it again from the widget gallery.

With ad-hoc signing, a new build can invalidate Downloads consent even when the switch still looks enabled. If this happens, quit CheckSub, run `tccutil reset SystemPolicyDownloadsFolder app.checksub.ledger` in Terminal, then open the installed app and allow Downloads access when macOS asks. This resets only that permission for CheckSub.

Medium and large desktop widgets show upcoming charges and expirations through the end of the month. The extension is included in `CheckSub.app/Contents/PlugIns/`. For this ad-hoc build, open **Ledger → Desktop Widget…**, click **Turn On Local Widget**, then add CheckSub from the macOS widget gallery. The snapshot in `~/Downloads/CheckSub Widget/upcoming-v1.json` contains subscription names and schedule rules. Disabling sharing clears the snapshot.

The app shares your manual language choice in a separate `interface-language.txt` file in the same folder. It contains only `en` or `zh-Hans`. Choosing the system setting removes that file. If the extension cannot read the preference, it follows the system language. macOS controls when a placed widget refreshes. Its gallery, standard system menus, file pickers, and permission prompts use the macOS language.

**If the widget is blank:** check the widget-sharing dialog in CheckSub and run the sync action again. This also recreates an accidentally deleted snapshot. If macOS shows a Downloads permission for CheckSub in **System Settings → Privacy & Security → Files & Folders**, enable it and retry. A successful write by the app does not guarantee that macOS permits the extension to read it. On affected Macs, the app calendar remains available.

For a team-signed build, configure the same registered App Group for both targets. Set `CHECKSUB_MAC_APP_GROUP` to that identifier, clear `CHECKSUB_MAC_ENTITLEMENTS_SUFFIX` to use the team entitlements, and select the corresponding signing identity and profiles. The two targets can then use the system-managed shared container. [Apple App Groups](https://developer.apple.com/documentation/xcode/configuring-app-groups)

## Build and test

Open `CheckSub.xcodeproj` in Xcode 26, choose **CheckSub Mac → My Mac**, and run. The native SwiftUI app bundles CPython, SQLite support, the logo catalog, and the SVG renderer.

```sh
python3 -B -m unittest discover -s Tests -p 'test_*.py'
xcodebuild test -project CheckSub.xcodeproj -scheme 'CheckSub Mac' \
  -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO \
  CHECKSUB_BUNDLE_BASE=app.checksub.ledger.publictest
```

The Python tests require Python 3.11 or later. Native UI tests use a separate temporary ledger and need a Mac desktop session with UI automation access. You can also run the scheduling and calendar checks independently:

```sh
xcrun swiftc -parse-as-library Shared/Upcoming.swift Tests/WidgetRules.swift \
  -o "$TMPDIR/checksub-widget-rules"
"$TMPDIR/checksub-widget-rules"
xcrun swiftc -parse-as-library Shared/Upcoming.swift Mac/MacCalendarExport.swift Tests/CalendarExportRules.swift \
  -o "$TMPDIR/checksub-calendar-rules"
"$TMPDIR/checksub-calendar-rules"
```

Run `python3 scripts/release.py` to build a Release app, verify its signatures and embedded catalog, and generate the DMG, ZIP, and checksums in `dist/`. Packaging uses Finder to set and verify the drag-to-install layout.

## Source and licenses

The native app lives in [Mac](Mac/) and [Native](Native/), the billing and storage code in [App](App/), and the widget in [Shared](Shared/) and [Widget](Widget/). CheckSub source and documentation use the [MIT License](LICENSE). Bundled dependencies and brand assets retain their original terms, including eight catalog entries marked noncommercial or no-derivatives. [Third-party notices](THIRD_PARTY_NOTICES.md)
