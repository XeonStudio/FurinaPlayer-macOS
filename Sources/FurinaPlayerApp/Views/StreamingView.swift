import SwiftUI
import AVFoundation
import AppKit

enum StreamingPlatform: String, CaseIterable, Identifiable {
    case netease = "网易云音乐"
    case qqmusic = "QQ 音乐"
    case bilibili = "Bilibili 音频"
    case itunes = "Apple / iTunes"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .netease: return Loc.t("网易云音乐", "NetEase Cloud Music")
        case .qqmusic: return Loc.t("QQ 音乐", "QQ Music")
        case .bilibili: return Loc.t("Bilibili 音频", "Bilibili Audio")
        case .itunes: return "Apple / iTunes"
        }
    }

    var providerKey: String {
        switch self {
        case .netease: return "netease"
        case .qqmusic: return "qqmusic"
        case .bilibili: return "bilibili"
        case .itunes: return "itunes"
        }
    }
}

enum StreamingWorkspaceMode: String, CaseIterable, Identifiable {
    case search = "发现与搜索"
    case myPlaylists = "我的歌单"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .search: return Loc.t("发现与搜索", "Discover & Search")
        case .myPlaylists: return Loc.t("我的歌单", "My Playlists")
        }
    }
}

enum StreamingQualityOption: String, CaseIterable, Identifiable {
    case hires = "Hi-Res"
    case lossless = "无损 FLAC"
    case high = "高音质 320k"
    case standard = "标准"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .hires: return "Hi-Res"
        case .lossless: return Loc.t("无损 FLAC", "Lossless FLAC")
        case .high: return Loc.t("高音质 320k", "High 320k")
        case .standard: return Loc.t("标准", "Standard")
        }
    }

    var neteaseLevel: String {
        switch self {
        case .hires: return "hires"
        case .lossless: return "lossless"
        case .high: return "exhigh"
        case .standard: return "standard"
        }
    }
}

private struct StreamingRemoteImageView: View {
    let urlString: String?
    let provider: String
    let fallbackSymbol: String
    let titleSeed: String
    var cornerRadius: CGFloat = 10
    var isCircular: Bool = false

    @State private var loadedImage: NSImage?

    private var seedGradient: LinearGradient {
        let hash = abs(titleSeed.hashValue)
        let palettes: [(Color, Color)] = [
            (Color(red: 0.14, green: 0.34, blue: 0.62), Color(red: 0.08, green: 0.16, blue: 0.34)),
            (Color(red: 0.22, green: 0.42, blue: 0.68), Color(red: 0.11, green: 0.19, blue: 0.36)),
            (Color(red: 0.16, green: 0.46, blue: 0.58), Color(red: 0.09, green: 0.18, blue: 0.28)),
            (Color(red: 0.28, green: 0.32, blue: 0.64), Color(red: 0.12, green: 0.14, blue: 0.32))
        ]
        let pair = palettes[hash % palettes.count]
        return LinearGradient(colors: [pair.0.opacity(0.85), pair.1.opacity(0.92)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        Group {
            if isCircular {
                imageContent
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
            } else {
                imageContent
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(Color.white.opacity(0.12), lineWidth: 1))
            }
        }
        .task(id: "\(provider)|\(urlString ?? "")") {
            loadedImage = nil
            guard let u = urlString, !u.isEmpty else { return }
            let img = await StreamingAccountClient.shared.loadRemoteImage(from: u, provider: provider)
            if !Task.isCancelled {
                loadedImage = img
            }
        }
    }

    @ViewBuilder
    private var imageContent: some View {
        ZStack {
            if isCircular {
                Circle().fill(seedGradient)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius).fill(seedGradient)
            }

            if let img = loadedImage {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundColor(.white.opacity(0.62))
            }
        }
    }
}

struct StreamingView: View {
    @ObservedObject var vm: PlayerViewModel

    @State private var workspaceMode: StreamingWorkspaceMode = .search
    @State private var selectedPlatform: StreamingPlatform = .netease
    @State private var selectedQuality: StreamingQualityOption = .lossless
    @State private var searchCategory: StreamingSearchCategory = .songs
    @State private var query: String = ""
    @State private var recentSearches: [String] = ["HOYO-MiX", "ChiliChill", "Aimer", "Synthwave"]

    @State private var results: [TrackItem] = []
    @State private var albumResults: [StreamingAlbumItem] = []
    @State private var artistResults: [StreamingArtistItem] = []
    @State private var lastSearchKeyByCategory: [StreamingSearchCategory: String] = [:]

    @State private var selectedAlbumDetail: StreamingAlbumDetail?
    @State private var selectedArtistDetail: StreamingArtistDetail?
    @State private var returnToArtistOnAlbumBack: Bool = false
    @State private var isLoadingDetail: Bool = false

    @State private var selectedPlaylist: StreamingPlaylistSummary?
    @State private var isSearching = false
    @State private var searchGeneration: Int = 0
    @State private var detailGeneration: Int = 0
    @State private var statusBanner: String = ""

    @State private var showAccountSheet = false
    @State private var showPlaylistImportSheet = false
    @State private var playlistUrlInput: String = ""

    // Account login & QR states
    @State private var loginTab: String = "netease" // "netease", "qqmusic", "bilibili"
    @State private var showEmbeddedWebLogin = false
    @State private var qrImage: NSImage?
    @State private var qrStatusText: String = ""
    @State private var qrKey: String = ""
    @State private var qrTimer: Timer?
    @State private var manualCookieInput: String = ""

    private var neteaseConnected: Bool { !vm.settings.neteaseCookie.isEmpty }
    private var qqConnected: Bool { !vm.settings.qqCookie.isEmpty }
    private var bilibiliConnected: Bool { !vm.settings.bilibiliCookie.isEmpty }

    private var activeCookieForSelectedPlatform: String {
        switch selectedPlatform {
        case .netease: return vm.settings.neteaseCookie
        case .qqmusic: return vm.settings.qqCookie
        case .bilibili: return vm.settings.bilibiliCookie
        case .itunes: return ""
        }
    }

