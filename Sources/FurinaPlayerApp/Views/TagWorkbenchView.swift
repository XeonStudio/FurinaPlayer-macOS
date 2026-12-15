import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FurinaAudioBridge

// MARK: - Tag Workbench Navigation & Filter Models

private enum TagWorkbenchTab: String, CaseIterable, Identifiable {
    case fields
    case lyrics
    case timing
    case cover
    case localCover
    case artists
    case spectrum
    case missing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fields: return Loc.t("编辑字段", "Edit Fields")
        case .lyrics: return Loc.t("歌词", "Lyrics")
        case .timing: return Loc.t("打轴", "Timing")
        case .cover: return Loc.t("封面", "Cover")
        case .localCover: return Loc.t("本地封面", "Local Cover")
        case .artists: return Loc.t("艺术家", "Artists")
        case .spectrum: return Loc.t("频谱", "Spectrum")
        case .missing: return Loc.t("元数据缺失", "Missing Info")
        }
    }

    var icon: String {
        switch self {
        case .fields: return "tag"
        case .lyrics: return "text.quote"
        case .timing: return "timer"
        case .cover: return "photo"
        case .localCover: return "folder.badge.gearshape"
        case .artists: return "person.2"
        case .spectrum: return "waveform.path.ecg"
        case .missing: return "exclamationmark.magnifyingglass"
        }
    }
}

private enum TagWorkbenchBatchTool: String, CaseIterable, Identifiable {
    case tagConvert
    case autoNumber
    case findReplace
    case actionGroups
    case consistency
    case csvImport

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tagConvert: return Loc.t("标签转换 (文件名↔标签)", "Filename <-> Tag")
        case .autoNumber: return Loc.t("自动编号", "Auto Numbering")
        case .findReplace: return Loc.t("查找与替换", "Find & Replace")
        case .actionGroups: return Loc.t("批处理动作组", "Action Groups")
        case .consistency: return Loc.t("专辑一致性检查", "Album Consistency")
        case .csvImport: return Loc.t("导入 CSV/TSV 表格", "Import CSV / TSV")
        }
    }
}

private enum LibraryScopeFilter: String, CaseIterable, Identifiable {
    case all
    case folder
    case album
    case artist
    case genre

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return Loc.t("全部歌曲", "All Tracks")
        case .folder: return Loc.t("文件夹", "Folder")
        case .album: return Loc.t("专辑", "Album")
        case .artist: return Loc.t("艺术家", "Artist")
        case .genre: return Loc.t("流派", "Genre")
        }
    }
}

private enum MissingFilterOption: Hashable, Identifiable {
    case none
    case anyMissing
    case specific(MissingMetadataFilter)

    var id: String {
        switch self {
        case .none: return "none"
        case .anyMissing: return "any"
        case .specific(let f): return f.rawValue
        }
    }

    var title: String {
        switch self {
        case .none: return Loc.t("不限缺失项", "All Metadata")
        case .anyMissing: return Loc.t("缺少元数据", "Missing Any Metadata")
        case .specific(let f): return f.displayName
        }
    }

    static var allOptions: [MissingFilterOption] {
        [.none, .anyMissing] + MissingMetadataFilter.allCases.map { .specific($0) }
    }
}

private final class WorkbenchImageCache {
    static let shared = WorkbenchImageCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 400
    }

    func image(for trackId: String, data: Data?) -> NSImage? {
        guard let data, !data.isEmpty else { return nil }
        let key = "\(trackId)_\(data.count)_\(data.prefix(16).hashValue)" as NSString
        if let hit = cache.object(forKey: key) {
            return hit
        }
        if let img = NSImage(data: data) {
            cache.setObject(img, forKey: key)
            return img
        }
        return nil
    }
}

// MARK: - Main ECHO Tag Workbench View

struct TagWorkbenchView: View {
    @ObservedObject var vm: PlayerViewModel
    @ObservedObject var service: LocalTagMetadataService

    @State private var selectedTab: TagWorkbenchTab = .fields
    @State private var activeBatchTool: TagWorkbenchBatchTool? = nil

    // Left table filters & selection
    @State private var searchText: String = ""
    @State private var scopeFilter: LibraryScopeFilter = .all
    @State private var selectedScopeValue: String = ""
    @State private var missingFilter: MissingFilterOption = .none
    @State private var onlyDirty: Bool = false
    @State private var selectedTrackIds: Set<String> = []
    @State private var primaryTrackId: String? = nil

    // Inline row title editing
    @State private var inlineEditingTrackId: String? = nil
    @State private var inlineEditingTitle: String = ""

    @State private var bannerStatus: String = ""

    private var cardBg: Color {
        vm.isLightAppearance ? Color.black.opacity(0.035) : Color.white.opacity(0.045)
    }

