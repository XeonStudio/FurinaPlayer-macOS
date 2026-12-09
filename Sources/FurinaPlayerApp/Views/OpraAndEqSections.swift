import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Complete OPRA / AutoEQ Headphone Correction Workbench (Matches ECHO Screenshots 1 & 2)

struct OpraHeadphoneWorkbench: View {
    @ObservedObject var vm: PlayerViewModel
    @ObservedObject var catalog: OpraCatalogService

    @State private var sourceMode: Int = 0 // 0 = OPRA (All), 1 = AutoEQ
    @State private var subTab: Int = 0     // 0 = 所有生产商, 1 = 收藏型号, 2 = 最近使用
    @State private var searchQuery: String = ""
    @State private var selectedVendor: OpraJsonVendorItem? = nil
    @State private var selectedProduct: OpraJsonProductItem? = nil
    @State private var selectedPresetId: String = ""

    private var filteredVendors: [OpraJsonVendorItem] {
        catalog.vendors.filter { v in
            sourceMode == 0 || v.eqCount > 0
        }
    }

    private var activeProductsList: [OpraJsonProductItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        var base: [OpraJsonProductItem]
        if subTab == 1 {
            base = catalog.allProducts.filter { vm.isOpraProductFavorite(vendorName: $0.vendorName, productName: $0.name) }
        } else if subTab == 2 {
            let order = vm.settings.opraRecent
            let matched = catalog.allProducts.filter { order.contains("\($0.vendorName)|\($0.name)") }
            base = matched.sorted {
                (order.firstIndex(of: "\($0.vendorName)|\($0.name)") ?? 999) <
                (order.firstIndex(of: "\($1.vendorName)|\($1.name)") ?? 999)
            }
        } else if !q.isEmpty {
            base = catalog.allProducts.filter {
                $0.name.localizedCaseInsensitiveContains(q) || $0.vendorName.localizedCaseInsensitiveContains(q)
            }
        } else if let v = selectedVendor {
            base = catalog.productsByVendor[v.id] ?? []
        } else {
            return []
        }

        if sourceMode == 1 {
            base = base.compactMap { prod in
                let autoEqs = prod.eqs.filter(\.isAutoEq)
                if autoEqs.isEmpty { return nil }
                var copy = prod
                copy.eqs = autoEqs
                return copy
            }
        }
        return Array(base.prefix(240))
    }

    private var activePreset: OpraJsonPresetItem? {
        guard let prod = selectedProduct else { return nil }
        return prod.eqs.first(where: { $0.id == selectedPresetId }) ?? prod.eqs.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top Bar matching Screenshot 1 & 2
            HStack(spacing: 12) {
                Picker("", selection: $sourceMode) {
                    Text("OPRA").tag(0)
                    Text("AutoEQ").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary).font(.system(size: 12))
                    TextField(Loc.t("搜索品牌或型号，例如 HD 650", "Search vendor or model, e.g. HD 650"), text: $searchQuery)
                        .textFieldStyle(.plain)
                        .frame(width: 220)
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.08))
                .cornerRadius(8)

