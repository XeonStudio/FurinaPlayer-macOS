import SwiftUI

struct HomeView: View {
    @ObservedObject var vm: PlayerViewModel
    let onOpenFile: () -> Void
    let onOpenFolder: () -> Void
    @State private var activityTab: Int = 0 // 0 = Played, 1 = Recently Added

    private var cardBg: Color {
        vm.isLightAppearance ? Color.black.opacity(0.045) : Color.white.opacity(0.07)
    }

    private var cardStroke: Color {
        vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.11)
    }

    private var spotlightTrack: TrackItem? {
        vm.currentTrack ?? vm.featuredTrack ?? vm.tracks.first
    }

    private var spotlightArtwork: NSImage? {
        if vm.currentTrack != nil, let art = vm.currentArtwork { return art }
        if let feat = spotlightTrack, let cached = vm.artworkCache[feat.id] { return cached }
        return vm.featuredArtwork
    }

    private var homeLyrics: [LyricLineItem] {
        if !vm.currentLyrics.isEmpty { return vm.currentLyrics }
        if let t = spotlightTrack, !t.isStreaming {
            return LyricParser.loadSidecarLyrics(for: t.fileURL)
        }
        return []
    }

    private var activeLyricPrimary: String {
        let lines = homeLyrics
        if !lines.isEmpty {
            let idx = min(max(vm.activeLyricIndex ?? 0, 0), lines.count - 1)
            return lines[idx].text
        }
        if let t = spotlightTrack {
            return Loc.t("暂无歌词 · \(t.title)", "No Lyrics · \(t.title)")
        }
        return Loc.t("从你的音乐库或在线歌单开始播放", "Start listening from your library or streams")
    }

    private var activeLyricSecondary: String {
        let lines = homeLyrics
        if !lines.isEmpty {
            let idx = min(max(vm.activeLyricIndex ?? 0, 0), lines.count - 1)
            if let tr = lines[idx].translation, !tr.isEmpty {
                return tr
            }
            if lines.indices.contains(idx + 1) {
                return lines[idx + 1].text
            }
            return spotlightTrack?.artist ?? ""
        }
        if let t = spotlightTrack {
            return "\(t.artist) • \(t.album)"
        }
        return Loc.t("暂无歌词同步信息", "No synchronized lyrics loaded")
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // 1. ECHO-style Hero Spotlight (Artwork Left + Title/Actions/Facts/Lyrics Right)
                    heroSpotlightSection

                    // 2. 4-Column Frosted Glass Library Stats Row
                    statsRowSection

                    // 3. Lower Two-Column Layout: Left (Recent Activity + For You) | Right (Weekly Echo + Artist Ranking)
                    HStack(alignment: .top, spacing: 18) {
                        VStack(alignment: .leading, spacing: 20) {
                            recentActivitySection
                            recommendedSection
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 16) {
                            weeklyEchoCard
                            artistRankingCard
                        }
                        .frame(width: 296)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 18)
                .padding(.bottom, 26)
            }
            .transparentScrollBackground()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var heroSpotlightSection: some View {
        HStack(alignment: .top, spacing: 24) {
            CoverTileView(track: spotlightTrack, artwork: spotlightArtwork, size: 176)
                .onTapGesture {
                    if let t = spotlightTrack {
                        vm.playTrack(t)
                    } else {
                        onOpenFile()
                    }
                }

            VStack(alignment: .leading, spacing: 10) {
                Text(spotlightTrack?.title ?? "FurinaPlayer")
                    .font(.system(size: 28, weight: .bold))
                    .lineLimit(1)

                Text(spotlightTrack != nil ? "\(spotlightTrack!.artist)  •  \(spotlightTrack!.album)" : Loc.t("原生 Swift / CoreAudio / Metal • 支持 macOS Monterey 12+", "Native Swift / CoreAudio / Metal • macOS Monterey 12+"))
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                // Action buttons row matching ECHO screenshot
                HStack(spacing: 8) {
                    Button {
                        if let t = spotlightTrack {
                            if vm.currentTrack?.id == t.id {
                                vm.togglePlayPause()
                            } else {
                                vm.playTrack(t)
                            }
                        } else {
                            onOpenFile()
                        }
                    } label: {
                        Label(
                            vm.isPlaying ? Loc.t("暂停播放", "Pause") : (spotlightTrack != nil ? Loc.t("继续播放", "Play") : Loc.t("打开本地音频", "Open Audio")),
                            systemImage: vm.isPlaying ? "pause.fill" : "play.fill"
                        )
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color(red: 0.16, green: 0.56, blue: 1.0))
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)

                    glassPillButton(title: Loc.t("查看专辑", "Albums"), icon: "opticaldisc") {
                        vm.selectedTab = .albums
                    }

                    glassPillButton(title: Loc.t("换一首", "Next Pick"), icon: "shuffle") {
                        if vm.tracks.isEmpty {
                            onOpenFolder()
                        } else {
                            vm.pickAnotherFeaturedTrack()
                        }
                    }

                    glassPillButton(title: Loc.t("全部随机播放", "Shuffle All"), icon: "play.square.stack") {
                        if vm.tracks.isEmpty {
                            onOpenFolder()
                        } else {
                            vm.shuffleAllAndPlay()
                        }
                    }
                }
                .padding(.top, 2)

                // Audio facts row
                HStack(spacing: 10) {
                    Text(spotlightTrack?.format ?? "PCM")
                    Text("•")
                    Text("\(spotlightTrack?.sampleRate ?? Int(vm.activeSampleRate)) Hz")
                    Text("•")
                    Text(vm.settings.outputMode == .coreAudioExclusive ? "CoreAudio Hog" : "CoreAudio")
                    Text("•")
                    Text((vm.settings.preferLiquidGlass && LiquidGlassSupport.isSupported) ? Loc.t("液态玻璃已启用", "Liquid Glass Active") : LiquidGlassSupport.osVersionString)
                }
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundColor(.secondary)

                Divider().background(cardStroke)

                // 2-line live scrolling lyric bar (.home-now-lyric)
                Button {
                    vm.selectedTab = .nowPlaying
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(red: 0.25, green: 0.72, blue: 1.0))
                            .frame(width: 3, height: 32)
                            .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(activeLyricPrimary)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.primary.opacity(0.94))
                                .lineLimit(1)
                            Text(activeLyricSecondary)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        .clipped()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func glassPillButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.primary.opacity(0.9))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(vm.isLightAppearance ? Color.black.opacity(0.05) : Color.white.opacity(0.10))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var statsRowSection: some View {
        HStack(spacing: 12) {
            statTile(icon: "person.2", count: "\(vm.uniqueArtistsCount)", label: Loc.t("艺术家", "Artists")) {
                vm.selectedTab = .artists
            }
            statTile(icon: "opticaldisc", count: "\(vm.uniqueAlbumsCount)", label: Loc.t("专辑", "Albums")) {
                vm.selectedTab = .albums
            }
            statTile(icon: "music.note", count: "\(vm.tracks.count)", label: Loc.t("歌曲", "Tracks")) {
                vm.selectedTab = .library
            }
            statTile(icon: "folder", count: "\(vm.settings.libraryFolders.count)", label: Loc.t("文件夹", "Folders")) {
                vm.selectedTab = .folders
            }
        }
    }

    private func statTile(icon: String, count: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(.secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(count)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    Text(label)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(cardBg)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var recentActivitySection: some View {
        let items: [TrackItem] = {
            if activityTab == 0 {
                let historyIds = vm.playHistory.map { $0.trackId }
                let matched = historyIds.compactMap { id in vm.tracks.first(where: { $0.id == id }) }
                var seen = Set<String>()
                let unique = matched.filter { seen.insert($0.id).inserted }
                return unique.isEmpty ? Array(vm.tracks.prefix(4)) : Array(unique.prefix(4))
            } else {
                return Array(vm.tracks.sorted { $0.addedAt > $1.addedAt }.prefix(4))
            }
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text(Loc.t("最近活动", "Recent Activity"))
                    .font(.system(size: 16, weight: .bold))
                Picker("", selection: $activityTab) {
                    Text(Loc.t("已播放", "Played")).tag(0)
                    Text(Loc.t("新添加", "Added")).tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
                Spacer()
                Button(Loc.t("全部", "All")) {
                    vm.selectedTab = activityTab == 0 ? .history : .library
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)
            }

            if items.isEmpty {
                emptyActivityBox
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 12)], spacing: 12) {
                    ForEach(items) { track in
                        trackSquareCard(track)
                    }
                }
            }
        }
    }

    private var recommendedSection: some View {
        let picks = Array(vm.tracks.prefix(4))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(Loc.t("为你推荐", "For You"))
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button(Loc.t("全部随机", "Shuffle")) {
                    vm.shuffleAllAndPlay()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)
            }

            if picks.isEmpty {
                emptyActivityBox
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 12)], spacing: 12) {
                    ForEach(picks) { track in
                        trackSquareCard(track)
                    }
                }
            }
        }
    }

    private func trackSquareCard(_ track: TrackItem) -> some View {
        Button {
            vm.playTrack(track)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                CoverTileView(track: track, artwork: vm.artworkCache[track.id], size: 128)
                Text(track.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 128, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private var emptyActivityBox: some View {
        Button(action: onOpenFolder) {
            HStack(spacing: 10) {
                Image(systemName: "folder.badge.plus")
                Text(Loc.t("导入音乐文件夹后，这里将展示封面卡片与推荐曲目", "Import a music folder to populate recent activity and recommendations"))
            }
            .font(.system(size: 12))
            .foregroundColor(.secondary)
            .padding(20)
            .frame(maxWidth: .infinity)
            .background(cardBg)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var weeklyEchoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(Loc.t("本周回声", "Weekly Echo"))
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Text(Loc.t("84天热力", "Last 84d"))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(vm.weeklyEcho.trackPlaysCount)")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    Text(Loc.t("首", "tracks"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(vm.weeklyEcho.totalMinutes)")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    Text(Loc.t("分钟", "min"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }

            // 12 columns x 7 rows Heatmap
            HStack(spacing: 4) {
                ForEach(0..<12, id: \.self) { col in
                    VStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { row in
                            let level = vm.weeklyEcho.heatmap[col][row]
                            RoundedRectangle(cornerRadius: 3)
                                .fill(heatColor(level: level))
                                .frame(width: 17, height: 17)
                        }
                    }
                }
            }

            HStack(spacing: 4) {
                Spacer()
                Text(Loc.t("少", "Less")).font(.system(size: 9.5)).foregroundColor(.secondary)
                ForEach(0..<5, id: \.self) { lv in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(heatColor(level: lv))
                        .frame(width: 10, height: 10)
                }
                Text(Loc.t("多", "More")).font(.system(size: 9.5)).foregroundColor(.secondary)
            }
        }
        .padding(16)
        .background(cardBg)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardStroke, lineWidth: 1))
    }

    private func heatColor(level: Int) -> Color {
        switch level {
        case 1: return Color(red: 0.18, green: 0.45, blue: 0.88).opacity(0.38)
        case 2: return Color(red: 0.18, green: 0.52, blue: 0.96).opacity(0.58)
        case 3: return Color(red: 0.22, green: 0.62, blue: 1.00).opacity(0.78)
        case 4: return Color(red: 0.30, green: 0.78, blue: 1.00)
        default: return vm.isLightAppearance ? Color.black.opacity(0.06) : Color.white.opacity(0.08)
        }
    }

    private var artistRankingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(Loc.t("艺人排行榜", "Top Artists"))
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Button(Loc.t("全部", "All")) {
                    vm.selectedTab = .artists
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }

            if vm.artistRankings.isEmpty {
                Text(Loc.t("播放曲目后自动生成榜单", "Play tracks to populate artist rankings"))
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(Array(vm.artistRankings.prefix(4).enumerated()), id: \.element.id) { idx, item in
                    Button {
                        vm.searchQuery = item.artist
                        vm.selectedTab = .library
                    } label: {
                        HStack(spacing: 10) {
                            Text("\(idx + 1)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(idx == 0 ? Color(red: 0.35, green: 0.82, blue: 1.0) : .secondary)
                                .frame(width: 16)
                            Text(item.artist)
                                .font(.system(size: 12.5, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            Text("\(item.playCount > 0 ? item.playCount : item.trackCount) " + (item.playCount > 0 ? Loc.t("次", "plays") : Loc.t("首", "tracks")))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(cardBg)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardStroke, lineWidth: 1))
    }
}
