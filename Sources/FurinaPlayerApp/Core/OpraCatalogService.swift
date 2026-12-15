import Foundation
import AppKit

struct OpraEqBandModel: Codable, Hashable {
    var filterType: Int32 // 0=Peak, 1=LowShelf, 2=HighShelf, 3=LowPass, 4=HighPass
    var freqHz: Float
    var gainDb: Float
    var q: Float
}

struct OpraJsonPresetItem: Identifiable, Hashable {
    let id: String
    let productId: String
    let vendorId: String
    let vendorName: String
    let productName: String
    let author: String
    let details: String
    let preampDb: Float
    let bands: [OpraEqBandModel]
    var isAutoEq: Bool {
        author.localizedCaseInsensitiveContains("autoeq") || id.localizedCaseInsensitiveContains("autoeq")
    }
}

struct OpraJsonProductItem: Identifiable, Hashable {
    let id: String
    let vendorId: String
    let vendorName: String
    let name: String
    let subtype: String
    let assetURL: URL?
    var eqs: [OpraJsonPresetItem]
}

struct OpraJsonVendorItem: Identifiable, Hashable {
    let id: String
    let name: String
    let logoURL: URL?
    var productCount: Int
    var eqCount: Int
}

final class OpraCatalogService: ObservableObject {
    static let assetBaseURL = "https://opra.roonlabs.net/"
    static let remoteDbURL = URL(string: "https://opra.roonlabs.net/database_v1.jsonl")!

    @Published var vendors: [OpraJsonVendorItem] = []
    @Published var allProducts: [OpraJsonProductItem] = []
    @Published var productsByVendor: [String: [OpraJsonProductItem]] = [:]
    @Published var totalPresetCount: Int = 0
    @Published var isLoading: Bool = false
    @Published var isRefreshing: Bool = false
    @Published var loadStatusText: String = ""
    @Published var cachedImages: [String: NSImage] = [:]

    private var inFlightImageKeys: Set<String> = []
    private var lastLoadedStats: (vendors: Int, products: Int, eqs: Int, isFallback: Bool)?

    func refreshLocalizedStatusText() {
        guard !isRefreshing, let s = lastLoadedStats else { return }
        if s.isFallback {
            loadStatusText = Loc.t(
                "\(s.vendors) 个品牌 · \(s.products) 款耳机 · \(s.eqs) 组曲线 (内置库)",
                "\(s.vendors) brands · \(s.products) models · \(s.eqs) curves (Built-in)"
            )
        } else {
            loadStatusText = Loc.t(
                "\(s.vendors) 个品牌 · \(s.products) 款耳机 · \(s.eqs) 组曲线",
                "\(s.vendors) brands · \(s.products) models · \(s.eqs) curves"
            )
        }
    }