    private var cardBorder: Color {
        vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.09)
    }

    private var dirtyIdSet: Set<String> {
        Set(service.dirtyDrafts.map(\.id))
    }

    private var missingReport: MissingMetadataReport {
        service.scanMissingMetadata()
    }

    private var availableScopeValues: [String] {
        switch scopeFilter {
        case .all:
            return []
        case .folder:
            return Array(Set(service.drafts.map { $0.fileURL.deletingLastPathComponent().path })).sorted()
        case .album:
            return Array(Set(service.drafts.map(\.album).filter { !$0.isEmpty })).sorted()
        case .artist:
            return Array(Set(service.drafts.map(\.artist).filter { !$0.isEmpty })).sorted()
        case .genre:
            return Array(Set(service.drafts.map(\.genre).filter { !$0.isEmpty })).sorted()
        }
    }

    private var filteredDrafts: [TrackTagDraft] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let dirtyIds = onlyDirty ? dirtyIdSet : []
        let report = missingReport

        let anyMissingIds: Set<String> = {
            if case .anyMissing = missingFilter {
                var union = Set<String>()
                for key in [MissingMetadataFilter.missingAlbum, .missingArtist, .missingGenre, .missingYear, .missingTrackNumber] {
                    union.formUnion(report.buckets[key] ?? [])
                }
                return union
            }
            return []
        }()

        let specificMissingIds: Set<String> = {
            if case .specific(let f) = missingFilter {
                return Set(report.buckets[f] ?? [])
            }
            return []
        }()

        return service.drafts.filter { draft in
            if onlyDirty && !dirtyIds.contains(draft.id) {
                return false
            }

            switch scopeFilter {
            case .all:
                break
            case .folder:
                if !selectedScopeValue.isEmpty,
                   draft.fileURL.deletingLastPathComponent().path != selectedScopeValue {
                    return false
                }
            case .album:
                if !selectedScopeValue.isEmpty, draft.album != selectedScopeValue {
                    return false
                }
            case .artist:
                if !selectedScopeValue.isEmpty, draft.artist != selectedScopeValue {
                    return false
                }
            case .genre:
                if !selectedScopeValue.isEmpty, draft.genre != selectedScopeValue {
                    return false
                }
            }

            switch missingFilter {
            case .none:
                break
            case .anyMissing:
                if !anyMissingIds.contains(draft.id) { return false }
            case .specific:
                if !specificMissingIds.contains(draft.id) { return false }
            }

            if !q.isEmpty {
                let hay = [
                    draft.title,
                    draft.artist,
                    draft.album,
                    draft.albumArtist,
                    draft.fileURL.lastPathComponent
                ]
                if !hay.contains(where: { $0.localizedCaseInsensitiveContains(q) }) {
                    return false
                }
            }
            return true
        }
    }

    private var selectedDrafts: [TrackTagDraft] {
        service.drafts.filter { selectedTrackIds.contains($0.id) }
    }

    private var activeDraft: TrackTagDraft? {
        if let pid = primaryTrackId,
           selectedTrackIds.contains(pid),
           let match = service.drafts.first(where: { $0.id == pid }) {
            return match
        }
        return selectedDrafts.first
    }

    var body: some View {
        VStack(spacing: 12) {
            topWorkbenchBar

            if !bannerStatus.isEmpty || !service.lastStatusMessage.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(Color(red: 0.30, green: 0.78, blue: 1.0))
                    Text(bannerStatus.isEmpty ? service.lastStatusMessage : bannerStatus)
                        .font(.system(size: 11.5))
                        .foregroundColor(.primary.opacity(0.9))
                        .lineLimit(1)
                    Spacer()
                    if !bannerStatus.isEmpty {
                        Button {
                            bannerStatus = ""
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(red: 0.20, green: 0.56, blue: 0.96).opacity(0.14))
                .cornerRadius(8)
            }

            HStack(spacing: 14) {
                leftLibraryPane
                    .frame(minWidth: 360, idealWidth: 410, maxWidth: 440)

                rightContextualPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
        .onAppear {
            if service.drafts.isEmpty {
                reloadFromLibrary()
            }
        }
        .onChange(of: scopeFilter) { newScope in
            if newScope == .all {
                selectedScopeValue = ""
            } else {
                selectedScopeValue = availableScopeValues.first ?? ""
            }
        }
    }

    // MARK: - Top Workbench Bar

    private var topWorkbenchBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(TagWorkbenchTab.allCases) { tab in
                        let isActive = activeBatchTool == nil && selectedTab == tab
                        Button {
                            activeBatchTool = nil
                            selectedTab = tab
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 11))
                                Text(tab.title)
                                    .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .foregroundColor(isActive ? .white : .primary.opacity(0.84))
                            .background(
                                isActive
                                    ? Color(red: 0.22, green: 0.56, blue: 0.98)
                                    : Color.white.opacity(vm.isLightAppearance ? 0.45 : 0.05)
                            )
                            .cornerRadius(7)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Menu {
                ForEach(TagWorkbenchBatchTool.allCases) { tool in
                    Button(tool.title) {
                        activeBatchTool = tool
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "wand.and.stars")
                    Text(activeBatchTool?.title ?? Loc.t("批量工具", "Batch Tools"))
                        .lineLimit(1)
                }
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
            .menuStyle(.borderedButton)
            .fixedSize()

            Spacer(minLength: 4)

            // Dirty Count Badge
            let dirtyCount = service.dirtyDrafts.count
            Text(Loc.t("\(dirtyCount) 待保存", "\(dirtyCount) Unsaved"))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(dirtyCount > 0 ? Color(red: 1.0, green: 0.72, blue: 0.22) : .secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background((dirtyCount > 0 ? Color.orange : Color.gray).opacity(0.14))
                .clipShape(Capsule())

            // Undo / Redo / Refresh
            Button {
                service.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!service.canUndo)
            .help(Loc.t("撤销 (\(service.undoCount))", "Undo (\(service.undoCount))"))

            Button {
                service.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!service.canRedo)
            .help(Loc.t("重做 (\(service.redoCount))", "Redo (\(service.redoCount))"))

            Button {
                reloadFromLibrary()
            } label: {
                Image(systemName: service.isBusy ? "hourglass" : "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(service.isBusy)
            .help(Loc.t("刷新本地曲库元数据", "Reload Track Metadata"))

            Button {
                saveAllChanges()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.down")
                    Text(Loc.t("保存全部修改", "Save All"))
                }
                .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(dirtyCount == 0 || service.isBusy)
        }
        .padding(10)
        .background(cardBg)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(cardBorder, lineWidth: 1)
        )
        .cornerRadius(10)
    }

    // MARK: - Left Library Pane

    private var leftLibraryPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Search box
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                TextField(Loc.t("搜索标题、艺术家、专辑或文件名", "Search title, artist, album, or filename"), text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(vm.isLightAppearance ? 0.65 : 0.07))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardBorder, lineWidth: 1))
            .cornerRadius(8)

            // Scope + Missing Filter + Dirty Toggle
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Picker("", selection: $scopeFilter) {
                        ForEach(LibraryScopeFilter.allCases) { sc in
                            Text(sc.title).tag(sc)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 110)

                    Picker("", selection: $missingFilter) {
                        ForEach(MissingFilterOption.allOptions) { opt in
                            Text(opt.title).tag(opt)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)

                    Button {
                        onlyDirty.toggle()
                    } label: {
                        Text(Loc.t("仅待保存", "Unsaved"))
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .foregroundColor(onlyDirty ? .white : .primary.opacity(0.8))
                            .background(onlyDirty ? Color.orange : Color.white.opacity(0.07))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if scopeFilter != .all && !availableScopeValues.isEmpty {
                    Picker("", selection: $selectedScopeValue) {
                        Text(Loc.t("全部", "All")).tag("")
                        ForEach(availableScopeValues, id: \.self) { val in
                            let label = scopeFilter == .folder ? URL(fileURLWithPath: val).lastPathComponent : val
                            Text(label).tag(val)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }
            }

            // Selection toolbar
            HStack(spacing: 8) {
                Text(Loc.t("显示 \(filteredDrafts.count) 首 · 已选 \(selectedTrackIds.count) 首", "\(filteredDrafts.count) shown · \(selectedTrackIds.count) selected"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)

                Spacer()

                Button(Loc.t("全选本页", "Select Page")) {
                    let pageSlice = filteredDrafts.prefix(50).map(\.id)
                    selectedTrackIds.formUnion(pageSlice)
                    if primaryTrackId == nil { primaryTrackId = pageSlice.first }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button(Loc.t("全选筛选 (≤200)", "Select Filtered")) {
                    let capSlice = filteredDrafts.prefix(200).map(\.id)
                    selectedTrackIds = Set(capSlice)
                    primaryTrackId = capSlice.first
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                if !selectedTrackIds.isEmpty {
                    Button(Loc.t("清空", "Clear")) {
                        selectedTrackIds.removeAll()
                        primaryTrackId = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            Divider().background(cardBorder)

            // Multi-select track list
            if filteredDrafts.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "music.note.list")
                        .font(.system(size: 26))
                        .foregroundColor(.secondary)
                    Text(service.isBusy
                        ? Loc.t("正在扫描音频标签...", "Scanning metadata...")
                        : Loc.t("没有符合条件的本地曲目", "No matching local tracks"))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let dirtySet = dirtyIdSet
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filteredDrafts) { draft in
                            trackRow(draft: draft, isDirty: dirtySet.contains(draft.id))
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(12)
        .background(cardBg)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardBorder, lineWidth: 1))
        .cornerRadius(12)
    }

    private func trackRow(draft: TrackTagDraft, isDirty: Bool) -> some View {
        let isSelected = selectedTrackIds.contains(draft.id)
        let isEditingTitle = inlineEditingTrackId == draft.id

        return HStack(spacing: 8) {
            // Multi-select checkbox
            Button {
                if isSelected {
                    selectedTrackIds.remove(draft.id)
                    if primaryTrackId == draft.id {
                        primaryTrackId = selectedTrackIds.first
                    }
                } else {
                    selectedTrackIds.insert(draft.id)
                    primaryTrackId = draft.id
                }
            } label: {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 14))
                    .foregroundColor(isSelected ? Color(red: 0.25, green: 0.68, blue: 1.0) : .secondary)
            }
            .buttonStyle(.plain)

            // Artwork thumbnail
            Group {
                if let img = WorkbenchImageCache.shared.image(for: draft.id, data: draft.artworkData) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Color.white.opacity(0.06)
                        Image(systemName: "music.note")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
            }
            .frame(width: 32, height: 32)
            .cornerRadius(6)
            .clipped()

            // Title / Inline Edit + Artist & Album
            VStack(alignment: .leading, spacing: 2) {
                if isEditingTitle {
                    HStack(spacing: 4) {
                        TextField("", text: $inlineEditingTitle, onCommit: {
                            commitInlineTitle(for: draft)
                        })
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))

                        Button {
                            commitInlineTitle(for: draft)
                        } label: {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    HStack(spacing: 4) {
                        Text(draft.title.isEmpty ? draft.fileURL.lastPathComponent : draft.title)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .onTapGesture(count: 2) {
                                inlineEditingTrackId = draft.id
                                inlineEditingTitle = draft.title
                            }

                        Button {
                            inlineEditingTrackId = draft.id
                            inlineEditingTitle = draft.title
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 9.5))
                                .foregroundColor(.secondary.opacity(0.75))
                        }
                        .buttonStyle(.plain)
                        .help(Loc.t("快速编辑标题", "Quick edit title"))
                    }
                }

                HStack(spacing: 4) {
                    Text(draft.artist.isEmpty ? Loc.t("未知艺术家", "Unknown Artist") : draft.artist)
                        .lineLimit(1)
                    if !draft.album.isEmpty {
                        Text("·")
                        Text(draft.album)
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
            }

            Spacer(minLength: 4)

            if !draft.trackNumber.isEmpty {
                Text("#\(draft.trackNumber)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.06))
                    .cornerRadius(4)
            }

            if isDirty {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 7, height: 7)
                    .help(Loc.t("有未保存的更改", "Unsaved changes"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            isSelected
                ? Color(red: 0.20, green: 0.54, blue: 0.96).opacity(vm.isLightAppearance ? 0.14 : 0.22)
                : Color.clear
        )
        .cornerRadius(7)
        .contentShape(Rectangle())
        .onTapGesture {
            if NSEvent.modifierFlags.contains(.command) {
                if isSelected {
                    selectedTrackIds.remove(draft.id)
                    if primaryTrackId == draft.id {
                        primaryTrackId = selectedTrackIds.first
                    }
                } else {
                    selectedTrackIds.insert(draft.id)
                    primaryTrackId = draft.id
                }
            } else {
                selectedTrackIds = [draft.id]
                primaryTrackId = draft.id
            }
        }
    }

    private func commitInlineTitle(for draft: TrackTagDraft) {
        service.updateField(trackId: draft.id, field: .title, value: inlineEditingTitle)
        inlineEditingTrackId = nil
    }

    // MARK: - Right Contextual Pane

    @ViewBuilder
    private var rightContextualPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let batchTool = activeBatchTool {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(batchTool.title)
                            .font(.system(size: 15, weight: .bold))
                        Spacer()
                        Button {
                            activeBatchTool = nil
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.uturn.left")
                                Text(Loc.t("返回标签页", "Back to Tab"))
                            }
                            .font(.system(size: 11.5))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Divider().background(cardBorder)

                    batchToolView(for: batchTool)
                }
                .padding(16)
            } else if selectedTab == .missing {
                MissingMetadataOverviewPanel(
                    report: missingReport,
                    totalCount: service.drafts.count,
                    isLight: vm.isLightAppearance,
                    onSelectFilter: { filterOpt in
                        missingFilter = filterOpt
                        activeBatchTool = nil
                        bannerStatus = Loc.t("已筛选：\(filterOpt.title)", "Filtered: \(filterOpt.title)")
                    }
                )
                .padding(16)
            } else if selectedDrafts.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "cursorarrow.click.2")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary.opacity(0.8))
                    Text(Loc.t("在左侧点选歌曲开始编辑 · 支持单选多选与批量修改", "Select tracks on the left to edit · Single, multi-select & batch supported"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    if let first = filteredDrafts.first {
                        Button(Loc.t("选中首条曲目", "Select First Track")) {
                            selectedTrackIds = [first.id]
                            primaryTrackId = first.id
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                switch selectedTab {
                case .fields:
                    FieldsEditorPanel(
                        service: service,
                        selectedDrafts: selectedDrafts,
                        selectedIds: selectedTrackIds,
                        isLight: vm.isLightAppearance
                    )
                    .padding(16)
                case .lyrics:
                    if let draft = activeDraft {
                        LyricsEditorPanel(
                            vm: vm,
                            service: service,
                            draft: draft,
                            selectedIds: selectedTrackIds,
                            isLight: vm.isLightAppearance,
                            statusMessage: $bannerStatus
                        )
                        .padding(16)
                    }
                case .timing:
                    if let draft = activeDraft {
                        LyricsTimingPanel(
                            vm: vm,
                            service: service,
                            draft: draft,
                            isLight: vm.isLightAppearance,
                            statusMessage: $bannerStatus
                        )
                        .padding(16)
                    }
                case .cover:
                    if let draft = activeDraft {
                        CoverEditorPanel(
                            service: service,
                            activeDraft: draft,
                            selectedIds: selectedTrackIds,
                            isLight: vm.isLightAppearance,
                            statusMessage: $bannerStatus
                        )
                        .padding(16)
                    }
                case .localCover:
                    LocalCoverMatcherPanel(
                        service: service,
                        targetDrafts: selectedDrafts.isEmpty ? service.drafts : selectedDrafts,
                        isLight: vm.isLightAppearance,
                        statusMessage: $bannerStatus
                    )
                    .padding(16)
                case .artists:
                    ArtistsPanel(
                        service: service,
                        selectedDrafts: selectedDrafts,
                        isLight: vm.isLightAppearance,
                        onSelectTrackIds: { ids in
                            selectedTrackIds = Set(ids)
                            primaryTrackId = ids.first
                        },
                        statusMessage: $bannerStatus
                    )
                    .padding(16)
                case .spectrum:
                    if let draft = activeDraft {
                        SpectrumInspectorPanel(
                            vm: vm,
                            draft: draft,
                            isLight: vm.isLightAppearance
                        )
                        .padding(16)
                    }
                case .missing:
                    EmptyView()
                }
            }
        }
        .background(cardBg)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardBorder, lineWidth: 1))
        .cornerRadius(12)
    }

    @ViewBuilder
    private func batchToolView(for tool: TagWorkbenchBatchTool) -> some View {
        let targetIds: Set<String> = selectedTrackIds.isEmpty ? Set(filteredDrafts.map(\.id)) : selectedTrackIds
        let orderedIds: [String] = (selectedTrackIds.isEmpty ? filteredDrafts : selectedDrafts).map(\.id)

        switch tool {
        case .tagConvert:
            BatchTagConvertPanel(
                service: service,
                targetIds: targetIds,
                isLight: vm.isLightAppearance,
                statusMessage: $bannerStatus,
                onReloadNeeded: { reloadFromLibrary() }
            )
        case .autoNumber:
            BatchAutoNumberPanel(
                service: service,
                orderedIds: orderedIds,
                isLight: vm.isLightAppearance,
                statusMessage: $bannerStatus
            )
        case .findReplace:
            BatchFindReplacePanel(
                service: service,
                targetIds: targetIds,
                isLight: vm.isLightAppearance,
                statusMessage: $bannerStatus
            )
        case .actionGroups:
            BatchActionGroupsPanel(
                service: service,
                targetIds: targetIds,
                isLight: vm.isLightAppearance,
                statusMessage: $bannerStatus
            )
        case .consistency:
            BatchConsistencyPanel(
                service: service,
                isLight: vm.isLightAppearance,
                onSelectTracks: { ids in
                    selectedTrackIds = Set(ids)
                    primaryTrackId = ids.first
                    activeBatchTool = nil
                    selectedTab = .fields
                },
                statusMessage: $bannerStatus
            )
        case .csvImport:
            BatchCsvImportPanel(
                service: service,
                isLight: vm.isLightAppearance,
                statusMessage: $bannerStatus
            )
        }
    }

    // MARK: - Actions

    private func reloadFromLibrary() {
        let localTracks = vm.tracks.filter { !$0.isStreaming }
        Task {
            await service.loadTracks(localTracks)
            if !selectedTrackIds.isEmpty {
                let valid = Set(service.drafts.map(\.id))
                selectedTrackIds = selectedTrackIds.intersection(valid)
                if let p = primaryTrackId, !valid.contains(p) {
                    primaryTrackId = selectedTrackIds.first
                }
            }
        }
    }

    private func saveAllChanges() {
        // Flush any active TextField before committing drafts
        NSApp.keyWindow?.makeFirstResponder(nil)

        let playingIds: Set<String>
        if vm.isPlaying, let curId = vm.currentTrack?.id {
            playingIds = [curId]
        } else {
            playingIds = []
        }

        Task {
            let result = await service.saveDirtyDraftsToDisk(playingTrackIds: playingIds)
            if !result.updatedTracks.isEmpty {
                vm.workbenchApplyLibraryUpdates(editedTracks: result.updatedTracks)
            }
            bannerStatus = result.statusMessage
        }
    }
}

// MARK: - 1. Fields Editor Panel

private struct FieldsEditorPanel: View {
    @ObservedObject var service: LocalTagMetadataService
    let selectedDrafts: [TrackTagDraft]
    let selectedIds: Set<String>
    let isLight: Bool

    @State private var showExtendedFields: Bool = false

    private let primaryFields: [TagFieldKey] = [
        .title, .artist, .album, .albumArtist, .year, .genre, .trackNumber, .discNumber
    ]
    private let extendedFields: [TagFieldKey] = [
        .totalTracks, .totalDiscs, .composer, .lyricist, .bpm, .comment
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Header summary
                HStack(spacing: 12) {
                    if selectedDrafts.count == 1, let single = selectedDrafts.first {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(single.title.isEmpty ? single.fileURL.lastPathComponent : single.title)
                                .font(.system(size: 15, weight: .bold))
                                .lineLimit(1)
                            Text("\(single.format.uppercased()) · \(single.sampleRate) Hz · \(single.fileURL.lastPathComponent)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Loc.t("批量编辑 \(selectedDrafts.count) 首曲目", "Batch Editing \(selectedDrafts.count) Tracks"))
                                .font(.system(size: 15, weight: .bold))
                            Text(Loc.t("不同值字段显示「多个不同值」，输入新值将覆盖全部选中曲目", "Mixed fields display 'Multiple Values'; editing overwrites all selected tracks"))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                }

                let columns = [
                    GridItem(.flexible(), spacing: 12),
                    GridItem(.flexible(), spacing: 12)
                ]

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(primaryFields) { field in
                        TagFieldInputRow(
                            field: field,
                            service: service,
                            selectedDrafts: selectedDrafts,
                            selectedIds: selectedIds,
                            isLight: isLight
                        )
                    }
                }

                DisclosureGroup(
                    isExpanded: $showExtendedFields,
                    content: {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(extendedFields) { field in
                                TagFieldInputRow(
                                    field: field,
                                    service: service,
                                    selectedDrafts: selectedDrafts,
                                    selectedIds: selectedIds,
                                    isLight: isLight
                                )
                            }
                        }
                        .padding(.top, 8)
                    },
                    label: {
                        Text(Loc.t("扩展字段（总曲数 / 总碟数 / 作曲 / 作词 / BPM / 备注）", "Extended Fields (Total Tracks / Discs / Composer / Lyricist / BPM / Comment)"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                )
                .padding(10)
                .background(Color.white.opacity(isLight ? 0.45 : 0.04))
                .cornerRadius(8)
            }
        }
    }
}

private struct TagFieldInputRow: View {
    let field: TagFieldKey
    @ObservedObject var service: LocalTagMetadataService
    let selectedDrafts: [TrackTagDraft]
    let selectedIds: Set<String>
    let isLight: Bool

    @State private var text: String = ""

    private var values: [String] {
        selectedDrafts.map { field.value(in: $0) }
    }

    private var isMixed: Bool {
        Set(values).count > 1
    }

    private var commonValue: String {
        isMixed ? "" : (values.first ?? "")
    }

    private var isDirty: Bool {
        selectedDrafts.contains { draft in
            guard let base = service.baselines[draft.id] else { return false }
            return field.value(in: draft) != field.value(in: base)
        }
    }

    private var baselineCommonValue: String? {
        let bases = selectedDrafts.compactMap { service.baselines[$0.id].map { field.value(in: $0) } }
        guard bases.count == selectedDrafts.count, Set(bases).count <= 1 else { return nil }
        return bases.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(field.displayName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(isDirty ? Color.orange : .secondary)

                if isDirty {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 5, height: 5)
                }

                Spacer()

                if isDirty {
                    Button {
                        revertFieldToBaseline()
                    } label: {
                        Image(systemName: "arrow.uturn.left")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("还原此字段", "Revert field"))
                }

                Button {
                    text = ""
                    service.batchSetField(trackIds: selectedIds, field: field, value: "")
                } label: {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary.opacity(0.75))
                }
                .buttonStyle(.plain)
                .help(Loc.t("清空此字段", "Clear field"))
            }

            HStack(spacing: 4) {
                TextField(
                    isMixed ? Loc.t("多个不同值", "Multiple Values") : "",
                    text: $text,
                    onEditingChanged: { editing in
                        if !editing {
                            commitIfNeeded()
                        }
                    },
                    onCommit: {
                        commitIfNeeded()
                    }
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.white.opacity(isLight ? 0.72 : 0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isDirty ? Color.orange.opacity(0.65) : Color.white.opacity(isLight ? 0.14 : 0.10), lineWidth: 1)
                )
                .cornerRadius(6)
            }
        }
        .onAppear {
            text = commonValue
        }
        .onChange(of: selectedIds) { _ in
            text = commonValue
        }
        .onChange(of: commonValue) { newVal in
            text = newVal
        }
        .onChange(of: isMixed) { _ in
            text = commonValue
        }
    }

    private func commitIfNeeded() {
        if isMixed && text.isEmpty {
            return
        }
        if text != commonValue || isMixed {
            service.batchSetField(trackIds: selectedIds, field: field, value: text)
        }
    }

    private func revertFieldToBaseline() {
        service.recordSnapshotForUndo()
        for idx in service.drafts.indices where selectedIds.contains(service.drafts[idx].id) {
            if let base = service.baselines[service.drafts[idx].id] {
                field.setValue(field.value(in: base), on: &service.drafts[idx])
            }
        }
        text = baselineCommonValue ?? commonValue
    }
}

// MARK: - 2. Lyrics Editor Panel

private struct LyricsEditorPanel: View {
    @ObservedObject var vm: PlayerViewModel
    @ObservedObject var service: LocalTagMetadataService
    let draft: TrackTagDraft
    let selectedIds: Set<String>
    let isLight: Bool
    @Binding var statusMessage: String

    @State private var lrcText: String = ""
    @State private var selectedLineIndex: Int = 0

    private var lines: [String] {
        lrcText.components(separatedBy: .newlines)
    }

    private var isPlayingThisTrack: Bool {
        vm.currentTrack?.id == draft.id && vm.isPlaying
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Toolbar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button {
                        togglePlaySelectedTrack()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isPlayingThisTrack ? "pause.fill" : "play.fill")
                            Text(isPlayingThisTrack ? Loc.t("暂停", "Pause") : Loc.t("播放此曲", "Play Track"))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button(Loc.t("打点 (时间戳)", "Stamp Time")) {
                        let stamped = LyricsWorkbenchHelper.stampTimestamp(
                            in: lrcText,
                            lineIndex: selectedLineIndex,
                            timeSeconds: vm.currentTrack?.id == draft.id ? vm.currentTime : 0
                        )
                        applyLyrics(stamped)
                        if selectedLineIndex + 1 < lines.count {
                            selectedLineIndex += 1
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("-0.1s") {
                        applyLyrics(LyricsWorkbenchHelper.shiftAllTimestamps(in: lrcText, deltaSeconds: -0.1))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("+0.1s") {
                        applyLyrics(LyricsWorkbenchHelper.shiftAllTimestamps(in: lrcText, deltaSeconds: 0.1))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(Loc.t("按时间排序", "Sort")) {
                        applyLyrics(LyricsWorkbenchHelper.sortLinesByTimestamp(in: lrcText))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(Loc.t("去除时间轴", "Strip Times")) {
                        applyLyrics(LyricsWorkbenchHelper.stripTimestamps(in: lrcText))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(Loc.t("简", "Hans")) {
                        applyLyrics(LyricsWorkbenchHelper.convertChinese(lrcText, toTraditional: false))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(Loc.t("繁", "Hant")) {
                        applyLyrics(LyricsWorkbenchHelper.convertChinese(lrcText, toTraditional: true))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(Loc.t("导入歌词", "Import")) {
                        importLyricsFile()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Menu(Loc.t("导出歌词", "Export")) {
                        ForEach(LyricsExportFormat.allCases) { fmt in
                            Button(fmt.rawValue.uppercased()) {
                                exportLyricsFile(format: fmt)
                            }
                        }
                    }
                    .controlSize(.small)

                    Button(Loc.t("本地 LRC 批量匹配", "Batch Match LRC")) {
                        batchMatchLocalLyricsFolder()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            // Editor + Clickable Preview Split
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Loc.t("LRC 原文编辑器", "LRC Raw Editor"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)

                    TextEditor(text: $lrcText)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(6)
                        .background(Color.black.opacity(isLight ? 0.04 : 0.25))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08), lineWidth: 1))
                        .cornerRadius(8)
                        .onChange(of: lrcText) { newVal in
                            if newVal != draft.lyricsText {
                                service.updateLyrics(trackId: draft.id, lrcText: newVal)
                            }
                        }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 4) {
                    Text(Loc.t("行预览与快速定位（双击跳转播放）", "Line Preview (Double-click to seek)"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                                let isSelected = idx == selectedLineIndex
                                Text(line.isEmpty ? " " : line)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(isSelected ? Color(red: 0.22, green: 0.56, blue: 0.98).opacity(0.25) : Color.clear)
                                    .cornerRadius(5)
                                    .onTapGesture(count: 2) {
                                        selectedLineIndex = idx
                                        seekToLineTimestamp(line)
                                    }
                                    .onTapGesture {
                                        selectedLineIndex = idx
                                    }
                            }
                        }
                        .padding(4)
                    }
                    .background(Color.black.opacity(isLight ? 0.04 : 0.20))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    .cornerRadius(8)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            lrcText = draft.lyricsText
        }
        .onChange(of: draft.id) { _ in
            lrcText = draft.lyricsText
            selectedLineIndex = 0
        }
        .onChange(of: draft.lyricsText) { newVal in
            if lrcText != newVal {
                lrcText = newVal
            }
        }
    }

    private func applyLyrics(_ updated: String) {
        lrcText = updated
        service.updateLyrics(trackId: draft.id, lrcText: updated)
    }

    private func togglePlaySelectedTrack() {
        if vm.currentTrack?.id == draft.id {
            vm.togglePlayPause()
        } else if let trackItem = vm.tracks.first(where: { $0.id == draft.id }) {
            vm.playTrack(trackItem)
        }
    }

    private func seekToLineTimestamp(_ line: String) {
        let parsed = LyricParser.parse(lrcContent: line)
        if let first = parsed.first, vm.currentTrack?.id == draft.id {
            vm.commitSeek(to: first.timeSeconds)
        }
    }

    private func importLyricsFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .xml]
        panel.allowsOtherFileTypes = true
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else { return }
        let imported = LyricsWorkbenchHelper.importLyrics(content: raw, filenameExtension: url.pathExtension)
        applyLyrics(imported)
        statusMessage = Loc.t("已导入歌词：\(url.lastPathComponent)", "Imported lyrics: \(url.lastPathComponent)")
    }

    private func exportLyricsFile(format: LyricsExportFormat) {
        let panel = NSSavePanel()
        let stem = draft.fileURL.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = "\(stem).\(format.rawValue)"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        let output = LyricsWorkbenchHelper.exportLyrics(lrcText, format: format)
        try? output.write(to: dest, atomically: true, encoding: .utf8)
        statusMessage = Loc.t("已导出歌词：\(dest.lastPathComponent)", "Exported lyrics: \(dest.lastPathComponent)")
    }

    private func batchMatchLocalLyricsFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = Loc.t("选择歌词文件夹", "Choose Lyrics Folder")
        guard panel.runModal() == .OK, let folderURL = panel.url else { return }

        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }

        let lyricFiles = contents.filter { ["lrc", "txt"].contains($0.pathExtension.lowercased()) }
        var map = [String: URL]()
        for file in lyricFiles {
            let key = file.deletingPathExtension().lastPathComponent.lowercased()
            map[key] = file
        }

        let targets = selectedIds.isEmpty ? Set(service.drafts.map(\.id)) : selectedIds
        service.recordSnapshotForUndo()
        var matched = 0

        for idx in service.drafts.indices where targets.contains(service.drafts[idx].id) {
            let d = service.drafts[idx]
            let fileStem = d.fileURL.deletingPathExtension().lastPathComponent.lowercased()
            let titleKey = d.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let artistTitleKey = "\(d.artist) - \(d.title)".lowercased()
            let matchedURL = map[fileStem] ?? map[titleKey] ?? map[artistTitleKey]
            if let url = matchedURL,
               let data = try? Data(contentsOf: url),
               let content = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) {
                service.drafts[idx].lyricsText = content
                service.drafts[idx].lyricsModified = true
                matched += 1
            }
        }
        statusMessage = Loc.t("批量匹配本地歌词完成：成功匹配 \(matched) 首", "Matched \(matched) local lyric files")
    }
}

// MARK: - 3. Word/Line Timing Panel (打轴)

private struct LyricsTimingPanel: View {
    @ObservedObject var vm: PlayerViewModel
    @ObservedObject var service: LocalTagMetadataService
    let draft: TrackTagDraft
    let isLight: Bool
    @Binding var statusMessage: String

    @State private var selectedLineIdx: Int = 0
    @State private var activeWordIdx: Int = 0
    @State private var speedSelection: Float = 1.0

    private var lines: [String] {
        draft.lyricsText.components(separatedBy: .newlines)
    }

    private var currentCleanTokens: [String] {
        guard lines.indices.contains(selectedLineIdx) else { return [] }
        let stripped = LyricsWorkbenchHelper.stripTimestamps(in: lines[selectedLineIdx])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return [] }
        var tokens = [String]()
        var asciiBuf = ""
        for ch in stripped {
            if ch.isASCII && !ch.isWhitespace {
                asciiBuf.append(ch)
            } else if ch.isWhitespace {
                if !asciiBuf.isEmpty {
                    tokens.append(asciiBuf + " ")
                    asciiBuf = ""
                } else if let last = tokens.last {
                    tokens[tokens.count - 1] = last + " "
                }
            } else {
                if !asciiBuf.isEmpty {
                    tokens.append(asciiBuf)
                    asciiBuf = ""
                }
                tokens.append(String(ch))
            }
        }
        if !asciiBuf.isEmpty { tokens.append(asciiBuf) }
        return tokens
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    if vm.currentTrack?.id == draft.id {
                        vm.togglePlayPause()
                    } else if let item = vm.tracks.first(where: { $0.id == draft.id }) {
                        vm.playTrack(item)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: (vm.currentTrack?.id == draft.id && vm.isPlaying) ? "pause.fill" : "play.fill")
                        Text((vm.currentTrack?.id == draft.id && vm.isPlaying) ? Loc.t("暂停", "Pause") : Loc.t("播放此曲", "Play"))
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Text(LyricsWorkbenchHelper.formatLrcTimestamp(vm.currentTrack?.id == draft.id ? vm.currentTime : 0))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(red: 0.30, green: 0.80, blue: 1.0))

                Spacer()

                Text(Loc.t("倍速:", "Speed:"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)

                Picker("", selection: $speedSelection) {
                    Text("0.5x").tag(Float(0.5))
                    Text("0.75x").tag(Float(0.75))
                    Text("1.0x").tag(Float(1.0))
                    Text("1.25x").tag(Float(1.25))
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
                .onChange(of: speedSelection) { newRate in
                    vm.settings.playbackRate = newRate
                    vm.audioBridge.playbackRate = newRate
                }
            }

            // Timing Step Buttons
            HStack(spacing: 8) {
                Button(Loc.t("行起点", "Stamp Line")) {
                    let now = vm.currentTrack?.id == draft.id ? vm.currentTime : 0
                    let nextText = LyricsWorkbenchHelper.stampTimestamp(in: draft.lyricsText, lineIndex: selectedLineIdx, timeSeconds: now)
                    service.updateLyrics(trackId: draft.id, lrcText: nextText)
                    if selectedLineIdx + 1 < lines.count {
                        selectedLineIdx += 1
                        activeWordIdx = 0
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(Loc.t("当前字打点", "Stamp Word")) {
                    stampCurrentWord()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(currentCleanTokens.isEmpty)

                Button("−10ms") {
                    let next = LyricsWorkbenchHelper.shiftAllTimestamps(in: draft.lyricsText, deltaSeconds: -0.01)
                    service.updateLyrics(trackId: draft.id, lrcText: next)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("+10ms") {
                    let next = LyricsWorkbenchHelper.shiftAllTimestamps(in: draft.lyricsText, deltaSeconds: 0.01)
                    service.updateLyrics(trackId: draft.id, lrcText: next)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button(Loc.t("补全字时间", "Interpolate Words")) {
                    let next = LyricsWorkbenchHelper.interpolateWordTiming(in: draft.lyricsText)
                    service.updateLyrics(trackId: draft.id, lrcText: next)
                    statusMessage = Loc.t("已自动插值生成逐字卡拉OK时间轴", "Generated word-by-word karaoke timing")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            // Active Line Word Preview
            if !currentCleanTokens.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(currentCleanTokens.enumerated()), id: \.offset) { wIdx, tok in
                            let isCur = wIdx == activeWordIdx
                            Text(tok)
                                .font(.system(size: 13, weight: isCur ? .bold : .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .foregroundColor(isCur ? .white : .primary)
                                .background(isCur ? Color.orange : Color.white.opacity(0.08))
                                .cornerRadius(6)
                                .onTapGesture {
                                    activeWordIdx = wIdx
                                }
                        }
                    }
                    .padding(6)
                }
                .background(Color.black.opacity(isLight ? 0.04 : 0.22))
                .cornerRadius(8)
            }

            // Lines List
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                        let isSel = idx == selectedLineIdx
                        Text(line.isEmpty ? " " : line)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(isSel ? Color(red: 0.22, green: 0.56, blue: 0.98).opacity(0.24) : Color.clear)
                            .cornerRadius(5)
                            .onTapGesture {
                                selectedLineIdx = idx
                                activeWordIdx = 0
                            }
                    }
                }
                .padding(4)
            }
            .background(Color.black.opacity(isLight ? 0.04 : 0.20))
            .cornerRadius(8)
        }
        .onAppear {
            speedSelection = vm.settings.playbackRate
        }
    }

    private func stampCurrentWord() {
        var mutableLines = lines
        guard mutableLines.indices.contains(selectedLineIdx) else { return }
        let tokens = currentCleanTokens
        guard tokens.indices.contains(activeWordIdx) else { return }

        let now = vm.currentTrack?.id == draft.id ? vm.currentTime : 0
        let mins = Int(max(0, now)) / 60
        let secs = max(0, now) - Double(mins * 60)
        let wordTag = String(format: "<%02d:%05.2f>", mins, secs)

        // Rebuild line preserving existing word timestamps for prior tokens
        let rawLine = mutableLines[selectedLineIdx]
        var linePrefix = LyricsWorkbenchHelper.formatLrcTimestamp(now)
        if let firstBracket = rawLine.range(of: #"^\[\d{1,3}:\d{2}(?:[\.:]\d{1,3})?\]"#, options: .regularExpression) {
            linePrefix = String(rawLine[firstBracket])
        }

        // Extract existing <mm:ss.xx> tags mapped by token index if present
        var built = linePrefix
        for (i, tok) in tokens.enumerated() {
            if i == activeWordIdx {
                built += "\(wordTag)\(tok)"
            } else {
                built += tok
            }
        }
        mutableLines[selectedLineIdx] = built
        service.updateLyrics(trackId: draft.id, lrcText: mutableLines.joined(separator: "\n"))

        if activeWordIdx + 1 < tokens.count {
            activeWordIdx += 1
        } else if selectedLineIdx + 1 < mutableLines.count {
            selectedLineIdx += 1
            activeWordIdx = 0
        }
    }
}

// MARK: - 4. Embedded Cover Panel & 5. Local Cover Batch Matcher

private struct CoverEditorPanel: View {
    @ObservedObject var service: LocalTagMetadataService
    let activeDraft: TrackTagDraft
    let selectedIds: Set<String>
    let isLight: Bool
    @Binding var statusMessage: String

    private var imageDims: (w: Int, h: Int)? {
        guard let data = activeDraft.artworkData,
              let rep = NSBitmapImageRep(data: data) else { return nil }
        return (rep.pixelsWide, rep.pixelsHigh)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 18) {
                Group {
                    if let data = activeDraft.artworkData, let img = NSImage(data: data) {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.white.opacity(0.05))
                            VStack(spacing: 6) {
                                Image(systemName: "photo")
                                    .font(.system(size: 36))
                                    .foregroundColor(.secondary)
                                Text(Loc.t("无内嵌封面", "No Embedded Artwork"))
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                .frame(width: 220, height: 220)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.10), lineWidth: 1))

                VStack(alignment: .leading, spacing: 10) {
                    Text(Loc.t("封面信息（将应用到 \(selectedIds.count) 首选中曲目）", "Artwork Info (Applies to \(selectedIds.count) selected tracks)"))
                        .font(.system(size: 13, weight: .bold))

                    if let dims = imageDims {
                        Text(Loc.t("分辨率：\(dims.w) × \(dims.h) px", "Resolution: \(dims.w) × \(dims.h) px"))
                            .font(.system(size: 12, design: .monospaced))

                        if min(dims.w, dims.h) < 500 {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.orange)
                                Text(Loc.t("分辨率低于 500px，建议替换为高清封面。", "Resolution is below 500px; consider replacing with higher quality artwork."))
                                    .font(.system(size: 11.5))
                                    .foregroundColor(.orange)
                            }
                            .padding(8)
                            .background(Color.orange.opacity(0.14))
                            .cornerRadius(8)
                        }
                    }

                    HStack(spacing: 8) {
                        Button(Loc.t("选择本地封面", "Choose Local Cover")) {
                            chooseCoverFile()
                        }
                        .buttonStyle(.borderedProminent)

                        Button(Loc.t("导出封面", "Export Cover")) {
                            exportCoverFile()
                        }
                        .buttonStyle(.bordered)
                        .disabled(activeDraft.artworkData == nil)
                    }

                    HStack(spacing: 8) {
                        Button(Loc.t("保留原封面", "Keep Original")) {
                            revertCoverToBaseline()
                        }
                        .buttonStyle(.bordered)

                        Button(Loc.t("移除内嵌封面", "Remove Embedded")) {
                            service.batchUpdateArtwork(trackIds: selectedIds, artworkData: nil)
                            statusMessage = Loc.t("已标记移除 \(selectedIds.count) 首曲目的内嵌封面", "Marked artwork removal for \(selectedIds.count) tracks")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                Spacer()
            }
            Spacer()
        }
    }

    private func chooseCoverFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .image]
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else { return }
        service.batchUpdateArtwork(trackIds: selectedIds, artworkData: data)
        statusMessage = Loc.t("已更新 \(selectedIds.count) 首曲目的封面：\(url.lastPathComponent)", "Updated cover for \(selectedIds.count) tracks")
    }

    private func exportCoverFile() {
        guard let data = activeDraft.artworkData else { return }
        let isPng = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(activeDraft.fileURL.deletingPathExtension().lastPathComponent).\(isPng ? "png" : "jpg")"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        try? data.write(to: dest)
        statusMessage = Loc.t("已导出封面至 \(dest.lastPathComponent)", "Exported cover to \(dest.lastPathComponent)")
    }

    private func revertCoverToBaseline() {
        service.recordSnapshotForUndo()
        for idx in service.drafts.indices where selectedIds.contains(service.drafts[idx].id) {
            if let base = service.baselines[service.drafts[idx].id] {
                service.drafts[idx].artworkData = base.artworkData
                service.drafts[idx].artworkModified = false
            }
        }
        statusMessage = Loc.t("已恢复选中曲目的原封面", "Restored original cover")
    }
}

