import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct AudioEditorView: View {
    @ObservedObject var vm: PlayerViewModel
    @State private var selectedURL: URL?
    @State private var waveformPeaks: [Double] = []
    @State private var startRatio: Double = 0.0
    @State private var endRatio: Double = 1.0
    @State private var fadeInSec: Double = 0.0
    @State private var fadeOutSec: Double = 0.0
    @State private var normalizePeak: Bool = true
    @State private var applyDspChain: Bool = true
    @State private var exportStatus: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("音频波形编辑器", "Audio Waveform Editor"))
                        .font(.system(size: 20, weight: .bold))
                    Text(selectedURL?.lastPathComponent ?? (vm.currentTrack?.title ?? Loc.t("请选择或加载一首音频", "Select or load an audio track")))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(Loc.t("加载当前播放曲目", "Load Current Track")) {
                    if let url = vm.currentTrack?.fileURL {
                        loadWaveform(url: url)
                    }
                }
                .buttonStyle(.bordered)
                .disabled(vm.currentTrack == nil)

                Button(Loc.t("选择音频文件", "Open File")) {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.audio]
                    if panel.runModal() == .OK, let url = panel.url {
                        loadWaveform(url: url)
                    }
                }
                .buttonStyle(.borderedProminent)
            }

            // Dual-channel waveform preview + A-B selection overlay
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.black.opacity(0.28))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.1), lineWidth: 1))

                if waveformPeaks.isEmpty {
                    Text(Loc.t("点击右上角加载音频以生成波形概览", "Load an audio track above to render waveform"))
                        .foregroundColor(.secondary)
                } else {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Canvas { context, size in
                                let midY = size.height * 0.5
                                let count = waveformPeaks.count
                                let barW = max(1.5, size.width / CGFloat(count))
                                for i in 0..<count {
                                    let amp = min(max(waveformPeaks[i], 0.02), 1.0)
                                    let h = amp * size.height * 0.86
                                    let x = CGFloat(i) * barW
                                    let rect = CGRect(x: x, y: midY - h * 0.5, width: max(1.0, barW - 0.8), height: h)
                                    let ratio = Double(i) / Double(count)
                                    let inRange = ratio >= startRatio && ratio <= endRatio
                                    context.fill(Path(rect), with: .color(inRange ? Color(red: 0.30, green: 0.78, blue: 1.0) : Color.white.opacity(0.22)))
                                }
                            }

                            // A-B Region highlight
                            let xA = CGFloat(startRatio) * geo.size.width
                            let wAB = CGFloat(max(0.01, endRatio - startRatio)) * geo.size.width
                            Rectangle()
                                .fill(Color.blue.opacity(0.14))
                                .frame(width: wAB, height: geo.size.height)
                                .offset(x: xA)
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(12)
                }
            }
            .frame(height: 210)

            // A-B Trim & Export Controls
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 24) {
                    VStack(alignment: .leading) {
                        Text(String(format: "A 点起点: %.0f%%", startRatio * 100)).font(.system(size: 11, design: .monospaced))
                        Slider(value: $startRatio, in: 0...max(0.05, endRatio - 0.02))
                    }
                    VStack(alignment: .leading) {
                        Text(String(format: "B 点终点: %.0f%%", endRatio * 100)).font(.system(size: 11, design: .monospaced))
                        Slider(value: $endRatio, in: min(0.95, startRatio + 0.02)...1.0)
                    }
                }

                HStack(spacing: 24) {
                    VStack(alignment: .leading) {
                        Text(String(format: "淡入 (Fade In): %.1f s", fadeInSec)).font(.system(size: 11, design: .monospaced))
                        Slider(value: $fadeInSec, in: 0...5.0)
                    }
                    VStack(alignment: .leading) {
                        Text(String(format: "淡出 (Fade Out): %.1f s", fadeOutSec)).font(.system(size: 11, design: .monospaced))
                        Slider(value: $fadeOutSec, in: 0...5.0)
                    }
                }

                HStack(spacing: 20) {
                    Toggle(Loc.t("真峰值标准化 (-0.1 dBFS)", "Normalize (-0.1 dBFS)"), isOn: $normalizePeak)
                    Toggle(Loc.t("离线应用「声音增益与处理」信号链", "Apply Sound Gain & Processing Chain"), isOn: $applyDspChain)
                    Spacer()
                    Button(Loc.t("导出处理后 WAV", "Export Processed WAV")) {
                        exportProcessedWav()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedURL == nil)
                }

                if !exportStatus.isEmpty {
                    Text(exportStatus)
                        .font(.system(size: 12))
                        .foregroundColor(Color(red: 0.4, green: 0.85, blue: 1.0))
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            Spacer()
        }
        .padding(24)
        .onAppear {
            if selectedURL == nil, let url = vm.currentTrack?.fileURL {
                loadWaveform(url: url)
            }
        }
    }

    private func loadWaveform(url: URL) {
        selectedURL = url
        exportStatus = ""
        DispatchQueue.global(qos: .userInitiated).async {
            let peaks = vm.audioBridge.readWaveformPeaks(at: url, bucketCount: 240).map { $0.doubleValue }
            DispatchQueue.main.async {
                self.waveformPeaks = peaks
            }
        }
    }

    private func exportProcessedWav() {
        guard let src = selectedURL else { return }
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.wav]
        savePanel.nameFieldStringValue = src.deletingPathExtension().lastPathComponent + "_edited.wav"
        guard savePanel.runModal() == .OK, let dest = savePanel.url else { return }

        let totalDur = max(1.0, vm.duration)
        let sSec = startRatio * totalDur
        let eSec = endRatio * totalDur
        exportStatus = Loc.t("正在离线渲染导出...", "Rendering offline export...")

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try vm.audioBridge.exportWav(
                    from: src,
                    to: dest,
                    startSeconds: sSec,
                    endSeconds: eSec,
                    fadeInSeconds: fadeInSec,
                    fadeOutSeconds: fadeOutSec,
                    normalize: normalizePeak,
                    applyDsp: applyDspChain
                )
                DispatchQueue.main.async {
                    self.exportStatus = Loc.t("导出成功: \(dest.lastPathComponent)", "Exported: \(dest.lastPathComponent)")
                }
            } catch {
                DispatchQueue.main.async {
                    self.exportStatus = Loc.t("导出失败: \(error.localizedDescription)", "Export failed: \(error.localizedDescription)")
                }
            }
        }
    }
}
