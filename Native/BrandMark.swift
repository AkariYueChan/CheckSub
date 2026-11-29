import SwiftUI
import ImageIO

private final class Artwork {
    let image: CGImage
    let plate: String
    init(_ image: CGImage, _ plate: String) { self.image = image; self.plate = plate }
}

private enum NativeArt {
    static let cache: NSCache<NSString,Artwork> = {
        let cache = NSCache<NSString,Artwork>()
        cache.totalCostLimit = 16 * 1024 * 1024
        return cache
    }()

    static func load(id: String, plate: String?, dark: Bool, generation: Int) async -> Artwork? {
        let appearance = dark ? "dark" : "light"
        let cacheKey = ("\(generation)/" + appearance + "/" + id) as NSString
        if let value = cache.object(forKey: cacheKey) { return value }
        let path = id.hasPrefix("custom-") ? "/custom-logos/" + id : "/brands/" + id + ".svg"
        guard let bytes = try? await NativeLedger.bytes("artwork", [path, appearance]), !bytes.isEmpty, !Task.isCancelled else { return nil }
        return await Task.detached(priority: .utility) {
            let png = bytes.starts(with: [0x89,0x50,0x4e,0x47])
            let image: CGImage?
            if png, let source = CGImageSourceCreateWithData(bytes as CFData, nil) {
                image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            } else {
                image = SVGRenderer.render(bytes, pixels: 144)
            }
            guard let image else { return nil as Artwork? }
            let mode = png && !dark ? classify(image) : (plate ?? classify(image))
            let art = Artwork(image, mode)
            cache.setObject(art, forKey: cacheKey, cost: image.bytesPerRow * image.height)
            return art
        }.value
    }

    /// Uploaded logos lack database annotations. Compare their visible ink against both dark-mode surfaces.
    static func classify(_ image: CGImage) -> String {
        let side = 40
        var pixels = [UInt8](repeating: 0, count: side*side*4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side*4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0,y: 0,width: side,height: side))
            return true
        }
        guard drawn else { return "mist" }
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value/12.92 : pow((value+0.055)/1.055,2.4) }
        func contrast(_ a: Double, _ b: Double) -> Double { (max(a,b)+0.05)/(min(a,b)+0.05) }
        var ink = 0.0, black = 0.0, white = 0.0, night = 0.0, mist = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[i+3])
            if alpha < 20 { continue }
            let r=Double(pixels[i])/alpha, g=Double(pixels[i+1])/alpha, b=Double(pixels[i+2])/alpha
            let low=min(r,g,b), high=max(r,g,b), weight=alpha/255
            ink += weight
            if high < 0.24 && high-low < 0.04 { black += weight }
            if low > 0.82 && high-low < 0.07 { white += weight }
            let lum = 0.2126*linear(r) + 0.7152*linear(g) + 0.0722*linear(b)
            night += weight*min(4.5,contrast(lum,0.022))
            mist += weight*min(4.5,contrast(lum,0.525))
        }
        if ink > 0 && ink < 0.96*Double(side*side) {
            if black >= 0.998*ink { return "mono" }
            if white >= 0.99*ink { return "white" }
        }
        return mist > night + 0.48*ink ? "mist" : "night"
    }
}