private struct LocalCoverMatcherPanel: View {
    @ObservedObject var service: LocalTagMetadataService
    let targetDrafts: [TrackTagDraft]
    let isLight: Bool
    @Binding var statusMessage: String

    @State private var pattern: String = "%album%.jpg"
    @State private var folderURL: URL? = nil
    @State private var previewMatches: [(trackId: String, title: String, imageURL: URL)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Loc.t("本地封面批量匹配", "Batch Local Cover Matcher"))
                .font(.system(size: 14, weight: .bold))

            HStack(spacing: 10) {
                TextField("%album%.jpg / %filename%.jpg", text: $pattern)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)

                Button(Loc.t("从曲目所在目录扫描", "Scan Track Folders")) {
                    folderURL = nil
                    scanMatches()
                }
                .buttonStyle(.bordered)

                Button(Loc.t("选择封面目录", "Choose Cover Folder")) {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let url = panel.url {
                        folderURL = url
                        scanMatches()
                    }
                }
                .buttonStyle(.bordered)

                Spacer()

                Button(Loc.t("应用匹配封面 (\(previewMatches.count))", "Apply Matched (\(previewMatches.count))")) {
                    applyMatches()
                }
                .buttonStyle(.borderedProminent)
                .disabled(previewMatches.isEmpty)
            }

            HStack(spacing: 6) {
                ForEach(["%album%.jpg", "%filename%.jpg", "cover.jpg", "folder.jpg"], id: \.self) { preset in
                    Button(preset) {
                        pattern = preset
                        scanMatches()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            Divider()

            if previewMatches.isEmpty {
                Text(Loc.t("点击上方扫描按钮以匹配本地图片文件（支持 .jpg / .jpeg / .png / .webp）。", "Click scan above to match local image files."))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(previewMatches, id: \.trackId) { item in
                            HStack(spacing: 10) {
                                if let img = NSImage(contentsOf: item.imageURL) {
                                    Image(nsImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 30, height: 30)
                                        .cornerRadius(4)
                                        .clipped()
                                }
                                Text(item.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                                Text(item.imageURL.lastPathComponent)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(isLight ? 0.5 : 0.04))
                            .cornerRadius(6)
                        }
                    }
                }
            }
        }
        .onAppear {
            scanMatches()
        }
    }

    private func scanMatches() {
        var found = [(trackId: String, title: String, imageURL: URL)]()
        let exts = ["jpg", "jpeg", "png", "webp"]

        for draft in targetDrafts {
            let dir = folderURL ?? draft.fileURL.deletingLastPathComponent()
            let stem = draft.fileURL.deletingPathExtension().lastPathComponent
            let rendered = pattern
                .replacingOccurrences(of: "%album%", with: draft.album)
                .replacingOccurrences(of: "%artist%", with: draft.artist)
                .replacingOccurrences(of: "%title%", with: draft.title)
                .replacingOccurrences(of: "%filename%", with: stem)

            var candidateURL: URL? = nil
            let direct = dir.appendingPathComponent(rendered)
            if FileManager.default.fileExists(atPath: direct.path) {
                candidateURL = direct
            } else {
                let baseName = (rendered as NSString).deletingPathExtension
                for ext in exts {
                    let alt = dir.appendingPathComponent("\(baseName).\(ext)")
                    if FileManager.default.fileExists(atPath: alt.path) {
                        candidateURL = alt
                        break
                    }
                }
            }

            if let match = candidateURL {
                found.append((draft.id, draft.title, match))
            }
        }
        previewMatches = found
    }

    private func applyMatches() {
        service.recordSnapshotForUndo()
        var applied = 0
        for item in previewMatches {
            if let data = try? Data(contentsOf: item.imageURL),
               let idx = service.drafts.firstIndex(where: { $0.id == item.trackId }) {
                service.drafts[idx].artworkData = data
                service.drafts[idx].artworkModified = true
                applied += 1
            }
        }
        statusMessage = Loc.t("已批量写入 \(applied) 首曲目的本地封面", "Applied local covers to \(applied) tracks")
    }
}

