#if os(macOS)
import SwiftUI

// MARK: - 分类占比环形图（汇总卡右半部）
/// 一个分类的数据。fraction 是该分类占当月同币种账单总额的比例（0…1），不存在预算分母。
struct MacRatioItem: Identifiable, Equatable {
    let id: Int
    let name: String
    let amount: String
    let percent: String
    let fraction: Double
    let colorIndex: Int
}

enum MacRatio {
    static func percentValue(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 显示用百分比：正份额但四舍五入后为 0.00 时写「<0.01%」，不让它显示成 0。
    static func percentText(_ raw: String, fraction: Double, shared: Bool) -> String {
        if fraction > 0, (percentValue(raw) ?? 0) < 0.005 { return "<0.01%" }
        // 最大项舍入后显示 100.00% 却并非独占时，写「>99.99%」，与「<0.01%」对称。
        if shared, (percentValue(raw) ?? fraction * 100) >= 99.995 { return ">99.99%" }
        let base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return base.hasSuffix("%") ? base : base + "%"
    }

    /// 结果按占比从大到小排列，id 与色标序号都是名次。取值优先级：后端精确 fraction，其次 percent/100，最后按金额占比；非正份额不进入图和列表。
    static func items(_ shares: [CategoryShare], currency: String, currencies: [CurrencyOption]) -> [MacRatioItem] {
        let amounts: [Double] = shares.map { Double($0.amount) ?? 0 }
        let amountTotal = amounts.filter { $0.isFinite && $0 > 0 }.reduce(0, +)
        var drawn: [(index: Int, share: CategoryShare, fraction: Double)] = []
        for (index, share) in shares.enumerated() {
            let shown = percentValue(share.percent)
            let fraction: Double
            if let exact = share.fraction, exact.isFinite {
                fraction = exact
            } else if let shown, shown > 0 {
                fraction = shown / 100
            } else if amountTotal > 0, amounts[index] > 0 {
                fraction = amounts[index] / amountTotal
            } else {
                fraction = 0
            }
            guard fraction > 0 else { continue }
            drawn.append((index, share, fraction))
        }
        let ordered = drawn.sorted { $0.fraction != $1.fraction ? $0.fraction > $1.fraction : $0.index < $1.index }
        return ordered.enumerated().map { rank, entry in
            MacRatioItem(
                id: rank,
                name: entry.share.category.isEmpty ? L10n.text("Uncategorized", "未分类") : entry.share.category,
                amount: Fmt.amount(entry.share.amount, currency, currencies),
                percent: percentText(entry.share.percent, fraction: entry.fraction, shared: ordered.count > 1),
                fraction: entry.fraction,
                colorIndex: rank)
        }
    }
}

/// 汇总卡分栏：宽屏时左列撑满与右半部同高（标题与总额靠上，统计靠下），圆环列居中；窄屏纵向堆叠。
struct MacSummarySplit<Left: View, Right: View>: View {
    let wide: Bool
    @ViewBuilder let left: Left
    @ViewBuilder let right: Right
    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: 40) {
                left.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                right
                    .padding(.top, 14)
                    .padding(.bottom, 22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 14) { left; right }
        }
    }
}

/// 环与图例共用的一行数据。颜色、文字、扇区角度在数据变化时一次算好，鼠标悬停时不再重算。
struct MacRatioEntry: Identifiable, Equatable {
    let id: Int
    let name: String
    let amount: String
    let shown: String
    let spoken: String
    let color: Color
    let start: Double
    let end: Double
    let from: Double
    let to: Double
}

/// 悬停状态单独放在这里。只有环、中心和各行的小壳视图观察它，父视图与整体布局不随鼠标移动重算。
@MainActor
final class MacRatioHover: ObservableObject {
    @Published private(set) var id: Int?

    func set(_ new: Int?) {
        if id != new { id = new }
    }
}

/// 一次算好的布局，只在 items 或币种变化时重建。
struct MacRatioLayout: Equatable {
    let entries: [MacRatioEntry]
    let restTitle: String
    let restValue: String
    let amountWidth: CGFloat

    static let empty = MacRatioLayout(entries: [], restTitle: "", restValue: "", amountWidth: 76)

