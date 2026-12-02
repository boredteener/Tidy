import SwiftUI
import Photos
import PhotosUI
import AVKit
import UIKit


enum Decision: String, Codable { case keep, remove }
struct Ledger: Codable {
    var decisions: [String: Decision] = [:]
    var deleted = 0
    var estimatedBytes: Double = 0
}
struct MonthGroup: Identifiable {
    let id: String
    let title: String
    let assets: [PHAsset]
}
struct UndoEntry {
    let id: String
    let previous: Decision?
    let favoriteBefore: Bool?
}
final class LibraryStore: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published var authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var months: [MonthGroup] = []
    @Published var ledger = Ledger()
    @Published var busy = false
    @Published var error: String?
    @Published var loaded = false
    @Published var theme: TidyTheme = TidyTheme(rawValue: UserDefaults.standard.string(forKey: "tidy.theme") ?? "") ?? .lavender {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "tidy.theme") }
    }
    @Published var measuredSizes: [String: Double] = [:]
    var accent: Color { theme.color }
    var libraryAssets: [PHAsset] { months.flatMap(\.assets) }
    func resolve(_ ids: [String]) -> [PHAsset] { ids.compactMap { all[$0] } }
    func canUndo(in assets: [PHAsset]) -> Bool {
        guard canUndo, let last = history.last else { return false }
        return assets.contains { $0.localIdentifier == last.id }
    }
    private let defaultsKey = "tidy.ledger.v1"
    private var all: [String: PHAsset] = [:]
    private var history: [UndoEntry] = []
    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode(Ledger.self, from: data) { ledger = saved }
        PHPhotoLibrary.shared().register(self)
    }
    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
    var allowed: Bool { authorization == .authorized || authorization == .limited }
    func refresh() {
        authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard allowed else { months = []; all = [:]; loaded = true; return }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        let fetched = PHAsset.fetchAssets(with: options)
        let cal = Calendar.current
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        var groups: [String: [PHAsset]] = [:]
        var names: [String: String] = [:]
        var order: [String] = []
        var index: [String: PHAsset] = [:]
        fetched.enumerateObjects { asset, _, _ in
            index[asset.localIdentifier] = asset
            let key: String
            let name: String
            if let date = asset.creationDate {
                let parts = cal.dateComponents([.year, .month], from: date)
                key = String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
                name = formatter.string(from: date)
            } else { key = "unknown"; name = "Undated" }
            if groups[key] == nil { order.append(key); groups[key] = []; names[key] = name }
            groups[key]?.append(asset)
        }
        all = index
        months = order.map { MonthGroup(id: $0, title: names[$0] ?? $0, assets: groups[$0] ?? []) }
        // Limited access can temporarily hide assets. Preserve their decisions.
        if authorization == .authorized {
            ledger.decisions = ledger.decisions.filter { index[$0.key] != nil }
            history.removeAll { index[$0.id] == nil }
        }
        save()
        loaded = true
    }
    func requestAccess() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
    }
    func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }
    func save() {
        if let data = try? JSONEncoder().encode(ledger) { UserDefaults.standard.set(data, forKey: defaultsKey) }
    }
    func assets(in key: String) -> [PHAsset] { months.first { $0.id == key }?.assets ?? [] }
    func pending(in key: String) -> [PHAsset] {
        assets(in: key).filter { ledger.decisions[$0.localIdentifier] == nil }
    }
    func reviewed(_ assets: [PHAsset]) -> Int { assets.filter { ledger.decisions[$0.localIdentifier] != nil }.count }
    var reviewedTotal: Int { ledger.deleted + all.values.filter { ledger.decisions[$0.localIdentifier] != nil }.count }
    var queued: [PHAsset] { months.flatMap(\.assets).filter { ledger.decisions[$0.localIdentifier] == .remove } }
    var canUndo: Bool { !history.isEmpty && !busy }
    func decide(_ asset: PHAsset, _ decision: Decision) {
        guard !busy, all[asset.localIdentifier] != nil else { return }
        let id = asset.localIdentifier
        history.append(UndoEntry(id: id, previous: ledger.decisions[id], favoriteBefore: nil))
        ledger.decisions[id] = decision
        save()
        feedback()
    }
    func favorite(_ asset: PHAsset) {
        guard !busy else { return }
        if asset.isFavorite { decide(asset, .keep); return }
        busy = true
        let id = asset.localIdentifier
        let previous = ledger.decisions[id]
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest(for: asset).isFavorite = true
        }) { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                if success {
                    self.history.append(UndoEntry(id: id, previous: previous, favoriteBefore: false))
                    self.ledger.decisions[id] = .keep
                    self.save(); self.feedback(); self.refresh()
                } else { self.error = error?.localizedDescription ?? "Couldn't favorite this item." }
            }
        }
    }
    func undo() {
        guard canUndo, let entry = history.last else { return }
        if let before = entry.favoriteBefore, let asset = all[entry.id] {
            busy = true
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest(for: asset).isFavorite = before
            }) { [weak self] success, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busy = false
                    if success { self.restore(entry); self.refresh() }
                    else { self.error = error?.localizedDescription ?? "Couldn't undo favorite." }
                }
            }
        } else { restore(entry) }
    }
    private func restore(_ entry: UndoEntry) {
        _ = history.popLast()
        ledger.decisions[entry.id] = entry.previous
        save(); feedback()
    }
    func rescue(_ asset: PHAsset) {
        guard !busy else { return }
        ledger.decisions[asset.localIdentifier] = .keep
        history.removeAll { $0.id == asset.localIdentifier }
        save()
    }
    func resetMonth(_ key: String) { resetReview(assets(in: key)) }
    func resetReview(_ assets: [PHAsset]) {
        guard !busy else { return }
        let ids = Set(assets.map(\.localIdentifier))
        for id in ids { ledger.decisions.removeValue(forKey: id) }
        history.removeAll { ids.contains($0.id) }
        save()
    }
    func estimate(_ asset: PHAsset) -> Double {
        if let measured = measuredSizes[asset.localIdentifier] { return measured }
        // Deliberately approximate: PhotoKit has no public cheap exact file-size API.
        if asset.mediaType == .video {
            let pixels = Double(asset.pixelWidth) * Double(asset.pixelHeight)
            return max(0, asset.duration) * max(250_000, pixels * 0.55)
        }
        return max(0, Double(asset.pixelWidth) * Double(asset.pixelHeight) * 0.23)
    }
    func bytes(_ count: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(min(max(count, 0), 9e15)), countStyle: .file)
    }
    var queuedBytes: Double { queued.reduce(0) { $0 + estimate($1) } }
    func deleteQueued() {
        guard !busy else { return }
        let targets = queued
        guard !targets.isEmpty else { return }
        let ids = Set(targets.map(\.localIdentifier))
        let total = targets.reduce(0) { $0 + estimate($1) }
        busy = true
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets(targets as NSArray)
        }) { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                if success {
                    self.ledger.deleted += targets.count
                    self.ledger.estimatedBytes += total
                    for id in ids { self.ledger.decisions.removeValue(forKey: id) }
                    self.history.removeAll { ids.contains($0.id) }
                    self.save(); self.refresh(); self.feedback()
                } else { self.error = error?.localizedDescription ?? "Deletion was cancelled or couldn't be completed." }
            }
        }
    }
    private func feedback() {
        if UserDefaults.standard.object(forKey: "tidy.haptics") as? Bool ?? true {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
    }
}