// MARK: - 6. Artists Panel

private struct ArtistsPanel: View {
    @ObservedObject var service: LocalTagMetadataService
    let selectedDrafts: [TrackTagDraft]
    let isLight: Bool
    let onSelectTrackIds: ([String]) -> Void
    @Binding var statusMessage: String

    @State private var showAllLibraryArtists: Bool = false
    @State private var renameTargetArtist: String? = nil
    @State private var renameNewValue: String = ""

    private struct ArtistEntry: Identifiable {
        let id: String
        let name: String
        let trackIds: [String]
        let albumCount: Int
        let artworkData: Data?
    }

    private var entries: [ArtistEntry] {
        let source = showAllLibraryArtists ? service.drafts : selectedDrafts
        let grouped = Dictionary(grouping: source) { d in
            let trimmed = d.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? Loc.t("未知艺术家", "Unknown Artist") : trimmed
        }
        return grouped.map { name, items in
            let albums = Set(items.map(\.album).filter { !$0.isEmpty })
            let art = items.compactMap(\.artworkData).first
            return ArtistEntry(id: name, name: name, trackIds: items.map(\.id), albumCount: albums.count, artworkData: art)
        }.sorted { $0.trackIds.count > $1.trackIds.count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(Loc.t("艺术家汇总 (\(entries.count))", "Artists Summary (\(entries.count))"))
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Toggle(Loc.t("显示全库艺术家", "All Library Artists"), isOn: $showAllLibraryArtists)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
            }

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(entries) { entry in
                        HStack(spacing: 10) {
                            Group {
                                if let img = WorkbenchImageCache.shared.image(for: "art_\(entry.id)", data: entry.artworkData) {
                                    Image(nsImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                } else {
                                    ZStack {
                                        Color.white.opacity(0.06)
                                        Image(systemName: "person.fill").foregroundColor(.secondary)
                                    }
                                }
                            }
                            .frame(width: 36, height: 36)
                            .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                if renameTargetArtist == entry.name {
                                    HStack(spacing: 6) {
                                        TextField("", text: $renameNewValue)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 200)
                                        Button(Loc.t("统一", "Apply")) {
                                            service.batchSetField(trackIds: Set(entry.trackIds), field: .artist, value: renameNewValue)
                                            statusMessage = Loc.t("已更新 \(entry.trackIds.count) 首曲目艺术家为 \(renameNewValue)", "Updated artist for \(entry.trackIds.count) tracks")
                                            renameTargetArtist = nil
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.mini)
                                    }
                                } else {
                                    Text(entry.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text(Loc.t("\(entry.trackIds.count) 首曲目 · \(entry.albumCount) 张专辑", "\(entry.trackIds.count) tracks · \(entry.albumCount) albums"))
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                }
                            }

                            Spacer()

                            Button(Loc.t("重命名", "Rename")) {
                                renameTargetArtist = entry.name
                                renameNewValue = entry.name
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)

                            Button(Loc.t("选中曲目", "Select")) {
                                onSelectTrackIds(entry.trackIds)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        .padding(8)
                        .background(Color.white.opacity(isLight ? 0.5 : 0.04))
                        .cornerRadius(8)
                    }
                }
            }
        }
    }
}

