import SwiftUI
import WidgetKit

// "This month, from today" widget for iOS 26 and macOS 26: systemMedium (4×2) list and systemLarge (4×4)
// day-grouped list with counts. Reads only the snapshot written by the app through WidgetSnapshot (App Group,
// or on macOS the opted-in Downloads folder; the widget never creates or writes it);
// all date logic lives in Shared/Upcoming.swift.

#if !CHECKSUB_WIDGET_TESTS
@main
#endif
struct CheckSubWidgets: WidgetBundle {
    #if os(macOS) && !CHECKSUB_WIDGET_TESTS
    init() { _ = WidgetInstallationWatch.current }
    #endif
    var body: some Widget { UpcomingWidget() }
}

struct UpcomingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: UpcomingProvider()) { entry in
            UpcomingView(entry: entry)
        }
        .configurationDisplayName("Upcoming Subscriptions")
        .description("Subscriptions with charges due or expirations from today to the end of this month. Amounts are never shown.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

#if os(macOS)
/// WidgetKit can keep the read-only extension alive across a Finder replacement.
/// Retire only this process when its installed bundle moves away; the next request loads the new binary.
enum WidgetInstallationWatch {
    static let current: [DispatchSourceFileSystemObject] = {
        let bundle = Bundle.main
        guard bundle.bundleURL.pathExtension == "appex", let executable = bundle.executableURL else { return [] }
        let app = bundle.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard app.pathExtension == "app" else { return [] }
        return [app, executable].compactMap { watchReplacement(of: $0) { exit(EXIT_SUCCESS) } }
    }()

    static func watchReplacement(of url: URL, retired: @escaping () -> Void) -> DispatchSourceFileSystemObject? {
        let fd = open(url.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.rename, .delete, .revoke],
                                                               queue: .global(qos: .utility))
        source.setEventHandler {
            var original = stat(), installed = stat()
            if fstat(fd, &original) == 0 &&
                (stat(url.path, &installed) != 0 || original.st_ino != installed.st_ino || original.st_dev != installed.st_dev) {
                retired()
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        return source
    }
}
#endif

// MARK: - Timeline

struct UpcomingEntry: TimelineEntry {
    enum Source: Equatable { case live, sample }

    let date: Date
    let today: CivilDate
    /// nil = the app has not written a snapshot yet.
    let events: [UpcomingEvent]?
    let source: Source
    let language: LedgerLanguage
    var copy: WidgetText { WidgetText(language: language.resolved()) }
}

struct UpcomingProvider: TimelineProvider {
    var clock: () -> Date = Date.init
    var readRules: () -> [WidgetRule]? = { WidgetSnapshot.read() }
    var timeZone: TimeZone = .autoupdatingCurrent
    var readLanguage: () -> LedgerLanguage = { WidgetSnapshot.language() }

    func placeholder(in context: Context) -> UpcomingEntry { sample() }

    func getSnapshot(in context: Context, completion: @escaping (UpcomingEntry) -> Void) {
        completion(snapshot(preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UpcomingEntry>) -> Void) {
        completion(timeline(preview: context.isPreview))
    }

    func sample() -> UpcomingEntry { UpcomingSamples.entry(now: clock(), timeZone: timeZone, language: readLanguage()) }

    func snapshot(preview: Bool) -> UpcomingEntry {
        preview ? sample() : Self.live(at: clock(), rules: readRules(), timeZone: timeZone, language: readLanguage())
    }

    func timeline(preview: Bool) -> Timeline<UpcomingEntry> {
        if preview { return Timeline(entries: [sample()], policy: .never) }
        let now = clock()
        let rules = readRules()
        let language = readLanguage()
        guard let rules else {
            let missing = Self.live(at: now, rules: nil, timeZone: timeZone, language: language)
            return Timeline(entries: [missing], policy: .after(now.addingTimeInterval(30 * 60)))
        }
        // A delayed reload at month end must still have entries for the following days.
        let dates = Upcoming.entryDates(from: now, count: 7, timeZone: timeZone)
        let entries = dates.map { Self.live(at: $0, rules: rules, timeZone: timeZone, language: language) }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(24 * 3600)))
    }

    static func live(at date: Date, rules: [WidgetRule]?, timeZone: TimeZone = .current, language: LedgerLanguage = .system) -> UpcomingEntry {
        let today = CivilDate.today(now: date, timeZone: timeZone)
        return UpcomingEntry(date: date, today: today,
                             events: rules.map { Upcoming.events(for: $0, today: today) }, source: .live, language: language)
    }
}

/// Gallery and placeholder content only. Never written to or mixed with the App Group snapshot.
enum UpcomingSamples {
    static func entry(now: Date, timeZone: TimeZone = .current, language: LedgerLanguage = .system) -> UpcomingEntry {
        let today = CivilDate.today(now: now, timeZone: timeZone)
        let effective = language.resolved()
        return UpcomingEntry(date: now, today: today, events: events(today: today, language: effective),
                             source: .sample, language: language)
    }

    static func events(today: CivilDate, language: LedgerLanguage) -> [UpcomingEvent] {
        let rows: [(String, Int, Bool, Bool)] = [
            (language.text("Video Plus", "视频会员"), 0, true, false), (language.text("Cloud Storage 2TB", "云存储 2TB"), 1, true, false),
            (language.text("Dictionary App", "词典 App"), 4, true, false), (language.text("Music Family", "音乐家庭版"), 4, true, true), (language.text("Fitness Course Pack", "健身课程包"), 9, false, true),
            (language.text("News Digest", "新闻订阅"), 12, true, false), (language.text("Podcast Plus", "播客会员"), 12, true, false),
        ]
        let last = today.lastDayOfMonth
        return rows.enumerated().map { index, row in
            let date = min(today.adding(days: row.1) ?? today, last)
            return UpcomingEvent(subscriptionID: -(index + 1), name: row.0, date: date, renews: row.2, ends: row.3)
        }
    }
}

// MARK: - Type scale

/// iOS keeps the Home Screen text styles. macOS text styles are about 10 pt, too small for a desktop widget,
/// so Mac sizes are explicit and the lists carry more rows (ViewThatFits still drops rows that do not fit).
private enum Scale {
    #if os(macOS)
    static var title: Font { .system(size: 13, weight: .semibold) }
    static var name: Font { .system(size: 13) }
    /// Medium-widget row names: 13 pt medium, so the name outweighs the 11 pt status and day text.
    static var listName: Font { .system(size: 13, weight: .medium) }
    static var kind: Font { .system(size: 11, weight: .semibold) }
    static var meta: Font { .system(size: 11) }
    static var count: Font { .system(size: 11, weight: .medium) }
    static var stripValue: Font { .system(size: 16, weight: .semibold) }
    static func day(_ today: Bool) -> Font { .system(size: 12, weight: today ? .bold : .semibold) }
    static var dayHeading: Font { .system(size: 13, weight: .bold) }
    static var dayDate: Font { .system(size: 12, weight: .medium) }
    /// Leading column of a medium row: today/tomorrow word, otherwise weekday and day of month. It replaces the old
    /// relative-day column plus the trailing date column, so the name column gets that width back.
    static let leadWidth: CGFloat = 54
    static let rowPad: CGFloat = 2
    static let mediumSide: CGFloat = 16
    static let mediumTop: CGFloat = 10
    static let largeSide: CGFloat = 16
    static let largeTop: CGFloat = 12
    #else
    static var title: Font { .subheadline.weight(.semibold) }
    static var name: Font { .subheadline }
    static var listName: Font { .subheadline }
    static var kind: Font { .caption2.weight(.semibold) }
    static var meta: Font { .caption }
    static var count: Font { .caption.weight(.medium) }
    static var stripValue: Font { .headline }
    static func day(_ today: Bool) -> Font { .caption.weight(today ? .bold : .semibold) }
    static var dayHeading: Font { .caption.weight(.bold) }
    static var dayDate: Font { .caption }
    static let leadWidth: CGFloat = 54
    static let rowPad: CGFloat = 2
    static let mediumSide: CGFloat = 15
    static let mediumTop: CGFloat = 10
    static let largeSide: CGFloat = 16
    static let largeTop: CGFloat = 14
    #endif
}

// MARK: - Palette

struct Palette {
    let scheme: ColorScheme

    var accent: Color {
        scheme == .dark ? Color(red: 0.78, green: 0.78, blue: 1) : Color(red: 0.24, green: 0.23, blue: 0.65)
    }
    var expiry: Color {
        scheme == .dark ? Color(red: 1, green: 0.70, blue: 0.38) : Color(red: 0.70, green: 0.33, blue: 0)
    }
    var rowFill: Color {
        #if os(macOS)
        return scheme == .dark ? Color.white.opacity(0.09) : Color(red: 0.24, green: 0.23, blue: 0.65).opacity(0.07)
        #else
        return scheme == .dark ? Color.white.opacity(0.06) : Color(red: 0.24, green: 0.23, blue: 0.65).opacity(0.05)
        #endif
    }
    #if os(macOS)
    /// Mac event box fill: light is a little deeper than the widget background, dark is deeper than the background; single-colour uses a low-opacity neutral.
    func eventFill(fullColor: Bool) -> Color {
        if !fullColor { return Color.primary.opacity(scheme == .dark ? 0.10 : 0.07) }
        return scheme == .dark ? Color.black.opacity(0.34) : Color(red: 0.24, green: 0.23, blue: 0.65).opacity(0.09)
    }
    /// Hairline that keeps the box edge clear on dark backgrounds.
    func eventStroke(fullColor: Bool) -> Color {
        if !fullColor { return Color.primary.opacity(0.10) }
        return scheme == .dark ? Color.white.opacity(0.10) : Color(red: 0.24, green: 0.23, blue: 0.65).opacity(0.10)
    }
    #endif
    var background: LinearGradient {
        let colors = scheme == .dark
            ? [Color(red: 0.090, green: 0.106, blue: 0.161), Color(red: 0.051, green: 0.067, blue: 0.110)]
            : [Color.white, Color(red: 0.949, green: 0.957, blue: 0.980)]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }
}

#if os(macOS)
/// Full-width rounded box behind one event row. Drawn outside the row content, so spoken labels and privacy marks are unaffected.
private struct EventBox: ViewModifier {
    let palette: Palette
    let fullColor: Bool

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(palette.eventFill(fullColor: fullColor))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(palette.eventStroke(fullColor: fullColor), lineWidth: 0.5)
            }
    }
}
#endif

