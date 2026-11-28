#if os(macOS)
import SwiftUI

/// Feedback for controls that already supply their own layout and glass surface.
struct MacTargetFeedback<S: InsettableShape>: ButtonStyle {
    let shape: S
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = enabled && configuration.isPressed
        let lit = enabled && hovered
        configuration.label
            .background { shape.fill(Color.primary.opacity(pressed ? 0.20 : lit ? 0.10 : 0)) }
            .overlay { shape.strokeBorder(Color.primary.opacity(pressed ? 0.45 : lit ? 0.30 : 0)).allowsHitTesting(false) }
            .contentShape(shape)
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: lit)
    }
}

/// 「全部」页统一的原生操作按钮：材质、细边、语义色，以及悬停、按压、禁用态。
/// 自绘图标（垃圾桶、编辑、导入、导出、清除）在下方 Glyphs 区分段补充。
enum MacActionTone {
    case neutral, accent, danger

    /// 墨色：中性跟随前景色，强调沿用导航选中色，危险与原删除钮的柔红一致。
    var ink: Color {
        switch self {
        case .neutral: return Color.primary.opacity(0.82)
        case .accent: return Color.tabSelectedText
        case .danger: return Color.adaptive(light: (0.65, 0.08, 0.14), dark: (1, 0.62, 0.61))
        }
    }

    /// 静止时的细边：中性用卡片描边，语义色用自身的淡色，避免变成实心色块。
    var restStroke: Color {
        switch self {
        case .neutral: return Color.cardStroke
        default: return ink.opacity(0.30)
        }
    }
}

/// 统一按钮样式：bordered 为带细边的胶囊式小按钮，否则为仅在悬停时显形的图标按钮。
/// 整个形状都可点；焦点环交给系统，保留键盘与 VoiceOver 行为。
/// 主次：primary 是带语义色底的主操作（导入/导出、编辑），secondary 是中性表面（筛选、清除）。
enum MacActionRank { case primary, secondary }

struct MacActionButtonStyle: ButtonStyle {
    var tone: MacActionTone = .neutral
    var bordered = true
    var rank: MacActionRank = .secondary
    /// 无边图标按钮的常态淡色底（删除用），保证空白卡片里也看得见。
    var soft = false

    func makeBody(configuration: Configuration) -> some View {
        MacActionChrome(configuration: configuration, tone: tone, bordered: bordered, rank: rank, soft: soft)
    }
}