// MARK: - 7. Dual L/R Waveform + 0-24 kHz Spectrogram Panel (频谱)

private struct MouseTrackingOverlay: NSViewRepresentable {
    var onMove: (CGPoint?) -> Void

    func makeNSView(context: Context) -> TrackingNSView {
        let view = TrackingNSView()
        view.onMove = onMove
        return view
    }

    func updateNSView(_ nsView: TrackingNSView, context: Context) {
        nsView.onMove = onMove
    }

    final class TrackingNSView: NSView {
        var onMove: ((CGPoint?) -> Void)?
        private var trackingArea: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingArea {
                removeTrackingArea(existing)
            }
            let opts: NSTrackingArea.Options = [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect]
            let area = NSTrackingArea(rect: bounds, options: opts, owner: self, userInfo: nil)
            addTrackingArea(area)
            trackingArea = area
        }

        override func mouseMoved(with event: NSEvent) {
            let loc = convert(event.locationInWindow, from: nil)
            let normalizedY = bounds.height > 0 ? 1.0 - (loc.y / bounds.height) : 0.5
            onMove?(CGPoint(x: loc.x, y: normalizedY * bounds.height))
        }

        override func mouseExited(with event: NSEvent) {
            onMove?(nil)
        }
    }
}

private struct SpectrumInspectorPanel: View {
    @ObservedObject var vm: PlayerViewModel
    let draft: TrackTagDraft
    let isLight: Bool