// MARK: - Views

struct UpcomingView: View {
    let entry: UpcomingEntry
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.widgetFamily) private var family

    var body: some View {
        UpcomingContent(entry: entry, family: family, fullColor: renderingMode == .fullColor)
            .widgetURL(WidgetSnapshot.allURL)
            .containerBackground(for: .widget) { Palette(scheme: scheme).background }
    }
}

struct UpcomingContent: View {
    let entry: UpcomingEntry
    private var copy: WidgetText { entry.copy }
    let family: WidgetFamily
    let fullColor: Bool
    var missingMessage: String?
    private var noticeText: String { missingMessage ?? entry.copy.notSynced() }
    @Environment(\.colorScheme) private var scheme
    private var palette: Palette { Palette(scheme: scheme) }

    // System margins are off (contentMarginsDisabled), so these are the only insets. Budget on a ~170 pt
    // medium widget: 20 inset + ~19 header + 4 gap + 4 x 26.3 rows + 3 x 1.5 gaps = ~153 pt.
    private let sideInset: CGFloat = Scale.mediumSide
    private let verticalInset: CGFloat = Scale.mediumTop

    var body: some View {
        Group {
            if family == .systemLarge {
                LargeUpcoming(entry: entry, palette: palette, fullColor: fullColor, missingMessage: noticeText)
            } else {
                content
            }
        }
            .padding(.horizontal, family == .systemLarge ? Scale.largeSide : sideInset)
            .padding(.vertical, family == .systemLarge ? Scale.largeTop : verticalInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(\.locale, entry.language.locale)
    }

    /// `trailing` is the total count, or the hidden count when rows overflow. Never takes a row of its own.
    private func header(trailing: String?, hidden: Int = 0) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            #if os(macOS)
            Text(copy.monthName(entry.today.month))
                .font(Scale.title)
                .minimumScaleFactor(0.75)
                .foregroundStyle(fullColor ? palette.accent : .primary)
                .widgetAccentable()
            Label(copy.chargeWord, systemImage: "arrow.triangle.2.circlepath")
                .labelStyle(KindLabelStyle())
                .font(Scale.kind)
                .foregroundStyle(fullColor ? palette.accent : .primary)
                .fixedSize()
            Label(copy.expiryWord, systemImage: "hourglass")
                .labelStyle(KindLabelStyle())
                .font(Scale.kind)
                .foregroundStyle(fullColor ? palette.expiry : .primary)
                .widgetAccentable()
                .fixedSize()
            #else
            Text(copy.title(month: entry.today.month))
                .font(Scale.title)
                .foregroundStyle(fullColor ? palette.accent : .primary)
                .widgetAccentable()
                .truncationMode(.tail)
            #endif
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(Scale.count)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(copy.spokenHeader(month: entry.today.month, events: entry.events, today: entry.today, hidden: hidden))
    }