private struct MacActionChrome: View {
    let configuration: ButtonStyleConfiguration
    let tone: MacActionTone
    let bordered: Bool
    let rank: MacActionRank
    let soft: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        let ink = tone.ink
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let pressed = configuration.isPressed
        let dark = scheme == .dark
        let tint: Double = (rank == .primary ? 0.14 : 0.04) + (hovering ? 0.05 : 0) + (pressed ? 0.08 : 0)
        configuration.label
            .foregroundStyle(ink)
            .padding(.horizontal, bordered ? 11 : 0)
            .frame(minWidth: bordered ? nil : 34, minHeight: bordered ? 30 : 34)
            .background { surface(shape: shape, ink: ink, tint: tint, pressed: pressed, dark: dark) }
            .overlay { outline(shape: shape, ink: ink, pressed: pressed, dark: dark) }
            .contentShape(shape)
            .scaleEffect(pressed && !reduceMotion ? 0.98 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovering = $0 && isEnabled }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: pressed)
    }

    /// 表面：语义色底 + 自适应顶部高光 + 轻阴影；悬停时阴影抬起，按下时阴影消失、内缘变深。
    @ViewBuilder private func surface(shape: RoundedRectangle, ink: Color, tint: Double, pressed: Bool, dark: Bool) -> some View {
        if bordered {
            ZStack {
                shape.fill(Color.pageBackground.opacity(dark ? 0.35 : 0.0))
                shape.fill(ink.opacity(tint))
                shape.fill(LinearGradient(colors: [Color.white.opacity(dark ? 0.10 : 0.75), Color.white.opacity(dark ? 0.02 : 0.12)],
                                          startPoint: .top, endPoint: .bottom).opacity(pressed ? 0.35 : 1))
            }
            .shadow(color: Color.black.opacity(pressed ? 0 : dark ? 0.38 : 0.10), radius: pressed ? 0 : hovering ? 3 : 1.5, y: pressed ? 0 : 1)
        } else {
            shape.fill(ink.opacity(pressed ? 0.24 : hovering ? 0.17 : (soft ? 0.10 : 0)))
        }
    }

    /// 轮廓：静止时清晰的细边，悬停与按下时转为语义色；上缘一道高光线，按下时换成内凹暗边。
    @ViewBuilder private func outline(shape: RoundedRectangle, ink: Color, pressed: Bool, dark: Bool) -> some View {
        let rest: Color = rank == .primary ? ink.opacity(0.42) : tone.restStroke
        ZStack {
            shape.strokeBorder(hovering || pressed ? ink.opacity(0.60) : (bordered ? rest : (soft ? ink.opacity(0.24) : Color.clear)), lineWidth: 1)
            if bordered && !pressed {
                shape.inset(by: 1).stroke(LinearGradient(colors: [Color.white.opacity(dark ? 0.20 : 0.90), Color.clear],
                                                         startPoint: .top, endPoint: .center), lineWidth: 1)
            }
            if bordered && pressed {
                shape.strokeBorder(Color.black.opacity(dark ? 0.40 : 0.16), lineWidth: 1.5)
                    .blur(radius: 1)
                    .clipShape(shape)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Glyphs（自绘图标）

enum MacGlyphKind { case trash, edit, importTray, exportTray, clear, plus, theme, themeHalf, folder, check, checkOn, checkOff, calendar, calendarOn, calendarBody, calendarHead, grid, gridOn, chevrons }

/// 24×24 网格里的线性图标：圆角线端、统一线宽，只描边不填色，不会变成厚重色块。
struct MacGlyphShape: Shape {
    let kind: MacGlyphKind

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let ox = rect.midX - 12 * s, oy = rect.midY - 12 * s
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        var p = Path()
        switch kind {
        case .trash:
            // 盖子与提手
            p.move(to: pt(4, 6.5)); p.addLine(to: pt(20, 6.5))
            p.move(to: pt(9, 6.5)); p.addLine(to: pt(9, 3.3)); p.addLine(to: pt(15, 3.3)); p.addLine(to: pt(15, 6.5))
            // 上宽下窄的桶身，底部圆角
            p.move(to: pt(6, 6.5)); p.addLine(to: pt(7, 18.6))
            p.addQuadCurve(to: pt(8.7, 20.4), control: pt(7.1, 20.4))
            p.addLine(to: pt(15.3, 20.4))
            p.addQuadCurve(to: pt(17, 18.6), control: pt(16.9, 20.4))
            p.addLine(to: pt(18, 6.5))
            // 两道竖纹
            p.move(to: pt(9.6, 10.6)); p.addLine(to: pt(9.6, 16.2))
            p.move(to: pt(14.4, 10.6)); p.addLine(to: pt(14.4, 16.2))
        case .edit:
            // 斜放的铅笔：笔身、笔尖、笔帽分隔线，底部一条书写线
            p.move(to: pt(4.6, 17.6)); p.addLine(to: pt(5.6, 13.6)); p.addLine(to: pt(15.4, 3.8))
            p.addLine(to: pt(18.4, 6.8)); p.addLine(to: pt(8.6, 16.6)); p.closeSubpath()
            p.move(to: pt(13.2, 6)); p.addLine(to: pt(16.2, 9))
            p.move(to: pt(11.5, 20.2)); p.addLine(to: pt(19.5, 20.2))
        case .importTray:
            // 托盘 + 向下的箭头
            p.move(to: pt(4, 13.6)); p.addLine(to: pt(4, 17.4))
            p.addQuadCurve(to: pt(6.1, 19.5), control: pt(4, 19.5))
            p.addLine(to: pt(17.9, 19.5))
            p.addQuadCurve(to: pt(20, 17.4), control: pt(20, 19.5))
            p.addLine(to: pt(20, 13.6))
            p.move(to: pt(12, 4)); p.addLine(to: pt(12, 14.2))
            p.move(to: pt(8, 10.4)); p.addLine(to: pt(12, 14.4)); p.addLine(to: pt(16, 10.4))
        case .exportTray:
            // 托盘 + 向上的箭头
            p.move(to: pt(4, 13.6)); p.addLine(to: pt(4, 17.4))
            p.addQuadCurve(to: pt(6.1, 19.5), control: pt(4, 19.5))
            p.addLine(to: pt(17.9, 19.5))
            p.addQuadCurve(to: pt(20, 17.4), control: pt(20, 19.5))
            p.addLine(to: pt(20, 13.6))
            p.move(to: pt(12, 14.4)); p.addLine(to: pt(12, 4.2))
            p.move(to: pt(8, 8.2)); p.addLine(to: pt(12, 4.2)); p.addLine(to: pt(16, 8.2))
        case .clear:
            // 圆环里的叉：清除筛选
            p.addEllipse(in: CGRect(x: ox + 3.5 * s, y: oy + 3.5 * s, width: 17 * s, height: 17 * s))
            p.move(to: pt(9, 9)); p.addLine(to: pt(15, 15))
            p.move(to: pt(15, 9)); p.addLine(to: pt(9, 15))
        case .plus:
            p.move(to: pt(12, 5)); p.addLine(to: pt(12, 19))
            p.move(to: pt(5, 12)); p.addLine(to: pt(19, 12))
        case .theme:
            // 细圆环；右半的实心半圆由 themeHalf 填充：深浅主题
            p.addEllipse(in: CGRect(x: ox + 3.5 * s, y: oy + 3.5 * s, width: 17 * s, height: 17 * s))
        case .themeHalf:
            // 圆内右半实心半圆，与外环留出间隙
            p.move(to: pt(12, 7.2))
            p.addCurve(to: pt(16.8, 12), control1: pt(14.65, 7.2), control2: pt(16.8, 9.35))
            p.addCurve(to: pt(12, 16.8), control1: pt(16.8, 14.65), control2: pt(14.65, 16.8))
            p.closeSubpath()
        case .folder:
            p.move(to: pt(3.5, 17.5)); p.addLine(to: pt(3.5, 6.5)); p.addQuadCurve(to: pt(5, 5), control: pt(3.5, 5))
            p.addLine(to: pt(9.2, 5)); p.addLine(to: pt(11.4, 7.5)); p.addLine(to: pt(18.5, 7.5))
            p.addQuadCurve(to: pt(20.5, 9.5), control: pt(20.5, 7.5)); p.addLine(to: pt(20.5, 17.5))
            p.addQuadCurve(to: pt(18.5, 19.5), control: pt(20.5, 19.5)); p.addLine(to: pt(5.5, 19.5))
            p.addQuadCurve(to: pt(3.5, 17.5), control: pt(3.5, 19.5))
        case .check:
            p.move(to: pt(5, 12.5)); p.addLine(to: pt(10, 17.5)); p.addLine(to: pt(19, 7))
        case .checkOff:
            p.addRoundedRect(in: CGRect(x: ox + 4 * s, y: oy + 4 * s, width: 16 * s, height: 16 * s), cornerSize: CGSize(width: 4.5 * s, height: 4.5 * s))
        case .checkOn:
            p.addRoundedRect(in: CGRect(x: ox + 4 * s, y: oy + 4 * s, width: 16 * s, height: 16 * s), cornerSize: CGSize(width: 4.5 * s, height: 4.5 * s))
            p.move(to: pt(8.2, 12.4)); p.addLine(to: pt(11, 15.2)); p.addLine(to: pt(16, 9))
        case .calendar, .calendarOn:
            p.addRoundedRect(in: CGRect(x: ox + 3.5 * s, y: oy + 5 * s, width: 17 * s, height: 15.5 * s), cornerSize: CGSize(width: 3.6 * s, height: 3.6 * s))
            p.move(to: pt(3.5, 10.2)); p.addLine(to: pt(20.5, 10.2))
            p.move(to: pt(8, 3)); p.addLine(to: pt(8, 6.6))
            p.move(to: pt(16, 3)); p.addLine(to: pt(16, 6.6))
            p.move(to: pt(8, 14.8)); p.addLine(to: pt(8.01, 14.8))
            p.move(to: pt(12, 14.8)); p.addLine(to: pt(12.01, 14.8))
            p.move(to: pt(16, 14.8)); p.addLine(to: pt(16.01, 14.8))
        case .calendarBody:
            p.addRoundedRect(in: CGRect(x: ox + 3.5 * s, y: oy + 5 * s, width: 17 * s, height: 15.5 * s), cornerSize: CGSize(width: 3.6 * s, height: 3.6 * s))
        case .calendarHead:
            p.move(to: pt(3.5, 10.2)); p.addLine(to: pt(3.5, 8.6))
            p.addQuadCurve(to: pt(7.1, 5), control: pt(3.5, 5))
            p.addLine(to: pt(16.9, 5))
            p.addQuadCurve(to: pt(20.5, 8.6), control: pt(20.5, 5))
            p.addLine(to: pt(20.5, 10.2)); p.closeSubpath()
        case .grid, .gridOn:
            for (x, y) in [(4.0, 4.0), (13.5, 4.0), (4.0, 13.5), (13.5, 13.5)] {
                p.addRoundedRect(in: CGRect(x: ox + x * s, y: oy + y * s, width: 6.5 * s, height: 6.5 * s), cornerSize: CGSize(width: 1.9 * s, height: 1.9 * s))
            }
        case .chevrons:
            p.move(to: pt(8.5, 10)); p.addLine(to: pt(12, 6.5)); p.addLine(to: pt(15.5, 10))
            p.move(to: pt(8.5, 14)); p.addLine(to: pt(12, 17.5)); p.addLine(to: pt(15.5, 14))
        }
        return p
    }
}

/// 图标视图：线宽随尺寸缩放（16pt 时约 1.5pt），颜色取自当前前景色，对读屏隐藏。
struct MacGlyph: View {
    let kind: MacGlyphKind
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            MacGlyphShape(kind: kind)
                .stroke(style: StrokeStyle(lineWidth: size / 24 * 1.9, lineCap: .round, lineJoin: .round))
            switch kind {
            case .theme:
                MacGlyphShape(kind: .themeHalf).fill(style: FillStyle())
            case .gridOn:
                MacGlyphShape(kind: .grid).fill(style: FillStyle())
            case .calendarOn:
                MacGlyphShape(kind: .calendarBody).fill(style: FillStyle()).opacity(0.22)
                MacGlyphShape(kind: .calendarHead).fill(style: FillStyle())
            default:
                EmptyView()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - 组合按钮

/// 菜单类控件（筛选下拉）的表面：与按钮同一套自适应高光、细边、悬停抬起，尾部留给下拉箭头。
struct MacMenuSurface: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let dark = scheme == .dark
        content
            .padding(.leading, 11)
            .padding(.trailing, 8)
            .frame(minHeight: 30)
            .background {
                ZStack {
                    shape.fill(Color.pageBackground.opacity(dark ? 0.35 : 0))
                    shape.fill(Color.primary.opacity(hovering ? 0.09 : 0.04))
                    shape.fill(LinearGradient(colors: [Color.white.opacity(dark ? 0.10 : 0.75), Color.white.opacity(dark ? 0.02 : 0.12)],
                                              startPoint: .top, endPoint: .bottom))
                }
                .shadow(color: Color.black.opacity(dark ? 0.38 : 0.10), radius: hovering ? 3 : 1.5, y: 1)
            }
            .overlay {
                ZStack {
                    shape.strokeBorder(hovering ? Color.primary.opacity(0.45) : Color.cardStroke, lineWidth: 1)
                    shape.inset(by: 1).stroke(LinearGradient(colors: [Color.white.opacity(dark ? 0.20 : 0.90), Color.clear],
                                                             startPoint: .top, endPoint: .center), lineWidth: 1)
                }
                .allowsHitTesting(false)
            }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovering = $0 && isEnabled }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Native menu picker. The whole row (title, gap and value) is the Menu label, so a click anywhere on it
/// opens the menu; only the value is drawn with MacMenuSurface. The label collapses to one accessibility
/// element, while the menu's own items stay untouched. The inline Picker inside the Menu provides the
/// checkmark, keyboard navigation and VoiceOver.
struct MacMenuPicker<Value: Hashable, Content: View>: View {
    let title: String
    let valueText: String
    @Binding var selection: Value
    var maxValueWidth: CGFloat = 200
    @ViewBuilder let content: Content

    var body: some View {
        Menu {
            Picker(title, selection: $selection) { content }
                .pickerStyle(.inline)
                .labelsHidden()
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text(valueText).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: maxValueWidth, alignment: .leading)
                    MacGlyph(kind: .chevrons, size: 14)
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.primary)
                .modifier(MacMenuSurface())
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
        }
        // Plain style: the label is drawn as-is and the full label area is the native click target.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(title)
        .accessibilityValue(valueText)
    }
}

/// 筛选条里的开关：与按钮同一表面，开启时换成强调色；仍是 Toggle，键盘空格与读屏的开关语义保留。
struct MacChipToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        return Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 6) {
                MacGlyph(kind: on ? .checkOn : .checkOff, size: 15)
                configuration.label.font(.system(size: 14, weight: .medium)).fixedSize()
            }
        }
        .buttonStyle(MacActionButtonStyle(tone: on ? .accent : .neutral, bordered: true, rank: on ? .primary : .secondary))
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}