    @State private var envelope: FurinaAuditionEnvelope? = nil
    @State private var spectrogramImage: NSImage? = nil
    @State private var specBytes: [UInt8] = []
    @State private var isLoading: Bool = false
    @State private var hoverPoint: CGPoint? = nil
    @State private var hoverSize: CGSize = .zero

    nonisolated private static let infernoPalette: [UInt32] = {
        var lut = [UInt32](repeating: 0, count: 256)
        let stops: [(t: Double, r: Double, g: Double, b: Double)] = [
            (0.00, 6, 8, 18),
            (0.20, 32, 16, 88),
            (0.45, 118, 28, 128),
            (0.68, 212, 68, 56),
            (0.86, 250, 162, 30),
            (1.00, 255, 246, 178)
        ]
        for i in 0..<256 {
            let u = Double(i) / 255.0
            var s0 = stops[0], s1 = stops.last!
            for idx in 0..<(stops.count - 1) {
                if u >= stops[idx].t && u <= stops[idx + 1].t {
                    s0 = stops[idx]
                    s1 = stops[idx + 1]
                    break
                }
            }
            let span = max(1e-6, s1.t - s0.t)
            let f = (u - s0.t) / span
            let r = UInt32(min(255, max(0, (s0.r + (s1.r - s0.r) * f).rounded())))
            let g = UInt32(min(255, max(0, (s0.g + (s1.g - s0.g) * f).rounded())))
            let b = UInt32(min(255, max(0, (s0.b + (s1.b - s0.b) * f).rounded())))
            lut[i] = (255 << 24) | (b << 16) | (g << 8) | r // little-endian RGBA8888
        }
        return lut
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("双声道波形与 0–24 kHz 频谱分析", "Dual L/R Waveform & 0–24 kHz Spectrogram"))
                        .font(.system(size: 14, weight: .bold))
                    Text("\(draft.title) · \(draft.format.uppercased()) · \(envelope.map { "\($0.sampleRate) Hz" } ?? "\(draft.sampleRate) Hz")")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if let readout = hoverReadoutText {
                    Text(readout)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(Color(red: 0.32, green: 0.86, blue: 1.0))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.35))
                        .cornerRadius(6)
                }
            }

            if isLoading {
                VStack(spacing: 10) {
                    Spacer()
                    ProgressView()
                    Text(Loc.t("正在解码音频并执行 STFT 频谱分析...", "Decoding audio & computing STFT spectrogram..."))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let env = envelope {
                // 1. Dual L/R Waveform
                VStack(alignment: .leading, spacing: 4) {
                    Text(Loc.t("立体声 L / R 波形包络", "Stereo L / R Waveform Envelope"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)

                    waveformCanvas(env: env)
                        .frame(height: 120)
                        .background(Color.black.opacity(isLight ? 0.06 : 0.34))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08), lineWidth: 1))
                        .cornerRadius(8)
                }

                // 2. 0-24 kHz Spectrogram
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(Loc.t("STFT 频谱图 (0 – 24 kHz)", "STFT Spectrogram (0 – 24 kHz)"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(Loc.t("悬停查看频率 / 时间 / 电平", "Hover to inspect frequency, time & level"))
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .topLeading) {
                            if let img = spectrogramImage {
                                Image(nsImage: img)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: geo.size.width, height: geo.size.height)
                            }

                            // Frequency tick overlay
                            VStack {
                                HStack { Text("24 kHz"); Spacer() }
                                Spacer()
                                HStack { Text("12 kHz"); Spacer() }
                                Spacer()
                                HStack { Text("5 kHz"); Spacer() }
                                Spacer()
                                HStack { Text("1 kHz"); Spacer() }
                                Spacer()
                                HStack { Text("20 Hz"); Spacer() }
                            }
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundColor(.white.opacity(0.75))
                            .padding(6)
                            .allowsHitTesting(false)

                            if let hp = hoverPoint {
                                Path { p in
                                    p.move(to: CGPoint(x: hp.x, y: 0))
                                    p.addLine(to: CGPoint(x: hp.x, y: geo.size.height))
                                    p.move(to: CGPoint(x: 0, y: hp.y))
                                    p.addLine(to: CGPoint(x: geo.size.width, y: hp.y))
                                }
                                .stroke(Color.white.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                .allowsHitTesting(false)
                            }

                            MouseTrackingOverlay { pt in
                                hoverPoint = pt
                                hoverSize = geo.size
                            }
                        }
                    }
                    .frame(minHeight: 220, maxHeight: .infinity)
                    .background(Color.black)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.10), lineWidth: 1))
                    .cornerRadius(8)
                }
            } else {
                Text(Loc.t("无法解析该音频文件的频谱包络。", "Unable to decode spectrogram for this track."))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
        .onAppear { loadEnvelope() }
        .onChange(of: draft.id) { _ in loadEnvelope() }
    }

    private func waveformCanvas(env: FurinaAuditionEnvelope) -> some View {
        Canvas { context, size in
            let lMin = env.leftMin
            let lMax = env.leftMax
            let rMin = env.rightMin
            let rMax = env.rightMax
            let count = min(lMin.count, lMax.count)
            guard count > 0 else { return }

            let halfH = size.height * 0.5
            let lMid = halfH * 0.5
            let rMid = halfH + halfH * 0.5
            let stepX = size.width / CGFloat(count)

            // Center divider
            var divPath = Path()
            divPath.move(to: CGPoint(x: 0, y: halfH))
            divPath.addLine(to: CGPoint(x: size.width, y: halfH))
            context.stroke(divPath, with: .color(Color.white.opacity(0.14)), lineWidth: 1)

            for i in 0..<count {
                let x = CGFloat(i) * stepX
                let w = max(1.0, stepX)
                let lx0 = CGFloat(lMax[i].doubleValue) * (halfH * 0.44)
                let lx1 = CGFloat(lMin[i].doubleValue) * (halfH * 0.44)
                let lTop = lMid - max(0.5, lx0)
                let lBot = lMid - min(-0.5, lx1)
                context.fill(
                    Path(CGRect(x: x, y: lTop, width: w, height: max(1, lBot - lTop))),
                    with: .color(Color(red: 0.24, green: 0.78, blue: 1.0).opacity(0.88))
                )

                if i < rMin.count && i < rMax.count {
                    let rx0 = CGFloat(rMax[i].doubleValue) * (halfH * 0.44)
                    let rx1 = CGFloat(rMin[i].doubleValue) * (halfH * 0.44)
                    let rTop = rMid - max(0.5, rx0)
                    let rBot = rMid - min(-0.5, rx1)
                    context.fill(
                        Path(CGRect(x: x, y: rTop, width: w, height: max(1, rBot - rTop))),
                        with: .color(Color(red: 0.25, green: 0.90, blue: 0.68).opacity(0.86))
                    )
                }
            }
        }
    }

    private var hoverReadoutText: String? {
        guard let hp = hoverPoint, hoverSize.width > 1, hoverSize.height > 1,
              let env = envelope else { return nil }

        let nx = min(max(Double(hp.x / hoverSize.width), 0), 1)
        let ny = min(max(Double(hp.y / hoverSize.height), 0), 1)
        let u = 1.0 - ny

        let timeSec = nx * max(0.1, draft.durationSeconds)
        let f0 = 2600.0
        let fMax = min(24000.0, max(8000.0, Double(env.sampleRate) * 0.5))
        let hz = f0 * (pow(1.0 + fMax / f0, u) - 1.0)
        let freqStr = hz >= 1000 ? String(format: "%.2f kHz", hz / 1000.0) : String(format: "%.0f Hz", hz)

        let cols = Int(env.specCols)
        let bins = Int(env.specBins)
        var dbStr = ""
        if cols > 0, bins > 0, specBytes.count >= cols * bins {
            let col = min(cols - 1, max(0, Int(nx * Double(cols - 1))))
            let bin = min(bins - 1, max(0, Int(u * Double(bins - 1))))
            let val = specBytes[col * bins + bin]
            let db = -84.0 + (Double(val) / 255.0) * 80.0
            dbStr = String(format: " | %.1f dBFS", db)
        }

        let mins = Int(timeSec) / 60
        let secs = timeSec - Double(mins * 60)
        return String(format: "%02d:%05.2f | %@%@", mins, secs, freqStr, dbStr)
    }

    private func loadEnvelope() {
        let url = draft.fileURL
        let bridge = vm.audioBridge
        isLoading = true
        envelope = nil
        spectrogramImage = nil
        specBytes = []

        Task.detached(priority: .userInitiated) {
            let env = bridge.computeAuditionEnvelope(at: url, bucketCount: 640)
            var renderedImg: NSImage? = nil
            var bytes = [UInt8]()

            if let env, let data = Data(base64Encoded: env.specLeftBase64) {
                bytes = [UInt8](data)
                let cols = Int(env.specCols)
                let bins = Int(env.specBins)
                if cols > 0, bins > 0, bytes.count >= cols * bins {
                    var pixels = [UInt32](repeating: 0, count: cols * bins)
                    let lut = Self.infernoPalette
                    for y in 0..<bins {
                        let b = bins - 1 - y
                        let rowOffset = y * cols
                        for x in 0..<cols {
                            let v = Int(bytes[x * bins + b])
                            pixels[rowOffset + x] = lut[v]
                        }
                    }
                    let colorSpace = CGColorSpaceCreateDeviceRGB()
                    let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
                    renderedImg = pixels.withUnsafeMutableBytes { rawBuf -> NSImage? in
                        guard let ctx = CGContext(
                            data: rawBuf.baseAddress,
                            width: cols,
                            height: bins,
                            bitsPerComponent: 8,
                            bytesPerRow: cols * 4,
                            space: colorSpace,
                            bitmapInfo: bitmapInfo
                        ), let cgImg = ctx.makeImage() else { return nil }
                        return NSImage(cgImage: cgImg, size: NSSize(width: cols, height: bins))
                    }
                }
            }

            let finalImg = renderedImg
            let finalBytes = bytes
            await MainActor.run {
                self.envelope = env
                self.spectrogramImage = finalImg
                self.specBytes = finalBytes
                self.isLoading = false
            }
        }
    }
}

// MARK: - 8. Missing Metadata Overview Panel (8 Clickable Stat Cards)