@main
struct TidyApp: App {
    @StateObject private var store = LibraryStore()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store).tint(store.accent)
                .onAppear { store.refresh() }
                .onChange(of: phase) { _, value in if value == .active { store.refresh() } }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: LibraryStore
    var body: some View {
        Group {
            if store.allowed {
                TabView {
                    NavigationStack { HomeView() }
                        .tabItem { Label("Home", systemImage: "house.fill") }
                    NavigationStack { CleanToolsView() }
                        .tabItem { Label("Clean", systemImage: "sparkles") }
                    NavigationStack { QueueView() }
                        .tabItem { Label("Review", systemImage: "tray.full") }
                        .badge(store.queued.count)
                    NavigationStack { StatsView() }
                        .tabItem { Label("Activity", systemImage: "chart.bar.xaxis") }
                }
            } else {
                VStack(spacing: 22) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 64, weight: .light)).foregroundStyle(store.accent)
                    Text("tidy.").font(.system(size: 52, weight: .heavy, design: .rounded))
                    Text("A little less clutter.").font(.title2.bold())
                    Text("Give Tidy access to your camera roll to sort photos and videos. Nothing is uploaded by Tidy, and nothing is deleted without your confirmation.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button(store.authorization == .notDetermined ? "Get started" : "Open Settings") {
                        if store.authorization == .notDetermined { store.requestAccess() }
                        else if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                }.padding(32)
            }
        }
        .alert("Tidy", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK", role: .cancel) { store.error = nil }
        } message: { Text(store.error ?? "") }
    }
}

