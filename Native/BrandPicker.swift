import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import ImageIO

struct BrandPicker: View {
    let selectedID: String?
    let onPick: (Brand?) -> Void
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale // read in body: the picker re-renders its text when the interface language changes
    @State private var catalog: [Brand] = []
    @State private var query = ""
    @State private var adding = false
    @State private var removing: Brand?
    @State private var error: Error?
    @State private var loaded = false
    @State private var visibleLimit = 120
    @FocusState private var searchFocused: Bool

    private let favorites = ["apple-music","icloud","netflix","deepseek","spotify","openai","bahamut-anime","workbuddy"]
    private func choose(_ brand: Brand?) { onPick(brand); dismiss() }

    #if os(macOS)
    private let markSize: CGFloat = 34
    private let secondaryFont: Font = .subheadline
    #else
    private let markSize: CGFloat = 38
    private let secondaryFont: Font = .caption
    #endif

    var body: some View {
        let _ = locale
        NavigationStack {
            List {
                if query.isEmpty {
                    #if os(macOS)
                    macEntries
                    #else
                    Button { choose(nil) } label: { Label(L10n.text("Use Name Initial", "使用名称首字"), systemImage:"textformat") }
                        .accessibilityIdentifier("brand.initial")
                    if !store.demo {
                        Button { adding = true } label: { Label(L10n.text("Add Custom Icon", "添加自定义图标"), systemImage:"plus.circle") }
                            .accessibilityIdentifier("brand.custom.add")
                    }
                    #endif
                }
                if !loaded {
                    if error == nil {
                        ProgressView(L10n.text("Loading Icon Library", "正在读取图标库"))
                            #if os(macOS)
                            .controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 12)
                            #endif
                    }
                    else { Button(L10n.text("Retry", "重新读取")) { Task { await load() } } }
                } else {
                    catalogSections
                }
            }
            #if os(macOS)
            .listStyle(.inset)
            .frame(minWidth: 440, idealWidth: 520, maxWidth: 600, minHeight: 420, idealHeight: 600, maxHeight: 760)
            #endif
            #if os(macOS)
            .safeAreaInset(edge: .top, spacing: 0) { macSearchBar }
            .onChange(of: query) { _, _ in visibleLimit = 120 }
            #else
            .searchable(text: $query, prompt: L10n.text("Search brands or products", "搜索中英文名称或产品"))
            #endif
            .navigationTitle(L10n.text("Subscription Icon", "订阅图标"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(L10n.text("Done", "关闭")) { dismiss() }
                        #if os(macOS)
                        .keyboardShortcut(.cancelAction)
                        #endif
                }
            }
            .task { await load() }
            .sheet(isPresented:$adding) {
                CustomBrandForm { new in adding = false; choose(new) }
            }
            #if os(macOS)
            .alert(L10n.text("Delete Custom Icon?", "删除自定义图标？"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { brand in
                Button(L10n.text("Cancel", "取消"), role: .cancel) {}
                if usage(of: brand) == 0 {
                    Button(L10n.text("Delete Icon", "删除图标"), role: .destructive) { Task { await removeCustom(brand) } }
                }
            } message: { brand in
                let count = usage(of: brand)
                if count > 0 {
                    Text(L10n.text(count == 1 ? "1 subscription uses “\(brand.en)”. Change its icon first, then delete it." : "\(count) subscriptions use “\(brand.en)”. Change their icons first, then delete it.", "有 \(count) 个订阅正在使用「\(brand.en)」。先为这些订阅更换图标，再删除。"))
                } else if selectedID == brand.id {
                    Text(L10n.text("After deleting “\(brand.en)”, this draft will use the name’s initial and the picker will close.", "删除「\(brand.en)」后，这份草稿将使用名称首字，图标选择器会关闭。"))
                } else {
                    Text(L10n.text("No subscriptions use “\(brand.en)”. This can’t be undone.", "目前没有订阅使用「\(brand.en)」。删除后无法撤销。"))
                }
            }
            #else
            .confirmationDialog(L10n.text("Delete This Custom Icon?", "删除这个自定义图标？"), isPresented: Binding(get:{removing != nil},set:{if !$0 {removing=nil}}), presenting:removing) { brand in
                Button(L10n.text("Delete “" + brand.en + "”", "删除「" + brand.en + "」"),role:.destructive) {
                    Task { await removeCustom(brand) }
                }
            }
            #endif
            .alert(L10n.text("Icon Library", "图标库"),isPresented: Binding(get:{error != nil},set:{if !$0 {error=nil}})) { Button(L10n.text("OK", "好")) {} } message: { Text(error?.localizedDescription ?? "") }
        }
    }
    private func removeCustom(_ brand: Brand) async {
        do {
            _ = try await store.mutate("DELETE", "/api/brands/custom/" + brand.id, [:])
            if selectedID == brand.id { choose(nil) } else { await load() }
        } catch { self.error = error }
    }

    private var needle: String { query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    #if os(macOS)
    private func usage(of brand: Brand) -> Int {
        guard let d = store.dashboard else { return 0 }
        return (d.subscriptions + d.archived_prepaid).filter { $0.logo_id == brand.id }.count
    }

    /// Full-width search under the title: matches Chinese and English names, aliases and ids across the whole library (not limited by batched display); Esc clears first, then closes.
    private var macSearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(catalog.isEmpty ? L10n.text("Search names, aliases, or products", "搜索中英文名称、别名或产品") : L10n.text("Search all \(catalog.count) icons by name or alias", "搜索全部 \(catalog.count) 个图标：中英文名称、别名或产品"), text: $query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onExitCommand { if query.isEmpty { dismiss() } else { query = "" } }
                .accessibilityIdentifier("brand.search")
            if !query.isEmpty {
                Button { query = ""; searchFocused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.text("Clear Search", "清空搜索"))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Color.secondary.opacity(0.10), in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1))
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
    }

    /// L10n.text("Use Name Initial", "使用名称首字") and L10n.text("Add Custom Icon", "添加自定义图标") live in separate sections; the initial entry shows the current marker.
    @ViewBuilder private var macEntries: some View {
        Section(L10n.text("Default", "默认")) {
            Button { choose(nil) } label: {
                HStack {
                    Label(L10n.text("Use Name Initial", "使用名称首字"), systemImage: "textformat")
                    Spacer()
                    if selectedID == nil {
                        Label(L10n.text("Current", "当前"), systemImage: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.tabSelectedText)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.vertical, 3)
            .accessibilityAddTraits(selectedID == nil ? [.isSelected] : [])
            .accessibilityIdentifier("brand.initial")
        }
        if !store.demo {
            Section(L10n.text("Custom", "自定义")) {
                Button { adding = true } label: { Label(L10n.text("Add Custom Icon", "添加自定义图标"), systemImage: "plus.circle") }
                    .buttonStyle(.borderless).padding(.vertical, 3)
                    .accessibilityIdentifier("brand.custom.add")
            }
        }
    }

    /// Popular brands: adaptive compact grid; the selected item has a bold outline and a small checkmark.
    private func macFavoriteGrid(_ items: [Brand]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
            ForEach(items) { brand in
                MacFavoriteBrand(brand: brand, selected: brand.id == selectedID) { choose(brand) }
            }
        }
        .padding(.vertical, 4)
    }
    #endif

    @ViewBuilder private var catalogSections: some View {
        if needle.isEmpty {
            let custom = catalog.filter { $0.custom == true }
            if !custom.isEmpty {
                Section(L10n.text("Custom", "自定义")) { ForEach(custom) { brand in row(brand) } }
            }
            let common: [Brand] = favorites.compactMap { id in catalog.first { $0.id == id } }
            #if os(macOS)
            Section(L10n.text("Popular", "常用")) { macFavoriteGrid(common) }
            let builtins = catalog.filter { $0.custom != true }
            let shown = Array(builtins.prefix(visibleLimit))
            Section(L10n.text("All Brands · ", "全部品牌 · ") + String(builtins.count)) {
                ForEach(shown) { brand in
                    row(brand, accessibilityID: favorites.contains(brand.id) ? "brand.catalog." + brand.id : nil)
                }
                if builtins.count > shown.count {
                    Button(L10n.text("Show More (\(builtins.count - shown.count) remaining), or search above", "显示更多（还有 \(builtins.count - shown.count) 个），或在上方搜索全库")) { visibleLimit += 200 }
                        .buttonStyle(.borderless).padding(.vertical, 3)
                }
            }
            #else
            Section(L10n.text("Popular", "常用")) { ForEach(common) { brand in row(brand) } }
            let builtins = catalog.filter { $0.custom != true }
            Section(L10n.text("All Brands", "全部品牌")) { ForEach(builtins) { brand in row(brand) } }
            #endif
        } else {
            let term = needle
            let matches = catalog.filter { brand in
                let keys = [brand.en, brand.zh, brand.id] + brand.aliases
                return keys.contains { $0.localizedCaseInsensitiveContains(term) }
            }
            if matches.isEmpty { ContentUnavailableView.search(text: query) }
            else {
                Section(L10n.text("Search Results · ", "搜索结果 · ") + String(matches.count)) {
                    #if os(macOS)
                    ForEach(matches.prefix(visibleLimit)) { brand in row(brand) }
                    if matches.count > visibleLimit {
                        Button(L10n.text("Show More Results (\(matches.count - visibleLimit) remaining)", "显示更多结果（还有 \(matches.count - visibleLimit) 个）")) { visibleLimit += 200 }
                            .buttonStyle(.borderless)
                    }
                    #else
                    ForEach(matches) { brand in row(brand) }
                    #endif
                }
            }
        }
    }

    private func load() async {
        do { catalog = try await store.brands(); loaded = true; error = nil }
        catch { self.error = error }
    }
    private func row(_ brand: Brand, accessibilityID: String? = nil) -> some View {
        Button { choose(brand) } label: {
            HStack(spacing:12) {
                BrandMark(id: brand.id, plate: brand.dark_plate, name: brand.en, size: markSize)
                VStack(alignment:.leading,spacing:2) {
                    Text(brand.en).font(.body.weight(.medium))
                    if !brand.zh.isEmpty { Text(brand.zh).font(secondaryFont).foregroundStyle(.secondary) }
                }
                Spacer()
                if brand.id == selectedID {
                    #if os(macOS)
                    Label(L10n.text("Current", "当前"), systemImage: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.tabSelectedText)
                    #else
                    Image(systemName:"checkmark").foregroundStyle(.tint)
                    #endif
                }
            }
            #if os(macOS)
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(brand.id == selectedID ? Color.indigo.opacity(0.12) : Color.clear, in: .rect(cornerRadius: 8))
            #endif
            .contentShape(Rectangle())
        }
        #if os(macOS)
        .buttonStyle(MacTargetFeedback(shape: RoundedRectangle(cornerRadius: 8)))
        #else
        .buttonStyle(.plain)
        #endif
        .accessibilityIdentifier(accessibilityID ?? ("brand." + brand.id))
        .accessibilityAddTraits(brand.id == selectedID ? [.isSelected] : [])
        #if os(macOS)
        .contextMenu {
            if brand.custom == true && !store.demo {
                Button(L10n.text("Delete Custom Icon", "删除自定义图标"), role: .destructive) { removing = brand }
            }
        }
        #else
        .swipeActions {
            if brand.custom == true && !store.demo {
                Button(L10n.text("Delete", "删除"),role:.destructive) { removing = brand }
            }
        }
        #endif
    }
}

#if os(macOS)
private struct MacFavoriteBrand: View {
    let brand: Brand
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) { tile }
            .buttonStyle(.plain)
            .help(title)
            .accessibilityLabel(title)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .accessibilityIdentifier("brand." + brand.id)
    }

