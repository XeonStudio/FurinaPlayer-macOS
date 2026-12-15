import SwiftUI
import AppKit

struct AlbumsView: View {
    @ObservedObject var vm: PlayerViewModel

    private var albumGroups: [(album: String, artist: String, tracks: [TrackItem], matchedTracks: [TrackItem])] {
        let q = vm.albumSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let grouped = Dictionary(grouping: vm.tracks, by: { $0.album })
        let sorted = grouped.map { (key, list) in
            let sortedTracks = list.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            let matched = q.isEmpty
                ? sortedTracks
                : sortedTracks.filter { PlayerViewModel.matchesTrackSearch($0, query: q, mode: vm.albumSearchMatchMode) }
            return (album: key, artist: sortedTracks.first?.artist ?? "Unknown", tracks: sortedTracks, matchedTracks: matched)
        }
        let filtered: [(album: String, artist: String, tracks: [TrackItem], matchedTracks: [TrackItem])]
        if q.isEmpty {
            filtered = sorted
        } else {
            filtered = sorted.filter { !$0.matchedTracks.isEmpty }
        }
        return filtered.sorted { $0.album.localizedCaseInsensitiveCompare($1.album) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("专辑", "Albums"))
                        .font(.system(size: 20, weight: .bold))
                    Text(
                        vm.albumSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? Loc.t("\(albumGroups.count) 张专辑", "\(albumGroups.count) albums")
                            : Loc.t("匹配 \(albumGroups.count) 张专辑", "\(albumGroups.count) albums matched")
                    )
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField(Loc.t("搜索专辑名、歌手或歌名...", "Search albums, artists, or songs..."), text: $vm.albumSearchQuery)
                        .textFieldStyle(.plain)
                        .frame(width: 210)
                    if !vm.albumSearchQuery.isEmpty {
                        Button {
                            vm.albumSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.07))
                .cornerRadius(8)

                Picker("", selection: $vm.albumSearchMatchMode) {
                    ForEach(SearchMatchMode.allCases) { mode in
                        Text(mode.localizedTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Divider().background(Color.white.opacity(0.08))

            ScrollView {
                if albumGroups.isEmpty {
                    emptyPlaceholder(
                        icon: "opticaldisc",
                        text: vm.albumSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? Loc.t("暂无专辑，请先扫描曲库目录", "No albums yet")
                            : Loc.t("未找到匹配的专辑或歌手/歌曲", "No matching albums found")
                    )
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 16)], spacing: 18) {
                        ForEach(albumGroups, id: \.album) { group in
                            let playTarget = group.matchedTracks.first ?? group.tracks.first
                            Button {
                                if let first = playTarget {
                                    vm.playbackQueue = group.tracks
                                    vm.playTrack(first)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    CoverTileView(track: group.tracks.first, artwork: group.tracks.first.flatMap { vm.artworkCache[$0.id] }, size: 152)
                                        .onAppear {
                                            if let rep = group.tracks.first { vm.preloadArtwork(for: rep) }
                                        }
                                    Text(group.album)
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                    Text("\(group.artist) • \(group.tracks.count) " + Loc.t("首", "tracks"))
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                    if !vm.albumSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                       let hit = group.matchedTracks.first {
                                        Text(Loc.t("命中：\(hit.title)", "Match: \(hit.title)"))
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundColor(Color(red: 0.35, green: 0.80, blue: 1.0))
                                            .lineLimit(1)
                                    }
                                }
                                .padding(10)
                                .background(Color.white.opacity(0.05))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(24)
                }
            }
            .transparentScrollBackground()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ArtistsView: View {
    @ObservedObject var vm: PlayerViewModel

    var body: some View {
        VStack(spacing: 0) {
            pageHeader(title: Loc.t("艺术家", "Artists"), subtitle: Loc.t("\(vm.artistRankings.count) 位艺人", "\(vm.artistRankings.count) artists"))
            Divider().background(Color.white.opacity(0.08))

            ScrollView {
                if vm.artistRankings.isEmpty {
                    emptyPlaceholder(icon: "person.2", text: Loc.t("暂无艺术家数据", "No artists yet"))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                        ForEach(vm.artistRankings) { item in
                            Button {
                                vm.searchQuery = item.artist
                                vm.selectedTab = .library
                            } label: {
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(Color(red: 0.20, green: 0.56, blue: 0.98).opacity(0.24))
                                        .frame(width: 44, height: 44)
                                        .overlay(Image(systemName: "person.fill").foregroundColor(Color(red: 0.4, green: 0.8, blue: 1.0)))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.artist)
                                            .font(.system(size: 13, weight: .semibold))
                                            .lineLimit(1)
                                        Text("\(item.trackCount) " + Loc.t("首曲目", "tracks") + " • \(item.playCount) " + Loc.t("次播放", "plays"))
                                            .font(.system(size: 11))
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(12)
                                .background(Color.white.opacity(0.05))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(24)
                }
            }
            .transparentScrollBackground()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FoldersView: View {
    @ObservedObject var vm: PlayerViewModel
    let onOpenFolder: () -> Void
    @State private var folderViewMode = 0 // 0 = 文件夹墙, 1 = 目录树
    @State private var folderQuery = ""

    private var filteredFolders: [String] {
        vm.settings.libraryFolders.filter {
            folderQuery.isEmpty || $0.localizedCaseInsensitiveContains(folderQuery)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(Loc.t("文件夹", "Folders"))
                    .font(.system(size: 20, weight: .bold))
                    .fixedSize(horizontal: true, vertical: false)

                Picker("", selection: $folderViewMode) {
                    Text(Loc.t("文件夹墙", "Grid")).tag(0)
                    Text(Loc.t("目录树", "List")).tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField(Loc.t("查找文件夹...", "Filter folders..."), text: $folderQuery)
                        .textFieldStyle(.plain)
                        .frame(width: 160)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.07))
                .cornerRadius(8)

                Button(action: onOpenFolder) {
                    Label(Loc.t("添加文件夹", "Add Folder"), systemImage: "folder.badge.plus")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.1))
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Divider().background(Color.white.opacity(0.08))

            ScrollView {
                if filteredFolders.isEmpty {
                    emptyPlaceholder(icon: "folder", text: Loc.t("尚未添加曲库文件夹", "No library folders added yet"))
                } else if folderViewMode == 0 {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                        ForEach(filteredFolders, id: \.self) { path in
                            let folderName = (path as NSString).lastPathComponent
                            let count = vm.tracks.filter { $0.filePath.hasPrefix(path) }.count
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 26))
                                        .foregroundColor(Color(red: 0.35, green: 0.78, blue: 1.0))
                                    Spacer()
                                    Text("\(count) " + Loc.t("首", "tracks"))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color.white.opacity(0.08)).cornerRadius(4)
                                }
                                Text(folderName).font(.system(size: 13.5, weight: .bold)).lineLimit(1)
                                Text(path).font(.system(size: 10.5)).foregroundColor(.secondary).lineLimit(1)
                                HStack(spacing: 8) {
                                    Button(Loc.t("查看歌曲", "Songs")) {
                                        vm.selectedTab = .library
                                    }.buttonStyle(.bordered).controlSize(.mini)
                                    Button(Loc.t("扫描", "Scan")) {
                                        vm.importFolders([URL(fileURLWithPath: path)])
                                    }.buttonStyle(.bordered).controlSize(.mini)
                                    Button("Finder") {
                                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
                                    }.buttonStyle(.bordered).controlSize(.mini)
                                }
                            }
                            .padding(14)
                            .background(Color.white.opacity(0.05))
                            .cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
                        }
                    }
                    .padding(24)
                } else {
                    VStack(spacing: 8) {
                        ForEach(filteredFolders, id: \.self) { path in
                            let count = vm.tracks.filter { $0.filePath.hasPrefix(path) }.count
                            HStack(spacing: 12) {
                                Image(systemName: "folder.fill")
                                    .foregroundColor(Color(red: 0.35, green: 0.78, blue: 1.0))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text((path as NSString).lastPathComponent).font(.system(size: 13, weight: .semibold))
                                    Text(path).font(.system(size: 11)).foregroundColor(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text("\(count) " + Loc.t("首歌曲", "tracks"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.secondary)
                                Button(Loc.t("重新扫描", "Rescan")) {
                                    vm.importFolders([URL(fileURLWithPath: path)])
                                }
                                .buttonStyle(.bordered).controlSize(.small)
                                Button(Loc.t("在 Finder 打开", "Show in Finder")) {
                                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
                                }
                                .buttonStyle(.bordered).controlSize(.small)
                            }
                            .padding(12)
                            .background(Color.white.opacity(0.05))
                            .cornerRadius(10)
                        }
                    }
                    .padding(24)
                }
            }
            .transparentScrollBackground()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct QueuePageView: View {
    @ObservedObject var vm: PlayerViewModel
    @State private var queueQuery = ""
    @State private var seamlessMode = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(Loc.t("播放队列", "Playback Queue"))
                    .font(.system(size: 20, weight: .bold))
                    .fixedSize(horizontal: true, vertical: false)

                Button {
                    vm.cyclePlaybackMode()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: vm.playbackMode.sfSymbol)
                            .font(.system(size: 11, weight: .semibold))
                        Text(vm.playbackMode.localizedTitle)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(7)
                }
                .buttonStyle(.plain)

                Toggle(Loc.t("同专辑无缝衔接", "Gapless Album"), isOn: $seamlessMode)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField(Loc.t("搜索队列...", "Search queue..."), text: $queueQuery)
                        .textFieldStyle(.plain)
                        .frame(width: 150)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.07))
                .cornerRadius(8)

                Button(Loc.t("清空队列", "Clear")) {
                    vm.playbackQueue.removeAll()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 14)
            Divider().background(Color.white.opacity(0.08))

            ScrollView {
                let items = vm.playbackQueue.enumerated().filter {
                    queueQuery.isEmpty ||
                    $0.element.title.localizedCaseInsensitiveContains(queueQuery) ||
                    $0.element.artist.localizedCaseInsensitiveContains(queueQuery)
                }
                if items.isEmpty {
                    emptyPlaceholder(icon: "list.bullet", text: Loc.t("待播队列为空", "Queue is empty"))
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(items, id: \.element.id) { idx, track in
                            queueRow(idx: idx, track: track)
                        }
                    }
                    .padding(20)
                }
            }
            .transparentScrollBackground()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func queueRow(idx: Int, track: TrackItem) -> some View {
        let current = vm.currentTrack?.id == track.id
        return HStack(spacing: 10) {
            Text("\(idx + 1)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 24, alignment: .trailing)
            CoverTileView(track: track, artwork: vm.artworkCache[track.id], size: 32)
            Button {
                vm.playTrack(track)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(size: 13, weight: current ? .semibold : .regular))
                        .foregroundColor(current ? (vm.isLightAppearance ? .accentColor : Color(red: 0.35, green: 0.8, blue: 1.0)) : .primary)
                    Text("\(track.artist) • \(track.album)")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Text("\(track.format) • \(track.sampleRate / 1000)k")
                .font(.system(size: 10, design: .monospaced))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(vm.isLightAppearance ? Color.black.opacity(0.06) : Color.white.opacity(0.08)).cornerRadius(4)

            Button("↑") {
                if idx > 0 { vm.playbackQueue.swapAt(idx, idx - 1) }
            }
            .buttonStyle(.bordered).controlSize(.mini).disabled(idx == 0)
            .help(Loc.t("上移", "Move Up"))

            Button("↓") {
                if idx + 1 < vm.playbackQueue.count { vm.playbackQueue.swapAt(idx, idx + 1) }
            }
            .buttonStyle(.bordered).controlSize(.mini).disabled(idx + 1 >= vm.playbackQueue.count)
            .help(Loc.t("下移", "Move Down"))

            Button {
                vm.playbackQueue.removeAll { $0.id == track.id }
            } label: {
                Image(systemName: "xmark").foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(current ? Color.white.opacity(0.09) : Color.white.opacity(0.03))
        .cornerRadius(8)
    }
}

struct HistoryView: View {
    @ObservedObject var vm: PlayerViewModel

    private var totalMinutes: Int {
        Int(vm.playHistory.reduce(0.0) { $0 + $1.durationSeconds } / 60.0)
    }

    var body: some View {
        VStack(spacing: 0) {
            pageHeader(title: Loc.t("播放统计与历史", "Listening Dashboard & History"), subtitle: "\(vm.playHistory.count) " + Loc.t("条记录", "entries"))
            Divider().background(Color.white.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // ECHO-style 4-card History Dashboard
                    HStack(spacing: 12) {
                        historyStatCard(title: Loc.t("统计播放", "Total Plays"), value: "\(vm.playHistory.count)", icon: "play.circle")
                        historyStatCard(title: Loc.t("累计时长", "Total Time"), value: Loc.t("\(totalMinutes) 分钟", "\(totalMinutes) min"), icon: "clock")
                        historyStatCard(title: Loc.t("最常听艺人", "Top Artist"), value: vm.artistRankings.first?.artist ?? "—", icon: "person.wave.2")
                        historyStatCard(title: Loc.t("本周回声", "Weekly Plays"), value: Loc.t("\(vm.weeklyEcho.trackPlaysCount) 首", "\(vm.weeklyEcho.trackPlaysCount) tracks"), icon: "waveform")
                    }

                    if vm.playHistory.isEmpty {
                        emptyPlaceholder(icon: "clock", text: Loc.t("暂无播放历史记录，播放本地歌曲后将生成统计仪表盘", "No playback history yet"))
                    } else {
                        Text(Loc.t("最近播放记录", "Recent Plays"))
                            .font(.system(size: 14, weight: .bold))
                        LazyVStack(spacing: 6) {
                            ForEach(vm.playHistory) { entry in
                                Button {
                                    if let match = vm.tracks.first(where: { $0.id == entry.trackId }) {
                                        vm.playTrack(match)
                                    }
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.title).font(.system(size: 13, weight: .medium))
                                            Text("\(entry.artist) • \(entry.album)")
                                                .font(.system(size: 11)).foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        Text(formatDate(entry.playedAt))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(12)
                                    .background(Color.white.opacity(0.05))
                                    .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(24)
            }
            .transparentScrollBackground()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func historyStatCard(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
                Image(systemName: icon).font(.system(size: 12)).foregroundColor(Color(red: 0.35, green: 0.80, blue: 1.0))
            }
            Text(value).font(.system(size: 18, weight: .bold)).lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.09), lineWidth: 1))
    }

    private func formatDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df.string(from: date)
    }
}

struct FavoritesView: View {
    @ObservedObject var vm: PlayerViewModel

    private var favTracks: [TrackItem] {
        vm.tracks.filter { $0.isFavorite }
    }

    var body: some View {
        VStack(spacing: 0) {
            pageHeader(title: Loc.t("我喜欢", "Favorites"), subtitle: Loc.t("\(favTracks.count) 首收藏曲目", "\(favTracks.count) tracks"))
            Divider().background(Color.white.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // ECHO-style Liked Hero Banner
                    HStack(spacing: 18) {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(LinearGradient(colors: [Color.pink.opacity(0.75), Color.purple.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 96, height: 96)
                            .overlay(Image(systemName: "heart.fill").font(.system(size: 36)).foregroundColor(.white))

                        VStack(alignment: .leading, spacing: 8) {
                            Text(Loc.t("我喜欢的音乐", "Liked Songs"))
                                .font(.system(size: 22, weight: .bold))
                            Text("\(favTracks.count) " + Loc.t("首已收藏曲目", "favorited tracks"))
                                .font(.system(size: 12)).foregroundColor(.secondary)
                            HStack(spacing: 10) {
                                Button(Loc.t("播放全部", "Play All")) {
                                    if let first = favTracks.first {
                                        vm.playbackQueue = favTracks
                                        vm.playTrack(first)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(favTracks.isEmpty)

                                Button(Loc.t("随机播放", "Shuffle")) {
                                    if let first = favTracks.shuffled().first {
                                        vm.playbackQueue = favTracks.shuffled()
                                        vm.playTrack(first)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(favTracks.isEmpty)
                            }
                        }
                        Spacer()
                    }
                    .padding(18)
                    .background(Color.white.opacity(0.05))
                    .cornerRadius(14)

                    if favTracks.isEmpty {
                        emptyPlaceholder(icon: "heart", text: Loc.t("暂无收藏曲目，可在底部播控条或曲目右键点亮红心", "No favorites yet"))
                    } else {
                        LazyVStack(spacing: 6) {
                            ForEach(favTracks) { track in
                                HStack {
                                    Button {
                                        vm.playTrack(track)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.title).font(.system(size: 13, weight: .medium))
                                            Text("\(track.artist) • \(track.album)")
                                                .font(.system(size: 11)).foregroundColor(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        vm.toggleFavorite(track: track)
                                    } label: {
                                        Image(systemName: "heart.fill").foregroundColor(.pink)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(12)
                                .background(Color.white.opacity(0.05))
                                .cornerRadius(8)
                            }
                        }
                    }
                }
                .padding(24)
            }
            .transparentScrollBackground()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct CoverTileView: View {
    let track: TrackItem?
    let artwork: NSImage?
    var size: CGFloat = 132

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.14, green: 0.25, blue: 0.48).opacity(0.65), Color(red: 0.10, green: 0.12, blue: 0.24).opacity(0.75)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if let img = artwork {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.28))
                    .foregroundColor(.white.opacity(0.45))
            }
        }
        .frame(width: size, height: size)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 10, x: 0, y: 6)
    }
}

private func pageHeader(title: String, subtitle: String) -> some View {
    HStack {
        Text(title)
            .font(.system(size: 20, weight: .bold))
            .fixedSize(horizontal: true, vertical: false)
        Spacer()
        Text(subtitle)
            .font(.system(size: 11, design: .monospaced))
            .foregroundColor(.secondary)
    }
    .padding(.horizontal, 24)
    .padding(.top, 18)
    .padding(.bottom, 14)
}

private func emptyPlaceholder(icon: String, text: String) -> some View {
    VStack(spacing: 12) {
        Image(systemName: icon)
            .font(.system(size: 36))
            .foregroundColor(.secondary)
        Text(text)
            .font(.system(size: 13))
            .foregroundColor(.secondary)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 60)
}