    /// 前 8 名沿用卡片色板；之后按黄金角转色相并轮换饱和度与明度。环与图例共用这一个函数。
    private static func tint(_ index: Int) -> Color {
        let n = Fmt.palette.count
        if index < n { return Fmt.palette[index] }
        let k = index - n
        let hue = (0.08 + Double(k) * 0.381966).truncatingRemainder(dividingBy: 1)
        let tones: [(Double, Double)] = [(0.52, 0.97), (0.38, 0.88), (0.62, 0.80), (0.30, 0.99)]
        let tone = tones[k % tones.count]
        return Color(hue: hue, saturation: tone.0, brightness: tone.1)
    }

    /// 读屏用同一个数字：大于、小于符号读成文字。
    private static func spokenText(_ shown: String) -> String {
        if shown.hasPrefix(">") { return L10n.text("above ", "高于 ") + String(shown.dropFirst()) }
        if shown.hasPrefix("<") { return L10n.text("below ", "低于 ") + String(shown.dropFirst()) }
        return shown
    }

    static func build(items: [MacRatioItem], diameter: CGFloat, ring: CGFloat) -> MacRatioLayout {
        let sum = items.reduce(0.0) { $0 + $1.fraction }
        guard sum > 0 else { return MacRatioLayout.empty }
        let single = items.count == 1
        let circumference = Double.pi * Double(diameter - ring - 4)
        let gap: Double = single ? 0.0 : 2.0 / circumference
        var cursor = 0.0
        var entries: [MacRatioEntry] = []
        entries.reserveCapacity(items.count)
        for item in items {
            let length = item.fraction / sum
            let s = cursor
            let e = cursor + length
            cursor = e
            let trimmed = length > gap * 3
            let from: Double = trimmed ? s + gap / 2 : s
            let to: Double = trimmed ? e - gap / 2 : e
            let shown: String = single ? "100%" : item.percent
            let entry = MacRatioEntry(id: item.id, name: item.name, amount: item.amount,
                                      shown: shown, spoken: spokenText(shown),
                                      color: tint(item.colorIndex),
                                      start: s, end: e, from: from, to: to)
            entries.append(entry)
        }

        var restTitle = ""
        var restValue = ""
        if single {
            restTitle = items[0].name
            restValue = "100%"
        } else {
            let first = items[0].fraction
            let equal = items.allSatisfy { abs($0.fraction - first) < 1e-9 }
            if equal {
                restTitle = L10n.text("All equal", "各类相同")
                restValue = items[0].percent
            } else if let top = items.max(by: { $0.fraction < $1.fraction }) {
                restTitle = top.name
                restValue = top.percent
            }
        }

        let longest = items.map { $0.amount.count }.max() ?? 4
        let width = min(150, max(76, CGFloat(longest) * 8.6 + 4))
        return MacRatioLayout(entries: entries, restTitle: restTitle, restValue: restValue, amountWidth: width)
    }
}

/// 二维环形占比图：环下方常驻逐项列表（色标、分类全名、金额、精确百分比）；环与色标同源。
/// 性能：布局只随 items 重算；悬停状态放在 MacRatioHover 里，父视图不订阅。
/// 只有两处观察它：环的 Canvas（扇区和中心文字都在其中绘制）和每行背后的高亮壳；图例行的文字内容不观察悬停。
struct MacRatioDonut: View {
    let items: [MacRatioItem]
    let currency: String

    // 用 @State 持有引用而不是 @StateObject：父视图不订阅悬停变化，鼠标移动不会让整图与图例重新求值。
    @State private var hover = MacRatioHover()
    private let diameter: CGFloat = 148
    private let ring: CGFloat = 22
    private let visibleRows = 7
    private let percentWidth: CGFloat = 72

    /// Read so the chart and its legend are rebuilt when the interface language changes.
    @Environment(\.locale) private var locale

    var body: some View {
        let _ = locale
        let layout = MacRatioLayout.build(items: items, diameter: diameter, ring: ring)
        let empty = layout.entries.isEmpty
        let side: CGFloat = empty ? 104 : diameter
        VStack(spacing: 16) {
            MacRatioRing(layout: layout, hover: hover, diameter: side, ring: ring)
            if !empty { legend(layout) }
        }
        .frame(maxWidth: 360)
        // 数据、币种变化（含切月）或视图消失时清掉悬停编号，避免旧编号落到新数据的另一个分类上。
        .onChange(of: items) { _, _ in hover.set(nil) }
        .onChange(of: currency) { _, _ in hover.set(nil) }
        .onDisappear { hover.set(nil) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.text("Category share, ", "分类占比，") + currency)
        .accessibilityIdentifier("overview.shareChart")
    }