    private var title: String {
        brand.zh.isEmpty || brand.zh == brand.en ? brand.en : brand.en + " · " + brand.zh
    }

    private var tile: some View {
        HStack(spacing: 6) {
            BrandMark(id: brand.id, plate: brand.dark_plate, name: brand.en, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(brand.en).font(.system(size: 13, weight: .semibold))
                if !brand.zh.isEmpty && brand.zh != brand.en {
                    Text(brand.zh).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.tabSelectedText)
                    .font(.system(size: 14))
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(selected ? Color.tabSelectedFill : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.tabSelectedText : Color.secondary.opacity(0.25), lineWidth: selected ? 2 : 1)
        }
        .contentShape(Rectangle())
    }
}
#endif

private struct BrandIssue: LocalizedError {
    let en: String
    let zh: String
    init(_ en: String, _ zh: String) { self.en = en; self.zh = zh }
    var errorDescription: String? { L10n.text(en, zh) }
}

private struct ImportedMark {
    let mime: String
    let bytes: Data
    static func load(_ data: Data, svg: Bool) throws -> ImportedMark {
        if svg {
            guard data.count <= 1024*1024 else { throw BrandIssue("SVG icons can be up to 1 MB.", "SVG 图标最大为 1 MB。") }
            return ImportedMark(mime:"image/svg+xml",bytes:data)
        }
        guard data.count <= 8*1024*1024,
              let src = CGImageSourceCreateWithData(data as CFData,nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
                                                                      kCGImageSourceCreateThumbnailWithTransform:true,
                                                                      kCGImageSourceThumbnailMaxPixelSize:448] as CFDictionary) else {
            throw BrandIssue("Choose a valid image under 8 MB.", "请选择 8 MB 以内的有效图片。")
        }
        let w=thumb.width,h=thumb.height
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { throw BrandIssue("Couldn’t read the image.", "无法读取图像。") }
        ctx.draw(thumb,in:CGRect(x:0,y:0,width:w,height:h))
        let bytes = NSMutableData()
        guard let output = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else {
            throw BrandIssue("Couldn’t convert the image.", "无法转换图像。")
        }
        CGImageDestinationAddImage(dest, output, nil)
        guard CGImageDestinationFinalize(dest) else { throw BrandIssue("Couldn’t write the image.", "无法写入图像。") }
        return ImportedMark(mime: "image/png", bytes: bytes as Data)
    }
}

