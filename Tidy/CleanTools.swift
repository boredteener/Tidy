import SwiftUI
import Photos
import UIKit
import CryptoKit

enum TidyTheme: String, CaseIterable, Identifiable {
    case lavender = "Lavender", pink = "Blush", cream = "Vanilla", blue = "Baby blue", green = "Matcha", mono = "Monochrome"
    var id: String { rawValue }
    var color: Color {
        switch self {
        case .lavender: return Color(red: 0.52, green: 0.37, blue: 0.78)
        case .pink: return Color(red: 0.77, green: 0.32, blue: 0.51)
        case .cream: return Color(red: 0.55, green: 0.43, blue: 0.32)
        case .blue: return Color(red: 0.24, green: 0.47, blue: 0.72)
        case .green: return Color(red: 0.25, green: 0.53, blue: 0.40)
        case .mono: return Color(uiColor: .label)
        }
    }
}

struct TidyIcon: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    var alternate: String? { id == "AppIcon" ? nil : id }
    static let all = [
        TidyIcon(id: "AppIcon", title: "Pink Photo Stack", subtitle: "The original blush design"),
        TidyIcon(id: "SignatureT", title: "Signature T", subtitle: "Lavender monogram"),
        TidyIcon(id: "CleanMemories", title: "Clean Memories", subtitle: "Cream Polaroids"),
        TidyIcon(id: "TheSwipe", title: "The Swipe", subtitle: "A little motion"),
        TidyIcon(id: "LiquidGlass", title: "Liquid Glass", subtitle: "Glossy pink"),
        TidyIcon(id: "TidyBox", title: "Tidy Box", subtitle: "Sage green organization")
    ]
}
struct IconPickerView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var current = UIApplication.shared.alternateIconName ?? "AppIcon"
    @State private var changing = false
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 18) {
                ForEach(TidyIcon.all) { icon in
                    Button {
                        guard !changing, current != icon.id else { return }
                        guard UIApplication.shared.supportsAlternateIcons else {
                            store.error = "Alternate icons are not supported by this installation."
                            return
                        }
                        changing = true
                        UIApplication.shared.setAlternateIconName(icon.alternate) { error in
                            DispatchQueue.main.async {
                                changing = false
                                if let error { store.error = error.localizedDescription }
                                else { current = UIApplication.shared.alternateIconName ?? "AppIcon" }
                            }
                        }
                    } label: {
                        VStack(spacing: 8) {
                            Image("Preview_" + icon.id).resizable().scaledToFit()
                                .frame(width: 88, height: 88).clipShape(RoundedRectangle(cornerRadius: 21))
                            Text(icon.title).font(.subheadline.bold()).foregroundStyle(.primary)
                            Text(icon.subtitle).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Image(systemName: current == icon.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(store.accent)
                        }.frame(maxWidth: .infinity).padding(12)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
                    }.buttonStyle(.plain).disabled(changing)
                }
            }.padding(18)
            Text("iOS may show a confirmation when you change your home screen icon. Your system tint still applies.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 18)
        }.navigationTitle("App icons").background(Color(uiColor: .systemGroupedBackground))
    }
}

struct CleanCollection: Identifiable {
    let id = UUID()
    let title: String
    let ids: [String]
}

enum ScanKind: String, CaseIterable, Identifiable {
    case duplicates = "Exact duplicates", similar = "Similar photos", blurry = "Blurry photos", large = "Large files"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .duplicates: return "square.on.square"
        case .similar: return "photo.stack"
        case .blurry: return "camera.filters"
        case .large: return "internaldrive"
        }
    }
    var detail: String {
        switch self {
        case .duplicates: return "Compare original image bytes. Locally available originals only."
        case .similar: return "Find visually similar photos using a small image fingerprint."
        case .blurry: return "Look for low-detail images that may be out of focus."
        case .large: return "Measure locally available original photo and video resources."
        }
    }
}

struct ScanResult {
    var groups: [CleanCollection] = []
    var sizes: [String: Double] = [:]
    var skipped = 0
    var scanned = 0
}