    private func header(_ layout: MacRatioLayout) -> some View {
        HStack(spacing: 10) {
            Color.clear.frame(width: 10, height: 1)
            Text(L10n.text("Category", "分类")).frame(maxWidth: .infinity, alignment: .leading)
            Text(L10n.text("Amount · ", "金额 · ") + currency).minimumScaleFactor(0.8).frame(width: layout.amountWidth, alignment: .trailing)
            Text(L10n.text("Share", "占比")).frame(width: percentWidth, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Color.white.opacity(0.72))
        .lineLimit(1)
        .padding(.horizontal, 8)
        .accessibilityHidden(true)
    }

    private func rows(_ layout: MacRatioLayout) -> some View {
        VStack(spacing: 4) {
            ForEach(layout.entries) { entry in
                MacRatioRow(entry: entry, currency: currency, amountWidth: layout.amountWidth,
                            percentWidth: percentWidth, hover: hover)
            }
        }
    }

    /// 所有分类从一开始就列在图下；常见 4 项直接铺开，超过 visibleRows 项才用限高的原生滚动区。
    @ViewBuilder private func legend(_ layout: MacRatioLayout) -> some View {
        let scrolls = layout.entries.count > visibleRows
        VStack(spacing: 6) {
            header(layout).padding(.trailing, scrolls ? 8 : 0)
            if scrolls {
                ScrollView(.vertical) { rows(layout).padding(.trailing, 8) }
                    .scrollIndicators(.visible)
                    .frame(height: CGFloat(visibleRows) * 30)
                    .focusable()
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("overview.share.list")
            } else {
                rows(layout)
            }
        }
    }
}

/// 环：悬停只让 MacRatioRingCanvas 重绘（扇区高亮和中心文字都在其中绘制）；本视图自身不观察悬停，frame 固定，不参与重新布局。
struct MacRatioRing: View {
    let layout: MacRatioLayout
    let hover: MacRatioHover
    let diameter: CGFloat
    let ring: CGFloat

    var body: some View {
        let _ = locale
        ZStack {
            MacRatioRingCanvas(layout: layout, hover: hover, ring: ring)
                .accessibilityHidden(true)
            center
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        // 真实的环悬停入口：连续位置映射到扇区，只在命中的段变化时写入 hover.id。
        .onContinuousHover { phase in
            switch phase {
            case .active(let p): hover.set(hit(p))
            case .ended: hover.set(nil)
            }
        }
    }

    private func hit(_ p: CGPoint) -> Int? {
        let c = Double(diameter / 2)
        let dx = Double(p.x) - c
        let dy = Double(p.y) - c
        let r = (dx * dx + dy * dy).squareRoot()
        // 命中区与 Canvas 实画的环同一几何：中心线半径 ± ring/2；圆心空洞和环外都不命中。
        let mid = Double(MacRatioRingCanvas.radius(diameter, ring: ring))
        let half = Double(ring) / 2
        guard r >= mid - half, r <= mid + half else { return nil }
        var f = atan2(dx, -dy) / (2 * Double.pi)
        if f < 0 { f += 1 }
        let found = layout.entries.first { f >= $0.start && f < $0.end }
        return found?.id ?? layout.entries.last?.id
    }

    /// Read so the empty-state text follows the interface language.
    @Environment(\.locale) private var locale

    /// 空态文字保留为带读屏 id 的单行文字；非空时中心文字由 Canvas 内部绘制，这里不再创建视图。
    @ViewBuilder private var center: some View {
        if layout.entries.isEmpty {
            Text(L10n.text("No category data", "暂无占比"))
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.6))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: diameter - 8)
                .accessibilityIdentifier("overview.share.empty")
        }
    }
}

/// 环的绘制层：笔画宽度固定，高亮只靠颜色和透明度；中心文字也在同一个 Canvas 内局部测量与绘制。
struct MacRatioRingCanvas: View {
    let layout: MacRatioLayout
    @ObservedObject var hover: MacRatioHover
    let ring: CGFloat