/// 图标加文字的操作按钮：文字提供读屏名称，图标对读屏隐藏。
struct MacLabeledAction: View {
    let kind: MacGlyphKind
    let title: String
    var tone: MacActionTone = .neutral
    var bordered = true
    var rank: MacActionRank = .secondary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                MacGlyph(kind: kind, size: 15)
                Text(title).font(.system(size: 14, weight: .medium)).fixedSize()
            }
        }
        .buttonStyle(MacActionButtonStyle(tone: tone, bordered: bordered, rank: rank))
    }
}

/// 仅图标的操作按钮：32pt 点按区，必须传入读屏标签与悬停提示。
struct MacIconAction: View {
    let kind: MacGlyphKind
    let label: String
    let help: String
    var tone: MacActionTone = .neutral
    let action: () -> Void

    var body: some View {
        Button(action: action) { MacGlyph(kind: kind, size: 17) }
            .buttonStyle(MacActionButtonStyle(tone: tone, bordered: false))
            .help(help)
            .accessibilityLabel(label)
    }
}

/// 整行可点的选择行样式（图标行、付款方式行等）：常态就有淡底与细边，一眼能看出可点；悬停、按压逐级加深，选中用强调色，禁用变淡；焦点环仍交给系统。
struct MacRowChoiceStyle: ButtonStyle {
    var selected = false
    var cornerRadius: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        MacRowChoiceChrome(configuration: configuration, selected: selected, cornerRadius: cornerRadius)
    }
}