struct HomeView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var settings = false
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("tidy.").font(.system(size: 42, weight: .heavy, design: .rounded))
                        Text("Make room for what matters.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { settings = true } label: {
                        Image(systemName: "gearshape").font(.title2).padding(12)
                            .background(.thinMaterial, in: Circle())
                    }.accessibilityLabel("Settings")
                }
                VStack(alignment: .leading, spacing: 8) {
                    Label("Ready for cleanup", systemImage: "sparkles").font(.subheadline.weight(.semibold))
                    Text(store.bytes(store.queuedBytes)).font(.system(size: 36, weight: .bold, design: .rounded))
                    Text("\(store.queued.count) items marked • estimated size").font(.footnote)
                    NavigationLink { QueueView() } label: {
                        Label("Review deletions", systemImage: "arrow.right").font(.subheadline.bold())
                            .padding(.vertical, 9).padding(.horizontal, 13)
                            .background(.white.opacity(0.2), in: Capsule())
                    }.buttonStyle(.plain)
                }.foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20).background(store.accent, in: RoundedRectangle(cornerRadius: 26))
                if store.authorization == .limited {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        Label("Limited photo access — manage in Settings", systemImage: "lock.shield")
                            .font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.bordered)
                }
                HStack {
                    Text("Your camera roll").font(.title2.bold())
                    Spacer()
                    Text("\(store.months.count) months").font(.caption).foregroundStyle(.secondary)
                }.padding(.top, 8)
                if store.months.isEmpty {
                    ContentUnavailableView("No photos yet", systemImage: "photo", description: Text("Your photos and videos will appear here."))
                }
                ForEach(store.months) { group in
                    NavigationLink { SwipeView(monthID: group.id, fallbackTitle: group.title) } label: {
                        MonthRow(group: group, count: store.reviewed(group.assets))
                    }.buttonStyle(.plain)
                }
            }.padding(18)
        }.background(Color(uiColor: .systemGroupedBackground))
            .navigationBarHidden(true)
            .refreshable { store.refresh() }
            .sheet(isPresented: $settings) { NavigationStack { SettingsView() } }
    }
}

struct MonthRow: View {
    @EnvironmentObject var store: LibraryStore
    let group: MonthGroup
    let count: Int
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                if let first = group.assets.first {
                    AssetImage(asset: first, thumbnail: true).frame(width: 52, height: 52)
                        .clipped().clipShape(RoundedRectangle(cornerRadius: 14))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.title).font(.headline)
                    Text("\(group.assets.count) items · \(count) reviewed").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: count == group.assets.count ? "checkmark.circle.fill" : "chevron.right")
                    .foregroundStyle(store.accent)
            }
            ProgressView(value: Double(count), total: Double(max(1, group.assets.count))).tint(store.accent)
        }.padding(14).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}