enum LocalAnalyzer {
    // PhotoKit streams the original without making a temporary copy or uploading it.
    static func readOriginal(_ asset: PHAsset, hash: Bool) async -> (String?, Double)? {
        let resources = PHAssetResource.assetResources(for: asset)
        let preferred: PHAssetResourceType = asset.mediaType == .video ? .video : .photo
        guard let resource = resources.first(where: { $0.type == preferred }) else { return nil }
        return await withCheckedContinuation { continuation in
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = false
            let lock = NSLock()
            var digest = SHA256()
            var count: Double = 0
            PHAssetResourceManager.default().requestData(for: resource, options: options, dataReceivedHandler: { data in
                lock.lock(); defer { lock.unlock() }
                count += Double(data.count)
                if hash { digest.update(data: data) }
            }, completionHandler: { error in
                lock.lock(); defer { lock.unlock() }
                guard error == nil, count > 0 else { continuation.resume(returning: nil); return }
                let fingerprint = hash ? digest.finalize().map { String(format: "%02x", $0) }.joined() : nil
                continuation.resume(returning: (fingerprint, count))
            })
        }
    }

    static func thumbnail(_ asset: PHAsset) -> [UInt8]? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = false
        var image: CGImage?
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 96, height: 96), contentMode: .aspectFit, options: options) { result, info in
            guard (info?[PHImageCancelledKey] as? Bool) != true, (info?[PHImageResultIsDegradedKey] as? Bool) != true else { return }
            image = result?.cgImage
        }
        guard let image else { return nil }
        var pixels = [UInt8](repeating: 0, count: 64 * 64)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 64))
            return true
        }
        return drawn ? pixels : nil
    }

    static func fingerprint(_ p: [UInt8]) -> UInt64 {
        var hash: UInt64 = 0
        for y in 0..<8 {
            for x in 0..<8 {
                let row = (y * 8 + 4) * 64
                if p[row + x * 7 + 2] > p[row + (x + 1) * 7 + 2] {
                    hash |= UInt64(1) << (y * 8 + x)
                }
            }
        }
        return hash
    }

    static func sharpness(_ p: [UInt8]) -> Double {
        var sum = 0.0
        var squared = 0.0
        var n = 0.0
        for y in 1..<63 {
            for x in 1..<63 {
                let i = y * 64 + x
                let value = Double(4 * Int(p[i]) - Int(p[i-1]) - Int(p[i+1]) - Int(p[i-64]) - Int(p[i+64]))
                sum += value; squared += value * value; n += 1
            }
        }
        return max(0, squared / n - (sum / n) * (sum / n))
    }

    static func scan(_ assets: [PHAsset], kind: ScanKind, progress: @escaping (Int, Int) async -> Void) async -> ScanResult {
        var result = ScanResult()
        var exact: [String: [String]] = [:]
        var clusters: [(hash: UInt64, ratio: Double, ids: [String])] = []
        var bands: [UInt16: [Int]] = [:]
        var blurry: [String] = []
        var large: [(String, Double)] = []
        let candidates = kind == .large ? assets : assets.filter { $0.mediaType == .image }
        for (i, asset) in candidates.enumerated() {
            if Task.isCancelled { return result }
            let id = asset.localIdentifier
            switch kind {
            case .duplicates:
                if let (hash, size) = await readOriginal(asset, hash: true), let hash {
                    exact[hash, default: []].append(id)
                    result.sizes[id] = size
                } else { result.skipped += 1 }
            case .large:
                if let (_, size) = await readOriginal(asset, hash: false) {
                    result.sizes[id] = size
                    if size >= 5_000_000 { large.append((id, size)) }
                } else { result.skipped += 1 }
            case .similar:
                if let pixels = thumbnail(asset) {
                    let hash = fingerprint(pixels)
                    let ratio = Double(asset.pixelWidth) / Double(max(1, asset.pixelHeight))
                    var matches = Set<Int>()
                    for band in 0..<8 {
                        let key = UInt16(band * 256) + UInt16((hash >> (band * 8)) & 255)
                        matches.formUnion(bands[key] ?? [])
                    }
                    if let index = matches.sorted().first(where: {
                        abs(log(max(0.001, ratio) / max(0.001, clusters[$0].ratio))) < 0.25 &&
                        (clusters[$0].hash ^ hash).nonzeroBitCount <= 5
                    }) { clusters[index].ids.append(id) }
                    else {
                        let index = clusters.count
                        clusters.append((hash, ratio, [id]))
                        for band in 0..<8 {
                            let key = UInt16(band * 256) + UInt16((hash >> (band * 8)) & 255)
                            bands[key, default: []].append(index)
                        }
                    }
                } else { result.skipped += 1 }
            case .blurry:
                if let pixels = thumbnail(asset) {
                    if sharpness(pixels) < 110 { blurry.append(id) }
                } else { result.skipped += 1 }
            }
            result.scanned = i + 1
            if i % 10 == 0 || i + 1 == candidates.count { await progress(i + 1, candidates.count) }
        }
        switch kind {
        case .duplicates:
            result.groups = exact.values.filter { $0.count > 1 }.sorted { ($0.first ?? "") < ($1.first ?? "") }.enumerated().map { CleanCollection(title: "Duplicate set \($0.offset + 1)", ids: $0.element) }
        case .similar:
            result.groups = clusters.filter { $0.ids.count > 1 }.enumerated().map { CleanCollection(title: "Similar set \($0.offset + 1)", ids: $0.element.ids) }
        case .blurry:
            if !blurry.isEmpty { result.groups = [CleanCollection(title: "Possibly blurry", ids: blurry)] }
        case .large:
            if !large.isEmpty {
                result.groups = [CleanCollection(title: "5 MB and larger", ids: large.sorted { $0.1 > $1.1 }.map { $0.0 })]
            }
        }
        return result
    }
}