    private static let imageCacheDir: URL? = {
        guard let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let dir = appSup.appendingPathComponent("FurinaPlayer/opra/imgcache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func requestImage(for url: URL?) {
        guard let url = url else { return }
        let key = url.absoluteString
        if cachedImages[key] != nil || inFlightImageKeys.contains(key) { return }
        inFlightImageKeys.insert(key)

        let filename = url.lastPathComponent
        let diskURL = Self.imageCacheDir?.appendingPathComponent(filename)

        Task.detached(priority: .utility) {
            if let diskURL = diskURL,
               let data = try? Data(contentsOf: diskURL),
               let img = NSImage(data: data) {
                await MainActor.run {
                    self.cachedImages[key] = img
                    self.inFlightImageKeys.remove(key)
                }
                return
            }
            if let (data, resp) = try? await URLSession.shared.data(from: url),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let img = NSImage(data: data) {
                if let diskURL = diskURL {
                    try? data.write(to: diskURL)
                }
                await MainActor.run {
                    self.cachedImages[key] = img
                    self.inFlightImageKeys.remove(key)
                }
            } else {
                await MainActor.run {
                    _ = self.inFlightImageKeys.remove(key)
                }
            }
        }
    }

    private func prefetchTopLogos() {
        for v in vendors.prefix(60) {
            requestImage(for: v.logoURL)
        }
    }

    private static func locateDatabaseFile() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let appSup = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(appSup.appendingPathComponent("FurinaPlayer/opra/database_v1.jsonl"))
            candidates.append(appSup.appendingPathComponent("ECHO Community/opra/database_v1.jsonl"))
            candidates.append(appSup.appendingPathComponent("ECHO/opra/database_v1.jsonl"))
        }
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("opra/database_v1.jsonl"))
        }
        let home = fm.homeDirectoryForCurrentUser
        candidates.append(home.appendingPathComponent("Library/Application Support/ECHO Community/opra/database_v1.jsonl"))
        return candidates.first(where: { fm.fileExists(atPath: $0.path) })
    }

    func loadCatalogIfNeeded(fallbackCProfiles: [OpraProfileItem]) {
        if !vendors.isEmpty || isLoading { return }
        isLoading = true
        Task.detached(priority: .userInitiated) {
            if let fileURL = Self.locateDatabaseFile(),
               let parsed = Self.parseJsonl(at: fileURL) {
                await MainActor.run {
                    self.vendors = parsed.vendors
                    self.allProducts = parsed.products
                    self.productsByVendor = parsed.byVendor
                    self.totalPresetCount = parsed.eqCount
                    self.isLoading = false
                    self.lastLoadedStats = (parsed.vendors.count, parsed.products.count, parsed.eqCount, false)
                    self.refreshLocalizedStatusText()
                    self.prefetchTopLogos()
                }
            } else {
                let fb = Self.buildFallback(from: fallbackCProfiles)
                await MainActor.run {
                    self.vendors = fb.vendors
                    self.allProducts = fb.products
                    self.productsByVendor = fb.byVendor
                    self.totalPresetCount = fb.eqCount
                    self.isLoading = false
                    self.lastLoadedStats = (fb.vendors.count, fb.products.count, fb.eqCount, true)
                    self.refreshLocalizedStatusText()
                }
            }
        }
    }

    func refreshFromNetwork(fallbackCProfiles: [OpraProfileItem]) {
        guard !isRefreshing else { return }
        isRefreshing = true
        loadStatusText = Loc.t("正在从 OPRA 同步最新数据库...", "Refreshing OPRA database...")
        Task.detached(priority: .userInitiated) {
            do {
                let (data, _) = try await URLSession.shared.data(from: Self.remoteDbURL)
                if data.count > 100_000,
                   let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
                    let dir = appSup.appendingPathComponent("FurinaPlayer/opra", isDirectory: true)
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let dest = dir.appendingPathComponent("database_v1.jsonl")
                    try data.write(to: dest)
                    if let parsed = Self.parseJsonl(at: dest) {
                        await MainActor.run {
                            self.vendors = parsed.vendors
                            self.allProducts = parsed.products
                            self.productsByVendor = parsed.byVendor
                            self.totalPresetCount = parsed.eqCount
                            self.isRefreshing = false
                            self.lastLoadedStats = (parsed.vendors.count, parsed.products.count, parsed.eqCount, false)
                            self.refreshLocalizedStatusText()
                        }
                        return
                    }
                }
            } catch {
                // ignore network error and keep cached data
            }
            await MainActor.run {
                self.isRefreshing = false
                if self.vendors.isEmpty {
                    self.loadCatalogIfNeeded(fallbackCProfiles: fallbackCProfiles)
                }
            }
        }
    }

    private struct ParseResult {
        let vendors: [OpraJsonVendorItem]
        let products: [OpraJsonProductItem]
        let byVendor: [String: [OpraJsonProductItem]]
        let eqCount: Int
    }

    private static func parseJsonl(at url: URL) -> ParseResult? {
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var vendorMap: [String: OpraJsonVendorItem] = [:]
        var productMap: [String: OpraJsonProductItem] = [:]
        var eqsByProduct: [String: [OpraJsonPresetItem]] = [:]
        var totalEqs = 0

        raw.enumerateLines { line, _ in
            guard !line.isEmpty,
                  let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = obj["type"] as? String,
                  let id = obj["id"] as? String,
                  let payload = obj["data"] as? [String: Any] else { return }

            if type == "vendor" {
                let name = payload["name"] as? String ?? id
                let logo = payload["logo"] as? String
                let logoURL = logo.flatMap { URL(string: assetBaseURL + $0) }
                vendorMap[id] = OpraJsonVendorItem(id: id, name: name, logoURL: logoURL, productCount: 0, eqCount: 0)
            } else if type == "product" {
                let name = payload["name"] as? String ?? ""
                let vid = payload["vendor_id"] as? String ?? ""
                let subtype = payload["subtype"] as? String ?? "headphones"
                let artPath = (payload["line_art_96x64_png"] as? String) ?? (payload["line_art_svg"] as? String)
                let artURL = artPath.flatMap { URL(string: assetBaseURL + $0) }
                let vname = vendorMap[vid]?.name ?? vid
                productMap[id] = OpraJsonProductItem(
                    id: id, vendorId: vid, vendorName: vname, name: name, subtype: subtype, assetURL: artURL, eqs: []
                )
            } else if type == "eq" {
                guard let pid = (payload["product_id"] as? String) ?? (obj["product_id"] as? String),
                      let params = payload["parameters"] as? [String: Any],
                      let rawBands = params["bands"] as? [[String: Any]] else { return }

                let author = payload["author"] as? String ?? "AutoEQ"
                let details = payload["details"] as? String ?? ""
                let gainDb = (params["gain_db"] as? NSNumber)?.floatValue ?? 0.0
                var bands: [OpraEqBandModel] = []
                bands.reserveCapacity(min(16, rawBands.count))
                for b in rawBands.prefix(16) {
                    let bTypeStr = (b["type"] as? String ?? "peak_dip").lowercased()
                    let fType: Int32
                    switch bTypeStr {
                    case "low_shelf", "ls": fType = 1
                    case "high_shelf", "hs": fType = 2
                    case "low_pass", "lp": fType = 3
                    case "high_pass", "hp": fType = 4
                    default: fType = 0
                    }
                    let freq = (b["frequency"] as? NSNumber)?.floatValue ?? 1000.0
                    let g = (b["gain_db"] as? NSNumber)?.floatValue ?? 0.0
                    let q = (b["q"] as? NSNumber)?.floatValue ?? 1.414
                    bands.append(OpraEqBandModel(filterType: fType, freqHz: freq, gainDb: g, q: q))
                }
                let vid = pid.components(separatedBy: "::").first ?? ""
                let vname = vendorMap[vid]?.name ?? vid
                let pname = productMap[pid]?.name ?? pid
                let item = OpraJsonPresetItem(
                    id: id, productId: pid, vendorId: vid, vendorName: vname,
                    productName: pname, author: author, details: details, preampDb: gainDb, bands: bands
                )
                eqsByProduct[pid, default: []].append(item)
                totalEqs += 1
            }
        }

        guard !vendorMap.isEmpty, !productMap.isEmpty else { return nil }

        var byVendor: [String: [OpraJsonProductItem]] = [:]
        var allProducts: [OpraJsonProductItem] = []
        allProducts.reserveCapacity(productMap.count)

        for (pid, var prod) in productMap {
            let eqs = (eqsByProduct[pid] ?? []).map { eq in
                OpraJsonPresetItem(
                    id: eq.id, productId: pid, vendorId: prod.vendorId,
                    vendorName: vendorMap[prod.vendorId]?.name ?? prod.vendorName,
                    productName: prod.name, author: eq.author, details: eq.details,
                    preampDb: eq.preampDb, bands: eq.bands
                )
            }
            prod.eqs = eqs
            allProducts.append(prod)
            byVendor[prod.vendorId, default: []].append(prod)
            if var v = vendorMap[prod.vendorId] {
                v.productCount += 1
                v.eqCount += eqs.count
                vendorMap[prod.vendorId] = v
            }
        }

        for vid in byVendor.keys {
            byVendor[vid]?.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        allProducts.sort {
            ($0.eqs.count, $0.name) > ($1.eqs.count, $1.name)
        }
        let sortedVendors = vendorMap.values
            .filter { $0.productCount > 0 }
            .sorted { ($0.eqCount, $0.productCount) > ($1.eqCount, $1.productCount) }

        return ParseResult(vendors: sortedVendors, products: allProducts, byVendor: byVendor, eqCount: totalEqs)
    }

    private static func buildFallback(from list: [OpraProfileItem]) -> ParseResult {
        let freqs: [Float] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
        var vMap: [String: OpraJsonVendorItem] = [:]
        var byVendor: [String: [OpraJsonProductItem]] = [:]
        var allProds: [OpraJsonProductItem] = []
        for prof in list {
            let vid = prof.vendor.lowercased().replacingOccurrences(of: " ", with: "_")
            let pid = "\(vid)::\(prof.model)"
            let bands = (0..<min(10, prof.bands.count)).map { i in
                OpraEqBandModel(filterType: 0, freqHz: freqs[i], gainDb: prof.bands[i], q: 1.414)
            }
            let eq = OpraJsonPresetItem(
                id: "\(pid)::\(prof.source)", productId: pid, vendorId: vid,
                vendorName: prof.vendor, productName: prof.model, author: prof.source,
                details: "10-Band Harman", preampDb: prof.preampDb, bands: bands
            )
            let prod = OpraJsonProductItem(
                id: pid, vendorId: vid, vendorName: prof.vendor, name: prof.model,
                subtype: "headphones", assetURL: nil, eqs: [eq]
            )
            allProds.append(prod)
            byVendor[vid, default: []].append(prod)
            var v = vMap[vid] ?? OpraJsonVendorItem(id: vid, name: prof.vendor, logoURL: nil, productCount: 0, eqCount: 0)
            v.productCount += 1
            v.eqCount += 1
            vMap[vid] = v
        }
        let vendors = vMap.values.sorted { ($0.eqCount, $0.productCount) > ($1.eqCount, $1.productCount) }
        return ParseResult(vendors: vendors, products: allProds, byVendor: byVendor, eqCount: list.count)
    }
}