struct SwipeView: View {
    @EnvironmentObject var store: LibraryStore
    let monthID: String
    let fallbackTitle: String
    var selectedIDs: [String]? = nil
    @State private var drag = CGSize.zero
    @State private var showReset = false
    @State private var play = false
    var assets: [PHAsset] {
        if let ids = selectedIDs { return store.resolve(ids) }
        return store.assets(in: monthID)
    }
    var current: PHAsset? { assets.first { store.ledger.decisions[$0.localIdentifier] == nil } }
    var count: Int { store.reviewed(assets) }
    var body: some View {
        VStack(spacing: 15) {
            HStack {
                Text("\(count) of \(assets.count) reviewed").font(.subheadline.weight(.medium))
                Spacer()
                Button { withAnimation(.snappy) { store.undo() } } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }.disabled(!store.canUndo(in: assets))
            }
            ProgressView(value: Double(count), total: Double(max(1, assets.count))).tint(store.accent)
            if let asset = current {
                GeometryReader { proxy in
                    ZStack {
                        RoundedRectangle(cornerRadius: 24).fill(Color(uiColor: .secondarySystemGroupedBackground))
                        AssetImage(asset: asset, thumbnail: false)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                        if asset.mediaType == .video {
                            Button { play = true } label: {
                                Image(systemName: "play.circle.fill").font(.system(size: 58))
                                    .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.5))
                            }.accessibilityLabel("Play video")
                        }
                        if abs(drag.width) > 25 || drag.height < -40 {
                            Text(drag.height < -abs(drag.width) ? "FAVORITE" : drag.width > 0 ? "KEEP" : "DELETE")
                                .font(.title.bold()).padding(12)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                                .foregroundStyle(drag.height < -abs(drag.width) ? store.accent : drag.width > 0 ? .green : .red)
                                .frame(maxHeight: .infinity, alignment: .top).padding(18)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .offset(x: drag.width, y: drag.height * 0.5)
                    .rotationEffect(.degrees(Double(drag.width / 22)))
                    .gesture(DragGesture(minimumDistance: 15).onChanged { v in
                        guard !store.busy else { return }; drag = v.translation
                    }.onEnded { v in
                        let x = v.translation.width, y = v.translation.height
                        withAnimation(.snappy) {
                            drag = .zero
                            if y < -90 && abs(y) > abs(x) { store.favorite(asset) }
                            else if x > 85 { store.decide(asset, .keep) }
                            else if x < -85 { store.decide(asset, .remove) }
                        }
                    })
                    .id(asset.localIdentifier)
                    .sheet(isPresented: $play) { VideoPreview(asset: asset) }
                }
                HStack {
                    if let date = asset.creationDate { Text(date.formatted(date: .abbreviated, time: .omitted)) }
                    if asset.mediaType == .video { Text("· \(Int(asset.duration)) sec") }
                    Spacer()
                    Text(store.bytes(store.estimate(asset)) + (store.measuredSizes[asset.localIdentifier] == nil ? " est." : ""))
                    if asset.isFavorite { Image(systemName: "heart.fill").foregroundStyle(store.accent) }
                }.font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 22) {
                    action("Delete", "trash", .red) { store.decide(asset, .remove) }
                    action("Favorite", "heart", store.accent) { store.favorite(asset) }
                    action("Keep", "checkmark", .green) { store.decide(asset, .keep) }
                }.frame(maxWidth: .infinity).disabled(store.busy)
                Text("← delete  ·  ↑ favorite  ·  keep →").font(.caption).foregroundStyle(.secondary)
            } else {
                Spacer()
                Image(systemName: "checkmark.seal.fill").font(.system(size: 70)).foregroundStyle(store.accent)
                Text("All caught up!").font(.title.bold())
                Text(selectedIDs == nil ? "You've reviewed everything in this month." : "You've reviewed every item in this collection.").foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Review again") { showReset = true }.buttonStyle(.bordered)
                Spacer()
            }
            NavigationLink { QueueView() } label: {
                Text("Review \(store.queued.count) deletions").font(.headline)
                    .frame(maxWidth: .infinity).padding(13)
                    .background(store.accent.opacity(0.13), in: Capsule())
            }.buttonStyle(.plain).foregroundStyle(store.accent)
        }.padding(18)
            .navigationTitle(store.months.first { $0.id == monthID }?.title ?? fallbackTitle)
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Reset this review?", isPresented: $showReset, titleVisibility: .visible) {
                Button("Reset review", role: .destructive) { store.resetReview(assets) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("This clears keep and delete marks for these items across all cleaning categories. It doesn't restore deleted photos or remove favorites.") }
    }
    func action(_ title: String, _ symbol: String, _ color: Color, _ perform: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { perform() } } label: {
            VStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 24, weight: .semibold))
                    .frame(width: 60, height: 60).background(color.opacity(0.14), in: Circle())
                Text(title).font(.caption.weight(.semibold))
            }.foregroundStyle(color)
        }.buttonStyle(.plain)
    }
}