private struct MacRowChoiceChrome: View {
    let configuration: ButtonStyleConfiguration
    let selected: Bool
    let cornerRadius: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let pressed = isEnabled && configuration.isPressed
        let lit = isEnabled && hovering
        let restAlpha: Double = pressed ? 0.24 : (lit ? 0.16 : 0.06)
        let pickedAlpha: Double = pressed ? 0.38 : (lit ? 0.30 : 0.16)
        let fill: Color = selected ? Color.tabSelectedText.opacity(pickedAlpha) : Color.primary.opacity(restAlpha)
        let stroke: Color = selected ? Color.tabSelectedText.opacity((pressed || lit) ? 1.0 : 0.75) : ((pressed || lit) ? Color.primary.opacity(0.45) : Color.cardStroke)
        configuration.label
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background { shape.fill(fill) }
            .overlay { shape.strokeBorder(stroke, lineWidth: selected ? 1.5 : 1).allowsHitTesting(false) }
            .contentShape(shape)
            .scaleEffect(pressed && !reduceMotion ? 0.99 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: lit)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: pressed)
    }
}

/// 选择类方块/胶囊（付款类型、卡组织）：常态淡底细边，悬停、按压逐级加深；选中用随深浅自适应的强调色底与 2pt 描边。整块可点，焦点环交给系统。
struct MacChoiceTileStyle<S: InsettableShape>: ButtonStyle {
    let shape: S
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        MacChoiceTileChrome(configuration: configuration, shape: shape, selected: selected)
    }
}

