import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import ImageIO

struct BrandPicker: View {
    let selectedID: String?
    let onPick: (Brand?) -> Void
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var catalog: [Brand] = []
    @State private var query = ""
    @State private var adding = false
    @State private var removing: Brand?
    @State private var error: String?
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
        NavigationStack {
            List {
                if query.isEmpty {
                    #if os(macOS)
                    macEntries
                    #else
                    Button { choose(nil) } label: { Label("Use Name Initial", systemImage:"textformat") }
                        .accessibilityIdentifier("brand.initial")
                    if !store.demo {
                        Button { adding = true } label: { Label("Add Custom Icon", systemImage:"plus.circle") }
                            .accessibilityIdentifier("brand.custom.add")
                    }
                    #endif
                }
                if !loaded {
                    if error == nil {
                        ProgressView("Loading Icon Library")
                            #if os(macOS)
                            .controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 12)
                            #endif
                    }
                    else { Button("Retry") { Task { await load() } } }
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
            .searchable(text: $query, prompt: "Search brands or products")
            #endif
            .navigationTitle("Subscription Icon")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("Done") { dismiss() }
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
            .alert("Delete Custom Icon?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { brand in
                Button("Cancel", role: .cancel) {}
                if usage(of: brand) == 0 {
                    Button("Delete Icon", role: .destructive) { Task { await removeCustom(brand) } }
                }
            } message: { brand in
                let count = usage(of: brand)
                if count > 0 {
                    Text(count == 1 ? "1 subscription uses “\(brand.en)”. Change its icon first, then delete it." : "\(count) subscriptions use “\(brand.en)”. Change their icons first, then delete it.")
                } else if selectedID == brand.id {
                    Text("After deleting “\(brand.en)”, this draft will use the name’s initial and the picker will close.")
                } else {
                    Text("No subscriptions use “\(brand.en)”. This can’t be undone.")
                }
            }
            #else
            .confirmationDialog("Delete This Custom Icon?", isPresented: Binding(get:{removing != nil},set:{if !$0 {removing=nil}}), presenting:removing) { brand in
                Button("Delete “" + brand.en + "”",role:.destructive) {
                    Task { await removeCustom(brand) }
                }
            }
            #endif
            .alert("Icon Library",isPresented: Binding(get:{error != nil},set:{if !$0 {error=nil}})) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func removeCustom(_ brand: Brand) async {
        do {
            _ = try await store.mutate("DELETE", "/api/brands/custom/" + brand.id, [:])
            if selectedID == brand.id { choose(nil) } else { await load() }
        } catch { self.error = error.localizedDescription }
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
            TextField(catalog.isEmpty ? "Search names, aliases, or products" : "Search all \(catalog.count) icons by name or alias", text: $query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onExitCommand { if query.isEmpty { dismiss() } else { query = "" } }
                .accessibilityIdentifier("brand.search")
            if !query.isEmpty {
                Button { query = ""; searchFocused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Color.secondary.opacity(0.10), in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1))
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
    }

    /// "Use Name Initial" and "Add Custom Icon" live in separate sections; the initial entry shows the current marker.
    @ViewBuilder private var macEntries: some View {
        Section("Default") {
            Button { choose(nil) } label: {
                HStack {
                    Label("Use Name Initial", systemImage: "textformat")
                    Spacer()
                    if selectedID == nil {
                        Label("Current", systemImage: "checkmark.circle.fill")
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
            Section("Custom") {
                Button { adding = true } label: { Label("Add Custom Icon", systemImage: "plus.circle") }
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
                Section("Custom") { ForEach(custom) { brand in row(brand) } }
            }
            let common: [Brand] = favorites.compactMap { id in catalog.first { $0.id == id } }
            #if os(macOS)
            Section("Popular") { macFavoriteGrid(common) }
            let builtins = catalog.filter { $0.custom != true }
            let shown = Array(builtins.prefix(visibleLimit))
            Section("All Brands · " + String(builtins.count)) {
                ForEach(shown) { brand in
                    row(brand, accessibilityID: favorites.contains(brand.id) ? "brand.catalog." + brand.id : nil)
                }
                if builtins.count > shown.count {
                    Button("Show More (" + String(builtins.count - shown.count) + " remaining), or search above") { visibleLimit += 200 }
                        .buttonStyle(.borderless).padding(.vertical, 3)
                }
            }
            #else
            Section("Popular") { ForEach(common) { brand in row(brand) } }
            let builtins = catalog.filter { $0.custom != true }
            Section("All Brands") { ForEach(builtins) { brand in row(brand) } }
            #endif
        } else {
            let term = needle
            let matches = catalog.filter { brand in
                let keys = [brand.en, brand.zh, brand.id] + brand.aliases
                return keys.contains { $0.localizedCaseInsensitiveContains(term) }
            }
            if matches.isEmpty { ContentUnavailableView.search(text: query) }
            else {
                Section("Search Results · " + String(matches.count)) {
                    #if os(macOS)
                    ForEach(matches.prefix(visibleLimit)) { brand in row(brand) }
                    if matches.count > visibleLimit {
                        Button("Show More Results (" + String(matches.count - visibleLimit) + " remaining)") { visibleLimit += 200 }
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
        catch { self.error = error.localizedDescription }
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
                    Label("Current", systemImage: "checkmark.circle.fill")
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
                Button("Delete Custom Icon", role: .destructive) { removing = brand }
            }
        }
        #else
        .swipeActions {
            if brand.custom == true && !store.demo {
                Button("Delete",role:.destructive) { removing = brand }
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

private struct ImportedMark {
    let mime: String
    let bytes: Data
    static func load(_ data: Data, svg: Bool) throws -> ImportedMark {
        if svg {
            guard data.count <= 1024*1024 else { throw LocalIssue("SVG icons can be up to 1 MB.") }
            return ImportedMark(mime:"image/svg+xml",bytes:data)
        }
        guard data.count <= 8*1024*1024,
              let src = CGImageSourceCreateWithData(data as CFData,nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
                                                                      kCGImageSourceCreateThumbnailWithTransform:true,
                                                                      kCGImageSourceThumbnailMaxPixelSize:448] as CFDictionary) else {
            throw LocalIssue("Choose a valid image under 8 MB.")
        }
        let w=thumb.width,h=thumb.height
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { throw LocalIssue("Couldn’t read the image.") }
        ctx.draw(thumb,in:CGRect(x:0,y:0,width:w,height:h))
        let bytes = NSMutableData()
        guard let output = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else {
            throw LocalIssue("Couldn’t convert the image.")
        }
        CGImageDestinationAddImage(dest, output, nil)
        guard CGImageDestinationFinalize(dest) else { throw LocalIssue("Couldn’t write the image.") }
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
    @State private var error: String?
    @State private var saving = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Display Name",text:$en)
                    TextField("Chinese Name (Optional)",text:$zh)
                }
                Section {
                    Button("Choose SVG or Image File") { file = true }
                    PhotosPicker(selection:$photo,matching:.images) { Label("Choose from Photos",systemImage:"photo") }
                    if artwork != nil { Label(filename,systemImage:"checkmark.circle").foregroundStyle(.secondary) }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(minWidth: 420, idealWidth: 480, maxWidth: 560, minHeight: 300, idealHeight: 360, maxHeight: 520)
            #endif
            .navigationTitle("Custom Icon")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("Cancel") { dismiss() }
                        #if os(macOS)
                        .keyboardShortcut(.cancelAction)
                        #endif
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button("Add") { Task { await save() } }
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
                    guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max) <= 8*1024*1024 else { throw LocalIssue("The file is too large.") }
                    artwork = try ImportedMark.load(Data(contentsOf:url),svg:url.pathExtension.lowercased()=="svg")
                    filename = url.lastPathComponent
                    if en.isEmpty { en = url.deletingPathExtension().lastPathComponent }
                    error = nil
                } catch { if (error as NSError).code != NSUserCancelledError { self.error = error.localizedDescription } }
            }
            .task(id:photo) {
                guard let photo else { return }
                do {
                    guard let data = try await photo.loadTransferable(type:Data.self) else { throw LocalIssue("Couldn’t read the photo.") }
                    let mark = try ImportedMark.load(data,svg:false)
                    guard !Task.isCancelled else { return }
                    artwork = mark; filename = "Selected Photo"; error = nil
                } catch { self.error = error.localizedDescription }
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
        } catch { self.error = error.localizedDescription }
    }
}
