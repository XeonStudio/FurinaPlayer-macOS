import SwiftUI
import AppKit

enum LibraryFilterMode: String, CaseIterable, Identifiable {
    case all = "全部"
    case lossless = "无损"
    case hiRes = "Hi-Res"
    case favorites = "我喜欢"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .all: return Loc.t("全部", "All")
        case .lossless: return Loc.t("无损", "Lossless")
        case .hiRes: return "Hi-Res"
        case .favorites: return Loc.t("我喜欢", "Favorites")
        }
    }
}

enum LibrarySortKey: String, CaseIterable, Identifiable {
    case title = "标题"
    case artist = "艺术家"
    case album = "专辑"
    case duration = "时长"
    case sampleRate = "采样率"
    case playCount = "播放次数"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .title: return Loc.t("标题", "Title")
        case .artist: return Loc.t("艺术家", "Artist")
        case .album: return Loc.t("专辑", "Album")
        case .duration: return Loc.t("时长", "Duration")
        case .sampleRate: return Loc.t("采样率", "Sample Rate")
        case .playCount: return Loc.t("播放次数", "Play Count")
        }
    }
}

struct LibraryBrowseView: View {
    @ObservedObject var vm: PlayerViewModel
    let onOpenFolder: () -> Void
    @State private var filterMode: LibraryFilterMode = .all
    @State private var sortKey: LibrarySortKey = .title
    @State private var sortAscending: Bool = true