private struct MacChoiceTileChrome<S: InsettableShape>: View {
    let configuration: ButtonStyleConfiguration
    let shape: S
    let selected: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let pressed = isEnabled && configuration.isPressed
        let lit = isEnabled && hovering
        let ink = Color.tabSelectedText
        let fill: Color = selected
            ? ink.opacity(pressed ? 0.32 : (lit ? 0.26 : 0.20))
            : Color.primary.opacity(pressed ? 0.20 : (lit ? 0.13 : 0.05))
        let stroke: Color = selected
            ? ink.opacity((pressed || lit) ? 1.0 : 0.85)
            : ((pressed || lit) ? Color.primary.opacity(0.55) : Color.cardStroke)
        configuration.label
            .background { shape.fill(fill) }
            .overlay { shape.strokeBorder(stroke, lineWidth: selected ? 2 : 1).allowsHitTesting(false) }
            .contentShape(shape)
            .scaleEffect(pressed && !reduceMotion ? 0.98 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: lit)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: pressed)
    }
}

/// 对话框与工具栏的主次按钮：主按钮实心强调色配白字，次按钮中性描边配前景色字，深浅外观下都有足够对比；悬停变亮、按压变深、禁用变淡。快捷键与焦点环不受影响。
struct MacDialogButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        MacDialogButtonChrome(configuration: configuration, primary: primary)
    }
}