    private var currentSearchKey: String {
        "\(selectedPlatform.providerKey)|\(query.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("在线流媒体", "Streaming Music"))
                        .font(.system(size: 20, weight: .bold))
                        .fixedSize(horizontal: true, vertical: false)
                    Text(Loc.t("扫码登录保存凭据 • 歌曲 / 专辑 / 艺术家检索 • 一键导入播放队列", "QR Login & Credentials • Songs, Albums & Artists • One-Click Queue Import"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Picker("", selection: $workspaceMode) {
                    ForEach(StreamingWorkspaceMode.allCases) { m in
                        Text(m.localizedTitle).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)

                Button {
                    showPlaylistImportSheet = true
                } label: {
                    Label(Loc.t("链接导入歌单", "Import URL"), systemImage: "link.badge.plus")
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)

                Button {
                    showAccountSheet = true
                    if !neteaseConnected && qrImage == nil {
                        startQrSession(provider: loginTab)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill((neteaseConnected || qqConnected || bilibiliConnected) ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                        Text((neteaseConnected || qqConnected || bilibiliConnected)
                             ? Loc.t("账号已登录", "Connected")
                             : Loc.t("扫码登录账号", "QR Sign In"))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider().background(Color.white.opacity(0.08))

            HStack(spacing: 0) {
                // Left Platform & Account Rail
                VStack(alignment: .leading, spacing: 14) {
                    Text(Loc.t("流媒体平台", "PLATFORMS"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.secondary)

                    ForEach(StreamingPlatform.allCases) { platform in
                        let selected = selectedPlatform == platform
                        let statusLabel: String = {
                            switch platform {
                            case .netease: return neteaseConnected ? (vm.settings.neteaseNickname.isEmpty ? Loc.t("已登录", "Connected") : vm.settings.neteaseNickname) : Loc.t("未登录 (可扫码)", "Not Signed In (QR)")
                            case .qqmusic: return qqConnected ? (vm.settings.qqNickname.isEmpty ? Loc.t("已登录", "Connected") : vm.settings.qqNickname) : Loc.t("未登录 (可扫码)", "Not Signed In (QR)")
                            case .bilibili: return bilibiliConnected ? (vm.settings.bilibiliNickname.isEmpty ? Loc.t("已登录", "Connected") : vm.settings.bilibiliNickname) : Loc.t("未登录 (可扫码)", "Not Signed In (QR)")
                            case .itunes: return Loc.t("公开检索", "Public Search")
                            }
                        }()
                        let connected = (platform == .netease && neteaseConnected)
                            || (platform == .qqmusic && qqConnected)
                            || (platform == .bilibili && bilibiliConnected)
                            || platform == .itunes

                        Button {
                            guard selectedPlatform != platform else { return }
                            selectedPlatform = platform
                            clearSearchDetailsAndCache()
                            if workspaceMode == .search && !query.trimmingCharacters(in: .whitespaces).isEmpty {
                                performSearch()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: platform == .netease ? "music.quarternote.3" : (platform == .qqmusic ? "waveform.circle" : (platform == .bilibili ? "play.tv" : "applelogo")))
                                    .font(.system(size: 13))
                                    .foregroundColor(selected ? Color(red: 0.35, green: 0.80, blue: 1.0) : .secondary)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(platform.localizedTitle)
                                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                    Text(statusLabel)
                                        .font(.system(size: 9.5))
                                        .foregroundColor(connected ? .green.opacity(0.85) : .secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(9)
                            .background(selected ? Color.white.opacity(0.09) : Color.white.opacity(0.03))
                            .cornerRadius(9)
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(selected ? Color.blue.opacity(0.45) : Color.white.opacity(0.05), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }

                    Divider().background(Color.white.opacity(0.08))

                    Text(Loc.t("音质偏好", "QUALITY"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.secondary)

                    ForEach(StreamingQualityOption.allCases) { q in
                        Button {
                            selectedQuality = q
                            vm.selectedStreamingQuality = q.neteaseLevel
                        } label: {
                            HStack {
                                Text(q.localizedTitle).font(.system(size: 11.5))
                                Spacer()
                                if selectedQuality == q {
                                    Image(systemName: "checkmark").font(.system(size: 10)).foregroundColor(Color(red: 0.35, green: 0.82, blue: 1.0))
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(selectedQuality == q ? Color.white.opacity(0.08) : Color.clear)
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()
                }
                .padding(14)
                .frame(width: 204)
                .background(Color.white.opacity(0.02))

                Divider().background(Color.white.opacity(0.08))

                // Main Content Area
                if workspaceMode == .myPlaylists {
                    userPlaylistsWorkspace
                } else {
                    searchWorkspace
                }
            }
        }
        .sheet(isPresented: $showAccountSheet) {
            accountSheetView
        }
        .sheet(isPresented: $showPlaylistImportSheet) {
            playlistImportSheetView
        }
        .onAppear {
            if (neteaseConnected || qqConnected || bilibiliConnected) && vm.userPlaylists.isEmpty {
                Task { await vm.refreshAllUserPlaylists() }
            }
        }
        .onDisappear {
            stopQrPolling()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("FurinaSnapshotStreamingState"))) { note in
            let mode = (note.object as? String) ?? (note.userInfo?["tab"] as? String) ?? ""
            applySnapshotDemoState(mode)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("FurinaSnapshotStreamingViewState"))) { note in
            let mode = (note.object as? String) ?? (note.userInfo?["tab"] as? String) ?? ""
            applySnapshotDemoState(mode)
        }
    }

    // MARK: - Search Workspace

    private var searchWorkspace: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let albumDetail = selectedAlbumDetail {
                albumDetailView(albumDetail)
            } else if let artistDetail = selectedArtistDetail {
                artistDetailView(artistDetail)
            } else {
                searchHeaderAndResults
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchHeaderAndResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField(Loc.t("搜索歌曲、专辑、艺术家...", "Search songs, albums, artists..."), text: $query)
                        .textFieldStyle(.plain)
                        .onSubmit { performSearch(resetDetail: true) }
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.08))
                .cornerRadius(8)

                Picker("", selection: $searchCategory) {
                    ForEach(StreamingSearchCategory.allCases) { category in
                        Text(category.localizedTitle).tag(category)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
                .onChange(of: searchCategory) { nextCat in
                    selectedAlbumDetail = nil
                    selectedArtistDetail = nil
                    returnToArtistOnAlbumBack = false
                    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty && lastSearchKeyByCategory[nextCat] != currentSearchKey {
                        performSearch(for: nextCat, resetDetail: false)
                    }
                }

                Button(isSearching ? Loc.t("搜索中...", "Searching...") : Loc.t("搜索", "Search")) {
                    performSearch(resetDetail: true)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSearching || query.trimmingCharacters(in: .whitespaces).isEmpty)

                if searchCategory == .songs && !results.isEmpty {
                    Button(Loc.t("全部导入队列", "Queue All")) {
                        vm.importStreamingPlaylistToQueue(results, replaceQueue: false, playFirst: false)
                    }
                    .buttonStyle(.bordered)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text(Loc.t("快捷搜索:", "Quick:")).font(.system(size: 10.5)).foregroundColor(.secondary)
                    ForEach(recentSearches, id: \.self) { term in
                        Button {
                            query = term
                            performSearch(resetDetail: true)
                        } label: {
                            Text(term)
                                .font(.system(size: 11))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.07))
                                .cornerRadius(12)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !statusBanner.isEmpty {
                HStack(spacing: 8) {
                    if isSearching {
                        ProgressView().scaleEffect(0.65).frame(width: 14, height: 14)
                    }
                    Text(statusBanner)
                        .font(.system(size: 11.5))
                        .foregroundColor(Color(red: 0.40, green: 0.85, blue: 1.0))
                }
            }

            Divider().background(Color.white.opacity(0.08))

            switch searchCategory {
            case .songs:
                trackResultsTable(tracks: results)
            case .albums:
                albumGridView(albums: albumResults)
            case .artists:
                artistGridView(artists: artistResults)
            }
        }
    }

    // MARK: - Album Grid & Detail

    @ViewBuilder
    private func albumGridView(albums: [StreamingAlbumItem]) -> some View {
        if albums.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "opticaldisc")
                    .font(.system(size: 34))
                    .foregroundColor(.secondary)
                Text(Loc.t("输入关键词搜索专辑或切换到「歌曲」查看单曲", "Search for albums or switch to Songs"))
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 16)], spacing: 18) {
                    ForEach(albums) { album in
                        albumCard(album) {
                            openAlbum(album, fromArtist: false)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .transparentScrollBackground()
        }
    }

    private func albumCard(_ album: StreamingAlbumItem, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                ZStack(alignment: .bottomTrailing) {
                    StreamingRemoteImageView(
                        urlString: album.coverURLString,
                        provider: album.provider,
                        fallbackSymbol: "opticaldisc",
                        titleSeed: album.title,
                        cornerRadius: 10
                    )
                    .aspectRatio(1, contentMode: .fit)
                    .shadow(color: .black.opacity(0.28), radius: 8, x: 0, y: 4)

                    if album.trackCount > 0 {
                        Text(Loc.t("\(album.trackCount) 首", "\(album.trackCount) tracks"))
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.65))
                            .cornerRadius(6)
                            .padding(6)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(album.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    HStack(spacing: 4) {
                        Text(album.artist)
                            .lineLimit(1)
                        if !album.releaseDate.isEmpty {
                            Text("·")
                            Text(String(album.releaseDate.prefix(4)))
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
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

    @ViewBuilder
    private func albumDetailView(_ detail: StreamingAlbumDetail) -> some View {
        let trackCount = max(detail.tracks.count, detail.album.trackCount)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button {
                    detailGeneration &+= 1
                    isLoadingDetail = false
                    selectedAlbumDetail = nil
                    if returnToArtistOnAlbumBack {
                        returnToArtistOnAlbumBack = false
                    }
                } label: {
                    Label(Loc.t("返回", "Back"), systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.bordered)

                Spacer()

                if isLoadingDetail {
                    HStack(spacing: 6) {
                        ProgressView().scaleEffect(0.65).frame(width: 14, height: 14)
                        Text(Loc.t("正在加载专辑曲目...", "Loading album tracks..."))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                }
            }

            HStack(alignment: .center, spacing: 18) {
                StreamingRemoteImageView(
                    urlString: detail.album.coverURLString,
                    provider: detail.album.provider,
                    fallbackSymbol: "opticaldisc",
                    titleSeed: detail.album.title,
                    cornerRadius: 14
                )
                .frame(width: 124, height: 124)
                .shadow(color: .black.opacity(0.32), radius: 12, x: 0, y: 6)

                VStack(alignment: .leading, spacing: 8) {
                    Text(detail.album.title)
                        .font(.system(size: 20, weight: .bold))
                        .lineLimit(2)

                    Text(Loc.t(
                        "专辑《\(detail.album.title)》共 \(trackCount) 首曲目 · \(detail.album.artist)",
                        "Album \"\(detail.album.title)\" · \(trackCount) tracks · \(detail.album.artist)"
                    ))
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
                    .lineLimit(2)

                    HStack(spacing: 8) {
                        Text(detail.album.provider.uppercased())
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.blue.opacity(0.24))
                            .cornerRadius(5)

                        if !detail.album.releaseDate.isEmpty {
                            Text(detail.album.releaseDate)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        if !detail.album.company.isEmpty {
                            Text("· \(detail.album.company)")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            vm.importStreamingPlaylistToQueue(detail.tracks, replaceQueue: true, playFirst: true)
                        } label: {
                            Label(Loc.t("播放全部", "Play All"), systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(detail.tracks.isEmpty)

                        Button {
                            vm.importStreamingPlaylistToQueue(detail.tracks, replaceQueue: false, playFirst: false)
                        } label: {
                            Label(Loc.t("加入队列", "Add to Queue"), systemImage: "text.badge.plus")
                        }
                        .buttonStyle(.bordered)
                        .disabled(detail.tracks.isEmpty)
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.09), lineWidth: 1))

            Divider().background(Color.white.opacity(0.08))

            trackResultsTable(
                tracks: detail.tracks,
                emptyText: isLoadingDetail
                    ? Loc.t("正在读取专辑曲目列表...", "Fetching album tracks...")
                    : Loc.t("暂无可播放曲目", "No tracks available in this album")
            )
        }
    }

    // MARK: - Artist Grid & Detail

    @ViewBuilder
    private func artistGridView(artists: [StreamingArtistItem]) -> some View {
        if artists.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "person.2")
                    .font(.system(size: 34))
                    .foregroundColor(.secondary)
                Text(Loc.t("输入关键词搜索艺术家或 UP 主", "Search for artists or creators"))
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 184), spacing: 16)], spacing: 16) {
                    ForEach(artists) { artist in
                        Button {
                            openArtist(artist)
                        } label: {
                            VStack(spacing: 10) {
                                StreamingRemoteImageView(
                                    urlString: artist.avatarURLString,
                                    provider: artist.provider,
                                    fallbackSymbol: "person.2",
                                    titleSeed: artist.name,
                                    isCircular: true
                                )
                                .frame(width: 96, height: 96)
                                .shadow(color: .black.opacity(0.26), radius: 8, x: 0, y: 4)

                                VStack(spacing: 4) {
                                    Text(artist.name)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)

                                    Text(artistMetaBadge(artist))
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .padding(.horizontal, 12)
                            .background(Color.white.opacity(0.05))
                            .cornerRadius(14)
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
            .transparentScrollBackground()
        }
    }

    private func artistMetaBadge(_ artist: StreamingArtistItem) -> String {
        if artist.albumCount > 0 && artist.trackCount > 0 {
            return Loc.t("\(artist.albumCount) 张专辑 · \(artist.trackCount) 首歌曲", "\(artist.albumCount) albums · \(artist.trackCount) tracks")
        }
        if artist.trackCount > 0 {
            return Loc.t("\(artist.trackCount) 首作品", "\(artist.trackCount) tracks")
        }
        if artist.albumCount > 0 {
            return Loc.t("\(artist.albumCount) 张专辑", "\(artist.albumCount) albums")
        }
        if !artist.alias.isEmpty {
            return artist.alias
        }
        return artist.provider.uppercased()
    }

    @ViewBuilder
    private func artistDetailView(_ detail: StreamingArtistDetail) -> some View {
        let trackCount = max(detail.hotTracks.count, detail.artist.trackCount)
        let albumCount = max(detail.albums.count, detail.artist.albumCount)

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button {
                    detailGeneration &+= 1
                    isLoadingDetail = false
                    selectedArtistDetail = nil
                    returnToArtistOnAlbumBack = false
                } label: {
                    Label(Loc.t("返回", "Back"), systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.bordered)

                Spacer()

                if isLoadingDetail {
                    HStack(spacing: 6) {
                        ProgressView().scaleEffect(0.65).frame(width: 14, height: 14)
                        Text(Loc.t("正在加载艺人热门歌曲与专辑...", "Loading artist tracks & albums..."))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                }
            }

            HStack(alignment: .center, spacing: 18) {
                StreamingRemoteImageView(
                    urlString: detail.artist.avatarURLString,
                    provider: detail.artist.provider,
                    fallbackSymbol: "person.2",
                    titleSeed: detail.artist.name,
                    isCircular: true
                )
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.32), radius: 12, x: 0, y: 6)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(detail.artist.name)
                            .font(.system(size: 20, weight: .bold))
                            .lineLimit(1)

                        Text(detail.artist.provider.uppercased())
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.blue.opacity(0.24))
                            .cornerRadius(5)
                    }

                    Text(Loc.t(
                        "艺人《\(detail.artist.name)》· \(trackCount) 首歌曲 · \(albumCount) 张专辑",
                        "Artist \"\(detail.artist.name)\" · \(trackCount) tracks · \(albumCount) albums"
                    ))
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)

                    if !detail.briefDesc.isEmpty {
                        Text(detail.briefDesc)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }

                    HStack(spacing: 10) {
                        Button {
                            vm.importStreamingPlaylistToQueue(detail.hotTracks, replaceQueue: true, playFirst: true)
                        } label: {
                            Label(Loc.t("播放热门歌曲", "Play Top Songs"), systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(detail.hotTracks.isEmpty)

                        Button {
                            vm.importStreamingPlaylistToQueue(detail.hotTracks, replaceQueue: false, playFirst: false)
                        } label: {
                            Label(Loc.t("全部加入队列", "Queue All"), systemImage: "text.badge.plus")
                        }
                        .buttonStyle(.bordered)
                        .disabled(detail.hotTracks.isEmpty)
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.09), lineWidth: 1))

            Divider().background(Color.white.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Section 1: Hot Songs
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(Loc.t("热门歌曲", "Top Songs"), systemImage: "music.note.list")
                                .font(.system(size: 14, weight: .bold))
                            Text("\(detail.hotTracks.count)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.white.opacity(0.08))
                                .cornerRadius(5)
                            Spacer()
                        }

                        if detail.hotTracks.isEmpty {
                            Text(isLoadingDetail
                                 ? Loc.t("正在读取热门歌曲...", "Loading top songs...")
                                 : Loc.t("暂无热门歌曲数据", "No top songs available"))
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            LazyVStack(spacing: 4) {
                                ForEach(detail.hotTracks) { item in
                                    trackRow(item: item)
                                }
                            }
                        }
                    }

                    // Section 2: Albums Grid
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(Loc.t("专辑作品", "Albums"), systemImage: "opticaldisc")
                                .font(.system(size: 14, weight: .bold))
                            Text("\(detail.albums.count)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.white.opacity(0.08))
                                .cornerRadius(5)
                            Spacer()
                        }

                        if detail.albums.isEmpty {
                            Text(isLoadingDetail
                                 ? Loc.t("正在读取专辑列表...", "Loading albums...")
                                 : Loc.t("暂无专辑作品", "No albums available"))
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 14)], spacing: 16) {
                                ForEach(detail.albums) { album in
                                    albumCard(album) {
                                        openAlbum(album, fromArtist: true)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .transparentScrollBackground()
        }
    }

    // MARK: - User Playlists Workspace (Auto Loaded on Login)

    private var userPlaylistsWorkspace: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if let pl = selectedPlaylist {
                    Button {
                        selectedPlaylist = nil
                    } label: {
                        Label(Loc.t("返回我的歌单", "Back"), systemImage: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.bordered)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(pl.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                        Text("\(pl.provider.uppercased()) · " + Loc.t("\(pl.trackCount) 首曲目", "\(pl.trackCount) tracks"))
                            .font(.system(size: 11)).foregroundColor(.secondary)
                    }

                    Spacer()

                    Button(Loc.t("追加至队列", "Append Queue")) {
                        vm.importStreamingPlaylistToQueue(results, replaceQueue: false, playFirst: false)
                    }
                    .buttonStyle(.bordered)
                    .disabled(results.isEmpty)

                    Button(Loc.t("导入播放队列并播放", "Replace Queue & Play")) {
                        vm.importStreamingPlaylistToQueue(results, replaceQueue: true, playFirst: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(results.isEmpty)
                } else {
                    Text(Loc.t("我的创建与收藏歌单", "My Created & Subscribed Playlists"))
                        .font(.system(size: 16, weight: .bold))
                    Spacer()
                    Button(Loc.t("刷新歌单", "Refresh Playlists")) {
                        Task { await vm.refreshAllUserPlaylists() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if !statusBanner.isEmpty {
                Text(statusBanner)
                    .font(.system(size: 11.5))
                    .foregroundColor(Color(red: 0.40, green: 0.85, blue: 1.0))
            }

            Divider().background(Color.white.opacity(0.08))

            if selectedPlaylist != nil {
                trackResultsTable(tracks: results)
            } else if vm.userPlaylists.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 38))
                        .foregroundColor(.secondary)
                    Text(Loc.t("尚未登录账号或暂无同步的歌单。点击右上角「扫码登录账号」，登录后将自动读取你创建和收藏的歌单。", "Sign in with QR code to automatically load your created and favorited playlists."))
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                    Button(Loc.t("立即扫码登录", "Sign In via QR Code")) {
                        showAccountSheet = true
                        startQrSession(provider: loginTab)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                        ForEach(vm.userPlaylists) { pl in
                            Button {
                                openPlaylist(pl)
                            } label: {
                                HStack(spacing: 12) {
                                    StreamingRemoteImageView(
                                        urlString: pl.coverURLString,
                                        provider: pl.provider,
                                        fallbackSymbol: "music.note.list",
                                        titleSeed: pl.title,
                                        cornerRadius: 8
                                    )
                                    .frame(width: 54, height: 54)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(pl.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text(Loc.t("\(pl.trackCount) 首 · \(pl.isOwned ? "我创建的" : "我收藏的")", "\(pl.trackCount) tracks · \(pl.isOwned ? "Owned" : "Subscribed")"))
                                            .font(.system(size: 10.5))
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                        Text(pl.provider.uppercased())
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundColor(Color(red: 0.4, green: 0.85, blue: 1.0))
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(10)
                                .background(Color.white.opacity(0.05))
                                .cornerRadius(10)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .transparentScrollBackground()
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func trackResultsTable(tracks: [TrackItem], emptyText: String? = nil) -> some View {
        HStack(spacing: 12) {
            Text(Loc.t("歌曲", "Song")).frame(maxWidth: .infinity, alignment: .leading)
            Text(Loc.t("来源", "Source")).frame(width: 90, alignment: .leading)
            Text(Loc.t("时长", "Duration")).frame(width: 50, alignment: .trailing)
            Text(Loc.t("操作", "Actions")).frame(width: 170, alignment: .trailing)
        }
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundColor(.secondary)
        .padding(.horizontal, 10)

        if tracks.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "music.note.tv")
                    .font(.system(size: 34))
                    .foregroundColor(.secondary)
                Text(emptyText ?? Loc.t("输入关键词搜索或从「我的歌单」打开曲目", "Enter keywords or select a user playlist"))
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(tracks) { item in
                        trackRow(item: item)
                    }
                }
            }
            .transparentScrollBackground()
        }
    }

    @ViewBuilder
    private func trackRow(item: TrackItem) -> some View {
        let playingNow = vm.currentTrack?.id == item.id && vm.isPlaying
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                CoverTileView(track: item, artwork: vm.artworkCache[item.id], size: 36)
                    .onAppear { vm.preloadArtwork(for: item) }

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 13, weight: playingNow ? .bold : .medium))
                        .foregroundColor(playingNow ? (vm.isLightAppearance ? .accentColor : Color(red: 0.35, green: 0.82, blue: 1.0)) : .primary)
                        .lineLimit(1)
                    Text(item.album.isEmpty ? item.artist : "\(item.artist) · \(item.album)")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(item.format)
                    .font(.system(size: 9.5, design: .monospaced))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.blue.opacity(0.25))
                    .cornerRadius(4)
                    .frame(width: 90, alignment: .leading)

                Text(formatDuration(item.durationSeconds))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .frame(width: 50, alignment: .trailing)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if playingNow { vm.togglePlayPause() }
                else { vm.playTrack(item) }
            }

            HStack(spacing: 6) {
                Button(playingNow ? Loc.t("暂停", "Pause") : Loc.t("播放", "Play")) {
                    if playingNow { vm.togglePlayPause() }
                    else { vm.playTrack(item) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)

                Button(Loc.t("加入队列", "+Queue")) {
                    vm.importStreamingPlaylistToQueue([item], replaceQueue: false, playFirst: false)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .frame(width: 170, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(playingNow ? Color.white.opacity(0.08) : Color.white.opacity(0.03))
        .cornerRadius(8)
    }

    // MARK: - QR Login & Auto Cookie Capture Modal

    private var accountSheetView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(Loc.t("流媒体扫码登录与凭据自动保存", "QR Login & Automatic Credential Capture"))
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button(Loc.t("完成", "Done")) {
                    stopQrPolling()
                    showAccountSheet = false
                }
            }

            Picker("", selection: $loginTab) {
                Text(Loc.t("网易云音乐", "NetEase Cloud Music")).tag("netease")
                Text(Loc.t("QQ 音乐", "QQ Music")).tag("qqmusic")
                Text("Bilibili").tag("bilibili")
            }
            .pickerStyle(.segmented)
            .onChange(of: loginTab) { next in
                showEmbeddedWebLogin = (next == "qqmusic")
                if next != "qqmusic" {
                    startQrSession(provider: next)
                }
            }

            Divider()

            HStack {
                Picker("", selection: $showEmbeddedWebLogin) {
                    Text(Loc.t("快速二维码扫码", "Fast QR Code")).tag(false)
                    Text(Loc.t("内嵌官网网页登录 (自动抓包 Cookie)", "Embedded Official Web Login")).tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 420)
                Spacer()
                if (loginTab == "netease" && neteaseConnected)
                    || (loginTab == "qqmusic" && qqConnected)
                    || (loginTab == "bilibili" && bilibiliConnected) {
                    Button(Loc.t("退出当前账号", "Sign Out")) {
                        Task {
                            if loginTab == "netease" { await vm.saveNeteaseCredential(cookie: "") }
                            else if loginTab == "qqmusic" { await vm.saveQqCredential(cookie: "") }
                            else { await vm.saveBilibiliCredential(cookie: "", uid: "") }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if showEmbeddedWebLogin {
                let webURL: URL = {
                    switch loginTab {
                    case "qqmusic": return URL(string: "https://y.qq.com/")!
                    case "bilibili": return URL(string: "https://passport.bilibili.com/login")!
                    default: return URL(string: "https://music.163.com/login")!
                    }
                }()
                Text(Loc.t("请在下方官方网页中使用手机扫码登录，系统将自动监听并抓取持久化登录凭据 Cookie。", "Scan QR code in the official page below. Credentials are captured automatically once signed in."))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)

                StreamingWebLoginView(targetURL: webURL, provider: loginTab) { capturedCookie in
                    Task {
                        if loginTab == "netease" { await vm.saveNeteaseCredential(cookie: capturedCookie) }
                        else if loginTab == "qqmusic" { await vm.saveQqCredential(cookie: capturedCookie) }
                        else { await vm.saveBilibiliCredential(cookie: capturedCookie) }
                        await MainActor.run {
                            self.workspaceMode = .myPlaylists
                            self.showAccountSheet = false
                            self.statusBanner = Loc.t("已自动抓取并保存登录凭据，正在加载你的歌单...", "Credentials saved; loading user playlists...")
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .cornerRadius(10)
            } else {
                HStack(spacing: 24) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.white)
                            .frame(width: 210, height: 210)
                        if let img = qrImage {
                            Image(nsImage: img)
                                .resizable()
                                .interpolation(.none)
                                .frame(width: 190, height: 190)
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: "qrcode")
                                    .font(.system(size: 40))
                                    .foregroundColor(.gray)
                                Text(loginTab == "qqmusic"
                                     ? Loc.t("请切换至官网网页扫码", "Switch to Web Login to scan QR")
                                     : Loc.t("正在生成二维码...", "Generating QR code..."))
                                    .font(.system(size: 11))
                                    .foregroundColor(.gray)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(qrStatusText.isEmpty ? Loc.t("打开对应 App 扫描左侧二维码完成登录", "Scan the QR code with the mobile app") : qrStatusText)
                            .font(.system(size: 13, weight: .semibold))
                        Text(Loc.t("扫码授权成功后，FurinaPlayer 将自动读取并持久化保存登录凭据，同时自动加载你的创建与收藏歌单。", "Credentials are saved automatically upon confirmation and your playlists will sync."))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)

                        HStack {
                            Button(Loc.t("刷新二维码", "Refresh QR")) {
                                startQrSession(provider: loginTab)
                            }
                            .buttonStyle(.bordered)
                            Button(Loc.t("切换网页官方登录", "Use Web Login")) {
                                stopQrPolling()
                                showEmbeddedWebLogin = true
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        Divider().padding(.vertical, 4)

                        Text(Loc.t("或直接粘贴 Cookie:", "Or paste Cookie manually:")).font(.system(size: 11)).foregroundColor(.secondary)
                        HStack {
                            TextField("MUSIC_U=... / uin=... / SESSDATA=...", text: $manualCookieInput)
                                .textFieldStyle(.roundedBorder)
                            Button(Loc.t("保存", "Save")) {
                                let c = manualCookieInput
                                Task {
                                    if loginTab == "netease" { await vm.saveNeteaseCredential(cookie: c) }
                                    else if loginTab == "qqmusic" { await vm.saveQqCredential(cookie: c) }
                                    else { await vm.saveBilibiliCredential(cookie: c) }
                                    await MainActor.run {
                                        self.workspaceMode = .myPlaylists
                                        self.showAccountSheet = false
                                    }
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 10)
                Spacer()
            }
        }
        .padding(20)
        .frame(width: 680, height: 520)
        .preferredColorScheme(vm.preferredSwiftUIScheme)
    }

    private var playlistImportSheetView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(Loc.t("导入在线歌单至播放队列", "Import Playlist URL to Queue"))
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button(Loc.t("关闭", "Close")) { showPlaylistImportSheet = false }
            }
            Text(Loc.t("粘贴网易云音乐或 QQ 音乐歌单链接（如 https://music.163.com/#/playlist?id=...）", "Paste a NetEase Cloud Music or QQ Music playlist URL (e.g. https://music.163.com/#/playlist?id=...)"))
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            TextField("https://music.163.com/#/playlist?id=...", text: $playlistUrlInput)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(Loc.t("解析歌单并导入队列", "Fetch & Import to Queue")) {
                    importFromPlaylistURL()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 460, height: 185)
        .preferredColorScheme(vm.preferredSwiftUIScheme)
    }

    // MARK: - Actions

    private func clearSearchDetailsAndCache() {
        detailGeneration &+= 1
        isLoadingDetail = false
        selectedAlbumDetail = nil
        selectedArtistDetail = nil
        returnToArtistOnAlbumBack = false
        results = []
        albumResults = []
        artistResults = []
        lastSearchKeyByCategory = [:]
    }

    private func startQrSession(provider: String) {
        stopQrPolling()
        qrImage = nil
        if provider == "qqmusic" {
            showEmbeddedWebLogin = true
            qrStatusText = Loc.t("QQ 音乐请直接通过网页官方登录框扫码并自动抓包", "Use the official QQ Music web sheet to scan")
            return
        }
        qrStatusText = Loc.t("正在请求登录二维码...", "Requesting QR code...")
        Task {
            if provider == "netease" {
                guard let res = await StreamingAccountClient.shared.startNeteaseQr() else {
                    await MainActor.run { qrStatusText = Loc.t("获取网易云二维码失败，请改用「内嵌官网网页登录」", "QR API failed; switch to Embedded Web Login") }
                    return
                }
                await MainActor.run {
                    self.qrKey = res.unikey
                    self.qrImage = StreamingQrHelpers.renderQRCode(from: res.qrURL)
                    self.qrStatusText = Loc.t("请打开网易云音乐 App 扫码登录", "Scan with NetEase Cloud Music App")
                }
            } else if provider == "bilibili" {
                guard let res = await StreamingAccountClient.shared.startBilibiliQr() else {
                    await MainActor.run { qrStatusText = Loc.t("获取 B 站二维码失败", "Failed to get Bilibili QR") }
                    return
                }
                await MainActor.run {
                    self.qrKey = res.qrKey
                    self.qrImage = StreamingQrHelpers.renderQRCode(from: res.qrURL)
                    self.qrStatusText = Loc.t("请打开哔哩哔哩 App 扫码确认", "Scan with Bilibili App")
                }
            }
            await MainActor.run {
                self.qrTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
                    pollActiveQr(provider: provider)
                }
            }
        }
    }

    private func pollActiveQr(provider: String) {
        let key = qrKey
        guard !key.isEmpty else { return }
        Task {
            if provider == "netease" {
                let res = await StreamingAccountClient.shared.pollNeteaseQr(unikey: key)
                await MainActor.run {
                    if res.code == 801 {
                        self.qrStatusText = Loc.t("等待手机扫码...", "Waiting for scan...")
                    } else if res.code == 802 {
                        self.qrStatusText = Loc.t("已扫码，请在手机端点击确认登录", "Scanned! Confirm on phone")
                    } else if res.code == 800 {
                        self.qrStatusText = Loc.t("二维码已过期，请点击刷新", "QR Expired")
                        self.stopQrPolling()
                    } else if res.code == 803, let cookie = res.cookie {
                        self.stopQrPolling()
                        self.qrStatusText = Loc.t("登录成功，正在保存凭据...", "Confirmed! Saving credentials...")
                        Task {
                            await self.vm.saveNeteaseCredential(cookie: cookie)
                            await MainActor.run {
                                self.workspaceMode = .myPlaylists
                                self.showAccountSheet = false
                            }
                        }
                    } else if res.code == 803 {
                        self.stopQrPolling()
                        self.showEmbeddedWebLogin = true
                    }
                }
            } else if provider == "bilibili" {
                let res = await StreamingAccountClient.shared.pollBilibiliQr(qrKey: key)
                await MainActor.run {
                    if res.code == 86101 {
                        self.qrStatusText = Loc.t("等待手机扫码...", "Waiting for scan...")
                    } else if res.code == 86090 {
                        self.qrStatusText = Loc.t("已扫码，请在手机确认登录", "Scanned! Confirm on phone")
                    } else if res.code == 0, let cookie = res.cookie {
                        self.stopQrPolling()
                        Task {
                            await self.vm.saveBilibiliCredential(cookie: cookie, uid: res.uid)
                            await MainActor.run {
                                self.workspaceMode = .myPlaylists
                                self.showAccountSheet = false
                            }
                        }
                    }
                }
            }
        }
    }

    private func stopQrPolling() {
        qrTimer?.invalidate()
        qrTimer = nil
    }

    private func openPlaylist(_ pl: StreamingPlaylistSummary) {
        selectedPlaylist = pl
        results = []
        statusBanner = Loc.t("正在读取歌单《\(pl.title)》...", "Loading playlist \(pl.title)...")
        Task {
            let loaded: [TrackItem]
            switch pl.provider {
            case "netease":
                loaded = await StreamingAccountClient.shared.fetchNeteasePlaylistTracks(playlistId: pl.id, cookie: vm.settings.neteaseCookie)
            case "qqmusic":
                loaded = await StreamingAccountClient.shared.fetchQqPlaylistTracks(dissId: pl.id, cookie: vm.settings.qqCookie)
            case "bilibili":
                loaded = await StreamingAccountClient.shared.fetchBilibiliFolderTracks(mediaId: pl.id, cookie: vm.settings.bilibiliCookie)
            default:
                loaded = []
            }
            await MainActor.run {
                self.results = loaded
                self.statusBanner = Loc.t("已加载 \(loaded.count) 首歌曲", "Loaded \(loaded.count) tracks")
            }
        }
    }

    private func importFromPlaylistURL() {
        guard let range = playlistUrlInput.range(of: #"\d{5,}"#, options: .regularExpression) else {
            statusBanner = Loc.t("未识别到有效歌单 ID", "No valid playlist ID found")
            showPlaylistImportSheet = false
            return
        }
        let pid = String(playlistUrlInput[range])
        let isQQ = playlistUrlInput.lowercased().contains("qq.com")
        showPlaylistImportSheet = false
        workspaceMode = .myPlaylists
        let pl = StreamingPlaylistSummary(
            id: pid,
            provider: isQQ ? "qqmusic" : "netease",
            title: isQQ ? Loc.t("QQ 歌单 #\(pid)", "QQ Playlist #\(pid)") : Loc.t("网易云歌单 #\(pid)", "NetEase Playlist #\(pid)"),
            trackCount: 0,
            coverURLString: nil,
            creator: Loc.t("URL 导入", "URL Import"),
            isOwned: false
        )
        selectedPlaylist = pl
        statusBanner = Loc.t("正在读取歌单 #\(pid)...", "Fetching playlist #\(pid)...")
        Task {
            let loaded = isQQ
                ? await StreamingAccountClient.shared.fetchQqPlaylistTracks(dissId: pid, cookie: vm.settings.qqCookie)
                : await StreamingAccountClient.shared.fetchNeteasePlaylistTracks(playlistId: pid, cookie: vm.settings.neteaseCookie)
            await MainActor.run {
                self.results = loaded
                if !loaded.isEmpty {
                    self.vm.importStreamingPlaylistToQueue(loaded, replaceQueue: false, playFirst: false)
                }
            }
        }
    }

    private func openAlbum(_ album: StreamingAlbumItem, fromArtist: Bool) {
        detailGeneration &+= 1
        let gen = detailGeneration
        returnToArtistOnAlbumBack = fromArtist
        isLoadingDetail = true
        selectedAlbumDetail = StreamingAlbumDetail(album: album, description: "", tracks: [])

        let cookie: String = {
            switch album.provider {
            case "netease": return vm.settings.neteaseCookie
            case "qqmusic": return vm.settings.qqCookie
            case "bilibili": return vm.settings.bilibiliCookie
            default: return ""
            }
        }()

        Task {
            let detail = await StreamingAccountClient.shared.fetchAlbumDetail(album: album, cookie: cookie)
            await MainActor.run {
                guard self.detailGeneration == gen else { return }
                self.selectedAlbumDetail = detail
                self.isLoadingDetail = false
                for t in detail.tracks.prefix(16) {
                    self.vm.preloadArtwork(for: t)
                }
            }
        }
    }

    private func openArtist(_ artist: StreamingArtistItem) {
        detailGeneration &+= 1
        let gen = detailGeneration
        returnToArtistOnAlbumBack = false
        selectedAlbumDetail = nil
        isLoadingDetail = true
        selectedArtistDetail = StreamingArtistDetail(artist: artist, briefDesc: artist.alias, hotTracks: [], albums: [])

        let cookie: String = {
            switch artist.provider {
            case "netease": return vm.settings.neteaseCookie
            case "qqmusic": return vm.settings.qqCookie
            case "bilibili": return vm.settings.bilibiliCookie
            default: return ""
            }
        }()

        Task {
            let detail = await StreamingAccountClient.shared.fetchArtistDetail(artist: artist, cookie: cookie)
            await MainActor.run {
                guard self.detailGeneration == gen else { return }
                self.selectedArtistDetail = detail
                self.isLoadingDetail = false
                for t in detail.hotTracks.prefix(16) {
                    self.vm.preloadArtwork(for: t)
                }
            }
        }
    }

    private func performSearch(for targetCategory: StreamingSearchCategory? = nil, resetDetail: Bool = true) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        if !recentSearches.contains(q) {
            recentSearches.insert(q, at: 0)
            if recentSearches.count > 8 { recentSearches = Array(recentSearches.prefix(8)) }
        }
        if resetDetail {
            selectedAlbumDetail = nil
            selectedArtistDetail = nil
            returnToArtistOnAlbumBack = false
            detailGeneration &+= 1
            isLoadingDetail = false
        }

        let cat = targetCategory ?? searchCategory
        let platform = selectedPlatform
        let provider = platform.providerKey
        let cookie = activeCookieForSelectedPlatform
        let key = "\(provider)|\(q)"

        searchGeneration &+= 1
        let gen = searchGeneration
        isSearching = true
        statusBanner = Loc.t("正在检索 \(platform.localizedTitle) · \(cat.localizedTitle)...", "Searching \(platform.localizedTitle) · \(cat.localizedTitle)...")

        Task {
            switch cat {
            case .songs:
                let tracks = await StreamingAccountClient.shared.searchTracks(query: q, platform: provider, cookie: cookie)
                await MainActor.run {
                    guard self.searchGeneration == gen else { return }
                    self.results = tracks
                    self.lastSearchKeyByCategory[.songs] = key
                    self.isSearching = false
                    self.statusBanner = tracks.isEmpty
                        ? Loc.t("\(platform.localizedTitle) 未找到匹配歌曲", "No \(platform.localizedTitle) tracks found")
                        : Loc.t("在 \(platform.localizedTitle) 找到 \(tracks.count) 首歌曲", "Found \(tracks.count) tracks on \(platform.localizedTitle)")
                    for t in tracks.prefix(12) {
                        self.vm.preloadArtwork(for: t)
                    }
                }
            case .albums:
                let albums = await StreamingAccountClient.shared.searchAlbums(query: q, platform: provider, cookie: cookie)
                await MainActor.run {
                    guard self.searchGeneration == gen else { return }
                    self.albumResults = albums
                    self.lastSearchKeyByCategory[.albums] = key
                    self.isSearching = false
                    self.statusBanner = albums.isEmpty
                        ? Loc.t("\(platform.localizedTitle) 未找到匹配专辑", "No \(platform.localizedTitle) albums found")
                        : Loc.t("在 \(platform.localizedTitle) 找到 \(albums.count) 张专辑", "Found \(albums.count) albums on \(platform.localizedTitle)")
                }
            case .artists:
                let artists = await StreamingAccountClient.shared.searchArtists(query: q, platform: provider, cookie: cookie)
                await MainActor.run {
                    guard self.searchGeneration == gen else { return }
                    self.artistResults = artists
                    self.lastSearchKeyByCategory[.artists] = key
                    self.isSearching = false
                    self.statusBanner = artists.isEmpty
                        ? Loc.t("\(platform.localizedTitle) 未找到匹配艺术家", "No \(platform.localizedTitle) artists found")
                        : Loc.t("在 \(platform.localizedTitle) 找到 \(artists.count) 位艺术家", "Found \(artists.count) artists on \(platform.localizedTitle)")
                }
            }
        }
    }

    private func formatDuration(_ sec: Double) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - Deterministic Snapshot Demo State (for --snapshot-ui)

    private func applySnapshotDemoState(_ mode: String) {
        let demoTracks: [TrackItem] = [
            TrackItem(id: "demo:ncm:1", filePath: "", title: Loc.t("La Vaguelette (轻涟)", "La Vaguelette"), artist: "HOYO-MiX / Cécilia Cara", album: "Fontaine OST - Fountain of Belleau", durationSeconds: 185, sampleRate: 48000, format: "FLAC", artworkData: nil, isFavorite: true, playCount: 0, addedAt: 0, isStreaming: true, providerName: "netease", providerTrackId: "2097319784"),
            TrackItem(id: "demo:ncm:2", filePath: "", title: "Sinner's Finale", artist: "HOYO-MiX", album: "Fontaine OST - Pelagic Primaevality", durationSeconds: 214, sampleRate: 48000, format: "FLAC", artworkData: nil, isFavorite: false, playCount: 0, addedAt: 0, isStreaming: true, providerName: "netease", providerTrackId: "2125849102"),
            TrackItem(id: "demo:ncm:3", filePath: "", title: "Pluie sur la ville", artist: "HOYO-MiX", album: "Fontaine OST - Fountain of Belleau", durationSeconds: 158, sampleRate: 44100, format: "NCM", artworkData: nil, isFavorite: false, playCount: 0, addedAt: 0, isStreaming: true, providerName: "netease", providerTrackId: "2097319788"),
            TrackItem(id: "demo:ncm:4", filePath: "", title: "Rondeau des fleurs et des rapieres", artist: "HOYO-MiX", album: "Fontaine OST - Fountain of Belleau", durationSeconds: 192, sampleRate: 44100, format: "NCM", artworkData: nil, isFavorite: false, playCount: 0, addedAt: 0, isStreaming: true, providerName: "netease", providerTrackId: "2097319790"),
            TrackItem(id: "demo:ncm:5", filePath: "", title: "Que le vent soit doux", artist: "HOYO-MiX", album: "Fontaine OST - Fountain of Belleau", durationSeconds: 171, sampleRate: 44100, format: "NCM", artworkData: nil, isFavorite: false, playCount: 0, addedAt: 0, isStreaming: true, providerName: "netease", providerTrackId: "2097319793"),
            TrackItem(id: "demo:ncm:6", filePath: "", title: "Fountain of Belleau", artist: "HOYO-MiX", album: "Fontaine OST - Fountain of Belleau", durationSeconds: 134, sampleRate: 44100, format: "NCM", artworkData: nil, isFavorite: false, playCount: 0, addedAt: 0, isStreaming: true, providerName: "netease", providerTrackId: "2097319795")
        ]

        let demoAlbums: [StreamingAlbumItem] = [
            StreamingAlbumItem(id: "demo:album:1", provider: "netease", albumId: "177130001", title: "Fountain of Belleau", artist: "HOYO-MiX", artistId: "12487174", coverURLString: nil, trackCount: 24, releaseDate: "2023-10-02", company: "miHoYo"),
            StreamingAlbumItem(id: "demo:album:2", provider: "netease", albumId: "177130002", title: "Pelagic Primaevality", artist: "HOYO-MiX", artistId: "12487174", coverURLString: nil, trackCount: 31, releaseDate: "2024-02-26", company: "miHoYo"),
            StreamingAlbumItem(id: "demo:album:3", provider: "netease", albumId: "177130003", title: "Cantus Aeternus", artist: "HOYO-MiX", artistId: "12487174", coverURLString: nil, trackCount: 19, releaseDate: "2024-07-08", company: "miHoYo"),
            StreamingAlbumItem(id: "demo:album:4", provider: "netease", albumId: "177130004", title: "Dawn", artist: "Aimer", artistId: "16152", coverURLString: nil, trackCount: 13, releaseDate: "2015-07-29", company: "DefSTAR"),
            StreamingAlbumItem(id: "demo:album:5", provider: "netease", albumId: "177130005", title: "Sun Dance", artist: "Aimer", artistId: "16152", coverURLString: nil, trackCount: 10, releaseDate: "2019-04-10", company: "SME"),
            StreamingAlbumItem(id: "demo:album:6", provider: "netease", albumId: "177130006", title: "o1", artist: "SawanoHiroyuki[nZk]", artistId: "15984", coverURLString: nil, trackCount: 14, releaseDate: "2015-09-09", company: "SME")
        ]

        let demoArtists: [StreamingArtistItem] = [
            StreamingArtistItem(id: "demo:artist:1", provider: "netease", artistId: "12487174", name: "HOYO-MiX", avatarURLString: nil, albumCount: 48, trackCount: 620, alias: Loc.t("米哈游音乐团队", "miHoYo Music Team")),
            StreamingArtistItem(id: "demo:artist:2", provider: "netease", artistId: "16152", name: "Aimer", avatarURLString: nil, albumCount: 32, trackCount: 245, alias: Loc.t("エメ", "Aimer")),
            StreamingArtistItem(id: "demo:artist:3", provider: "netease", artistId: "15984", name: Loc.t("澤野弘之", "Hiroyuki Sawano"), avatarURLString: nil, albumCount: 41, trackCount: 510, alias: "Sawano Hiroyuki"),
            StreamingArtistItem(id: "demo:artist:4", provider: "netease", artistId: "12932801", name: "ChiliChill", avatarURLString: nil, albumCount: 14, trackCount: 92, alias: Loc.t("电子 / 原创", "Electronic / Indie")),
            StreamingArtistItem(id: "demo:artist:5", provider: "netease", artistId: "17615", name: "ReoNa", avatarURLString: nil, albumCount: 16, trackCount: 118, alias: Loc.t("絶望系アニソンシンガー", "Anisong Vocalist")),
            StreamingArtistItem(id: "demo:artist:6", provider: "netease", artistId: "1050282", name: "YOASOBI", avatarURLString: nil, albumCount: 12, trackCount: 84, alias: "Ayase / ikura")
        ]

        workspaceMode = .search
        isSearching = false
        isLoadingDetail = false

        switch mode {
        case "songs":
            query = "HOYO-MiX"
            searchCategory = .songs
            selectedAlbumDetail = nil
            selectedArtistDetail = nil
            results = demoTracks
            statusBanner = Loc.t("在 网易云音乐 找到 \(demoTracks.count) 首歌曲", "Found \(demoTracks.count) tracks on NetEase Cloud Music")
        case "albums":
            query = "HOYO-MiX"
            searchCategory = .albums
            selectedAlbumDetail = nil
            selectedArtistDetail = nil
            albumResults = demoAlbums
            statusBanner = Loc.t("在 网易云音乐 找到 \(demoAlbums.count) 张专辑", "Found \(demoAlbums.count) albums on NetEase Cloud Music")
        case "artists":
            query = "HOYO-MiX"
            searchCategory = .artists
            selectedAlbumDetail = nil
            selectedArtistDetail = nil
            artistResults = demoArtists
            statusBanner = Loc.t("在 网易云音乐 找到 \(demoArtists.count) 位艺术家", "Found \(demoArtists.count) artists on NetEase Cloud Music")
        case "albumDetail":
            query = "HOYO-MiX"
            searchCategory = .albums
            selectedArtistDetail = nil
            returnToArtistOnAlbumBack = false
            selectedAlbumDetail = StreamingAlbumDetail(
                album: demoAlbums[0],
                description: "Fontaine Official Original Soundtrack",
                tracks: demoTracks
            )
        case "artistDetail":
            query = "HOYO-MiX"
            searchCategory = .artists
            selectedAlbumDetail = nil
            returnToArtistOnAlbumBack = false
            selectedArtistDetail = StreamingArtistDetail(
                artist: demoArtists[0],
                briefDesc: Loc.t("miHoYo 旗下原创音乐团队，负责游戏原声带作曲与制作。", "miHoYo's in-house music studio responsible for original game soundtracks."),
                hotTracks: demoTracks,
                albums: Array(demoAlbums.prefix(4))
            )
        case "reset":
            clearSearchDetailsAndCache()
            statusBanner = ""
        default:
            break
        }
    }
}