    var body: some View {
        let active = hover.id
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = Self.radius(size.width, ring: ring)
            let circle = Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
            if layout.entries.isEmpty {
                context.stroke(circle, with: .color(Color.white.opacity(0.16)), style: StrokeStyle(lineWidth: 1.5, dash: [2, 6]))
                return
            }
            context.stroke(circle, with: .color(Color.white.opacity(0.08)), lineWidth: ring)
            for e in layout.entries {
                let faded = active != nil && active != e.id
                let color = e.color.opacity(faded ? 0.4 : 1)
                if layout.entries.count == 1 {
                    context.stroke(circle, with: .color(color), lineWidth: ring)
                    continue
                }
                var p = Path()
                p.addArc(center: c, radius: radius, startAngle: .degrees(-90 + e.from * 360),
                         endAngle: .degrees(-90 + e.to * 360), clockwise: false)
                context.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: ring, lineCap: .butt))
            }
            // 中心文字也在这个固定 Canvas 里绘制：测量与排版都是局部的，不创建 SwiftUI 文字视图，对象数不随分类数增长。
            let focus = layout.entries.first { $0.id == active }
            drawCenter(&context, c, size.width - ring * 2 - 14,
                       focus?.name ?? layout.restTitle, focus?.shown ?? layout.restValue)
        }
    }

    /// 环的中心线半径：绘制与命中共用，两者不会再各算各的。
    static func radius(_ side: CGFloat, ring: CGFloat) -> CGFloat { side / 2 - ring / 2 - 2 }

    private func drawCenter(_ context: inout GraphicsContext, _ c: CGPoint, _ width: CGFloat,
                            _ title: String, _ value: String) {
        // 标题单行，按实际测量宽度截断到圆内；完整名称在图例行里。
        let titleFont = Font.system(size: 13, weight: .medium)
        let titleColor = Color.white.opacity(0.72)
        var keep = title.count
        var t: GraphicsContext.ResolvedText = context.resolve(Text(title).font(titleFont).foregroundStyle(titleColor))
        var ts = t.measure(in: CGSize(width: 1000, height: 40))
        var pass = 0
        while ts.width > width, keep > 1, pass < 4 {
            keep = max(1, min(keep - 1, Int(Double(keep) * Double(width / ts.width)) - 1))
            t = context.resolve(Text(String(title.prefix(keep)) + "…").font(titleFont).foregroundStyle(titleColor))
            ts = t.measure(in: CGSize(width: 1000, height: 40))
            pass += 1
        }
        let v = context.resolve(Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(Color.white))
        let vs = v.measure(in: CGSize(width: 1000, height: 40))
        let scale = vs.width > width ? width / vs.width : 1
        let vh = vs.height * scale
        let total = ts.height + 2 + vh
        let top = c.y - total / 2
        context.draw(t, at: CGPoint(x: c.x, y: top), anchor: .top)
        context.drawLayer { layer in
            layer.translateBy(x: c.x, y: top + ts.height + 2 + vh / 2)
            layer.scaleBy(x: scale, y: scale)
            layer.draw(v, at: .zero, anchor: .center)
        }
    }
}

/// 图例一行：内容只依赖 entry，不观察悬停；高亮由下面的小壳单独观察。
struct MacRatioRow: View {
    let entry: MacRatioEntry
    let currency: String
    let amountWidth: CGFloat
    let percentWidth: CGFloat
    let hover: MacRatioHover
    /// Read so each legend row is rebuilt when the interface language changes.
    @Environment(\.locale) private var locale

    var body: some View {
        let _ = locale
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            RoundedRectangle(cornerRadius: 3).fill(entry.color).frame(width: 10, height: 10)
            Text(entry.name)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(entry.amount)
                .foregroundStyle(Color.white.opacity(0.62))
                .monospacedDigit()
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: amountWidth, alignment: .trailing)
            Text(entry.shown)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: percentWidth, alignment: .trailing)
        }
        .font(.system(size: 14))
        .foregroundStyle(Color.white)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background { MacRatioHighlight(id: entry.id, hover: hover) }
        .onHover { inside in
            if inside { hover.set(entry.id) } else if hover.id == entry.id { hover.set(nil) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text(entry.name + ", share " + entry.spoken + ", amount " + currency + " " + entry.amount,
                                      entry.name + "，占比 " + entry.spoken + "，金额 " + currency + " " + entry.amount))
        .accessibilityIdentifier("overview.share.row." + String(entry.id))
    }
}

struct MacRatioHighlight: View {
    let id: Int
    @ObservedObject var hover: MacRatioHover

    var body: some View {
        RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(hover.id == id ? 0.10 : 0))
    }
}
#endif