    @ViewBuilder private var content: some View {
        switch entry.events {
        case nil:
            notice(symbol: "arrow.up.forward.app", text: noticeText)
        case let events? where events.isEmpty:
            notice(symbol: "checkmark.circle", text: copy.emptyText)
        case let events?:
            // Largest row count that fits (iOS default size: 4; the Mac list may start at 5).
            ViewThatFits(in: .vertical) {
                #if os(macOS)
                list(events, rows: 5)
                #endif
                list(events, rows: 4)
                list(events, rows: 3)
                list(events, rows: 2)
                list(events, rows: 1)
            }
        }
    }

    private func notice(symbol: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            header(trailing: nil)
            Notice(symbol: symbol, text: text)
        }
    }

    /// Header plus the first `rows` events; whatever is hidden is counted in the header, not on an extra line.
    private func list(_ events: [UpcomingEvent], rows: Int) -> some View {
        let shown = Array(events.prefix(rows))
        let hidden = events.count - shown.count
        return VStack(alignment: .leading, spacing: 4) {
            header(trailing: hidden > 0 ? copy.moreCount(hidden) : copy.itemCount(events.count), hidden: hidden)
            VStack(alignment: .leading, spacing: 1.5) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, event in
                    Row(event: event, today: entry.today, copy: copy, palette: palette, fullColor: fullColor,
                        sample: entry.source == .sample,
                        showLead: index == 0 || shown[index - 1].date != event.date)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct Row: View {
    let event: UpcomingEvent
    let today: CivilDate
    let copy: WidgetText
    let palette: Palette
    let fullColor: Bool
    let sample: Bool

    /// Mac: only the first row of a day shows the date column; later rows of that day keep it empty so names stay aligned.
    var showLead = true
    private var days: Int { Upcoming.days(from: today, to: event.date) }
    /// "Today"/"Tomorrow" for the next two days, then weekday and day of month ("Fri 27"); the full wording stays in the spoken label.
    private var lead: String { copy.dayColumn(event.date, today: today) }
    private var tint: Color { event.ends ? palette.expiry : palette.accent }

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    /// Only the first event on a day shows the date. Each row keeps its full spoken event label.
    private var macBody: some View {
        HStack(spacing: 8) {
            Text(showLead ? lead : " ")
                .font(Scale.day(days == 0))
                .monospacedDigit()
                .minimumScaleFactor(0.8)
                .foregroundStyle(fullColor && days <= 1 ? palette.accent : .primary)
                .widgetAccentable()
                .padding(.horizontal, showLead && days == 0 ? 4 : 0)
                .background {
                    if showLead && days == 0 {
                        Capsule().fill(fullColor ? palette.accent.opacity(0.16) : Color.primary.opacity(0.16))
                    }
                }
                .frame(width: Scale.leadWidth, alignment: .leading)
            Text(event.name)
                .font(Scale.listName)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .privacySensitive(!sample)
            KindIcons(event: event, palette: palette, fullColor: fullColor)
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, Scale.rowPad)
        .modifier(EventBox(palette: palette, fullColor: fullColor))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(copy.spokenEvent(event, today: today))
    }
    #endif

    private var iosBody: some View {
        HStack(spacing: 8) {
            Text(lead)
                .font(Scale.day(days == 0))
                .monospacedDigit()
                .minimumScaleFactor(0.8)
                .foregroundStyle(fullColor && days <= 1 ? palette.accent : .primary)
                .widgetAccentable()
                .frame(width: Scale.leadWidth, alignment: .leading)

            Text(event.name)
                .font(Scale.listName)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .privacySensitive(!sample)

            Label(copy.kindLabel(event), systemImage: event.ends ? "hourglass" : "arrow.triangle.2.circlepath")
                .labelStyle(KindLabelStyle())
                .font(Scale.kind)
                .foregroundStyle(fullColor ? tint : .primary)
                .widgetAccentable(event.ends)
                .fixedSize()
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, Scale.rowPad)
        .background {
            if fullColor {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(palette.rowFill)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(copy.spokenEvent(event, today: today))
    }
}

private struct KindLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// Kind icons for a row: charge and expiry side by side when both apply. The shapes differ, so they stay distinguishable in single-colour mode.
private struct KindIcons: View {
    let event: UpcomingEvent
    let palette: Palette
    let fullColor: Bool

    var body: some View {
        HStack(spacing: 4) {
            if event.renews || !event.ends {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(fullColor ? palette.accent : .primary)
            }
            if event.ends {
                Image(systemName: "hourglass")
                    .foregroundStyle(fullColor ? palette.expiry : .primary)
                    .widgetAccentable()
            }
        }
        .font(Scale.kind)
        .fixedSize()
    }
}

private struct Notice: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.secondary)
                .widgetAccentable()
            Text(text)
                .font(Scale.name)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Large (systemLarge, 4×4)

/// Same month-from-today events as the medium widget, grouped by day under a count strip.
private struct LargeUpcoming: View {
    let entry: UpcomingEntry
    private var copy: WidgetText { entry.copy }
    let palette: Palette
    let fullColor: Bool
    let missingMessage: String

    private var sample: Bool { entry.source == .sample }

    var body: some View {
        switch entry.events {
        case nil:
            shell { Notice(symbol: "arrow.up.forward.app", text: missingMessage) }
        case let events? where events.isEmpty:
            shell { Notice(symbol: "checkmark.circle", text: copy.emptyText) }
        case let events?:
            let groups = Upcoming.groups(events)
            let summary = Upcoming.summary(events, today: entry.today)
            // Most lines that fit the current Dynamic Type size; at the largest sizes the count strip goes first.
            ViewThatFits(in: .vertical) {
                // Written out one by one: ViewThatFits compares separate views, and a ForEach is not guaranteed to expand.
                #if os(macOS)
                page(events.count, groups: groups, summary: summary, lines: 14)
                page(events.count, groups: groups, summary: summary, lines: 13)
                #endif
                page(events.count, groups: groups, summary: summary, lines: 12)
                page(events.count, groups: groups, summary: summary, lines: 11)
                page(events.count, groups: groups, summary: summary, lines: 10)
                page(events.count, groups: groups, summary: summary, lines: 9)
                page(events.count, groups: groups, summary: summary, lines: 8)
                page(events.count, groups: groups, summary: summary, lines: 7)
                page(events.count, groups: groups, summary: summary, lines: 6)
                page(events.count, groups: groups, summary: summary, lines: 5)
                page(events.count, groups: groups, summary: nil, lines: 6)
                page(events.count, groups: groups, summary: nil, lines: 4)
                page(events.count, groups: groups, summary: nil, lines: 2)
            }
        }
    }

    /// Mac wording separates the true total from the other counts.
    private func totalText(_ count: Int) -> String {
        #if os(macOS)
        return copy.totalCount(count)
        #else
        return copy.itemCount(count)
        #endif
    }

    private func shell<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(trailing: nil, more: false)
            content()
        }
    }

    /// Header, optional count strip and as many day groups as `lines` allows (see Upcoming.pageGroups).
    private func page(_ total: Int, groups: [DayGroup], summary: UpcomingSummary?, lines: Int) -> some View {
        let page = Upcoming.pageGroups(groups, lines: lines)
        return VStack(alignment: .leading, spacing: 8) {
            header(trailing: page.hidden > 0 ? copy.moreCount(page.hidden) : totalText(total), more: page.hidden > 0, hidden: page.hidden)
            if let summary { strip(summary) }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(page.groups) { group in
                    VStack(alignment: .leading, spacing: 2) {
                        dayHeading(group.date)
                        ForEach(group.events) { event in
                            LargeRow(event: event, today: entry.today, copy: copy, palette: palette, fullColor: fullColor, sample: sample)
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// `trailing` is the total, or the hidden count when days overflow (with a chevron: tap opens All).
    private func header(trailing: String?, more: Bool, hidden: Int = 0) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(copy.title(month: entry.today.month))
                .font(Scale.title)
                .foregroundStyle(fullColor ? palette.accent : .primary)
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if let trailing {
                HStack(spacing: 2) {
                    Text(trailing)
                    if more {
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    }
                }
                .font(Scale.count)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(copy.spokenHeader(month: entry.today.month, events: entry.events, today: entry.today, hidden: hidden))
    }

    private func strip(_ summary: UpcomingSummary) -> some View {
        HStack(spacing: 6) {
            tile(copy.chargeWord, summary.renewals, "arrow.triangle.2.circlepath", palette.accent, accentable: false)
            tile(copy.expiryWord, summary.expiries, "hourglass", palette.expiry, accentable: true)
            tile(copy.soonTitle, summary.soon, "calendar", palette.accent, accentable: false)
        }
    }

    private func tile(_ title: String, _ value: Int, _ symbol: String, _ tint: Color, accentable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(title, systemImage: symbol)
                .labelStyle(KindLabelStyle())
                .minimumScaleFactor(0.75)
                .font(Scale.kind)
                .foregroundStyle(fullColor ? tint : .secondary)
                .widgetAccentable(accentable)
            Text(verbatim: value.formatted(.number.locale(copy.language.locale)))
                .font(Scale.stripValue)
                .monospacedDigit()
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background {
            if fullColor {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.rowFill)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + copy.language.text(", ", "，") + copy.itemCount(value))
    }

    private func dayHeading(_ date: CivilDate) -> some View {
        let days = Upcoming.days(from: entry.today, to: date)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(copy.relative(days))
                .font(Scale.dayHeading)
                .monospacedDigit()
                .foregroundStyle(fullColor && days <= 1 ? palette.accent : .primary)
                .widgetAccentable()
            Text(copy.groupTitle(date))
                .font(Scale.dayDate)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.leading, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Large-widget row: the day heading carries the date, so the row shows kind and name only.
private struct LargeRow: View {
    let event: UpcomingEvent
    let today: CivilDate
    let copy: WidgetText
    let palette: Palette
    let fullColor: Bool
    let sample: Bool

    private var tint: Color { event.ends ? palette.expiry : palette.accent }

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    /// The date heading labels the group. Each event has its own box, name, and status icons.
    private var macBody: some View {
        HStack(spacing: 8) {
            Text(event.name)
                .font(Scale.name)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .privacySensitive(!sample)
            KindIcons(event: event, palette: palette, fullColor: fullColor)
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .modifier(EventBox(palette: palette, fullColor: fullColor))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(copy.spokenEvent(event, today: today))
    }
    #endif

    private var iosBody: some View {
        HStack(spacing: 8) {
            Image(systemName: event.ends ? "hourglass" : "arrow.triangle.2.circlepath")
                .font(Scale.kind)
                .foregroundStyle(fullColor ? tint : .primary)
                .widgetAccentable(event.ends)
                .frame(width: 16)
            Text(event.name)
                .font(Scale.name)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .privacySensitive(!sample)
            Text(copy.kindLabel(event))
                .font(Scale.kind)
                .foregroundStyle(fullColor ? tint : .secondary)
                .fixedSize()
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background {
            if fullColor {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(palette.rowFill)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(copy.spokenEvent(event, today: today))
    }
}

// MARK: - Previews

#if DEBUG && !CHECKSUB_WIDGET_TESTS
private enum PreviewData {
    static let now = Date()
    static let today = CivilDate.today(now: now)
    static func entry(_ events: [UpcomingEvent]?) -> UpcomingEntry {
        UpcomingEntry(date: now, today: today, events: events, source: .sample, language: .system)
    }
    static var overflow: [UpcomingEvent] {
        (0..<7).map { index in
            UpcomingEvent(subscriptionID: -100 - index, name: "A very long subscription name that has to truncate in the widget \(index + 1)",
                          date: today, renews: index % 3 != 2, ends: index % 3 != 0)
        }
    }
    static var spread: [UpcomingEvent] {
        (1...10).map { index in
            UpcomingEvent(subscriptionID: -200 - index, name: "Subscription \(index)",
                          date: min(today.adding(days: index) ?? today, today.lastDayOfMonth),
                          renews: index % 4 != 0, ends: index % 4 == 0)
        }
    }
}

#Preview("Sample", as: .systemMedium) {
    UpcomingWidget()
} timeline: {
    UpcomingSamples.entry(now: PreviewData.now)
    PreviewData.entry(PreviewData.overflow)
    PreviewData.entry([])
    PreviewData.entry(nil)
}

#Preview("Large", as: .systemLarge) {
    UpcomingWidget()
} timeline: {
    UpcomingSamples.entry(now: PreviewData.now)
    PreviewData.entry(PreviewData.overflow + PreviewData.spread)
    PreviewData.entry([])
    PreviewData.entry(nil)
}
#endif