    private var displayedTracks: [TrackItem] {
        let filtered = vm.filteredTracks.filter { track in
            switch filterMode {
            case .all: return true
            case .lossless: return ["FLAC", "WAV", "AIFF", "AIF", "ALAC"].contains(track.format)
            case .hiRes: return track.sampleRate > 48000
            case .favorites: return track.isFavorite
            }
        }
        return filtered.sorted { a, b in
            let asc: Bool
            switch sortKey {
            case .title: asc = a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            case .artist: asc = a.artist.localizedCaseInsensitiveCompare(b.artist) == .orderedAscending
            case .album: asc = a.album.localizedCaseInsensitiveCompare(b.album) == .orderedAscending
            case .duration: asc = a.durationSeconds < b.durationSeconds
            case .sampleRate: asc = a.sampleRate < b.sampleRate
            case .playCount: asc = a.playCount < b.playCount
            }
            return sortAscending ? asc : !asc
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header + Filters + Sort + Search
            HStack(spacing: 10) {
                Text(Loc.t("歌曲", "Songs"))
                    .font(.system(size: 20, weight: .bold))
                    .fixedSize(horizontal: true, vertical: false)

                Picker("", selection: $filterMode) {
                    ForEach(LibraryFilterMode.allCases) { mode in
                        Text(mode.localizedTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 276)

                Picker("", selection: $sortKey) {
                    ForEach(LibrarySortKey.allCases) { k in
                        Text(k.localizedTitle).tag(k)
                    }
                }
                .frame(width: 124)

                Button {
                    sortAscending.toggle()
                } label: {
                    Image(systemName: sortAscending ? "arrow.up" : "arrow.down")
                        .font(.system(size: 11))
                        .padding(6)
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help(sortAscending ? Loc.t("升序排列", "Sort Ascending") : Loc.t("降序排列", "Sort Descending"))

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField(Loc.t("搜索歌名、歌手、专辑...", "Search title, artist, album..."), text: $vm.searchQuery)
                        .textFieldStyle(.plain)
                        .frame(width: 170)
                    if !vm.searchQuery.isEmpty {
                        Button {
                            vm.searchQuery = ""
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

                Picker("", selection: $vm.searchMatchMode) {
                    ForEach(SearchMatchMode.allCases) { mode in
                        Text(mode.localizedTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 136)

                if !vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(Loc.t("匹配 \(displayedTracks.count) 首", "\(displayedTracks.count) found"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(Color(red: 0.35, green: 0.80, blue: 1.0))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.16))
                        .cornerRadius(6)
                }

                Button(action: onOpenFolder) {
                    Label(Loc.t("添加目录", "Add Folder"), systemImage: "folder.badge.plus")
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
            .padding(.top, 16)
            .padding(.bottom, 12)

            Divider().background(Color.white.opacity(0.08))

            // Table Header
            HStack(spacing: 12) {
                Text("#").frame(width: 28, alignment: .trailing)
                Text(Loc.t("标题 / 艺术家", "Title / Artist")).frame(maxWidth: .infinity, alignment: .leading)
                Text(Loc.t("专辑", "Album")).frame(width: 160, alignment: .leading)
                Text(Loc.t("音质", "Format")).frame(width: 90, alignment: .leading)
                Text("").frame(width: 24)
                Text(Loc.t("时长", "Time")).frame(width: 48, alignment: .trailing)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundColor(.secondary)
            .padding(.horizontal, 36)
            .padding(.vertical, 7)

            Divider().background(Color.white.opacity(0.05))

            if displayedTracks.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 36))
                        .foregroundColor(.secondary)
                    Text(Loc.t("未找到匹配的曲目", "No tracks found"))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(displayedTracks.enumerated()), id: \.element.id) { index, track in
                            let isCurrent = vm.currentTrack?.id == track.id
                            HStack(spacing: 12) {
                                Button {
                                    vm.playTrack(track)
                                } label: {
                                    HStack(spacing: 12) {
                                        Text("\(index + 1)")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(isCurrent ? Color(red: 0.35, green: 0.8, blue: 1.0) : .secondary)
                                            .frame(width: 28, alignment: .trailing)

                                        CoverTileView(track: track, artwork: vm.artworkCache[track.id], size: 36)
                                            .onAppear { vm.preloadArtwork(for: track) }

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.title)
                                                .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                                                .foregroundColor(isCurrent ? (vm.isLightAppearance ? .accentColor : Color(red: 0.35, green: 0.82, blue: 1.0)) : .primary)
                                                .lineLimit(1)
                                            Text(track.artist)
                                                .font(.system(size: 11))
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                        Text(track.album)
                                            .font(.system(size: 12))
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                            .frame(width: 160, alignment: .leading)

                                        Text("\(track.format) • \(track.sampleRate / 1000)k")
                                            .font(.system(size: 10, design: .monospaced))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.white.opacity(0.08))
                                            .cornerRadius(4)
                                            .frame(width: 90, alignment: .leading)
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    vm.toggleFavorite(track: track)
                                } label: {
                                    Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                                        .font(.system(size: 12))
                                        .foregroundColor(track.isFavorite ? .pink : .secondary)
                                }
                                .buttonStyle(.plain)
                                .frame(width: 24)

                                Text(formatDuration(track.durationSeconds))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .frame(width: 48, alignment: .trailing)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(isCurrent ? Color.white.opacity(0.09) : Color.clear)
                            .cornerRadius(8)
                            .contextMenu {
                                Button(Loc.t("立即播放", "Play")) { vm.playTrack(track) }
                                Button(Loc.t("加入播放队列", "Add to Queue")) {
                                    if !vm.playbackQueue.contains(track) { vm.playbackQueue.append(track) }
                                }
                                Button(track.isFavorite ? Loc.t("取消喜欢", "Remove from Favorites") : Loc.t("我喜欢", "Add to Favorites")) {
                                    vm.toggleFavorite(track: track)
                                }
                                Divider()
                                Button(Loc.t("在波形编辑器中打开", "Open in Audio Editor")) {
                                    vm.currentTrack = track
                                    vm.selectedTab = .editor
                                }
                                Button(Loc.t("在 Finder 中显示", "Show in Finder")) {
                                    NSWorkspace.shared.activateFileViewerSelecting([track.fileURL])
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                }
                .transparentScrollBackground()
            }
        }
    }

    private func formatDuration(_ sec: Double) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