struct BrandMark: View {
    let id: String?
    let plate: String?
    let name: String
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: LedgerStore
    @State private var loaded: Artwork?
    @State private var loadedID: String?
    var body: some View {
        let art = loadedID == id ? loaded : nil
        let mode = art?.plate ?? plate ?? "night"
        let night = Color(red: 34/255, green: 41/255, blue: 54/255)
        let mist = Color(red: 184/255, green: 192/255, blue: 207/255)
        let shape = RoundedRectangle(cornerRadius: size*0.24, style: .continuous)
        ZStack {
            if let art {
                shape.fill(scheme == .dark ? (mode == "mist" ? mist : night) : (mode == "white" ? night : .white))
                Image(decorative: art.image, scale: 1)
                    .renderingMode(mode == "mono" && scheme == .dark ? .template : .original)
                    .resizable().scaledToFit().foregroundStyle(.white).padding(size*0.15)
            } else {
                shape.fill(Color.indigo.opacity(0.12))
                Text(String(name.prefix(1)).uppercased()).font(.system(size: size*0.47, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
            }
        }
        .overlay(shape.strokeBorder(Color.primary.opacity(0.11),lineWidth: 0.7))
        .frame(width:size,height:size).accessibilityHidden(true)
        .task(id: (id ?? "") + (scheme == .dark ? "/dark" : "/light") + "/\(store.importGeneration)") {
            guard let id else { loaded = nil; loadedID = nil; return }
            let value = await NativeArt.load(id: id, plate: plate, dark: scheme == .dark, generation: store.importGeneration)
            guard !Task.isCancelled else { return }
            loaded = value; loadedID = id
        }
    }
}

/// UnionPay and JCB show the real logos bundled in App/resources/logos.sqlite3 (iconify-logos, CC0-1.0).
/// The drawing below is their fallback and covers the other networks, at any size on a 3:2 card.
/// Colours and shapes follow the bundled brand artwork in App/resources/logos.sqlite3:
/// unionpay (three slanted bands #E21836 / #00447C / #007B84) and jcb (three rounded columns,
/// blue #1F286F→#006FBC, red #6C2C2F→#E60039, green #007940→#5CB531). Recognition rules match the web ledger.
struct CardNetworkMark: View {
    let network: String
    @Environment(\.colorScheme) private var scheme

    @State private var loadedID: String?
    @State private var loaded: Artwork?

    enum Network { case unionpay, visa, mastercard, amex, jcb, generic }

    private static let rules: [(network: Network, codes: [String], names: [String])] = [
        (.unionpay, ["cup", "up"], ["银联", "銀聯", "unionpay", "chinaunionpay"]),
        (.visa, [], ["visa", "维萨", "威士"]),
        (.mastercard, ["mc", "master"], ["mastercard", "万事达", "萬事達"]),
        (.amex, ["ae"], ["amex", "americanexpress", "美国运通", "美國運通", "运通", "運通"]),
        (.jcb, [], ["jcb", "japancreditbureau", "吉士美"]),
    ]

    /// Canonical network name for text; nil when the network is not recognised.
    static func displayName(_ network: String) -> String? {
        switch classify(network) {
        case .unionpay: return L10n.text("UnionPay", "银联 UnionPay")
        case .visa: return "Visa"
        case .mastercard: return "Mastercard"
        case .amex: return "American Express"
        case .jcb: return "JCB"
        case .generic: return nil
        }
    }

    static func classify(_ network: String) -> Network {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "._-&·・/"))
        let folded = network.precomposedStringWithCompatibilityMapping.lowercased()
        let key = String(String.UnicodeScalarView(folded.unicodeScalars.filter { !separators.contains($0) }))
        let match = rules.first { rule in rule.codes.contains(key) || rule.names.contains { key.contains($0) } }
        return match?.network ?? .generic
    }

    var body: some View {
        let kind = Self.classify(network)
        let dark = scheme == .dark
        let id = kind == .unionpay ? "unionpay" : (kind == .jcb ? "jcb" : nil)
        Group {
            if id != nil, id == loadedID, let art = loaded?.image {
                GeometryReader { proxy in
                    let h = proxy.size.height
                    let shape = RoundedRectangle(cornerRadius: h * 0.16, style: .continuous)
                    ZStack {
                        shape.fill(Color.white)
                        if kind == .unionpay && h < 20 {
                            Canvas { context, size in Self.drawCompactUnionPay(in: &context, size: size) }
                                .clipShape(shape)
                        }
                        Image(decorative: art, scale: 1)
                            .resizable().interpolation(.high).scaledToFit()
                            .padding(max(1, h * (h < 20 ? 0.03 : 0.07)))
                            .opacity(kind == .unionpay && h < 20 ? 0 : 1)
                    }
                    .overlay(shape.strokeBorder(dark ? Color.white.opacity(0.32) : Color.black.opacity(0.14),
                                                lineWidth: max(0.5, h / 40)))
                }
            } else {
                Canvas { context, size in Self.draw(kind, in: &context, size: size, dark: dark) }
            }
        }
        .aspectRatio(1.5, contentMode: .fit)
        .frame(idealWidth: 36, idealHeight: 24)
        .accessibilityHidden(true)
        .task(id: id) {
            guard let id else { loaded = nil; loadedID = nil; return }
            let artwork = await NativeArt.load(id: id, plate: nil, dark: false, generation: 0)
            guard !Task.isCancelled else { return }
            loaded = artwork
            loadedID = id
        }
    }