struct AssetImage: View {
    let asset: PHAsset
    let thumbnail: Bool
    @State private var image: UIImage?
    @State private var request: PHImageRequestID = PHInvalidImageRequestID
    @State private var failed = false
    @State private var generation = UUID()
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(uiColor: .tertiarySystemFill)
                if let image {
                    if thumbnail { Image(uiImage: image).resizable().scaledToFill() }
                    else { Image(uiImage: image).resizable().scaledToFit() }
                } else if failed {
                    Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                } else { ProgressView() }
            }.frame(width: geo.size.width, height: geo.size.height).clipped()
        }
        .onAppear { load() }
        .onDisappear { generation = UUID(); if request != PHInvalidImageRequestID { PHImageManager.default().cancelImageRequest(request) }; request = PHInvalidImageRequestID }
        .onChange(of: asset.localIdentifier) { _, _ in load() }
        .accessibilityLabel(asset.mediaType == .video ? "Video thumbnail" : "Photo")
    }
    private func load() {
        if request != PHInvalidImageRequestID { PHImageManager.default().cancelImageRequest(request) }
        image = nil; failed = false
        let token = UUID()
        generation = token
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = !thumbnail
        let target = thumbnail ? CGSize(width: 180, height: 180) : CGSize(width: 1600, height: 1600)
        request = PHImageManager.default().requestImage(for: asset, targetSize: target, contentMode: thumbnail ? .aspectFill : .aspectFit, options: options) { result, info in
            DispatchQueue.main.async {
                guard generation == token, (info?[PHImageCancelledKey] as? Bool) != true else { return }
                if let result { image = result; failed = false }
                else if (info?[PHImageResultIsDegradedKey] as? Bool) != true { failed = true }
            }
        }
    }
}

struct VideoPreview: View {
    let asset: PHAsset
    @Environment(\.dismiss) var dismiss
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var request: PHImageRequestID = PHInvalidImageRequestID
    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let player { VideoPlayer(player: player) }
                else if failed { Text("Video unavailable. Check your connection and try again.").foregroundStyle(.white).padding() }
                else { ProgressView().tint(.white) }
            }.navigationTitle("Video preview").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.onAppear {
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            request = PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                DispatchQueue.main.async {
                    if let item { player = AVPlayer(playerItem: item); player?.play() }
                    else { failed = true }
                }
            }
        }.onDisappear {
            if request != PHInvalidImageRequestID { PHImageManager.default().cancelImageRequest(request) }
            player?.pause()
        }
    }
}