private struct MacDialogButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let primary: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    private func fill(pressed: Bool, lit: Bool) -> Color {
        if primary {
            if pressed { return Color.adaptive(light: (0.22, 0.20, 0.66), dark: (0.28, 0.27, 0.72)) }
            if lit { return Color.adaptive(light: (0.35, 0.32, 0.86), dark: (0.40, 0.39, 0.90)) }
            return Color.adaptive(light: (0.30, 0.27, 0.80), dark: (0.36, 0.35, 0.86))
        }
        return Color.primary.opacity(pressed ? 0.20 : (lit ? 0.14 : 0.09))
    }

    private func stroke(pressed: Bool, lit: Bool, dark: Bool) -> Color {
        if primary { return dark ? Color.white.opacity(0.28) : Color.black.opacity(0.20) }
        return Color.primary.opacity((pressed || lit) ? 0.62 : 0.40)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let pressed = isEnabled && configuration.isPressed
        let lit = isEnabled && hovering
        let dark = scheme == .dark
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(primary ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .frame(minWidth: 64, minHeight: 28)
            .background { shape.fill(fill(pressed: pressed, lit: lit)) }
            .overlay { shape.strokeBorder(stroke(pressed: pressed, lit: lit, dark: dark), lineWidth: 1).allowsHitTesting(false) }
            .contentShape(shape)
            .scaleEffect(pressed && !reduceMotion ? 0.98 : 1)
            .opacity(isEnabled ? 1 : (primary ? 0.55 : 0.45))
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: lit)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: pressed)
    }
}

#endif
