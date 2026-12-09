import SwiftUI
import AVFoundation
import AppKit

enum StreamingPlatform: String, CaseIterable, Identifiable {
    case netease = "网易云音乐"
    case qqmusic = "QQ 音乐"
    case bilibili = "Bilibili 音频"
    case itunes = "Apple / iTunes"

    var id: String { rawValue }
}

enum StreamingWorkspaceMode: String, CaseIterable, Identifiable {
    case search = "发现与搜索"
    case myPlaylists = "我的歌单"

    var id: String { rawValue }
}

enum StreamingQualityOption: String, CaseIterable, Identifiable {
    case hires = "Hi-Res"
    case lossless = "无损 FLAC"
    case high = "高音质 320k"
    case standard = "标准"

    var id: String { rawValue }

    var neteaseLevel: String {
        switch self {
        case .hires: return "hires"
        case .lossless: return "lossless"
        case .high: return "exhigh"
        case .standard: return "standard"
        }
    }
}

struct StreamingView: View {
    @ObservedObject var vm: PlayerViewModel

    @State private var workspaceMode: StreamingWorkspaceMode = .search
    @State private var selectedPlatform: StreamingPlatform = .netease
    @State private var selectedQuality: StreamingQualityOption = .lossless
    @State private var query: String = ""
    @State private var recentSearches: [String] = ["HOYO-MiX", "ChiliChill", "Aimer", "Synthwave"]
    @State private var results: [TrackItem] = []
    @State private var selectedPlaylist: StreamingPlaylistSummary?
    @State private var isSearching = false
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

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("在线流媒体", "Streaming Music"))
                        .font(.system(size: 20, weight: .bold))
                        .fixedSize(horizontal: true, vertical: false)
                    Text(Loc.t("扫码登录保存凭据 • 自动读取创建与收藏歌单 • 一键导入播放队列", "QR Login & Credentials • Auto User Playlists • One-Click Queue Import"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Picker("", selection: $workspaceMode) {
                    ForEach(StreamingWorkspaceMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)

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
                            case .netease: return neteaseConnected ? (vm.settings.neteaseNickname.isEmpty ? "已登录" : vm.settings.neteaseNickname) : "未登录 (可扫码)"
                            case .qqmusic: return qqConnected ? (vm.settings.qqNickname.isEmpty ? "已登录" : vm.settings.qqNickname) : "未登录 (可扫码)"
                            case .bilibili: return bilibiliConnected ? (vm.settings.bilibiliNickname.isEmpty ? "已登录" : vm.settings.bilibiliNickname) : "未登录 (可扫码)"
                            case .itunes: return "公开检索"
                            }
                        }()
                        let connected = (platform == .netease && neteaseConnected)
                            || (platform == .qqmusic && qqConnected)
                            || (platform == .bilibili && bilibiliConnected)
                            || platform == .itunes

                        Button {
                            selectedPlatform = platform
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
                                    Text(platform.rawValue)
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
                                Text(q.rawValue).font(.system(size: 11.5))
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
    }

    // MARK: - Search Workspace

    private var searchWorkspace: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField(Loc.t("搜索歌曲、艺人、专辑...", "Search songs, artists, albums..."), text: $query)
                        .textFieldStyle(.plain)
                        .onSubmit { performSearch() }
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

                Button(isSearching ? Loc.t("搜索中...", "Searching...") : Loc.t("搜索", "Search")) {
                    performSearch()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSearching || query.trimmingCharacters(in: .whitespaces).isEmpty)

                if !results.isEmpty {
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
                            performSearch()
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
                Text(statusBanner)
                    .font(.system(size: 11.5))
                    .foregroundColor(Color(red: 0.40, green: 0.85, blue: 1.0))
            }

            Divider().background(Color.white.opacity(0.08))

            trackResultsTable(tracks: results)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                        Text("\(pl.provider.uppercased()) • \(pl.trackCount) 首曲目")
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
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Color.white.opacity(0.08))
                                        if let cStr = pl.coverURLString, let u = URL(string: cStr) {
                                            AsyncImage(url: u) { phase in
                                                if case .success(let img) = phase {
                                                    img.resizable().aspectRatio(contentMode: .fill)
                                                } else {
                                                    Image(systemName: "music.note.list").foregroundColor(.secondary)
                                                }
                                            }
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                        } else {
                                            Image(systemName: "music.note.list").foregroundColor(.secondary)
                                        }
                                    }
                                    .frame(width: 54, height: 54)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(pl.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text("\(pl.trackCount) 首 • \(pl.isOwned ? "我创建的" : "我收藏的")")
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
    private func trackResultsTable(tracks: [TrackItem]) -> some View {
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
                Text(Loc.t("输入关键词搜索或从「我的歌单」打开曲目", "Enter keywords or select a user playlist"))
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(tracks) { item in
                        let playingNow = vm.currentTrack?.id == item.id && vm.isPlaying
                        HStack(spacing: 12) {
                            CoverTileView(track: item, artwork: vm.artworkCache[item.id], size: 36)
                                .onAppear { vm.preloadArtwork(for: item) }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 13, weight: playingNow ? .bold : .medium))
                                    .foregroundColor(playingNow ? Color(red: 0.35, green: 0.82, blue: 1.0) : .white)
                                    .lineLimit(1)
                                Text("\(item.artist) • \(item.album)")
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
                }
            }
            .transparentScrollBackground()
        }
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
                Text("网易云音乐").tag("netease")
                Text("QQ 音乐").tag("qqmusic")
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
                                Text(loginTab == "qqmusic" ? "请切换至官网网页扫码" : "正在生成二维码...")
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
        .preferredColorScheme(.dark)
    }

    private var playlistImportSheetView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(Loc.t("导入在线歌单至播放队列", "Import Playlist URL to Queue"))
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button(Loc.t("关闭", "Close")) { showPlaylistImportSheet = false }
            }
            Text(Loc.t("粘贴网易云音乐或 QQ 音乐歌单链接（如 https://music.163.com/#/playlist?id=...）", "Paste a NetEase or QQ Music playlist URL"))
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
        .preferredColorScheme(.dark)
    }

    // MARK: - Actions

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
            title: isQQ ? "QQ 歌单 #\(pid)" : "网易云歌单 #\(pid)",
            trackCount: 0,
            coverURLString: nil,
            creator: "URL 导入",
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

    private func performSearch() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        if !recentSearches.contains(q) {
            recentSearches.insert(q, at: 0)
            if recentSearches.count > 8 { recentSearches = Array(recentSearches.prefix(8)) }
        }
        isSearching = true
        statusBanner = Loc.t("正在检索 \(selectedPlatform.rawValue)...", "Searching \(selectedPlatform.rawValue)...")

        switch selectedPlatform {
        case .netease: searchNetease(q: q)
        case .qqmusic, .bilibili, .itunes: searchITunesFallback(q: q, platformLabel: selectedPlatform)
        }
    }

    private func searchNetease(q: String) {
        guard let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://music.163.com/api/search/get/web?s=\(encoded)&type=1&offset=0&limit=25") else {
            isSearching = false
            return
        }
        var req = URLRequest(url: url)
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        if !vm.settings.neteaseCookie.isEmpty {
            req.setValue(vm.settings.neteaseCookie, forHTTPHeaderField: "Cookie")
        }
        URLSession.shared.dataTask(with: req) { data, _, _ in
            var parsed: [TrackItem] = []
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let result = json["result"] as? [String: Any],
               let songs = result["songs"] as? [[String: Any]] {
                for s in songs {
                    let idNum = s["id"] as? Int ?? 0
                    let name = s["name"] as? String ?? "Unknown"
                    let artistsArr = s["artists"] as? [[String: Any]] ?? []
                    let artistName = artistsArr.compactMap { $0["name"] as? String }.joined(separator: " / ")
                    let albumObj = s["album"] as? [String: Any]
                    let albumName = albumObj?["name"] as? String ?? ""
                    let picUrl = (albumObj?["picUrl"] as? String)?.replacingOccurrences(of: "http://", with: "https://")
                    let durMs = s["duration"] as? Double ?? 0
                    parsed.append(TrackItem(
                        id: "ncm:\(idNum)",
                        filePath: "https://music.163.com/song/media/outer/url?id=\(idNum).mp3",
                        title: name,
                        artist: artistName.isEmpty ? "Unknown" : artistName,
                        album: albumName,
                        durationSeconds: durMs / 1000.0,
                        sampleRate: 44100,
                        format: "NCM",
                        artworkData: nil,
                        isFavorite: false,
                        playCount: 0,
                        addedAt: Date().timeIntervalSince1970,
                        isStreaming: true,
                        providerName: "netease",
                        providerTrackId: "\(idNum)",
                        artworkURLString: picUrl.map { "\($0)?param=300y300" },
                        remoteStreamURLString: "https://music.163.com/song/media/outer/url?id=\(idNum).mp3"
                    ))
                }
            }
            DispatchQueue.main.async {
                if parsed.isEmpty {
                    self.searchITunesFallback(q: q, platformLabel: .netease)
                } else {
                    self.results = parsed
                    self.isSearching = false
                    self.statusBanner = Loc.t("找到 \(parsed.count) 首结果", "Found \(parsed.count) tracks")
                }
            }
        }.resume()
    }

    private func searchITunesFallback(q: String, platformLabel: StreamingPlatform) {
        guard let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&media=music&limit=25") else {
            isSearching = false
            return
        }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            var parsed: [TrackItem] = []
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = json["results"] as? [[String: Any]] {
                for r in arr {
                    let tid = r["trackId"] as? Int ?? Int.random(in: 1000...999999)
                    let name = r["trackName"] as? String ?? "Unknown"
                    let artist = r["artistName"] as? String ?? "Unknown"
                    let album = r["collectionName"] as? String ?? ""
                    let durMs = r["trackTimeMillis"] as? Double ?? 30000
                    let preview = r["previewUrl"] as? String
                    let art = r["artworkUrl100"] as? String
                    parsed.append(TrackItem(
                        id: "it:\(tid)",
                        filePath: preview ?? "",
                        title: name,
                        artist: artist,
                        album: album,
                        durationSeconds: durMs / 1000.0,
                        sampleRate: 44100,
                        format: "AAC",
                        artworkData: nil,
                        isFavorite: false,
                        playCount: 0,
                        addedAt: Date().timeIntervalSince1970,
                        isStreaming: true,
                        providerName: "itunes",
                        providerTrackId: "\(tid)",
                        artworkURLString: art,
                        remoteStreamURLString: preview
                    ))
                }
            }
            DispatchQueue.main.async {
                self.results = parsed
                self.isSearching = false
                self.statusBanner = Loc.t("找到 \(parsed.count) 首在线曲目", "Found \(parsed.count) online tracks")
            }
        }.resume()
    }

    private func formatDuration(_ sec: Double) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