private struct MissingMetadataOverviewPanel: View {
    let report: MissingMetadataReport
    let totalCount: Int
    let isLight: Bool
    let onSelectFilter: (MissingFilterOption) -> Void

    private var anyMissingCount: Int {
        var union = Set<String>()
        for key in [MissingMetadataFilter.missingAlbum, .missingArtist, .missingGenre, .missingYear, .missingTrackNumber] {
            union.formUnion(report.buckets[key] ?? [])
        }
        return union.count
    }

    private var cards: [(title: String, count: Int, icon: String, accent: Color, filter: MissingFilterOption)] {
        [
            (Loc.t("缺少元数据", "Missing Metadata"), anyMissingCount, "doc.badge.ellipsis", .orange, .anyMissing),
            (Loc.t("缺封面", "Missing Cover"), report.count(for: .missingCover), "photo.badge.exclamationmark", .pink, .specific(.missingCover)),
            (Loc.t("缺歌词", "Missing Lyrics"), report.count(for: .missingLyrics), "text.quote", .cyan, .specific(.missingLyrics)),
            (Loc.t("缺流派", "Missing Genre"), report.count(for: .missingGenre), "guitars", .purple, .specific(.missingGenre)),
            (Loc.t("缺专辑", "Missing Album"), report.count(for: .missingAlbum), "opticaldisc", .blue, .specific(.missingAlbum)),
            (Loc.t("缺艺术家", "Missing Artist"), report.count(for: .missingArtist), "person.crop.circle.badge.exclamationmark", .indigo, .specific(.missingArtist)),
            (Loc.t("缺年份", "Missing Year"), report.count(for: .missingYear), "calendar.badge.exclamationmark", .teal, .specific(.missingYear)),
            (Loc.t("缺曲序", "Missing Track #"), report.count(for: .missingTrackNumber), "list.number", .mint, .specific(.missingTrackNumber))
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(Loc.t("曲库元数据健康检查（共 \(totalCount) 首本地曲目）", "Library Metadata Health Check (\(totalCount) local tracks)"))
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Text(Loc.t("点击任意卡片可在左侧列表中立即筛选", "Click any card to filter the left table"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }

            let columns = [
                GridItem(.flexible(), spacing: 12),
                GridItem(.flexible(), spacing: 12)
            ]

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(cards, id: \.title) { card in
                    Button {
                        onSelectFilter(card.filter)
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(card.accent.opacity(0.18))
                                Image(systemName: card.icon)
                                    .font(.system(size: 18))
                                    .foregroundColor(card.accent)
                            }
                            .frame(width: 44, height: 44)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(card.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(.primary)
                                Text(Loc.t("\(card.count) 首缺失", "\(card.count) missing"))
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }

                            Spacer()

                            Text("\(card.count)")
                                .font(.system(size: 20, weight: .bold, design: .monospaced))
                                .foregroundColor(card.count > 0 ? card.accent : .secondary)
                        }
                        .padding(14)
                        .background(Color.white.opacity(isLight ? 0.55 : 0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(card.count > 0 ? card.accent.opacity(0.32) : Color.white.opacity(0.08), lineWidth: 1)
                        )
                        .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()
        }
    }
}

// MARK: - Batch Tools Panels

private struct BatchTagConvertPanel: View {
    @ObservedObject var service: LocalTagMetadataService
    let targetIds: Set<String>
    let isLight: Bool
    @Binding var statusMessage: String
    let onReloadNeeded: () -> Void

    @State private var mode: Int = 0 // 0 = Filename -> Tag, 1 = Tag -> Filename
    @State private var pattern: String = "%track% - %artist% - %title%"

    private var targetDrafts: [TrackTagDraft] {
        service.drafts.filter { targetIds.contains($0.id) }
    }

    private var renamePreviews: [FilenameRenamePreviewItem] {
        service.previewRenameFilenames(trackIds: targetIds, pattern: pattern)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $mode) {
                Text(Loc.t("文件名 → 标签", "Filename -> Tags")).tag(0)
                Text(Loc.t("标签 → 重命名文件", "Tags -> Rename Files")).tag(1)
            }
            .pickerStyle(.segmented)
            .frame(width: 300)

            HStack(spacing: 8) {
                TextField("%track% - %artist% - %title%", text: $pattern)
                    .textFieldStyle(.roundedBorder)

                Button(mode == 0 ? Loc.t("提取写入标签", "Apply to Tags") : Loc.t("执行重命名", "Execute Rename")) {
                    if mode == 0 {
                        service.applyFilenameToTags(trackIds: targetIds, pattern: pattern)
                        statusMessage = Loc.t("已从文件名提取标签至 \(targetIds.count) 首草稿", "Extracted tags from filename for \(targetIds.count) tracks")
                    } else {
                        let renamed = service.executeFilenameRenames(renamePreviews)
                        statusMessage = Loc.t("已重命名 \(renamed.count) 个磁盘文件", "Renamed \(renamed.count) files on disk")
                        if !renamed.isEmpty {
                            onReloadNeeded()
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(targetIds.isEmpty)
            }

            HStack(spacing: 6) {
                ForEach(["%track% - %artist% - %title%", "%artist% - %title%", "%track%. %title%", "%album% - %track% - %title%"], id: \.self) { p in
                    Button(p) { pattern = p }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
            }

            ScrollView {
                LazyVStack(spacing: 6) {
                    if mode == 0 {
                        ForEach(targetDrafts) { d in
                            let extracted = LocalTagMetadataService.extractTagsFromFilename(fileURL: d.fileURL, pattern: pattern)
                            HStack {
                                Text(d.fileURL.lastPathComponent)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "arrow.right")
                                    .foregroundColor(.secondary)
                                Text(extracted.isEmpty ? Loc.t("未匹配", "No Match") : extracted.map { "\($0.key.displayName): \($0.value)" }.joined(separator: " | "))
                                    .font(.system(size: 11))
                                    .foregroundColor(extracted.isEmpty ? .secondary : Color(red: 0.32, green: 0.84, blue: 0.56))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(6)
                            .background(Color.white.opacity(isLight ? 0.45 : 0.04))
                            .cornerRadius(6)
                        }
                    } else {
                        ForEach(renamePreviews) { item in
                            HStack {
                                Text(URL(fileURLWithPath: item.originalPath).lastPathComponent)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "arrow.right")
                                    .foregroundColor(.secondary)
                                Text(item.proposedFilename)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(item.conflict ? .red : Color(red: 0.32, green: 0.84, blue: 0.56))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if item.conflict {
                                    Text(Loc.t("冲突", "Conflict"))
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(.red)
                                }
                            }
                            .padding(6)
                            .background(Color.white.opacity(isLight ? 0.45 : 0.04))
                            .cornerRadius(6)
                        }
                    }
                }
            }
        }
    }
}

private struct BatchAutoNumberPanel: View {
    @ObservedObject var service: LocalTagMetadataService
    let orderedIds: [String]
    let isLight: Bool
    @Binding var statusMessage: String

    @State private var startAt: Int = 1
    @State private var zeroPadDigits: Int = 2
    @State private var writeTotalTracks: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Stepper(Loc.t("起始编号: \(startAt)", "Start At: \(startAt)"), value: $startAt, in: 1...999)
                Stepper(Loc.t("补零位数: \(zeroPadDigits)", "Zero Pad: \(zeroPadDigits)"), value: $zeroPadDigits, in: 1...4)
                Toggle(Loc.t("写入总曲数 (Total Tracks)", "Write Total Tracks"), isOn: $writeTotalTracks)
                    .toggleStyle(.checkbox)

                Spacer()

                Button(Loc.t("应用自动编号 (\(orderedIds.count) 首)", "Apply Auto-Numbering")) {
                    service.autoNumberTracks(
                        trackIds: orderedIds,
                        startAt: startAt,
                        zeroPadDigits: zeroPadDigits,
                        writeTotalTracks: writeTotalTracks
                    )
                    statusMessage = Loc.t("已为 \(orderedIds.count) 首曲目自动编号", "Auto-numbered \(orderedIds.count) tracks")
                }
                .buttonStyle(.borderedProminent)
                .disabled(orderedIds.isEmpty)
            }

            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(Array(orderedIds.enumerated()), id: \.offset) { offset, id in
                        if let draft = service.drafts.first(where: { $0.id == id }) {
                            let num = startAt + offset
                            let formatted = zeroPadDigits > 1 ? String(format: "%0\(zeroPadDigits)d", num) : "\(num)"
                            let preview = writeTotalTracks ? "\(formatted)/\(orderedIds.count)" : formatted
                            HStack {
                                Text(draft.title)
                                    .font(.system(size: 12))
                                    .lineLimit(1)
                                Spacer()
                                Text(draft.trackNumber.isEmpty ? "-" : draft.trackNumber)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.secondary)
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                                Text(preview)
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(Color(red: 0.30, green: 0.80, blue: 1.0))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(isLight ? 0.45 : 0.04))
                            .cornerRadius(6)
                        }
                    }
                }
            }
        }
    }
}

private struct BatchFindReplacePanel: View {
    @ObservedObject var service: LocalTagMetadataService
    let targetIds: Set<String>
    let isLight: Bool
    @Binding var statusMessage: String

