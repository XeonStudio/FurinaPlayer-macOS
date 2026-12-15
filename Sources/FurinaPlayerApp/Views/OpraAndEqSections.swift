import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Complete OPRA / AutoEQ Headphone Correction Workbench (Matches ECHO Screenshots 1 & 2)

struct OpraHeadphoneWorkbench: View {
    @ObservedObject var vm: PlayerViewModel
    @ObservedObject var catalog: OpraCatalogService

    @State private var sourceMode: Int = 0 // 0 = OPRA (All), 1 = AutoEQ
    @State private var subTab: Int = 0     // 0 = All Vendors, 1 = Favorites, 2 = Recent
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
                        }
                        .buttonStyle(.plain)
                        .help(Loc.t("清除搜索", "Clear search"))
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
                .help(Loc.t("刷新 OPRA 数据库", "Refresh OPRA Database"))

                Button(Loc.t("导入 APO (.txt)", "Import APO")) {
                    let panel = NSOpenPanel()
                    panel.title = Loc.t("导入 Equalizer APO 配置文件", "Import Equalizer APO Profile")
                    panel.prompt = Loc.t("导入", "Import")
                    panel.allowedContentTypes = [.plainText]
                    if panel.runModal() == .OK, let url = panel.url {
                        vm.importApoEq(from: url, targetIsOpra: true)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 6)

                Text(catalogStatusLabel)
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
                    .foregroundColor(.primary.opacity(0.8))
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
                            Text(Loc.t("\(v.productCount) 款 / \(v.eqCount) 个预设", "\(v.productCount) models / \(v.eqCount) presets"))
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
                            Text(Loc.t("\(v.productCount) 款 / \(v.eqCount) 个预设", "\(v.productCount) models / \(v.eqCount) presets"))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    } else {
                        Text(subTab == 1 ? Loc.t("收藏耳机", "Favorites") : (subTab == 2 ? Loc.t("最近使用", "Recent") : Loc.t("搜索结果", "Search Results")))
                            .font(.system(size: 13, weight: .bold))
                        Text(Loc.t("\(activeProductsList.count) 款", "\(activeProductsList.count) models"))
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
                                        Text(Loc.t("\(prod.eqs.count) 个预设 >", "\(prod.eqs.count) presets >"))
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
                            .fill(vm.isLightAppearance ? Color.black.opacity(0.06) : Color.white.opacity(0.08))
                            .frame(width: 42, height: 42)
                        Image(systemName: prod.subtype.contains("in_ear") ? "earbuds" : "headphones")
                            .font(.system(size: 18))
                            .foregroundColor(.primary.opacity(0.8))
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
                    .help(isFav ? Loc.t("取消收藏", "Remove from Favorites") : Loc.t("收藏型号", "Add to Favorites"))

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
                                            .fill(sel ? Color(red: 0.25, green: 0.72, blue: 1.0) : (vm.isLightAppearance ? Color.black.opacity(0.18) : Color.white.opacity(0.2)))
                                            .frame(width: 7, height: 7)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(eq.author).font(.system(size: 11.5, weight: .semibold)).foregroundColor(.primary)
                                            Text(eq.details.isEmpty ? Loc.t("\(eq.bands.count) 个滤波器", "\(eq.bands.count) filters") : eq.details)
                                                .font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(sel ? Color.blue.opacity(vm.isLightAppearance ? 0.16 : 0.24) : (vm.isLightAppearance ? Color.black.opacity(0.04) : Color.white.opacity(0.04)))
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
                Text(Loc.t(
                    "OPRA 滤波器 \(bCount)/\(bCount) · \(vm.settings.dsp.opraVoicingAdjusted ? "已调整" : "原曲线")",
                    "OPRA Filters \(bCount)/\(bCount) · \(vm.settings.dsp.opraVoicingAdjusted ? "Adjusted" : "Original")"
                ))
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

    private var catalogStatusLabel: String {
        if catalog.isRefreshing && !catalog.loadStatusText.isEmpty {
            return catalog.loadStatusText
        }
        let isBuiltin = catalog.loadStatusText.contains("内置库") || catalog.loadStatusText.contains("Built-in")
        let zh = "\(catalog.vendors.count) 品牌 · \(catalog.allProducts.count) 款 · \(catalog.totalPresetCount) 曲线" + (isBuiltin ? " (内置库)" : "")
        let en = "\(catalog.vendors.count) vendors · \(catalog.allProducts.count) models · \(catalog.totalPresetCount) presets" + (isBuiltin ? " (Built-in)" : "")
        return Loc.t(zh, en)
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
                let origPts: [CGPoint] = (0..<originalDb.count).map { i in
                    let x = padLeft + CGFloat(i) / CGFloat(originalDb.count - 1) * w
                    let y = yFor(CGFloat(originalDb[i]))
                    return CGPoint(x: x, y: y)
                }
                let origPath = SmoothCurvePathBuilder.cubicPath(points: origPts)
                context.stroke(origPath, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.3, dash: [4, 3]))
            }

            if adjustedDb.count > 1 {
                let adjPts: [CGPoint] = (0..<adjustedDb.count).map { i in
                    let x = padLeft + CGFloat(i) / CGFloat(adjustedDb.count - 1) * w
                    let y = yFor(CGFloat(adjustedDb[i]))
                    return CGPoint(x: x, y: y)
                }
                let adjPath = SmoothCurvePathBuilder.cubicPath(points: adjPts)
                let fillPath = SmoothCurvePathBuilder.closedAreaPath(points: adjPts, baselineY: yFor(0))
                context.fill(fillPath, with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.30, green: 0.72, blue: 1.0).opacity(0.22),
                        Color(red: 0.30, green: 0.72, blue: 1.0).opacity(0.02),
                        Color(red: 0.30, green: 0.72, blue: 1.0).opacity(0.18)
                    ]),
                    startPoint: CGPoint(x: padLeft, y: 0),
                    endPoint: CGPoint(x: padLeft, y: h)
                ))
                context.stroke(adjPath, with: .color(Color(red: 0.30, green: 0.72, blue: 1.0)), lineWidth: 2.2)
            }
        }
    }
}

// MARK: - Studio Parametric EQ + Mix Assistant + 10-Band Graphic EQ Workbench

struct ParametricEqWorkbench: View {
    @ObservedObject var vm: PlayerViewModel
    @ObservedObject var telemetry: AudioMeterTelemetry
    @State private var selectedBandIndex: Int = 0
    @State private var currentPresetName: String = ""
    @State private var userPresetName: String = ""