                Button {
                    catalog.refreshFromNetwork(fallbackCProfiles: vm.opraProfiles)
                } label: {
                    Image(systemName: catalog.isRefreshing ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                Button(Loc.t("导入 APO (.txt)", "Import APO")) {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.plainText]
                    if panel.runModal() == .OK, let url = panel.url {
                        vm.importApoEq(from: url, targetIsOpra: true)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 6)

                Text(catalog.loadStatusText.isEmpty ? "\(catalog.vendors.count) 品牌 · \(catalog.allProducts.count) 款 · \(catalog.totalPresetCount) 曲线" : catalog.loadStatusText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Toggle(Loc.t("开启", "Enabled"), isOn: Binding(
                    get: { vm.settings.dsp.opraEnabled },
                    set: { vm.settings.dsp.opraEnabled = $0; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                .fixedSize(horizontal: true, vertical: false)
            }

            // Second Bar: 所有生产商 | 收藏型号 | 最近使用
            HStack(spacing: 12) {
                Button {
                    subTab = 0
                } label: {
                    Label(Loc.t("所有生产商", "All Vendors"), systemImage: "building.2")
                        .font(.system(size: 12, weight: subTab == 0 ? .semibold : .regular))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(subTab == 0 ? Color.blue.opacity(0.28) : Color.white.opacity(0.05))
                        .cornerRadius(7)
                }
                .buttonStyle(.plain)

                Button {
                    subTab = 1
                } label: {
                    Label("\(Loc.t("收藏型号", "Favorites")) \(vm.settings.opraFavorites.count)", systemImage: "star")
                        .font(.system(size: 12, weight: subTab == 1 ? .semibold : .regular))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(subTab == 1 ? Color.blue.opacity(0.28) : Color.white.opacity(0.05))
                        .cornerRadius(7)
                }
                .buttonStyle(.plain)

                Button {
                    subTab = 2
                } label: {
                    Label("\(Loc.t("最近使用", "Recent")) \(vm.settings.opraRecent.count)", systemImage: "clock")
                        .font(.system(size: 12, weight: subTab == 2 ? .semibold : .regular))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(subTab == 2 ? Color.blue.opacity(0.28) : Color.white.opacity(0.05))
                        .cornerRadius(7)
                }
                .buttonStyle(.plain)

                Spacer()

                if vm.settings.dsp.opraEnabled && !vm.settings.dsp.opraSelectedModel.isEmpty {
                    Text(Loc.t("当前激活: \(vm.settings.dsp.opraSelectedVendor) \(vm.settings.dsp.opraSelectedModel)", "Active: \(vm.settings.dsp.opraSelectedVendor) \(vm.settings.dsp.opraSelectedModel)"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(red: 0.35, green: 0.85, blue: 1.0))
                }
            }

            Divider().background(Color.white.opacity(0.08))

            // Main Content: either Vendor Grid (Screenshot 1) OR Product List + Detail Inspector (Screenshot 2)
            let showingProducts = (selectedVendor != nil || !searchQuery.trimmingCharacters(in: .whitespaces).isEmpty || subTab != 0)
            if !showingProducts {
                vendorGridView
            } else {
                productSplitBrowserView
            }

            // OPRA Attribution Footer matching screenshot bottom bar
            HStack(spacing: 10) {
                Text("opra")
                    .font(.system(size: 15, weight: .black, design: .rounded))
                    .foregroundColor(.white.opacity(0.8))
                Text(Loc.t("OPRA 是开放、社区维护的耳机型号与 EQ 补偿曲线目录。先按生产商浏览，也可以直接搜索型号。", "OPRA is an open headphone & EQ compensation catalog. Browse by vendor or search models directly."))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                Link("OPRA GitHub", destination: URL(string: "https://github.com/opra-project/OPRA")!)
                    .font(.system(size: 11))
                Text("· CC BY-SA 4.0")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .padding(.top, 4)
        }
        .onAppear {
            catalog.loadCatalogIfNeeded(fallbackCProfiles: vm.opraProfiles)
            applySnapshotVendorOverride(vm.snapshotOpraVendorId)
            if selectedProduct == nil,
               !vm.settings.dsp.opraSelectedProductId.isEmpty,
               let match = catalog.allProducts.first(where: { $0.id == vm.settings.dsp.opraSelectedProductId }) {
                selectedProduct = match
                selectedPresetId = vm.settings.dsp.opraSelectedPresetId
            }
        }
        .onChange(of: vm.snapshotOpraVendorId) { newVid in
            applySnapshotVendorOverride(newVid)
        }
    }

    private func applySnapshotVendorOverride(_ vid: String?) {
        guard let vid = vid, !vid.isEmpty else {
            if vm.snapshotOpraVendorId == nil {
                selectedVendor = nil
            }
            return
        }
        if let v = catalog.vendors.first(where: { $0.id == vid }) {
            selectedVendor = v
            let list = catalog.productsByVendor[v.id] ?? []
            let preferred = list.first(where: { $0.name.localizedCaseInsensitiveContains("AirPods Max") }) ?? list.first
            selectedProduct = preferred
            selectedPresetId = preferred?.eqs.first?.id ?? ""
            if let eq = preferred?.eqs.first {
                vm.applyOpraJsonPreset(eq, enable: true)
            }
        }
    }

    // MARK: - Screenshot 1: Multi-Column Vendor Grid

    private var vendorGridView: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 126), spacing: 10)], spacing: 10) {
                ForEach(filteredVendors) { v in
                    Button {
                        selectedVendor = v
                        let firstProd = (catalog.productsByVendor[v.id] ?? []).first
                        selectedProduct = firstProd
                        selectedPresetId = firstProd?.eqs.first?.id ?? ""
                        if let eq = firstProd?.eqs.first {
                            vm.applyOpraJsonPreset(eq, enable: vm.settings.dsp.opraEnabled)
                        }
                    } label: {
                        VStack(spacing: 7) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.white.opacity(0.94))
                                    .frame(width: 58, height: 42)
                                if let logo = v.logoURL, let nsImg = catalog.cachedImages[logo.absoluteString] {
                                    Image(nsImage: nsImg)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: 48, height: 34)
                                } else {
                                    Text(String(v.name.prefix(3)).uppercased())
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundColor(.black.opacity(0.75))
                                        .onAppear { catalog.requestImage(for: v.logoURL) }
                                }
                            }
                            Text(v.name)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text("\(v.productCount) 款 / \(v.eqCount) 个预设")
                                .font(.system(size: 9.5))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.05))
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
        .frame(minHeight: 420)
    }

    // MARK: - Screenshot 2: Product List + Right Preview Inspector

    private var productSplitBrowserView: some View {
        HStack(alignment: .top, spacing: 18) {
            // Left Product List
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if selectedVendor != nil && searchQuery.isEmpty && subTab == 0 {
                        Button {
                            selectedVendor = nil
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.left")
                                Text(selectedVendor?.name ?? "")
                                    .font(.system(size: 13, weight: .bold))
                            }
                        }
                        .buttonStyle(.plain)
                        if let v = selectedVendor {
                            Text("\(v.productCount) 款 / \(v.eqCount) 个预设")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    } else {
                        Text(subTab == 1 ? Loc.t("收藏耳机", "Favorites") : (subTab == 2 ? Loc.t("最近使用", "Recent") : Loc.t("搜索结果", "Search Results")))
                            .font(.system(size: 13, weight: .bold))
                        Text("\(activeProductsList.count) 款")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }

                if activeProductsList.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "headphones").font(.system(size: 28)).foregroundColor(.secondary)
                        Text(Loc.t("没有找到匹配的耳机型号", "No matching headphone models"))
                            .font(.system(size: 12)).foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 280)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(activeProductsList) { prod in
                                let isSelected = selectedProduct?.id == prod.id
                                Button {
                                    selectedProduct = prod
                                    if let firstEq = prod.eqs.first {
                                        selectedPresetId = firstEq.id
                                        vm.applyOpraJsonPreset(firstEq, enable: vm.settings.dsp.opraEnabled)
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: prod.subtype.contains("in_ear") || prod.subtype.contains("earbud") ? "earbuds" : "headphones")
                                            .font(.system(size: 14))
                                            .foregroundColor(isSelected ? Color(red: 0.35, green: 0.85, blue: 1.0) : .secondary)
                                            .frame(width: 24)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(prod.name)
                                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                            Text(searchQuery.isEmpty ? prod.subtype : "\(prod.vendorName) · \(prod.subtype)")
                                                .font(.system(size: 10))
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text("\(prod.eqs.count) 个预设 >")
                                            .font(.system(size: 10.5))
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(isSelected ? Color(red: 0.20, green: 0.56, blue: 0.96).opacity(0.26) : Color.white.opacity(0.03))
                                    .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 420)

            // Right Inspector Panel matching Screenshot 2 right sidebar
            rightPresetInspector
                .frame(width: 360)
        }
    }

    private var rightPresetInspector: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let prod = selectedProduct {
                let isFav = vm.isOpraProductFavorite(vendorName: prod.vendorName, productName: prod.name)
                let isActiveThis = vm.settings.dsp.opraEnabled && vm.settings.dsp.opraSelectedModel == prod.name

                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.08))
                            .frame(width: 42, height: 42)
                        Image(systemName: prod.subtype.contains("in_ear") ? "earbuds" : "headphones")
                            .font(.system(size: 18))
                            .foregroundColor(.white.opacity(0.8))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(prod.vendorName).font(.system(size: 10.5)).foregroundColor(.secondary)
                        Text(prod.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    }
                    Spacer()
                    Button {
                        vm.toggleOpraProductFavorite(vendorName: prod.vendorName, productName: prod.name)
                    } label: {
                        Image(systemName: isFav ? "star.fill" : "star")
                            .foregroundColor(isFav ? .yellow : .secondary)
                    }
                    .buttonStyle(.plain)

                    Button(isActiveThis ? Loc.t("已开启", "Enabled") : Loc.t("应用", "Apply")) {
                        if let eq = activePreset {
                            vm.applyOpraJsonPreset(eq, enable: true)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                // EQ Frequency Response Curve (+12 .. -12 dB)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(Loc.t("EQ 频率响应", "EQ Frequency Response")).font(.system(size: 11, weight: .semibold)).foregroundColor(.secondary)
                        Spacer()
                        Text(activePreset?.author ?? "AutoEQ").font(.system(size: 10.5)).foregroundColor(.secondary)
                    }
                    OpraCurveCanvas(
                        adjustedDb: vm.opraCurveAdjustedDb,
                        originalDb: vm.opraCurveOriginalDb,
                        showOriginalDashed: vm.settings.dsp.opraVoicingAdjusted
                    )
                    .frame(height: 135)
                }
                .padding(10)
                .background(Color.black.opacity(0.24))
                .cornerRadius(10)

                // Correction Source picker (Author list)
                VStack(alignment: .leading, spacing: 6) {
                    Text(Loc.t("校正来源", "Correction Source")).font(.system(size: 11, weight: .semibold)).foregroundColor(.secondary)
                    ScrollView {
                        VStack(spacing: 5) {
                            ForEach(prod.eqs) { eq in
                                let sel = activePreset?.id == eq.id
                                Button {
                                    selectedPresetId = eq.id
                                    vm.applyOpraJsonPreset(eq, enable: true)
                                } label: {
                                    HStack {
                                        Circle()
                                            .fill(sel ? Color(red: 0.25, green: 0.72, blue: 1.0) : Color.white.opacity(0.2))
                                            .frame(width: 7, height: 7)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(eq.author).font(.system(size: 11.5, weight: .semibold)).foregroundColor(.white)
                                            Text(eq.details.isEmpty ? "\(eq.bands.count) 个滤波器" : eq.details)
                                                .font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(sel ? Color.blue.opacity(0.24) : Color.white.opacity(0.04))
                                    .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 108)
                }

                // Correction Mode: 作者原始曲线 | 听感调整
                VStack(alignment: .leading, spacing: 6) {
                    Picker("", selection: Binding(
                        get: { vm.settings.dsp.opraVoicingAdjusted ? 1 : 0 },
                        set: {
                            vm.settings.dsp.opraVoicingAdjusted = ($0 == 1)
                            vm.saveAndSyncDsp()
                        }
                    )) {
                        Text(Loc.t("作者原始曲线", "Author Original")).tag(0)
                        Text(Loc.t("听感调整", "Voicing Adjustment")).tag(1)
                    }
                    .pickerStyle(.segmented)

                    Text(vm.settings.dsp.opraVoicingAdjusted
                         ? Loc.t("可选调整：减轻宽中频下切、收回部分提升并重算前级。", "Optional voicing: eases broad midrange cuts and extreme peaks.")
                         : Loc.t("保留作者频段与前级。校正独立运行，可与个人 EQ 叠加。", "Preserves original bands and preamp alongside personal EQ."))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                // Preamp Gain Slider + Filter Count
                HStack(spacing: 8) {
                    Text(Loc.t("前级增益", "Preamp")).font(.system(size: 11)).foregroundColor(.secondary)
                    Slider(value: Binding(
                        get: { Double(vm.settings.dsp.opraPreampDb) },
                        set: { vm.settings.dsp.opraPreampDb = Float($0); vm.saveAndSyncDsp() }
                    ), in: -18...6)
                    Text(String(format: "%+.1f dB", vm.settings.dsp.opraPreampDb))
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 56, alignment: .trailing)
                    Button(Loc.t("还原", "Reset")) {
                        if let eq = activePreset {
                            vm.settings.dsp.opraPreampDb = eq.preampDb
                            vm.saveAndSyncDsp()
                        }
                    }
                    .buttonStyle(.bordered).controlSize(.mini)
                }

                let bCount = activePreset?.bands.count ?? vm.settings.dsp.opraParametricBands.count
                Text("OPRA 滤波器 \(bCount)/\(bCount) · \(vm.settings.dsp.opraVoicingAdjusted ? "已调整" : "原曲线")")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.secondary)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "headphones").font(.system(size: 32)).foregroundColor(.secondary)
                    Text(Loc.t("从左侧选择耳机型号，预览并应用校正曲线", "Select a headphone model on the left to inspect & apply EQ"))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 360)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}