struct CleanToolsView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var shuffleIDs: [String] = []
    private var screenshots: [PHAsset] { store.libraryAssets.filter { $0.mediaSubtypes.contains(.photoScreenshot) } }
    private var memories: [PHAsset] {
        let calendar = Calendar.current
        let now = calendar.dateComponents([.month, .day, .year], from: Date())
        return store.libraryAssets.filter { asset in
            guard let date = asset.creationDate else { return false }
            let p = calendar.dateComponents([.month, .day, .year], from: date)
            return p.month == now.month && p.day == now.day && (p.year ?? 0) < (now.year ?? 0)
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                Text("A fresh start.").font(.system(size: 35, weight: .heavy, design: .rounded))
                Text("Choose what you want to clean. Your decisions are shared across every collection.").foregroundStyle(.secondary)
                Text("Quick clean").font(.title2.bold()).padding(.top, 10)
                NavigationLink { SwipeView(monthID: "screenshots", fallbackTitle: "Screenshots", selectedIDs: screenshots.map(\.localIdentifier)) } label: {
                    tile("Screenshots", "\(screenshots.count) items", "viewfinder")
                }.buttonStyle(.plain)
                NavigationLink { SwipeView(monthID: "memories", fallbackTitle: "On This Day", selectedIDs: memories.map(\.localIdentifier)) } label: {
                    tile("On This Day", "\(memories.count) memories from past years", "calendar.badge.clock")
                }.buttonStyle(.plain)
                NavigationLink { SwipeView(monthID: "shuffle", fallbackTitle: "Random shuffle", selectedIDs: shuffleIDs) } label: {
                    tile("Random shuffle", "A random mix of unreviewed items", "shuffle")
                }.buttonStyle(.plain).simultaneousGesture(TapGesture().onEnded { makeShuffle() })
                NavigationLink { AlbumCleanerView() } label: {
                    tile("Albums", "Clean one album at a time", "rectangle.stack")
                }.buttonStyle(.plain)
                Text("Smart clean").font(.title2.bold()).padding(.top, 10)
                ForEach(ScanKind.allCases) { kind in
                    NavigationLink { ScanView(kind: kind) } label: {
                        tile(kind.rawValue, kind.detail, kind.symbol)
                    }.buttonStyle(.plain)
                }
                Text("Scans are local. iCloud-only originals are skipped, and similar or blurry suggestions can be wrong. Nothing is automatically deleted.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 6)
            }.padding(18)
        }.navigationTitle("Clean").navigationBarTitleDisplayMode(.inline)
            .background(Color(uiColor: .systemGroupedBackground))
            .onAppear { makeShuffle() }
    }
    func makeShuffle() {
        shuffleIDs = store.libraryAssets.filter { store.ledger.decisions[$0.localIdentifier] == nil }.map(\.localIdentifier).shuffled()
    }
    func tile(_ title: String, _ subtitle: String, _ symbol: String) -> some View {
        HStack(spacing: 13) {
            Image(systemName: symbol).font(.system(size: 22, weight: .medium))
                .frame(width: 48, height: 48).foregroundStyle(store.accent)
                .background(store.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
        }.padding(13).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}

struct AlbumCleanerView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var albums: [CleanCollection] = []
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if albums.isEmpty { ContentUnavailableView("No albums", systemImage: "rectangle.stack") }
                ForEach(albums) { album in CollectionTile(collection: album) }
            }.padding(18)
        }.navigationTitle("Albums").background(Color(uiColor: .systemGroupedBackground)).onAppear { load() }
    }
    func load() {
        let fetched = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        var groups: [CleanCollection] = []
        let available = Set(store.libraryAssets.map(\.localIdentifier))
        fetched.enumerateObjects { album, _, _ in
            let assets = PHAsset.fetchAssets(in: album, options: nil)
            var ids: [String] = []
            assets.enumerateObjects { asset, _, _ in if available.contains(asset.localIdentifier) { ids.append(asset.localIdentifier) } }
            if !ids.isEmpty { groups.append(CleanCollection(title: album.localizedTitle ?? "Album", ids: ids)) }
        }
        albums = groups.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

struct CollectionTile: View {
    @EnvironmentObject var store: LibraryStore
    let collection: CleanCollection
    var body: some View {
        let assets = store.resolve(collection.ids)
        NavigationLink {
            SwipeView(monthID: collection.id.uuidString, fallbackTitle: collection.title, selectedIDs: collection.ids)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(collection.title).font(.headline)
                    Spacer()
                    Text("\(assets.count) items").font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                HStack(spacing: 7) {
                    ForEach(Array(assets.prefix(5)), id: \.localIdentifier) { asset in
                        AssetImage(asset: asset, thumbnail: true)
                            .frame(height: 64).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                ProgressView(value: Double(store.reviewed(assets)), total: Double(max(1, assets.count))).tint(store.accent)
                Text("\(store.reviewed(assets)) reviewed").font(.caption).foregroundStyle(.secondary)
            }.padding(14).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
        }.buttonStyle(.plain)
    }
}

struct ScanView: View {
    @EnvironmentObject var store: LibraryStore
    let kind: ScanKind
    @State private var worker: Task<ScanResult, Never>?
    @State private var token = UUID()
    @State private var running = false
    @State private var progress = 0
    @State private var total = 0
    @State private var result: ScanResult?
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                Image(systemName: kind.symbol).font(.system(size: 38)).foregroundStyle(store.accent)
                Text(kind.detail).foregroundStyle(.secondary)
                if running {
                    ProgressView(value: Double(progress), total: Double(max(1, total))).tint(store.accent)
                    Text("\(progress) of \(total) checked").font(.subheadline)
                    Button("Cancel scan", role: .cancel) { cancel() }.buttonStyle(.bordered)
                } else {
                    Button(result == nil ? "Start local scan" : "Scan again") { start() }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
                if let result, !running {
                    Text("\(result.scanned - result.skipped) analyzed • \(result.skipped) unavailable").font(.caption).foregroundStyle(.secondary)
                    if result.groups.isEmpty {
                        ContentUnavailableView("No matches found", systemImage: "checkmark.circle", description: Text("Try again later if your library changes."))
                    } else {
                        ForEach(result.groups) { group in CollectionTile(collection: group) }
                    }
                }
                Text("Only locally available media is analyzed. Large-file sizes refer to the original main resource, not every edited or Live Photo component. Always inspect suggested matches before deleting.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(18)
        }.navigationTitle(kind.rawValue).background(Color(uiColor: .systemGroupedBackground))
            .onDisappear { if running { cancel() } }
    }
    func start() {
        let snapshot = store.libraryAssets
        let scanKind = kind
        let id = UUID()
        token = id
        running = true; result = nil; progress = 0
        total = scanKind == .large ? snapshot.count : snapshot.filter { $0.mediaType == .image }.count
        let task = Task.detached(priority: .utility) {
            await LocalAnalyzer.scan(snapshot, kind: scanKind) { done, count in
                await MainActor.run {
                    if token == id { progress = done; total = count }
                }
            }
        }
        worker = task
        Task { @MainActor in
            let response = await task.value
            guard token == id, !task.isCancelled else { return }
            store.measuredSizes.merge(response.sizes) { _, new in new }
            result = response; running = false; worker = nil
        }
    }
    func cancel() {
        token = UUID(); worker?.cancel(); worker = nil; running = false
    }
}