    init(vm: PlayerViewModel) {
        self.vm = vm
        self.telemetry = vm.telemetry
    }

    private let scaleSteps: [Float] = [6, 12, 18, 24]
    private let graphicLabels = ["31.3", "62.5", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    private let filterTypes: [(Int32, String)] = [
        (0, "Peak"), (1, "Low Shelf"), (2, "High Shelf"), (3, "Low Pass"), (4, "High Pass"), (5, "Notch")
    ]
    private let scopes: [(Int32, String)] = [
        (0, "Stereo"), (1, "Left"), (2, "Right"), (3, "Mid"), (4, "Side")
    ]
    private let wearingStyles: [(Int32, String)] = [
        (0, "Auto"), (1, "Over-Ear"), (2, "On-Ear"), (3, "IEM"), (4, "TWS"), (5, "Earbud")
    ]
    private let driverTypes: [(Int32, String)] = [
        (0, "Auto"), (1, "DD"), (2, "Planar"), (3, "BA"), (4, "Hybrid"), (5, "EST")
    ]
    private let tuningStyles: [(Int32, String)] = [
        (0, "Auto"), (1, "Harman"), (2, "Warm"), (3, "Bright"), (4, "V-Shaped"), (5, "Bass-Heavy"), (6, "Mid-Centric")
    ]
    private let bandColors: [Color] = [
        .purple,
        .cyan,
        .teal,
        .green,
        .yellow,
        .orange,
        Color(red: 0.58, green: 0.36, blue: 0.96),
        .blue,
        Color(red: 0.96, green: 0.72, blue: 0.16),
        .pink
    ]

    private var effectiveScaleDb: Float {
        let raw = vm.settings.dsp.eqScaleDb
        return scaleSteps.contains(raw) ? raw : 12.0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            topHeaderBar

            // Interactive Parametric Frequency Response Graph + Live FFT + Band Nodes
            InteractiveParametricEqCanvas(
                curveDb: vm.eqCurveDb,
                spectrumBins: vm.spectrumBins,
                showSpectrum: vm.settings.dsp.eqShowSpectrum,
                scaleDb: effectiveScaleDb,
                bands: $vm.settings.dsp.parametricBands,
                selectedBandIndex: $selectedBandIndex,
                bandColors: bandColors,
                onBeginDrag: {
                    vm.pushEqUndoSnapshot()
                },
                onChanged: {
                    syncAfterParametricEdit()
                }
            )
            .frame(height: 232)
            .padding(10)
            .background(Color.black.opacity(0.28))
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))

            if vm.settings.dsp.parametricEqAdvanced {
                parametricInspectorSection
            } else {
                mixAssistantCard
                graphicTenBandCard
            }