struct OpraCurveCanvas: View {
    let adjustedDb: [Float]
    let originalDb: [Float]
    let showOriginalDashed: Bool

    var body: some View {
        Canvas { context, size in
            let padLeft: CGFloat = 6
            let padRight: CGFloat = 28
            let w = max(20, size.width - padLeft - padRight)
            let h = size.height

            func yFor(_ db: CGFloat) -> CGFloat {
                let c = min(max(db, -15), 15)
                return (1.0 - (c + 15.0) / 30.0) * h
            }

            // Grid lines +12, +6, 0, -6, -12 dB
            for db in [CGFloat(12), 6, 0, -6, -12] {
                let y = yFor(db)
                var line = Path()
                line.move(to: CGPoint(x: padLeft, y: y))
                line.addLine(to: CGPoint(x: padLeft + w, y: y))
                context.stroke(line, with: .color(.white.opacity(db == 0 ? 0.18 : 0.06)), lineWidth: 1)
                let label = Text(String(format: "%+.0f dB", db)).font(.system(size: 8.5, design: .monospaced)).foregroundColor(.secondary)
                context.draw(label, at: CGPoint(x: padLeft + w + 14, y: y))
            }

            if showOriginalDashed && originalDb.count > 1 {
                var origPath = Path()
                for i in 0..<originalDb.count {
                    let x = padLeft + CGFloat(i) / CGFloat(originalDb.count - 1) * w
                    let y = yFor(CGFloat(originalDb[i]))
                    if i == 0 { origPath.move(to: CGPoint(x: x, y: y)) } else { origPath.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(origPath, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.3, dash: [4, 3]))
            }

            if adjustedDb.count > 1 {
                var adjPath = Path()
                for i in 0..<adjustedDb.count {
                    let x = padLeft + CGFloat(i) / CGFloat(adjustedDb.count - 1) * w
                    let y = yFor(CGFloat(adjustedDb[i]))
                    if i == 0 { adjPath.move(to: CGPoint(x: x, y: y)) } else { adjPath.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(adjPath, with: .color(Color(red: 0.30, green: 0.72, blue: 1.0)), lineWidth: 2.2)
            }
        }
    }
}

// MARK: - ECHO Interactive 16-Band Free-Form Parametric EQ Workbench

struct ParametricEqWorkbench: View {
    @ObservedObject var vm: PlayerViewModel
    @State private var selectedBandIndex: Int = 0

    private let filterTypes: [(Int32, String)] = [
        (0, "Peak"), (1, "Low Shelf"), (2, "High Shelf"), (3, "Low Pass"), (4, "High Pass"), (5, "Notch")
    ]
    private let scopes: [(Int32, String)] = [
        (0, "Stereo"), (1, "Left"), (2, "Right"), (3, "Mid"), (4, "Side")
    ]
    private let bandColors: [Color] = [
        .cyan, .green, .orange, .pink, .purple, .yellow, .mint, .indigo
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 12) {
                Toggle(Loc.t("启用参数均衡器", "Enable Parametric EQ"), isOn: Binding(
                    get: { vm.settings.dsp.eqEnabled },
                    set: { vm.settings.dsp.eqEnabled = $0; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                .fixedSize(horizontal: true, vertical: false)

                Picker("", selection: Binding(
                    get: { vm.settings.dsp.parametricEqAdvanced ? 1 : 0 },
                    set: { vm.settings.dsp.parametricEqAdvanced = ($0 == 1); vm.saveAndSyncDsp() }
                )) {
                    Text(Loc.t("自由参数 EQ (ECHO)", "Parametric EQ")).tag(1)
                    Text(Loc.t("经典 10 段图示推子", "10-Band Faders")).tag(0)
                }
                .pickerStyle(.segmented)
                .frame(width: 260)

                Spacer()

                Button(Loc.t("导入 APO", "Import APO")) {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.plainText]
                    if panel.runModal() == .OK, let url = panel.url {
                        vm.importApoEq(from: url, targetIsOpra: false)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                Menu(Loc.t("预置风格", "Presets")) {
                    Button(Loc.t("平直参考 (Flat)", "Flat")) { applyPreset(preamp: 0, tilt: 0, bands: [(1, 60, 0, 0.71), (0, 230, 0, 1.2), (0, 910, 0, 1.41), (0, 3600, 0, 1.41), (2, 11000, 0, 0.71)]) }
                    Button(Loc.t("哈曼暖声 (Harman Warm)", "Harman Warm")) { applyPreset(preamp: -3.5, tilt: -1.0, bands: [(1, 85, 3.8, 0.71), (0, 220, -1.2, 1.1), (0, 1800, 1.5, 1.2), (0, 5600, -1.5, 2.2), (2, 10000, 1.8, 0.71)]) }
                    Button(Loc.t("通透人声 (Vocal Air)", "Vocal Air")) { applyPreset(preamp: -3.0, tilt: 0.8, bands: [(4, 30, 0, 0.71), (0, 160, -2.0, 1.1), (0, 2800, 3.4, 1.3), (0, 6800, -1.8, 2.5), (2, 11500, 2.6, 0.71)]) }
                    Button(Loc.t("动感低频 (Bass Punch)", "Bass Punch")) { applyPreset(preamp: -4.5, tilt: -0.5, bands: [(1, 75, 4.8, 0.71), (0, 320, -1.8, 1.2), (0, 1200, 0.5, 1.2), (0, 4200, 1.6, 1.4), (2, 10000, 1.2, 0.71)]) }
                }
                .fixedSize(horizontal: true, vertical: false)

                Button(Loc.t("归零", "Reset")) {
                    vm.settings.dsp.preampDb = 0
                    vm.settings.dsp.eqTiltDb = 0
                    vm.settings.dsp.eqStrengthPercent = 100
                    vm.settings.dsp.eqBands = [Float](repeating: 0, count: 10)
                    for i in vm.settings.dsp.parametricBands.indices {
                        vm.settings.dsp.parametricBands[i].gainDb = 0
                    }
                    vm.saveAndSyncDsp()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }

            // Interactive Parametric Frequency Response Canvas with FFT overlay
            InteractiveParametricEqCanvas(
                curveDb: vm.eqCurveDb,
                spectrumBins: vm.spectrumBins,
                bands: $vm.settings.dsp.parametricBands,
                selectedBandIndex: $selectedBandIndex,
                isParametric: vm.settings.dsp.parametricEqAdvanced,
                bandColors: bandColors,
                onChanged: {
                    vm.settings.dsp.eqEnabled = true
                    vm.saveAndSyncDsp()
                }
            )
            .frame(height: 220)
            .padding(10)
            .background(Color.black.opacity(0.26))
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))

            if vm.settings.dsp.parametricEqAdvanced {
                // Global Preamp, Tilt & Strength controls
                HStack(spacing: 18) {
                    compactSlider(title: Loc.t("前级 Preamp", "Preamp"), valText: String(format: "%+.1f dB", vm.settings.dsp.preampDb), val: Binding(get: { Double(vm.settings.dsp.preampDb) }, set: { vm.settings.dsp.preampDb = Float($0); vm.saveAndSyncDsp() }), range: -12...6)
                    compactSlider(title: Loc.t("斜率 Tilt", "Tilt"), valText: String(format: "%+.1f dB", vm.settings.dsp.eqTiltDb), val: Binding(get: { Double(vm.settings.dsp.eqTiltDb) }, set: { vm.settings.dsp.eqTiltDb = Float($0); vm.saveAndSyncDsp() }), range: -6...6)
                    compactSlider(title: Loc.t("强度", "Strength"), valText: String(format: "%.0f%%", vm.settings.dsp.eqStrengthPercent), val: Binding(get: { Double(vm.settings.dsp.eqStrengthPercent) }, set: { vm.settings.dsp.eqStrengthPercent = Float($0); vm.saveAndSyncDsp() }), range: 0...150)
                }
                .padding(12)
                .background(Color.white.opacity(0.04))
                .cornerRadius(10)

                // Band strip selector + Add/Remove
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(vm.settings.dsp.parametricBands.enumerated()), id: \.element.id) { idx, band in
                            let sel = selectedBandIndex == idx
                            let c = bandColors[idx % bandColors.count]
                            Button {
                                selectedBandIndex = idx
                            } label: {
                                VStack(spacing: 2) {
                                    HStack(spacing: 4) {
                                        Circle().fill(band.enabled ? c : Color.gray.opacity(0.4)).frame(width: 6, height: 6)
                                        Text("\(Int(band.freqHz)) Hz").font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    }
                                    Text(String(format: "%+.1f dB · Q %.2f", band.gainDb, band.q))
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(sel ? c.opacity(0.20) : Color.white.opacity(0.04))
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(sel ? c.opacity(0.8) : Color.white.opacity(0.06), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }

                        if vm.settings.dsp.parametricBands.count < 16 {
                            Button {
                                vm.settings.dsp.parametricBands.append(ParametricEqBandModel(filterType: 0, freqHz: 1500, gainDb: 0, q: 1.41))
                                selectedBandIndex = vm.settings.dsp.parametricBands.count - 1
                                vm.saveAndSyncDsp()
                            } label: {
                                Label(Loc.t("添加频段", "Add"), systemImage: "plus")
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 10).padding(.vertical, 9)
                                    .background(Color.white.opacity(0.07))
                                    .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Selected Band Fine Controls
                if vm.settings.dsp.parametricBands.indices.contains(selectedBandIndex) {
                    let i = selectedBandIndex
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Toggle(Loc.t("启用频段 #\(i + 1)", "Band #\(i + 1)"), isOn: Binding(
                                get: { vm.settings.dsp.parametricBands[i].enabled },
                                set: { vm.settings.dsp.parametricBands[i].enabled = $0; vm.saveAndSyncDsp() }
                            ))
                            .toggleStyle(.switch)

                            Picker(Loc.t("类型", "Type"), selection: Binding(
                                get: { vm.settings.dsp.parametricBands[i].filterType },
                                set: { vm.settings.dsp.parametricBands[i].filterType = $0; vm.saveAndSyncDsp() }
                            )) {
                                ForEach(filterTypes, id: \.0) { t in Text(t.1).tag(t.0) }
                            }
                            .frame(width: 155)

                            Picker(Loc.t("作用声道", "Scope"), selection: Binding(
                                get: { vm.settings.dsp.parametricBands[i].scope },
                                set: { vm.settings.dsp.parametricBands[i].scope = $0; vm.saveAndSyncDsp() }
                            )) {
                                ForEach(scopes, id: \.0) { s in Text(s.1).tag(s.0) }
                            }
                            .frame(width: 145)

                            Spacer()

                            if vm.settings.dsp.parametricBands.count > 1 {
                                Button(Loc.t("移除频段", "Delete")) {
                                    vm.settings.dsp.parametricBands.remove(at: i)
                                    selectedBandIndex = max(0, min(i, vm.settings.dsp.parametricBands.count - 1))
                                    vm.saveAndSyncDsp()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        HStack(spacing: 18) {
                            compactSlider(
                                title: Loc.t("频率 Freq", "Freq"),
                                valText: String(format: "%.0f Hz", vm.settings.dsp.parametricBands[i].freqHz),
                                val: Binding(
                                    get: { log10(Double(max(20, vm.settings.dsp.parametricBands[i].freqHz))) },
                                    set: { vm.settings.dsp.parametricBands[i].freqHz = Float(pow(10.0, $0)); vm.saveAndSyncDsp() }
                                ),
                                range: log10(20.0)...log10(20000.0)
                            )
                            compactSlider(
                                title: Loc.t("增益 Gain", "Gain"),
                                valText: String(format: "%+.1f dB", vm.settings.dsp.parametricBands[i].gainDb),
                                val: Binding(
                                    get: { Double(vm.settings.dsp.parametricBands[i].gainDb) },
                                    set: { vm.settings.dsp.parametricBands[i].gainDb = Float($0); vm.saveAndSyncDsp() }
                                ),
                                range: -18...18
                            )
                            compactSlider(
                                title: "Q 值",
                                valText: String(format: "%.2f", vm.settings.dsp.parametricBands[i].q),
                                val: Binding(
                                    get: { Double(vm.settings.dsp.parametricBands[i].q) },
                                    set: { vm.settings.dsp.parametricBands[i].q = Float($0); vm.saveAndSyncDsp() }
                                ),
                                range: 0.25...12.0
                            )
                        }
                    }
                    .padding(14)
                    .background(Color.white.opacity(0.05))
                    .cornerRadius(12)
                }
            } else {
                // Classic 10-band Graphic Faders
                let bandLabels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
                HStack(spacing: 8) {
                    ForEach(0..<10, id: \.self) { idx in
                        VStack(spacing: 8) {
                            Text(String(format: "%+.1f", vm.settings.dsp.eqBands[idx]))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                            VerticalEqFader(
                                value: Binding(
                                    get: { Double(vm.settings.dsp.eqBands[idx]) },
                                    set: { vm.settings.dsp.eqBands[idx] = Float($0); vm.saveAndSyncDsp() }
                                ),
                                range: -12...12
                            )
                            .frame(height: 128)
                            Text(bandLabels[idx])
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.white.opacity(0.8))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.04))
                .cornerRadius(12)
            }
        }
    }

    private func applyPreset(preamp: Float, tilt: Float, bands: [(Int32, Float, Float, Float)]) {
        vm.settings.dsp.eqEnabled = true
        vm.settings.dsp.parametricEqAdvanced = true
        vm.settings.dsp.preampDb = preamp
        vm.settings.dsp.eqTiltDb = tilt
        vm.settings.dsp.parametricBands = bands.map {
            ParametricEqBandModel(enabled: true, filterType: $0.0, freqHz: $0.1, gainDb: $0.2, q: $0.3, scope: 0)
        }
        selectedBandIndex = 0
        vm.saveAndSyncDsp()
    }

    private func compactSlider(title: String, valText: String, val: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.system(size: 10.5)).foregroundColor(.secondary)
                Spacer()
                Text(valText).font(.system(size: 10.5, design: .monospaced))
            }
            Slider(value: val, in: range).controlSize(.small)
        }
    }
}

struct InteractiveParametricEqCanvas: View {
    let curveDb: [Float]
    let spectrumBins: [Float]
    @Binding var bands: [ParametricEqBandModel]
    @Binding var selectedBandIndex: Int
    let isParametric: Bool
    let bandColors: [Color]
    let onChanged: () -> Void

    @State private var draggingIndex: Int? = nil

    var body: some View {
        GeometryReader { geo in
            let w = max(40, geo.size.width)
            let h = max(40, geo.size.height)

            ZStack {
                Canvas { context, size in
                    let midY = size.height * 0.5

                    // Subtle live FFT spectrum overlay
                    if spectrumBins.count > 1 {
                        var spec = Path()
                        spec.move(to: CGPoint(x: 0, y: size.height))
                        for i in 0..<spectrumBins.count {
                            let x = CGFloat(i) / CGFloat(spectrumBins.count - 1) * size.width
                            let mag = CGFloat(min(max(spectrumBins[i], 0), 1))
                            spec.addLine(to: CGPoint(x: x, y: size.height - mag * size.height * 0.8))
                        }
                        spec.addLine(to: CGPoint(x: size.width, y: size.height))
                        spec.closeSubpath()
                        context.fill(spec, with: .color(Color.cyan.opacity(0.10)))
                    }

                    // dB & Frequency grid
                    for db in [CGFloat(12), 6, 0, -6, -12] {
                        let y = midY - (db / 18.0) * (size.height * 0.44)
                        var g = Path()
                        g.move(to: CGPoint(x: 0, y: y))
                        g.addLine(to: CGPoint(x: size.width, y: y))
                        context.stroke(g, with: .color(.white.opacity(db == 0 ? 0.16 : 0.06)), lineWidth: 1)
                    }
                    for f in [50.0, 100.0, 250.0, 1000.0, 4000.0, 10000.0] {
                        let x = CGFloat(log10(f / 20.0) / log10(1000.0)) * size.width
                        var v = Path()
                        v.move(to: CGPoint(x: x, y: 0))
                        v.addLine(to: CGPoint(x: x, y: size.height))
                        context.stroke(v, with: .color(.white.opacity(0.05)), lineWidth: 1)
                    }

                    // Resulting EQ response curve
                    if curveDb.count > 1 {
                        var path = Path()
                        for i in 0..<curveDb.count {
                            let x = CGFloat(i) / CGFloat(curveDb.count - 1) * size.width
                            let clamped = CGFloat(min(max(curveDb[i], -18), 18))
                            let y = midY - (clamped / 18.0) * (size.height * 0.44)
                            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                        context.stroke(path, with: .color(Color(red: 0.30, green: 0.80, blue: 1.0)), lineWidth: 2.3)
                    }
                }

                // Draggable Band Handles when in Parametric mode
                if isParametric {
                    ForEach(Array(bands.enumerated()), id: \.element.id) { idx, band in
                        let nx = CGFloat(log10(Double(max(20, min(20000, band.freqHz))) / 20.0) / log10(1000.0))
                        let x = nx * w
                        let clampedG = CGFloat(min(max(band.gainDb, -18), 18))
                        let y = (h * 0.5) - (clampedG / 18.0) * (h * 0.44)
                        let sel = selectedBandIndex == idx
                        let c = bandColors[idx % bandColors.count]

                        Circle()
                            .fill(band.enabled ? c : Color.gray)
                            .frame(width: sel ? 16 : 12, height: sel ? 16 : 12)
                            .overlay(Circle().stroke(Color.white, lineWidth: sel ? 2 : 1))
                            .shadow(color: c.opacity(0.6), radius: sel ? 6 : 2)
                            .position(x: x, y: y)
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { drag in
                                        selectedBandIndex = idx
                                        let fx = min(max(drag.location.x / w, 0.0), 1.0)
                                        let fy = min(max(drag.location.y, 0.0), h)
                                        let newFreq = Float(20.0 * pow(1000.0, Double(fx)))
                                        let newGain = Float(((h * 0.5) - fy) / (h * 0.44) * 18.0)
                                        bands[idx].freqHz = min(max(newFreq, 20), 20000)
                                        bands[idx].gainDb = min(max(newGain, -18), 18)
                                        onChanged()
                                    }
                            )
                    }
                }
            }
        }
    }
}