private struct CustomBrandForm: View {
    let onCreate: (Brand)->Void
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var en = ""
    @State private var zh = ""
    @State private var file = false
    @State private var photo: PhotosPickerItem?
    @State private var artwork: ImportedMark?
    @State private var filename = ""
    @State private var error: Error?
    @State private var saving = false
    @Environment(\.locale) private var locale
    var body: some View {
        let _ = locale
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.text("Display Name", "显示名称"),text:$en)
                    TextField(L10n.text("Chinese Name (Optional)", "中文名称（可选）"),text:$zh)
                }
                Section {
                    Button(L10n.text("Choose SVG or Image File", "从文件选择 SVG 或图片")) { file = true }
                    PhotosPicker(selection:$photo,matching:.images) { Label(L10n.text("Choose from Photos", "从照片选择"),systemImage:"photo") }
                    if artwork != nil { Label(filename.isEmpty ? L10n.text("Selected Photo", "已选照片") : filename,systemImage:"checkmark.circle").foregroundStyle(.secondary) }
                }
                if let error { Text(error.localizedDescription).foregroundStyle(.red) }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(minWidth: 420, idealWidth: 480, maxWidth: 560, minHeight: 300, idealHeight: 360, maxHeight: 520)
            #endif
            .navigationTitle(L10n.text("Custom Icon", "自定义图标"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(L10n.text("Cancel", "取消")) { dismiss() }
                        #if os(macOS)
                        .keyboardShortcut(.cancelAction)
                        #endif
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button(L10n.text("Add", "添加")) { Task { await save() } }
                        .disabled(saving || artwork == nil || en.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        #if os(macOS)
                        .keyboardShortcut(.defaultAction)
                        #endif
                }
            }
            .fileImporter(isPresented:$file,allowedContentTypes:[.svg,.image]) { result in
                do {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max) <= 8*1024*1024 else { throw BrandIssue("The file is too large.", "文件过大。") }
                    artwork = try ImportedMark.load(Data(contentsOf:url),svg:url.pathExtension.lowercased()=="svg")
                    filename = url.lastPathComponent
                    if en.isEmpty { en = url.deletingPathExtension().lastPathComponent }
                    error = nil
                } catch { if (error as NSError).code != NSUserCancelledError { self.error = error } }
            }
            .task(id:photo) {
                guard let photo else { return }
                do {
                    guard let data = try await photo.loadTransferable(type:Data.self) else { throw BrandIssue("Couldn’t read the photo.", "无法读取照片。") }
                    let mark = try ImportedMark.load(data,svg:false)
                    guard !Task.isCancelled else { return }
                    artwork = mark; filename = ""; error = nil
                } catch { self.error = error }
            }
        }
    }
    private func save() async {
        guard !saving, let artwork else { return }
        saving = true; defer { saving = false }
        do {
            let row = try await store.mutate("POST","/api/brands/custom",["en":en,"zh":zh,"mime":artwork.mime,"data":artwork.bytes.base64EncodedString()])
            let brand = try JSONDecoder().decode(Brand.self,from:JSONSerialization.data(withJSONObject:row))
            onCreate(brand)
        } catch { self.error = error }
    }
}