struct QueueView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var confirm = false
    @State private var preview: PHAsset?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("\(store.queued.count) items marked").font(.title.bold())
                Text("About \(store.bytes(store.queuedBytes)) · estimated").foregroundStyle(.secondary)
                Text("Nothing here has been deleted yet. Tap Keep to rescue an item, or tap its thumbnail to inspect it. iOS will ask before moving selected items to Recently Deleted.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if store.queued.isEmpty {
                    ContentUnavailableView("Nothing to delete", systemImage: "checkmark.circle", description: Text("Photos you swipe left on will appear here."))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 12) {
                        ForEach(store.queued, id: \.localIdentifier) { asset in
                            VStack(spacing: 5) {
                                Button { preview = asset } label: {
                                    AssetImage(asset: asset, thumbnail: true).frame(height: 110)
                                        .clipShape(RoundedRectangle(cornerRadius: 15))
                                        .overlay(alignment: .bottomTrailing) {
                                            if asset.mediaType == .video { Image(systemName: "play.circle.fill").foregroundStyle(.white).padding(7) }
                                        }
                                }.buttonStyle(.plain)
                                Button { store.rescue(asset) } label: {
                                    Label("Keep", systemImage: "checkmark").font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity).padding(7)
                                }.buttonStyle(.bordered).disabled(store.busy)
                            }
                        }
                    }
                }
            }.padding(18)
        }.navigationTitle("Review")
            .safeAreaInset(edge: .bottom) {
                if !store.queued.isEmpty {
                    Button(role: .destructive) { confirm = true } label: {
                        if store.busy { ProgressView().frame(maxWidth: .infinity) }
                        else { Label("Delete \(store.queued.count) items", systemImage: "trash").frame(maxWidth: .infinity) }
                    }.buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
                        .disabled(store.busy).padding().background(.regularMaterial)
                }
            }
            .confirmationDialog("Delete \(store.queued.count) selected items?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Continue to iOS confirmation", role: .destructive) { store.deleteQueued() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Deleted items are usually recoverable for 30 days in Photos. Deleting iCloud photos also affects synced devices.") }
            .sheet(isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } })) {
                if let asset = preview {
                    if asset.mediaType == .video { VideoPreview(asset: asset) }
                    else {
                        NavigationStack {
                            AssetImage(asset: asset, thumbnail: false).navigationTitle("Photo preview")
                                .navigationBarTitleDisplayMode(.inline)
                                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { preview = nil } } }
                        }
                    }
                }
            }
    }
}

struct StatsView: View {
    @EnvironmentObject var store: LibraryStore
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                stat("Items reviewed", "\(store.reviewedTotal)", "checkmark.circle")
                stat("Queued for deletion", "\(store.queued.count)", "tray")
                stat("Deleted through Tidy", "\(store.ledger.deleted)", "trash")
                stat("Kept in library", "\(store.libraryAssets.filter { store.ledger.decisions[$0.localIdentifier] == .keep }.count)", "heart")
                stat("Remaining to review", "\(store.libraryAssets.count - store.reviewed(store.libraryAssets))", "photo.on.rectangle")
                stat("Library reviewed", store.libraryAssets.isEmpty ? "0%" : "\(Int(Double(store.reviewed(store.libraryAssets)) / Double(store.libraryAssets.count) * 100))%", "chart.pie")
                stat("Estimated size of deleted items", store.bytes(store.ledger.estimatedBytes), "internaldrive")
                Text("Sizes are rough estimates based on dimensions and video duration, not actual file sizes. Space may not be reclaimed until Recently Deleted is emptied.").font(.footnote).foregroundStyle(.secondary)
            }.padding(18)
        }.navigationTitle("Activity").background(Color(uiColor: .systemGroupedBackground))
    }
    func stat(_ label: String, _ value: String, _ symbol: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(.subheadline).foregroundStyle(.secondary)
                Text(value).font(.system(size: 30, weight: .bold, design: .rounded))
            }
            Spacer()
            Image(systemName: symbol).font(.title2).foregroundStyle(store.accent)
        }.padding(18).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) var dismiss
    @AppStorage("tidy.haptics") private var haptics = true
    var body: some View {
        Form {
            Section("Preferences") { Toggle("Haptic feedback", isOn: $haptics) }
            Section("Appearance") {
                Picker("Theme", selection: $store.theme) {
                    ForEach(TidyTheme.allCases) { theme in Text(theme.rawValue).tag(theme) }
                }
                NavigationLink("App icon") { IconPickerView() }
            }
            Section("Privacy") {
                Text("Tidy processes your photo library on your device. iCloud-only items may download through Apple's Photos service for preview.")
                Button("Manage Photos access") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            Section("About") {
                LabeledContent("Version", value: "0.2")
                Text("No ads. No subscriptions. No swipe limits.")
            }
        }.navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}