    /// 14-19pt tall: full-bleed UnionPay bands with a large 银联 label, because the real logo's small print cannot be read at this size.
    private static func drawCompactUnionPay(in context: inout GraphicsContext, size: CGSize) {
        let w = size.width, h = size.height
        func band(_ topLeft: CGFloat, _ topRight: CGFloat) -> Path {
            Path { path in
                path.move(to: CGPoint(x: topLeft * w, y: 0))
                path.addLine(to: CGPoint(x: topRight * w, y: 0))
                path.addLine(to: CGPoint(x: (topRight - 0.14) * w, y: h))
                path.addLine(to: CGPoint(x: (topLeft - 0.14) * w, y: h))
                path.closeSubpath()
            }
        }
        context.fill(band(0.14, 0.47), with: .color(hex(0xE21836)))
        context.fill(band(0.47, 0.76), with: .color(hex(0x00447C)))
        context.fill(band(0.76, 1.0), with: .color(hex(0x007B84)))
        let label = context.resolve(Text(verbatim: "银联").font(.system(size: h * 0.52, weight: .heavy)).foregroundStyle(.white))
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.4), radius: 0.5, x: 0, y: 0.3))
            layer.draw(label, at: CGPoint(x: w * 0.5, y: h * 0.52), anchor: .center)
        }
    }

    private static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    /// Coordinates below use the 48 × 32 grid of the web ledger's network sprite.
    private static func draw(_ kind: Network, in context: inout GraphicsContext, size: CGSize, dark: Bool) {
        let w = size.width, h = size.height
        func x(_ value: CGFloat) -> CGFloat { value / 48 * w }
        func y(_ value: CGFloat) -> CGFloat { value / 32 * h }
        let card = RoundedRectangle(cornerRadius: h * 0.16, style: .continuous).path(in: CGRect(origin: .zero, size: size))
        let paper = Color.white
        let showText = h >= 18
        func label(_ text: String, _ size: CGFloat, _ weight: Font.Weight, italic: Bool = false) -> GraphicsContext.ResolvedText {
            var font = Font.system(size: size, weight: weight)
            if italic { font = font.italic() }
            return context.resolve(Text(text).font(font).foregroundStyle(.white))
        }

        switch kind {
        case .unionpay:
            context.fill(card, with: .color(paper))
            let left = x(4), top = y(5), width = x(40), height = y(22)
            func band(_ tl: CGFloat, _ tr: CGFloat, _ br: CGFloat, _ bl: CGFloat) -> Path {
                Path { path in
                    path.move(to: CGPoint(x: left + tl * width, y: top))
                    path.addLine(to: CGPoint(x: left + tr * width, y: top))
                    path.addLine(to: CGPoint(x: left + br * width, y: top + height))
                    path.addLine(to: CGPoint(x: left + bl * width, y: top + height))
                    path.closeSubpath()
                }
            }
            context.fill(band(0.117, 0.492, 0.380, 0.000), with: .color(hex(0xE21836)))
            context.fill(band(0.346, 0.710, 0.605, 0.230), with: .color(hex(0x00447C)))
            context.fill(band(0.620, 1.000, 0.880, 0.503), with: .color(hex(0x007B84)))
            if showText {
                context.draw(label("银联", y(9.5), .heavy), at: CGPoint(x: x(24), y: y(16)), anchor: .center)
            }
        case .jcb:
            context.fill(card, with: .color(paper))
            let columns: [(UInt32, UInt32, String)] = [(0x1F286F, 0x006FBC, "J"), (0x6C2C2F, 0xE60039, "C"), (0x007940, 0x5CB531, "B")]
            let gap = x(1.25), columnWidth = (x(34) - 2 * gap) / 3
            for (index, column) in columns.enumerated() {
                let rect = CGRect(x: x(7) + CGFloat(index) * (columnWidth + gap), y: y(5), width: columnWidth, height: y(22))
                let shape = RoundedRectangle(cornerRadius: columnWidth * 0.34, style: .continuous).path(in: rect)
                context.fill(shape, with: .linearGradient(Gradient(colors: [hex(column.0), hex(column.1)]),
                                                         startPoint: CGPoint(x: rect.minX, y: rect.midY),
                                                         endPoint: CGPoint(x: rect.maxX, y: rect.midY)))
                if showText {
                    context.draw(label(column.2, y(11), .black), at: CGPoint(x: rect.midX, y: rect.midY + y(1.5)), anchor: .center)
                }
            }
        case .visa:
            context.fill(card, with: .color(hex(0x1A1F71)))
            if showText {
                context.draw(label("VISA", y(13.5), .black, italic: true), at: CGPoint(x: x(24), y: y(15)), anchor: .center)
            }
            var stripe = Path()
            stripe.move(to: CGPoint(x: x(10), y: y(24)))
            stripe.addLine(to: CGPoint(x: x(38), y: y(24)))
            context.stroke(stripe, with: .color(hex(0xF7B600)), style: StrokeStyle(lineWidth: y(2.2), lineCap: .round))
        case .mastercard:
            context.fill(card, with: .color(paper))
            let red = Path(ellipseIn: CGRect(x: x(24) - y(14), y: y(7), width: y(18), height: y(18)))
            let orange = Path(ellipseIn: CGRect(x: x(24) - y(4), y: y(7), width: y(18), height: y(18)))
            context.fill(red, with: .color(hex(0xEB001B)))
            context.fill(orange, with: .color(hex(0xF79E1B)))
            context.drawLayer { layer in
                layer.clip(to: red)
                layer.fill(orange, with: .color(hex(0xFF5F00)))
            }
        case .amex:
            context.fill(card, with: .color(hex(0x016FD0)))
            let box = RoundedRectangle(cornerRadius: y(1.5)).path(in: CGRect(x: x(5.5), y: y(8.5), width: x(37), height: y(15)))
            context.stroke(box, with: .color(.white), lineWidth: max(0.75, y(1.4)))
            if showText {
                context.draw(label("AMEX", y(10), .black), at: CGPoint(x: x(24), y: y(16)), anchor: .center)
            }
        case .generic:
            context.fill(card, with: .color(hex(0x4A55D6)))
            context.drawLayer { layer in
                layer.clip(to: card)
                layer.fill(Path(CGRect(x: 0, y: y(8), width: w, height: y(5))), with: .color(hex(0x2F379C)))
            }
            let chip = RoundedRectangle(cornerRadius: y(1.5)).path(in: CGRect(x: x(6), y: y(17), width: x(9), height: y(7)))
            context.fill(chip, with: .color(hex(0xF4C95D)))
            var lines = Path()
            lines.move(to: CGPoint(x: x(21), y: y(22))); lines.addLine(to: CGPoint(x: x(29), y: y(22)))
            lines.move(to: CGPoint(x: x(32), y: y(22))); lines.addLine(to: CGPoint(x: x(42), y: y(22)))
            context.stroke(lines, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: y(2), lineCap: .round))
        }

        // A light hairline keeps white and navy cards readable against both light and dark surfaces.
        context.stroke(card, with: .color(dark ? .white.opacity(0.32) : .black.opacity(0.14)), lineWidth: max(0.5, h / 40))
    }
}