            bottomActionBar
        }
    }

    // MARK: - Top Header Bar

    private var topHeaderBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle(Loc.t("参数 EQ", "Parametric EQ"), isOn: Binding(
                    get: { vm.settings.dsp.eqEnabled },
                    set: { vm.settings.dsp.eqEnabled = $0; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                .fixedSize(horizontal: true, vertical: false)

                presetMenu

                Spacer(minLength: 6)

                // Sub-mode pill: [参数 EQ (Parametric) | 音频均衡 & Mix Assistant]
                HStack(spacing: 2) {
                    subModeButton(title: Loc.t("参数 EQ (Parametric)", "Parametric EQ"), isActive: vm.settings.dsp.parametricEqAdvanced) {
                        vm.settings.dsp.parametricEqAdvanced = true
                        vm.saveAndSyncDsp()
                    }
                    subModeButton(title: Loc.t("音频均衡 & Mix Assistant", "Graphic & Mix Assistant"), isActive: !vm.settings.dsp.parametricEqAdvanced) {
                        vm.settings.dsp.parametricEqAdvanced = false
                        vm.saveAndSyncDsp()
                    }
                }
                .padding(3)
                .background(Color.white.opacity(0.06))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08), lineWidth: 1))
            }

            HStack(spacing: 8) {
                pillToggleButton(
                    title: Loc.t("频谱", "Spectrum"),
                    systemImage: "waveform",
                    isOn: vm.settings.dsp.eqShowSpectrum,
                    accent: .cyan
                ) {
                    vm.settings.dsp.eqShowSpectrum.toggle()
                    vm.saveAndSyncDsp()
                }

                HStack(spacing: 4) {
                    iconActionButton(systemName: "arrow.uturn.backward", help: Loc.t("撤销 EQ", "Undo EQ"), disabled: vm.eqUndoStack.isEmpty) {
                        vm.undoEq()
                    }
                    iconActionButton(systemName: "arrow.uturn.forward", help: Loc.t("重做 EQ", "Redo EQ"), disabled: vm.eqRedoStack.isEmpty) {
                        vm.redoEq()
                    }
                    iconActionButton(systemName: "arrow.counterclockwise", help: Loc.t("重置 EQ 曲线", "Reset EQ"), disabled: false) {
                        resetAllEq()
                    }
                }

                // Vertical dB Scale Stepper: - ±12 dB +
                HStack(spacing: 0) {
                    Button { stepScale(delta: -1) } label: {
                        Text("-")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(effectiveScaleDb <= scaleSteps.first!)
                    .opacity(effectiveScaleDb <= scaleSteps.first! ? 0.35 : 0.9)
                    .help(Loc.t("缩小 dB 刻度范围", "Decrease dB scale range"))

                    Text("±\(Int(effectiveScaleDb)) dB")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .frame(minWidth: 52)
                        .foregroundColor(.white.opacity(0.9))

                    Button { stepScale(delta: 1) } label: {
                        Text("+")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(effectiveScaleDb >= scaleSteps.last!)
                    .opacity(effectiveScaleDb >= scaleSteps.last! ? 0.35 : 0.9)
                    .help(Loc.t("扩大 dB 刻度范围", "Increase dB scale range"))
                }
                .padding(.horizontal, 4)
                .background(Color.white.opacity(0.06))
                .cornerRadius(6)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.08), lineWidth: 1))

                pillToggleButton(
                    title: Loc.t("自动", "Auto Preamp"),
                    systemImage: "bolt.shield",
                    isOn: vm.settings.dsp.eqAutoPreamp,
                    accent: Color(red: 0.30, green: 0.80, blue: 1.0)
                ) {
                    vm.settings.dsp.eqAutoPreamp.toggle()
                    vm.applyEqAutoPreampIfEnabled()
                    vm.saveAndSyncDsp()
                }

                Spacer()

                Text(String(format: "Preamp %+.1f dB", vm.settings.dsp.preampDb))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.05))
                    .cornerRadius(6)
            }
        }
    }

    private var presetMenu: some View {
        Menu {
            Section(Loc.t("经典均衡预设 (9)", "Classic Presets")) {
                ForEach(EqPresetCatalog.classicPresets) { preset in
                    let displayName = localizedClassicPresetName(preset)
                    Button {
                        applyClassicPreset(preset)
                    } label: {
                        HStack {
                            Text(displayName)
                            if currentPresetName == preset.name || currentPresetName == displayName {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }

            Section(Loc.t("参数 EQ 预设", "Parametric Presets")) {
                ForEach(EqPresetCatalog.parametricPresets) { preset in
                    Button {
                        applyParametricPreset(preset)
                    } label: {
                        HStack {
                            Text(preset.name)
                            if currentPresetName == preset.name {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }

            Section(Loc.t("用户保存预设", "User Presets")) {
                if vm.settings.dsp.userEqPresets.isEmpty {
                    Text(Loc.t("暂无用户预设", "No user presets"))
                } else {
                    ForEach(vm.settings.dsp.userEqPresets) { userPreset in
                        Menu(userPreset.name) {
                            Button(Loc.t("应用预设", "Apply")) {
                                vm.applyUserEqPreset(userPreset)
                                currentPresetName = userPreset.name
                                selectedBandIndex = 0
                            }
                            Button(role: .destructive) {
                                vm.deleteUserEqPreset(id: userPreset.id)
                                if currentPresetName == userPreset.name {
                                    currentPresetName = ""
                                }
                            } label: {
                                Label(Loc.t("删除预设", "Delete"), systemImage: "trash")
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 10.5))
                Text(currentPresetName.isEmpty ? Loc.t("预置曲线", "Presets") : currentPresetName)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.07))
            .cornerRadius(7)
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Parametric Inspector Section

    private var parametricInspectorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 18) {
                compactSlider(
                    title: Loc.t("前级 Preamp", "Preamp"),
                    valText: String(format: "%+.1f dB", vm.settings.dsp.preampDb),
                    val: Binding(get: { Double(vm.settings.dsp.preampDb) }, set: { vm.settings.dsp.preampDb = Float($0); vm.saveAndSyncDsp() }),
                    range: -18...6
                )
                compactSlider(
                    title: Loc.t("斜率 Tilt", "Tilt"),
                    valText: String(format: "%+.1f dB", vm.settings.dsp.eqTiltDb),
                    val: Binding(get: { Double(vm.settings.dsp.eqTiltDb) }, set: { vm.settings.dsp.eqTiltDb = Float($0); vm.saveAndSyncDsp() }),
                    range: -6...6
                )
                compactSlider(
                    title: Loc.t("强度 Strength", "Strength"),
                    valText: String(format: "%.0f%%", vm.settings.dsp.eqStrengthPercent),
                    val: Binding(get: { Double(vm.settings.dsp.eqStrengthPercent) }, set: { vm.settings.dsp.eqStrengthPercent = Float($0); vm.saveAndSyncDsp() }),
                    range: 0...150
                )
            }
            .padding(12)
            .background(Color.white.opacity(0.04))
            .cornerRadius(10)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(vm.settings.dsp.parametricBands.enumerated()), id: \.element.id) { idx, band in
                        let sel = selectedBandIndex == idx
                        let c = bandColors[idx % bandColors.count]
                        Button {
                            selectedBandIndex = idx
                        } label: {
                            VStack(spacing: 2) {
                                HStack(spacing: 5) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(idx == 4 ? .black : .white)
                                        .frame(width: 15, height: 15)
                                        .background(band.enabled ? c : Color.gray.opacity(0.5))
                                        .clipShape(Circle())
                                    Text(formatFreqLabel(band.freqHz))
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                }
                                Text(String(format: "%+.1f dB · Q %.2f", band.gainDb, band.q))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(sel ? c.opacity(0.20) : Color.white.opacity(0.04))
                            .cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(sel ? c.opacity(0.85) : Color.white.opacity(0.06), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }

                    if vm.settings.dsp.parametricBands.count < 16 {
                        Button {
                            vm.pushEqUndoSnapshot()
                            vm.settings.dsp.parametricBands.append(ParametricEqBandModel(filterType: 0, freqHz: 1500, gainDb: 0, q: 1.41))
                            selectedBandIndex = vm.settings.dsp.parametricBands.count - 1
                            syncAfterParametricEdit()
                        } label: {
                            Label(Loc.t("添加频段", "Add Band"), systemImage: "plus")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(Color.white.opacity(0.07))
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if vm.settings.dsp.parametricBands.indices.contains(selectedBandIndex) {
                let i = selectedBandIndex
                let gainLimit = Double(max(18, effectiveScaleDb))
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Toggle(Loc.t("启用频段 #\(i + 1)", "Band #\(i + 1)"), isOn: Binding(
                            get: { vm.settings.dsp.parametricBands[i].enabled },
                            set: {
                                vm.pushEqUndoSnapshot()
                                vm.settings.dsp.parametricBands[i].enabled = $0
                                syncAfterParametricEdit()
                            }
                        ))
                        .toggleStyle(.switch)

                        Picker(Loc.t("类型", "Type"), selection: Binding(
                            get: { vm.settings.dsp.parametricBands[i].filterType },
                            set: {
                                vm.pushEqUndoSnapshot()
                                vm.settings.dsp.parametricBands[i].filterType = $0
                                syncAfterParametricEdit()
                            }
                        )) {
                            ForEach(filterTypes, id: \.0) { t in Text(t.1).tag(t.0) }
                        }
                        .frame(width: 155)

                        Picker(Loc.t("声道", "Scope"), selection: Binding(
                            get: { vm.settings.dsp.parametricBands[i].scope },
                            set: {
                                vm.pushEqUndoSnapshot()
                                vm.settings.dsp.parametricBands[i].scope = $0
                                syncAfterParametricEdit()
                            }
                        )) {
                            ForEach(scopes, id: \.0) { s in Text(s.1).tag(s.0) }
                        }
                        .frame(width: 145)

                        Spacer()

                        if vm.settings.dsp.parametricBands.count > 1 {
                            Button(Loc.t("移除频段", "Remove Band")) {
                                vm.pushEqUndoSnapshot()
                                vm.settings.dsp.parametricBands.remove(at: i)
                                selectedBandIndex = max(0, min(i, vm.settings.dsp.parametricBands.count - 1))
                                syncAfterParametricEdit()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    HStack(spacing: 18) {
                        compactSlider(
                            title: Loc.t("频率 Freq", "Freq"),
                            valText: formatFreqLabel(vm.settings.dsp.parametricBands[i].freqHz),
                            val: Binding(
                                get: { log10(Double(max(20, vm.settings.dsp.parametricBands[i].freqHz))) },
                                set: {
                                    vm.settings.dsp.parametricBands[i].freqHz = Float(pow(10.0, $0))
                                    syncAfterParametricEdit()
                                }
                            ),
                            range: log10(20.0)...log10(20000.0)
                        )
                        compactSlider(
                            title: Loc.t("增益 Gain", "Gain"),
                            valText: String(format: "%+.1f dB", vm.settings.dsp.parametricBands[i].gainDb),
                            val: Binding(
                                get: { Double(vm.settings.dsp.parametricBands[i].gainDb) },
                                set: {
                                    vm.settings.dsp.parametricBands[i].gainDb = Float($0)
                                    syncAfterParametricEdit()
                                }
                            ),
                            range: -gainLimit...gainLimit
                        )
                        compactSlider(
                            title: Loc.t("Q 值", "Q Factor"),
                            valText: String(format: "%.2f", vm.settings.dsp.parametricBands[i].q),
                            val: Binding(
                                get: { Double(vm.settings.dsp.parametricBands[i].q) },
                                set: {
                                    vm.settings.dsp.parametricBands[i].q = Float($0)
                                    syncAfterParametricEdit()
                                }
                            ),
                            range: 0.25...12.0
                        )
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.05))
                .cornerRadius(12)
            }
        }
    }

    // MARK: - Mix Assistant Card

    private var mixAssistantCard: some View {
        let mix = vm.settings.dsp.mixAssistant
        let activeTarget = MixAssistantAnalyzer.targetProfile(for: mix.targetId)
        let opraLinkedLabel: String = {
            if vm.settings.dsp.opraEnabled && !vm.settings.dsp.opraSelectedModel.isEmpty {
                let modelText = [vm.settings.dsp.opraSelectedVendor, vm.settings.dsp.opraSelectedModel]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                return Loc.t("已联动耳机校正: \(modelText)", "Linked OPRA: \(modelText)")
            }
            return Loc.t("OPRA 600 耳机匹配", "OPRA 600 Headphone Fit")
        }()

        return VStack(alignment: .leading, spacing: 12) {
            // Card Header
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("Mix Assistant 智能混音平衡助手", "Mix Assistant"))
                        .font(.system(size: 13.5, weight: .bold))
                    Text(Loc.t("源自 Neutron Pro Tonal Balance 感知学习 · De-Masking 防掩蔽 · Sculptor 音色塑形", "Tonal Balance Learning · De-Masking · Sculptor Tone Shaping"))
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }

                Spacer()

                HStack(spacing: 5) {
                    Circle()
                        .fill(vm.isMixAssistantAnalyzing ? Color.orange : (vm.mixAssistantResult != nil ? Color.green : Color(red: 0.30, green: 0.80, blue: 1.0)))
                        .frame(width: 6, height: 6)
                    if vm.isMixAssistantAnalyzing {
                        Text(Loc.t("正在感知分析...", "Analyzing..."))
                            .font(.system(size: 10.5, weight: .semibold))
                    } else if let res = vm.mixAssistantResult {
                        Text(Loc.t("已识别曲风: \(res.detectedGenreName)", "Detected: \(localizedGenreName(res.detectedGenreName))"))
                            .font(.system(size: 10.5, weight: .semibold))
                    } else {
                        Text(Loc.t("点击学习音频或分析音轨获取平衡推荐", "Click Learn or Analyze for balance recommendations"))
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.06))
                .cornerRadius(999)
            }

            // Row 1: Learn / Analyze, Target Profile Menu, De-Mask switch, Optimization Intensity
            HStack(spacing: 10) {
                Button {
                    vm.runMixAssistantAnalysis()
                } label: {
                    Label(Loc.t("学习音频 (Learn)", "Learn"), systemImage: "waveform.and.magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(vm.isMixAssistantAnalyzing)

                Button {
                    vm.runMixAssistantAnalysis()
                } label: {
                    Label(Loc.t("分析音轨 (Analyze)", "Analyze"), systemImage: "wand.and.stars")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(vm.isMixAssistantAnalyzing)

                Menu {
                    ForEach(MixAssistantAnalyzer.targetProfiles) { profile in
                        Button {
                            vm.settings.dsp.mixAssistant.targetId = profile.id
                            vm.saveAndSyncDsp()
                        } label: {
                            HStack {
                                Text(localizedTargetName(profile))
                                if mix.targetId == profile.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(Loc.t("目标风格:", "Target:"))
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                        Text(localizedTargetName(activeTarget))
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.06))
                    .cornerRadius(6)
                }
                .menuStyle(.borderlessButton)
                .help(Loc.t("选择 Mix Assistant 目标频响曲线", "Select Mix Assistant target curve"))

                Toggle(Loc.t("自动防掩蔽 (De-Mask)", "De-Mask"), isOn: Binding(
                    get: { vm.settings.dsp.mixAssistant.deMaskEnabled },
                    set: { vm.settings.dsp.mixAssistant.deMaskEnabled = $0; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)

                Picker(Loc.t("优化目标", "Goal"), selection: Binding(
                    get: { vm.settings.dsp.mixAssistant.intensityMode },
                    set: { vm.settings.dsp.mixAssistant.intensityMode = $0; vm.saveAndSyncDsp() }
                )) {
                    Text(Loc.t("温和 Gentle", "Gentle")).tag(Int32(0))
                    Text(Loc.t("标准均衡 Balanced", "Balanced")).tag(Int32(1))
                    Text(Loc.t("深度 Deep", "Deep")).tag(Int32(2))
                }
                .pickerStyle(.segmented)
                .fixedSize(horizontal: true, vertical: false)
            }

            // Row 2: OPRA Headphone Fit Box
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "headphones")
                        .font(.system(size: 12))
                        .foregroundColor(vm.settings.dsp.opraEnabled ? Color(red: 0.35, green: 0.85, blue: 1.0) : .secondary)
                    Text(opraLinkedLabel)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(vm.settings.dsp.opraEnabled ? (vm.isLightAppearance ? .accentColor : Color(red: 0.45, green: 0.88, blue: 1.0)) : .primary)
                    Spacer()
                    Toggle(Loc.t("联动耳机校正", "Link OPRA"), isOn: Binding(
                        get: { vm.settings.dsp.mixAssistant.linkOpraEnabled },
                        set: { vm.settings.dsp.mixAssistant.linkOpraEnabled = $0; vm.saveAndSyncDsp() }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)
                }

                HStack(spacing: 12) {
                    Picker(Loc.t("佩戴方式", "Wear"), selection: Binding(
                        get: { vm.settings.dsp.mixAssistant.wearingStyle },
                        set: { vm.settings.dsp.mixAssistant.wearingStyle = $0; vm.saveAndSyncDsp() }
                    )) {
                        ForEach(wearingStyles, id: \.0) { item in Text(item.1).tag(item.0) }
                    }
                    .frame(maxWidth: 165)

                    Picker(Loc.t("单元类别", "Driver"), selection: Binding(
                        get: { vm.settings.dsp.mixAssistant.driverType },
                        set: { vm.settings.dsp.mixAssistant.driverType = $0; vm.saveAndSyncDsp() }
                    )) {
                        ForEach(driverTypes, id: \.0) { item in Text(item.1).tag(item.0) }
                    }
                    .frame(maxWidth: 155)

                    Picker(Loc.t("调音风格", "Tuning"), selection: Binding(
                        get: { vm.settings.dsp.mixAssistant.tuningStyle },
                        set: { vm.settings.dsp.mixAssistant.tuningStyle = $0; vm.saveAndSyncDsp() }
                    )) {
                        ForEach(tuningStyles, id: \.0) { item in Text(item.1).tag(item.0) }
                    }
                    .frame(maxWidth: 175)

                    compactSlider(
                        title: Loc.t("拟合力度", "Fit Strength"),
                        valText: String(format: "%.0f%%", vm.settings.dsp.mixAssistant.opraFitStrengthPct),
                        val: Binding(
                            get: { Double(vm.settings.dsp.mixAssistant.opraFitStrengthPct) },
                            set: { vm.settings.dsp.mixAssistant.opraFitStrengthPct = Float($0); vm.saveAndSyncDsp() }
                        ),
                        range: 0...100
                    )
                }
            }
            .padding(10)
            .background(Color.black.opacity(0.22))
            .cornerRadius(9)
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.06), lineWidth: 1))

            // Row 3: Amount, Bass Sculpt, Treble Sculpt + Spectral Issue Tags + Apply / AB / Reset
            HStack(spacing: 16) {
                compactSlider(
                    title: Loc.t("匹配强度 Amount", "Amount"),
                    valText: String(format: "%.0f%%", vm.settings.dsp.mixAssistant.amountPct),
                    val: Binding(
                        get: { Double(vm.settings.dsp.mixAssistant.amountPct) },
                        set: { vm.settings.dsp.mixAssistant.amountPct = Float($0); vm.saveAndSyncDsp() }
                    ),
                    range: 0...150
                )
                compactSlider(
                    title: Loc.t("低频 Sculpt (Low Shelf)", "Bass Sculpt"),
                    valText: String(format: "%+.1f dB", vm.settings.dsp.mixAssistant.bassSculptDb),
                    val: Binding(
                        get: { Double(vm.settings.dsp.mixAssistant.bassSculptDb) },
                        set: { vm.settings.dsp.mixAssistant.bassSculptDb = Float($0); vm.saveAndSyncDsp() }
                    ),
                    range: -6...6
                )
                compactSlider(
                    title: Loc.t("高频 Sculpt (High Shelf)", "Treble Sculpt"),
                    valText: String(format: "%+.1f dB", vm.settings.dsp.mixAssistant.trebleSculptDb),
                    val: Binding(
                        get: { Double(vm.settings.dsp.mixAssistant.trebleSculptDb) },
                        set: { vm.settings.dsp.mixAssistant.trebleSculptDb = Float($0); vm.saveAndSyncDsp() }
                    ),
                    range: -6...6
                )
            }

            HStack(spacing: 8) {
                if let res = vm.mixAssistantResult {
                    let tags = res.spectralIssueSummary
                        .components(separatedBy: " · ")
                        .filter { !$0.isEmpty }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Text(String(format: "DR %.1f dB", res.dynamicRangeDb))
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.cyan.opacity(0.18))
                                .foregroundColor(.cyan)
                                .cornerRadius(5)

                            ForEach(tags, id: \.self) { tag in
                                let isBalanced = tag.contains("无明显掩蔽") || tag.localizedCaseInsensitiveContains("No Significant Masking")
                                Text(localizedSpectralIssueTag(tag))
                                    .font(.system(size: 10, weight: .medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background((isBalanced ? Color.green : Color.orange).opacity(0.18))
                                    .foregroundColor(isBalanced ? .green : .orange)
                                    .cornerRadius(5)
                            }
                        }
                    }
                } else {
                    Text(localizedTargetSubtitle(activeTarget))
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Button(Loc.t("应用助手方案 Apply", "Apply")) {
                    vm.applyMixAssistantSolution()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(vm.mixAssistantResult == nil)
                .fixedSize(horizontal: true, vertical: false)

                Button {
                    vm.toggleMixAssistantAB()
                } label: {
                    Text(vm.mixAssistantAbBypass ? Loc.t("A/B 旁路中", "A/B Bypass") : Loc.t("A/B 对比", "A/B"))
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(vm.mixAssistantAbBypass ? Color.orange.opacity(0.28) : (vm.isLightAppearance ? Color.black.opacity(0.06) : Color.white.opacity(0.08)))
                        .foregroundColor(vm.mixAssistantAbBypass ? .orange : .primary)
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)

                Button(Loc.t("重置", "Reset")) {
                    vm.resetMixAssistant()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    // MARK: - 10-Band Graphic EQ Card

    private var graphicTenBandCard: some View {
        let scale = Double(effectiveScaleDb)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("10 段图形均衡推子 (Graphic EQ)", "10-Band Graphic EQ"))
                        .font(.system(size: 13, weight: .bold))
                    Text(Loc.t("与上方参数 EQ 曲线双向实时同步", "Bidirectionally synced in real time with the parametric curve above"))
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(Loc.t("推子归零", "Zero Faders")) {
                    vm.pushEqUndoSnapshot()
                    vm.settings.dsp.eqBands = [Float](repeating: 0, count: 10)
                    vm.syncParametric10FromGraphic()
                    vm.applyEqAutoPreampIfEnabled()
                    vm.saveAndSyncDsp()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                ForEach(0..<10, id: \.self) { idx in
                    let val = idx < vm.settings.dsp.eqBands.count ? vm.settings.dsp.eqBands[idx] : 0
                    VStack(spacing: 8) {
                        Text(String(format: "%+.1f", val))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(abs(val) > 0.05 ? Color(red: 0.40, green: 0.85, blue: 1.0) : .secondary)
                        VerticalEqFader(
                            value: Binding(
                                get: { Double(idx < vm.settings.dsp.eqBands.count ? vm.settings.dsp.eqBands[idx] : 0) },
                                set: { newVal in
                                    guard idx < vm.settings.dsp.eqBands.count else { return }
                                    vm.settings.dsp.eqEnabled = true
                                    vm.settings.dsp.eqBands[idx] = Float(newVal)
                                    vm.syncParametric10FromGraphic()
                                    vm.applyEqAutoPreampIfEnabled()
                                    vm.saveAndSyncDsp()
                                }
                            ),
                            range: -scale...scale,
                            onEditingChanged: { began in
                                if began {
                                    vm.pushEqUndoSnapshot()
                                }
                            }
                        )
                        .frame(height: 134)
                        Text(graphicLabels[idx])
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundColor(.white.opacity(0.82))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.04))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    // MARK: - Bottom Bar

    private var bottomActionBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                TextField(Loc.t("保存为用户预设名称...", "Save as user preset name..."), text: $userPresetName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .frame(minWidth: 180)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.06))
            .cornerRadius(7)
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.08), lineWidth: 1))

            Button(Loc.t("保存到预设", "Save Preset")) {
                let trimmed = userPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                vm.saveUserEqPreset(name: trimmed)
                currentPresetName = trimmed
                userPresetName = ""
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(userPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Spacer()

            Button(Loc.t("重置曲线", "Reset Curve")) {
                resetAllEq()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(Loc.t("导入预设 / APO", "Import Preset / APO")) {
                let panel = NSOpenPanel()
                panel.title = Loc.t("导入 Equalizer APO 预设", "Import Equalizer APO Preset")
                panel.prompt = Loc.t("导入", "Import")
                panel.allowedContentTypes = [.plainText]
                if panel.runModal() == .OK, let url = panel.url {
                    vm.importApoEq(from: url, targetIsOpra: false)
                    currentPresetName = url.deletingPathExtension().lastPathComponent
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.white.opacity(0.04))
        .cornerRadius(10)
    }

    // MARK: - Helpers

    private func syncAfterParametricEdit() {
        vm.settings.dsp.eqEnabled = true
        vm.syncGraphic10FromParametric()
        vm.applyEqAutoPreampIfEnabled()
        vm.saveAndSyncDsp()
    }

    private func applyClassicPreset(_ preset: ClassicEqPreset) {
        vm.pushEqUndoSnapshot()
        vm.settings.dsp.eqEnabled = true
        vm.settings.dsp.preampDb = preset.preampDb
        vm.settings.dsp.eqTiltDb = 0
        vm.settings.dsp.eqStrengthPercent = 100
        vm.settings.dsp.eqBands = preset.bands10
        vm.syncParametric10FromGraphic()
        vm.applyEqAutoPreampIfEnabled()
        selectedBandIndex = 0
        currentPresetName = localizedClassicPresetName(preset)
        vm.saveAndSyncDsp()
    }

    private func applyParametricPreset(_ preset: ParametricEqPreset) {
        vm.pushEqUndoSnapshot()
        vm.settings.dsp.eqEnabled = true
        vm.settings.dsp.preampDb = preset.preampDb
        vm.settings.dsp.eqTiltDb = preset.tiltDb
        vm.settings.dsp.eqStrengthPercent = 100
        vm.settings.dsp.parametricBands = preset.bands
        vm.syncGraphic10FromParametric()
        vm.applyEqAutoPreampIfEnabled()
        selectedBandIndex = 0
        currentPresetName = preset.name
        vm.saveAndSyncDsp()
    }

    private func resetAllEq() {
        vm.pushEqUndoSnapshot()
        vm.settings.dsp.preampDb = 0
        vm.settings.dsp.eqTiltDb = 0
        vm.settings.dsp.eqStrengthPercent = 100
        vm.settings.dsp.eqBands = [Float](repeating: 0, count: 10)
        vm.settings.dsp.parametricBands = DspSettingsModel.defaultTenBandParametricNodes()
        selectedBandIndex = 0
        currentPresetName = ""
        vm.saveAndSyncDsp()
    }

    private func stepScale(delta: Int) {
        let idx = scaleSteps.firstIndex(of: effectiveScaleDb) ?? 1
        let nextIdx = min(max(idx + delta, 0), scaleSteps.count - 1)
        vm.settings.dsp.eqScaleDb = scaleSteps[nextIdx]
        vm.saveAndSyncDsp()
    }

    private func formatFreqLabel(_ hz: Float) -> String {
        if hz >= 1000 {
            return String(format: "%.1fk Hz", hz / 1000.0)
        }
        return String(format: "%.0f Hz", hz)
    }

    private func subModeButton(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                .foregroundColor(isActive ? .white : .secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isActive ? Color(red: 0.22, green: 0.60, blue: 0.96).opacity(0.38) : Color.clear)
                .cornerRadius(6)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
    }

    private func pillToggleButton(title: String, systemImage: String, isOn: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 10))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(isOn ? accent.opacity(0.24) : Color.white.opacity(0.05))
            .foregroundColor(isOn ? .white : .secondary)
            .cornerRadius(6)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(isOn ? accent.opacity(0.70) : Color.white.opacity(0.08), lineWidth: 1))
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
    }

    private func iconActionButton(systemName: String, help: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .semibold))
                .frame(width: 24, height: 22)
                .background(Color.white.opacity(0.06))
                .cornerRadius(6)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 0.92)
        .help(help)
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

    private func localizedClassicPresetName(_ preset: ClassicEqPreset) -> String {
        let en: String
        switch preset.id {
        case "flat": en = "Flat"
        case "pop": en = "Pop"
        case "rock": en = "Rock"
        case "jazz": en = "Jazz"
        case "classical": en = "Classical"
        case "electronic": en = "Electronic"
        case "country": en = "Country"
        case "bass_boost": en = "Bass Boost"
        case "treble_boost": en = "Treble Boost"
        default: return preset.name
        }
        return Loc.t(preset.name, en)
    }

    private func localizedTargetName(_ profile: MixTargetProfile) -> String {
        let en: String
        switch profile.id {
        case "auto_genre": en = "Auto Genre Detection"
        case "balanced_master": en = "Balanced Master"
        case "warm_vocals": en = "Warm Vocals"
        case "bass_punch": en = "Bass Punch"
        case "drums_transient": en = "Drums & Transient"
        case "modern_pop": en = "Modern Pop"
        case "acg_vibrant": en = "ACG Vibrant"
        case "rock_energy": en = "Rock Energy"
        case "classical_reference": en = "Classical Reference"
        case "bright_airy": en = "Bright & Airy"
        case "late_night": en = "Late Night"
        default: return profile.name
        }
        return Loc.t(profile.name, en)
    }

    private func localizedTargetSubtitle(_ profile: MixTargetProfile) -> String {
        let en: String
        switch profile.id {
        case "auto_genre": en = "Automatically matches the ideal target curve to track spectrum and dynamics"
        case "balanced_master": en = "Neutral full-range mastering balance preserving natural space and imaging"
        case "warm_vocals": en = "Enhances midrange presence and clarity while smoothing harsh upper frequencies"
        case "bass_punch": en = "Deepens sub-bass extension and kick impact without low-mid mud"
        case "drums_transient": en = "Emphasizes kick elasticity, snare snap, and cymbal air"
        case "modern_pop": en = "Tight low end, forward vocals, and polished high-frequency sheen"
        case "acg_vibrant": en = "Crisp, expressive highs and energetic upper-mid vocal presence"
        case "rock_energy": en = "Dense guitar body with punchy low-mid drum support"
        case "classical_reference": en = "Natural hall fundamentals and string overtones with zero artificial coloration"
        case "bright_airy": en = "Opens spatial depth and ultra-high harmonic air for extra clarity"
        case "late_night": en = "Equal-loudness contour for low-volume listening with warm bass and smooth highs"
        default: return profile.subtitle
        }
        return Loc.t(profile.subtitle, en)
    }

    private func localizedGenreName(_ raw: String) -> String {
        let en: String
        switch raw {
        case "古典 / 原声交响": en = "Classical / Acoustic"
        case "电子舞曲 / EDM": en = "Electronic / EDM"
        case "ACG / 日系燃曲": en = "ACG / J-Pop"
        case "摇滚 / 金属 Rock": en = "Rock / Metal"
        case "流行人声 / Vocal Pop": en = "Vocal Pop"
        case "现代流行 Modern Pop": en = "Modern Pop"
        case "标准均衡录音": en = "Balanced Recording"
        default: return raw
        }
        return Loc.t(raw, en)
    }

    private func localizedSpectralIssueTag(_ tag: String) -> String {
        let en: String
        switch tag {
        case "频谱分布均衡，无明显掩蔽": en = "Balanced Spectrum, No Significant Masking"
        case "低频轰鸣过量": en = "Excessive Sub-Bass Boom"
        case "250 Hz 浑浊堆积": en = "250 Hz Mud Buildup"
        case "1 kHz 鼻音突出": en = "1 kHz Nasal Resonance"
        case "3.2 kHz 齿音尖刺": en = "3.2 kHz Sibilance Spike"
        case "高频延伸不足": en = "Rolled-Off High Air"
        default: return tag
        }
        return Loc.t(tag, en)
    }
}

struct InteractiveParametricEqCanvas: View {
    let curveDb: [Float]
    let spectrumBins: [Float]
    let showSpectrum: Bool
    let scaleDb: Float
    @Binding var bands: [ParametricEqBandModel]
    @Binding var selectedBandIndex: Int
    let bandColors: [Color]
    let onBeginDrag: () -> Void
    let onChanged: () -> Void

    @State private var didPushDragUndo: Bool = false

    private let zones: [(low: Double, high: Double, label: String, color: Color)] = [
        (20, 60, "Sub", Color.purple.opacity(0.07)),
        (60, 250, "Bass", Color.blue.opacity(0.06)),
        (250, 1000, "Low-Mid", Color.teal.opacity(0.055)),
        (1000, 4000, "High-Mid", Color.green.opacity(0.055)),
        (4000, 10000, "Presence", Color.orange.opacity(0.06)),
        (10000, 20000, "Air", Color.pink.opacity(0.07))
    ]

    private let freqTicks: [(freq: Double, label: String)] = [
        (20, "20"), (50, "50"), (100, "100"), (250, "250"), (500, "500"),
        (1000, "1k"), (2000, "2k"), (4000, "4k"), (10000, "10k"), (20000, "20k")
    ]

    private var dbGridLines: [CGFloat] {
        if scaleDb <= 6 { return [6, 3, 0, -3, -6] }
        if scaleDb <= 12 { return [12, 6, 0, -6, -12] }
        if scaleDb <= 18 { return [18, 12, 6, 0, -6, -12, -18] }
        return [24, 12, 0, -12, -24]
    }

    private func xForFreq(_ f: Double, padLeft: CGFloat, plotW: CGFloat) -> CGFloat {
        let clamped = min(max(f, 20.0), 20000.0)
        return padLeft + CGFloat(log10(clamped / 20.0) / log10(1000.0)) * plotW
    }

    private func yForDb(_ db: CGFloat, padTop: CGFloat, plotH: CGFloat, scale: CGFloat) -> CGFloat {
        let clamped = min(max(db, -scale), scale)
        return padTop + (1.0 - (clamped + scale) / (2.0 * scale)) * plotH
    }

    var body: some View {
        GeometryReader { geo in
            let padLeft: CGFloat = 32
            let padRight: CGFloat = 10
            let padTop: CGFloat = 16
            let padBottom: CGFloat = 18
            let plotW = max(40, geo.size.width - padLeft - padRight)
            let plotH = max(40, geo.size.height - padTop - padBottom)
            let s = CGFloat(max(6, scaleDb))

            ZStack {
                Canvas { context, _ in
                    let zeroY = yForDb(0, padTop: padTop, plotH: plotH, scale: s)

                    // Subtle colored frequency zones
                    for zone in zones {
                        let x0 = xForFreq(zone.low, padLeft: padLeft, plotW: plotW)
                        let x1 = xForFreq(zone.high, padLeft: padLeft, plotW: plotW)
                        let rect = CGRect(x: x0, y: padTop, width: max(1, x1 - x0), height: plotH)
                        context.fill(Path(rect), with: .color(zone.color))
                        let label = Text(zone.label)
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundColor(.white.opacity(0.36))
                        context.draw(label, at: CGPoint(x: (x0 + x1) * 0.5, y: padTop + 7))
                    }

                    // Live FFT spectrum overlay
                    if showSpectrum && spectrumBins.count > 1 {
                        let baseY = padTop + plotH
                        var spec = Path()
                        spec.move(to: CGPoint(x: padLeft, y: baseY))
                        for i in 0..<spectrumBins.count {
                            let x = padLeft + CGFloat(i) / CGFloat(spectrumBins.count - 1) * plotW
                            let mag = CGFloat(min(max(spectrumBins[i], 0), 1))
                            spec.addLine(to: CGPoint(x: x, y: baseY - mag * plotH * 0.88))
                        }
                        spec.addLine(to: CGPoint(x: padLeft + plotW, y: baseY))
                        spec.closeSubpath()
                        context.fill(spec, with: .linearGradient(
                            Gradient(colors: [Color.cyan.opacity(0.22), Color.cyan.opacity(0.03)]),
                            startPoint: CGPoint(x: padLeft, y: padTop),
                            endPoint: CGPoint(x: padLeft, y: baseY)
                        ))
                    }

                    // Horizontal dB grid & axis labels
                    for db in dbGridLines {
                        let y = yForDb(db, padTop: padTop, plotH: plotH, scale: s)
                        var g = Path()
                        g.move(to: CGPoint(x: padLeft, y: y))
                        g.addLine(to: CGPoint(x: padLeft + plotW, y: y))
                        context.stroke(g, with: .color(.white.opacity(db == 0 ? 0.22 : 0.07)), lineWidth: 1)
                        let label = Text(String(format: "%+.0f", db))
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundColor(.secondary)
                        context.draw(label, at: CGPoint(x: padLeft * 0.45, y: y))
                    }

                    // Vertical frequency grid & bottom labels
                    for tick in freqTicks {
                        let x = xForFreq(tick.freq, padLeft: padLeft, plotW: plotW)
                        var v = Path()
                        v.move(to: CGPoint(x: x, y: padTop))
                        v.addLine(to: CGPoint(x: x, y: padTop + plotH))
                        context.stroke(v, with: .color(.white.opacity(0.06)), lineWidth: 1)
                        let label = Text(tick.label)
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundColor(.secondary)
                        context.draw(label, at: CGPoint(x: x, y: padTop + plotH + 10))
                    }

                    // Resulting EQ response curve
                    if curveDb.count > 1 {
                        let pts: [CGPoint] = (0..<curveDb.count).map { i in
                            let x = padLeft + CGFloat(i) / CGFloat(curveDb.count - 1) * plotW
                            let y = yForDb(CGFloat(curveDb[i]), padTop: padTop, plotH: plotH, scale: s)
                            return CGPoint(x: x, y: y)
                        }
                        let fillPath = SmoothCurvePathBuilder.closedAreaPath(points: pts, baselineY: zeroY)
                        context.fill(fillPath, with: .linearGradient(
                            Gradient(colors: [
                                Color(red: 0.30, green: 0.80, blue: 1.0).opacity(0.24),
                                Color(red: 0.30, green: 0.80, blue: 1.0).opacity(0.03),
                                Color(red: 0.30, green: 0.80, blue: 1.0).opacity(0.18)
                            ]),
                            startPoint: CGPoint(x: padLeft, y: padTop),
                            endPoint: CGPoint(x: padLeft, y: padTop + plotH)
                        ))
                        let smoothPath = SmoothCurvePathBuilder.cubicPath(points: pts)
                        context.stroke(
                            smoothPath,
                            with: .color(Color(red: 0.30, green: 0.80, blue: 1.0)),
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                        )
                    }
                }

                // Numbered colored circular band nodes
                ForEach(Array(bands.enumerated()), id: \.element.id) { idx, band in
                    let x = xForFreq(Double(band.freqHz), padLeft: padLeft, plotW: plotW)
                    let y = yForDb(CGFloat(band.gainDb), padTop: padTop, plotH: plotH, scale: s)
                    let sel = selectedBandIndex == idx
                    let c = bandColors[idx % bandColors.count]
                    let size: CGFloat = sel ? 21 : 17

                    ZStack {
                        Circle()
                            .fill(band.enabled ? c : Color.gray.opacity(0.65))
                        Circle()
                            .stroke(Color.white, lineWidth: sel ? 2 : 1)
                        Text("\(idx + 1)")
                            .font(.system(size: sel ? 10 : 9, weight: .bold, design: .rounded))
                            .foregroundColor(idx == 4 ? .black : .white)
                    }
                    .frame(width: size, height: size)
                    .shadow(color: c.opacity(0.65), radius: sel ? 6 : 2)
                    .position(x: x, y: y)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { drag in
                                if !didPushDragUndo {
                                    didPushDragUndo = true
                                    onBeginDrag()
                                }
                                selectedBandIndex = idx
                                let nx = min(max((drag.location.x - padLeft) / plotW, 0.0), 1.0)
                                let ny = min(max((drag.location.y - padTop) / plotH, 0.0), 1.0)
                                let newFreq = Float(20.0 * pow(1000.0, Double(nx)))
                                let newGain = (1.0 - Float(ny)) * (2.0 * scaleDb) - scaleDb
                                bands[idx].freqHz = min(max(newFreq, 20), 20000)
                                bands[idx].gainDb = min(max(newGain, -24), 24)
                                onChanged()
                            }
                            .onEnded { _ in
                                didPushDragUndo = false
                            }
                    )
                }
            }
        }
    }
}

private enum SmoothCurvePathBuilder {
    /// Builds a C1-continuous Catmull-Rom cubic Bezier path with clamped vertical control points
    /// so sharp EQ peaks glide cleanly without flat-region ringing or overshoot.
    static func cubicPath(points: [CGPoint]) -> Path {
        var path = Path()
        guard points.count > 1 else {
            if let first = points.first { path.move(to: first) }
            return path
        }
        path.move(to: points[0])
        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }
        for i in 0..<(points.count - 1) {
            let p0 = points[max(i - 1, 0)]
            let p1 = points[i]
            let p2 = points[i + 1]
            let p3 = points[min(i + 2, points.count - 1)]

            let minY = min(p1.y, p2.y) - 2.5
            let maxY = max(p1.y, p2.y) + 2.5
            let cp1 = CGPoint(
                x: p1.x + (p2.x - p0.x) / 6.0,
                y: min(max(p1.y + (p2.y - p0.y) / 6.0, minY), maxY)
            )
            let cp2 = CGPoint(
                x: p2.x - (p3.x - p1.x) / 6.0,
                y: min(max(p2.y - (p3.y - p1.y) / 6.0, minY), maxY)
            )
            path.addCurve(to: p2, control1: cp1, control2: cp2)
        }
        return path
    }

    static func closedAreaPath(points: [CGPoint], baselineY: CGFloat) -> Path {
        var path = cubicPath(points: points)
        guard let first = points.first, let last = points.last else { return path }
        path.addLine(to: CGPoint(x: last.x, y: baselineY))
        path.addLine(to: CGPoint(x: first.x, y: baselineY))
        path.closeSubpath()
        return path
    }
}