    @State private var selectedField: TagFieldKey? = nil
    @State private var findText: String = ""
    @State private var replaceText: String = ""
    @State private var caseSensitive: Bool = false
    @State private var useRegex: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(Loc.t("目标字段:", "Target Field:"))
                    .font(.system(size: 12, weight: .semibold))
                Picker("", selection: $selectedField) {
                    Text(Loc.t("全部文本字段", "All Text Fields")).tag(TagFieldKey?.none)
                    ForEach(TagFieldKey.allCases) { f in
                        Text(f.displayName).tag(TagFieldKey?.some(f))
                    }
                }
                .labelsHidden()
                .frame(width: 180)
                Spacer()
            }

            HStack(spacing: 10) {
                TextField(Loc.t("查找内容", "Find..."), text: $findText)
                    .textFieldStyle(.roundedBorder)
                TextField(Loc.t("替换为", "Replace with..."), text: $replaceText)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 16) {
                Toggle(Loc.t("区分大小写", "Case Sensitive"), isOn: $caseSensitive)
                    .toggleStyle(.checkbox)
                Toggle(Loc.t("正则表达式", "Regex"), isOn: $useRegex)
                    .toggleStyle(.checkbox)
                Spacer()
                Button(Loc.t("执行查找替换 (\(targetIds.count) 首)", "Run Find & Replace")) {
                    let rule = WorkbenchActionRule(
                        kind: .findReplace,
                        field: selectedField,
                        findText: findText,
                        replaceText: replaceText,
                        caseSensitive: caseSensitive,
                        useRegex: useRegex
                    )
                    service.applyActionRule(rule, to: targetIds)
                    statusMessage = Loc.t("已对 \(targetIds.count) 首曲目执行查找替换", "Applied find & replace to \(targetIds.count) tracks")
                }
                .buttonStyle(.borderedProminent)
                .disabled(findText.isEmpty || targetIds.isEmpty)
            }

            Divider()

            Text(Loc.t("一键快捷清洗（大小写 / 去空格 / 简繁转换）", "Quick Cleanup & Case Transforms"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)

            HStack(spacing: 8) {
                ForEach(TagCaseMode.allCases) { mode in
                    Button(mode.displayName) {
                        service.applyActionRule(WorkbenchActionRule(kind: .caseTransform, field: selectedField, caseMode: mode), to: targetIds)
                        statusMessage = Loc.t("已应用：\(mode.displayName)", "Applied: \(mode.displayName)")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 8) {
                Button(Loc.t("去除多余空格 (Trim)", "Trim Whitespace")) {
                    service.applyActionRule(WorkbenchActionRule(kind: .trimWhitespace, field: selectedField), to: targetIds)
                    statusMessage = Loc.t("已清理首尾与连续空白", "Trimmed whitespace")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(Loc.t("转为简体中文", "To Simplified Chinese")) {
                    service.applyActionRule(WorkbenchActionRule(kind: .convertChinese, field: selectedField, toTraditional: false), to: targetIds)
                    statusMessage = Loc.t("已转换为简体中文", "Converted to Simplified Chinese")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(Loc.t("转为繁体中文", "To Traditional Chinese")) {
                    service.applyActionRule(WorkbenchActionRule(kind: .convertChinese, field: selectedField, toTraditional: true), to: targetIds)
                    statusMessage = Loc.t("已转换为繁体中文", "Converted to Traditional Chinese")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Spacer()
        }
    }
}

private struct BatchActionGroupsPanel: View {
    @ObservedObject var service: LocalTagMetadataService
    let targetIds: Set<String>
    let isLight: Bool
    @Binding var statusMessage: String

    @State private var groupName: String = Loc.t("标准整理动作组", "Standard Cleanup Group")
    @State private var rules: [WorkbenchActionRule] = [
        WorkbenchActionRule(kind: .trimWhitespace, field: nil),
        WorkbenchActionRule(kind: .caseTransform, field: .title, caseMode: .titleCase)
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            // Left: Builder
            VStack(alignment: .leading, spacing: 10) {
                Text(Loc.t("新建 / 编辑动作组", "Build Action Group"))
                    .font(.system(size: 13, weight: .bold))

                HStack {
                    TextField(Loc.t("动作组名称", "Group Name"), text: $groupName)
                        .textFieldStyle(.roundedBorder)
                    Button(Loc.t("保存动作组", "Save Group")) {
                        let grp = WorkbenchActionGroup(name: groupName.isEmpty ? "Untitled" : groupName, rules: rules)
                        service.saveActionGroup(grp)
                        statusMessage = Loc.t("已保存动作组：\(grp.name)", "Saved action group: \(grp.name)")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(rules.isEmpty)
                }

                HStack(spacing: 6) {
                    Button(Loc.t("+ 去空格", "+ Trim")) {
                        rules.append(WorkbenchActionRule(kind: .trimWhitespace))
                    }
                    Button(Loc.t("+ 词首大写", "+ Title Case")) {
                        rules.append(WorkbenchActionRule(kind: .caseTransform, caseMode: .titleCase))
                    }
                    Button(Loc.t("+ 简繁转换", "+ Chinese")) {
                        rules.append(WorkbenchActionRule(kind: .convertChinese, toTraditional: false))
                    }
                    Button(Loc.t("+ 查找替换", "+ Replace")) {
                        rules.append(WorkbenchActionRule(kind: .findReplace, findText: "_", replaceText: " "))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(rules.indices, id: \.self) { idx in
                            HStack {
                                Text("\(idx + 1). \(describeRule(rules[idx]))")
                                    .font(.system(size: 11.5))
                                Spacer()
                                Button {
                                    rules.remove(at: idx)
                                } label: {
                                    Image(systemName: "trash").foregroundColor(.red)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(8)
                            .background(Color.white.opacity(isLight ? 0.5 : 0.04))
                            .cornerRadius(6)
                        }
                    }
                }

                Button(Loc.t("立即应用当前规则到选中曲目 (\(targetIds.count))", "Run Rules on Selected (\(targetIds.count))")) {
                    let grp = WorkbenchActionGroup(name: groupName, rules: rules)
                    service.applyActionGroup(grp, to: targetIds)
                    statusMessage = Loc.t("已执行动作组：\(rules.count) 条规则", "Applied \(rules.count) rules")
                }
                .buttonStyle(.bordered)
                .disabled(rules.isEmpty || targetIds.isEmpty)
            }
            .frame(maxWidth: .infinity)

            Divider()

            // Right: Saved Groups
            VStack(alignment: .leading, spacing: 10) {
                Text(Loc.t("已保存动作组 (\(service.savedActionGroups.count))", "Saved Groups (\(service.savedActionGroups.count))"))
                    .font(.system(size: 13, weight: .bold))

                if service.savedActionGroups.isEmpty {
                    Text(Loc.t("暂无保存的动作组", "No saved action groups"))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(service.savedActionGroups) { grp in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(grp.name).font(.system(size: 12, weight: .semibold))
                                        Text(Loc.t("\(grp.rules.count) 条规则", "\(grp.rules.count) rules"))
                                            .font(.system(size: 10.5))
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Button(Loc.t("应用", "Apply")) {
                                        service.applyActionGroup(grp, to: targetIds)
                                        statusMessage = Loc.t("已应用动作组「\(grp.name)」", "Applied group '\(grp.name)'")
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.mini)
                                    .disabled(targetIds.isEmpty)

                                    Button {
                                        service.deleteActionGroup(id: grp.id)
                                    } label: {
                                        Image(systemName: "trash").font(.system(size: 11))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                                .padding(8)
                                .background(Color.white.opacity(isLight ? 0.5 : 0.04))
                                .cornerRadius(6)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func describeRule(_ rule: WorkbenchActionRule) -> String {
        let fieldLabel = rule.field?.displayName ?? Loc.t("全部字段", "All Fields")
        switch rule.kind {
        case .trimWhitespace: return "[\(fieldLabel)] " + Loc.t("去除多余空格", "Trim Whitespace")
        case .caseTransform: return "[\(fieldLabel)] \(rule.caseMode.displayName)"
        case .convertChinese: return "[\(fieldLabel)] " + (rule.toTraditional ? Loc.t("转繁体", "To Traditional") : Loc.t("转简体", "To Simplified"))
        case .findReplace: return "[\(fieldLabel)] '\(rule.findText)' → '\(rule.replaceText)'"
        case .setValue: return "[\(fieldLabel)] = '\(rule.fixedValue)'"
        }
    }
}

private struct BatchConsistencyPanel: View {
    @ObservedObject var service: LocalTagMetadataService
    let isLight: Bool
    let onSelectTracks: ([String]) -> Void
    @Binding var statusMessage: String

    private var issues: [AlbumConsistencyIssue] {
        service.checkAlbumConsistency()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(Loc.t("检测到 \(issues.count) 项专辑一致性问题", "Found \(issues.count) album consistency issues"))
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
            }

            if issues.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.green)
                    Text(Loc.t("所有专辑标签均保持一致，未发现冲突！", "All albums are consistent!"))
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(issues) { issue in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(issue.albumName)
                                        .font(.system(size: 12.5, weight: .bold))
                                    Text(issue.description)
                                        .font(.system(size: 11.5))
                                        .foregroundColor(.orange)
                                }
                                Spacer()

                                Button(Loc.t("选中曲目", "Select")) {
                                    onSelectTracks(issue.affectedTrackIds)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button(Loc.t("一键统一", "Unify")) {
                                    unifyIssue(issue)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            .padding(10)
                            .background(Color.white.opacity(isLight ? 0.5 : 0.04))
                            .cornerRadius(8)
                        }
                    }
                }
            }
        }
    }

    private func unifyIssue(_ issue: AlbumConsistencyIssue) {
        let ids = Set(issue.affectedTrackIds)
        let affected = service.drafts.filter { ids.contains($0.id) }

        func mostCommonValue(_ values: [String]) -> String? {
            let clean = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard !clean.isEmpty else { return nil }
            var freq = [String: Int]()
            for v in clean { freq[v, default: 0] += 1 }
            return freq.max { $0.value < $1.value }?.key
        }

        switch issue.kind {
        case .albumArtistMismatch:
            if let val = mostCommonValue(affected.map(\.albumArtist)) {
                service.batchSetField(trackIds: ids, field: .albumArtist, value: val)
                statusMessage = Loc.t("已统一《\(issue.albumName)》专辑艺术家为 \(val)", "Unified album artist to \(val)")
            }
        case .yearMismatch:
            if let val = mostCommonValue(affected.map(\.year)) {
                service.batchSetField(trackIds: ids, field: .year, value: val)
                statusMessage = Loc.t("已统一《\(issue.albumName)》年份为 \(val)", "Unified year to \(val)")
            }
        case .genreMismatch:
            if let val = mostCommonValue(affected.map(\.genre)) {
                service.batchSetField(trackIds: ids, field: .genre, value: val)
                statusMessage = Loc.t("已统一《\(issue.albumName)》流派为 \(val)", "Unified genre to \(val)")
            }
        case .totalTracksMismatch:
            service.batchSetField(trackIds: ids, field: .totalTracks, value: "\(affected.count)")
            statusMessage = Loc.t("已统一《\(issue.albumName)》总曲数为 \(affected.count)", "Unified total tracks to \(affected.count)")
        case .duplicateTrackNumber, .missingTrackNumber:
            let albumTracks = service.drafts.filter { $0.album == issue.albumName }.map(\.id)
            service.autoNumberTracks(trackIds: albumTracks, startAt: 1, zeroPadDigits: 2, writeTotalTracks: true)
            statusMessage = Loc.t("已为《\(issue.albumName)》重新自动编号", "Re-numbered tracks in \(issue.albumName)")
        }
    }
}

private struct BatchCsvImportPanel: View {
    @ObservedObject var service: LocalTagMetadataService
    let isLight: Bool
    @Binding var statusMessage: String

    @State private var csvContent: String = "filename,title,artist,album,year,genre,track\n"

    private var parsedRows: [[String: String]] {
        LocalTagMetadataService.parseDelimitedMetadata(content: csvContent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(Loc.t("支持通过 filename / filepath / title 列匹配本地曲目并写入标签。", "Match local tracks by filename, filepath, or title column."))
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                Spacer()
                Button(Loc.t("打开 CSV / TSV 文件", "Open CSV / TSV")) {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText]
                    if panel.runModal() == .OK, let url = panel.url,
                       let data = try? Data(contentsOf: url),
                       let str = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) {
                        csvContent = str
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(Loc.t("应用匹配行 (\(parsedRows.count))", "Apply (\(parsedRows.count) rows)")) {
                    let count = service.applyCsvRows(parsedRows)
                    statusMessage = Loc.t("CSV/TSV 导入成功：匹配并更新 \(count) 首曲目", "Imported CSV/TSV: updated \(count) tracks")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(parsedRows.isEmpty)
            }

            TextEditor(text: $csvContent)
                .font(.system(size: 11.5, design: .monospaced))
                .padding(6)
                .background(Color.black.opacity(isLight ? 0.04 : 0.25))
                .cornerRadius(8)
        }
    }
}
