import SwiftUI
import AVFoundation
import AppKit
import UniformTypeIdentifiers

struct ConverterView: View {
    @ObservedObject var vm: PlayerViewModel
    @State private var selectedSection = 0 // 0 = Converter, 1 = Hearing Test
    @State private var sourceFileURL: URL?
    @State private var convertStatus: String = ""
    @State private var targetFormat: String = "wav"

    // 9-band Pure-Tone Hearing Test (125Hz - 16kHz)
    private let testFreqs: [Double] = [125, 250, 500, 1000, 2000, 4000, 8000, 12000, 16000]
    @State private var thresholdsDb: [Double] = [Double](repeating: 0.0, count: 9)
    @State private var activeFreqIdx: Int?
    @State private var toneEngine: AVAudioEngine?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(Loc.t("格式转换与黄金听感测听", "Format Converter & Hearing Test"))
                    .font(.system(size: 20, weight: .bold))
                Spacer()
                Picker("", selection: $selectedSection) {
                    Text(Loc.t("格式转换工作台", "Format Converter")).tag(0)
                    Text(Loc.t("9 频点纯音测听", "Pure-Tone Hearing Test")).tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
            }

            if selectedSection == 0 {
                converterSection
            } else {
                hearingTestSection
            }

            Spacer()
        }
        .padding(24)
        .onDisappear { stopTone() }
    }

    private var converterSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Loc.t("支持标准音频转码为无损 WAV，以及识别加密音频容器头（.ncm / .mgg / .mflac / .kgm / .vpr / .kwm）。", "Convert audio to lossless WAV and inspect encrypted container headers (.ncm/.mgg/.mflac/.kgm/.vpr/.kwm)."))
                .font(.system(size: 12))
                .foregroundColor(.secondary)

            HStack(spacing: 12) {
                Button(Loc.t("选择源文件", "Choose Source File")) {
                    let panel = NSOpenPanel()
                    if panel.runModal() == .OK, let url = panel.url {
                        sourceFileURL = url
                        convertStatus = inspectContainer(url: url)
                    }
                }
                .buttonStyle(.bordered)

                if let url = sourceFileURL {
                    Text(url.lastPathComponent)
                        .font(.system(size: 12, weight: .medium))
                }

                Spacer()

                Picker("", selection: $targetFormat) {
                    Text("WAV").tag("wav")
                    Text("DSF (SDM)").tag("dsf")
                    Text("DoP WAV").tag("dop")
                    Text("FLAC").tag("flac")
                    Text("MP3").tag("mp3")
                }
                .pickerStyle(.segmented)
                .frame(width: 310)

                Button(Loc.t("开始解密 / 转码", "Decrypt / Convert")) {
                    convertAudio()
                }
                .buttonStyle(.borderedProminent)
                .disabled(sourceFileURL == nil)
            }

            if !convertStatus.isEmpty {
                Text(convertStatus)
                    .font(.system(size: 12))
                    .foregroundColor(Color(red: 0.4, green: 0.85, blue: 1.0))
            }
        }
        .padding(18)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var hearingTestSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Loc.t("点击各频点播放纯音并调节刚好听清的补偿阈值（dB），完成后可一键生成 10 段 EQ 黄金听感曲线。", "Click each frequency to audition a pure tone, adjust threshold (dB), then generate a 10-band EQ compensation curve."))
                .font(.system(size: 12))
                .foregroundColor(.secondary)

            HStack(spacing: 10) {
                ForEach(0..<9, id: \.self) { idx in
                    VStack(spacing: 6) {
                        Button(activeFreqIdx == idx ? Loc.t("停止", "Stop") : "\(Int(testFreqs[idx]))") {
                            if activeFreqIdx == idx {
                                stopTone()
                            } else {
                                playTone(freq: testFreqs[idx], idx: idx)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Text(String(format: "%+.0f dB", thresholdsDb[idx]))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)

                        Slider(value: $thresholdsDb[idx], in: -12...12)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.04))
            .cornerRadius(12)

            HStack {
                Spacer()
                Button(Loc.t("生成并应用 10 段 EQ 黄金听感", "Apply 10-Band EQ Compensation")) {
                    applyHearingCompensation()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private func inspectContainer(url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "ncm" {
            return Loc.t("检测到网易云加密容器 .ncm：点击右侧按钮可直接解密并转码。", "Detected NetEase .ncm container: ready for AES/RC4 decryption.")
        }
        let encryptedExts = ["mgg", "mflac", "kgm", "vpr", "kwm"]
        if encryptedExts.contains(ext) {
            return Loc.t("检测到加密音频容器 .\(ext)：当前版本支持原生 .ncm 解密，其余容器需外部解密工具。", "Detected encrypted container .\(ext): native decryption currently supports .ncm.")
        }
        let ffNote = NcmDecryptor.locateFfmpeg() != nil ? "FFmpeg + CoreAudio" : "CoreAudio WAV"
        return Loc.t("标准音频文件 (\(ext.uppercased()))，可用引擎：\(ffNote)。", "Standard audio (\(ext.uppercased())), engine: \(ffNote).")
    }

    private func convertAudio() {
        guard let src = sourceFileURL else { return }
        let ext = src.pathExtension.lowercased()

        if ext == "ncm" {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.prompt = Loc.t("选择解密输出目录", "Choose Output Directory")
            guard panel.runModal() == .OK, let outDir = panel.url else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let decryptedURL = try NcmDecryptor.decryptNcm(at: src, toDirectory: outDir)
                    DispatchQueue.main.async {
                        convertStatus = Loc.t("NCM 解密成功: \(decryptedURL.lastPathComponent)", "NCM Decrypted: \(decryptedURL.lastPathComponent)")
                    }
                } catch {
                    DispatchQueue.main.async {
                        convertStatus = Loc.t("NCM 解密失败: \(error.localizedDescription)", "NCM Decrypt failed: \(error.localizedDescription)")
                    }
                }
            }
            return
        }

        let fileExt = targetFormat == "dop" ? "wav" : targetFormat
        let suffix = targetFormat == "dop" ? "_dop_dsd.wav" : "_converted.\(fileExt)"
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = src.deletingPathExtension().lastPathComponent + suffix
        guard savePanel.runModal() == .OK, let dest = savePanel.url else { return }

        if targetFormat == "dsf" {
            convertStatus = Loc.t("正在执行 SDM 1-bit DSF 调制编码...", "Encoding 1-bit DSF via SDM...")
            var cfg = vm.buildCurrentDspConfig()
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try vm.audioBridge.exportDsf(from: src, to: dest, configPtr: &cfg)
                    DispatchQueue.main.async {
                        convertStatus = Loc.t("DSF 1-bit 转换完成: \(dest.lastPathComponent)", "DSF 1-bit Exported: \(dest.lastPathComponent)")
                    }
                } catch {
                    DispatchQueue.main.async {
                        convertStatus = Loc.t("DSF 转换失败: \(error.localizedDescription)", "DSF Failed: \(error.localizedDescription)")
                    }
                }
            }
            return
        }

        if targetFormat == "dop" {
            convertStatus = Loc.t("正在封装 24-bit DoP (0x05/0xFA)...", "Encoding 24-bit DoP WAV...")
            var cfg = vm.buildCurrentDspConfig()
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try vm.audioBridge.exportDopWav(from: src, to: dest, configPtr: &cfg)
                    DispatchQueue.main.async {
                        convertStatus = Loc.t("DoP 封装完成: \(dest.lastPathComponent)", "DoP WAV Exported: \(dest.lastPathComponent)")
                    }
                } catch {
                    DispatchQueue.main.async {
                        convertStatus = Loc.t("DoP 转换失败: \(error.localizedDescription)", "DoP Failed: \(error.localizedDescription)")
                    }
                }
            }
            return
        }

        if targetFormat == "wav" {
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try vm.audioBridge.exportWav(from: src, to: dest, startSeconds: 0, endSeconds: 0, fadeInSeconds: 0, fadeOutSeconds: 0, normalize: false, applyDsp: false)
                    DispatchQueue.main.async {
                        convertStatus = Loc.t("WAV 转码完成: \(dest.lastPathComponent)", "WAV Converted: \(dest.lastPathComponent)")
                    }
                } catch {
                    DispatchQueue.main.async {
                        convertStatus = Loc.t("转码失败: \(error.localizedDescription)", "Failed: \(error.localizedDescription)")
                    }
                }
            }
            return
        }

        guard let ffmpegPath = NcmDecryptor.locateFfmpeg() else {
            convertStatus = Loc.t("未检测到 ffmpeg，当前仅支持原生无损 WAV 转码。", "FFmpeg not found; only native WAV conversion is available.")
            return
        }

        convertStatus = Loc.t("正在调用 FFmpeg 转码...", "Transcoding via FFmpeg...")
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: ffmpegPath)
            proc.arguments = ["-y", "-i", src.path, dest.path]
            do {
                try proc.run()
                proc.waitUntilExit()
                DispatchQueue.main.async {
                    if proc.terminationStatus == 0 {
                        convertStatus = Loc.t("转码完成: \(dest.lastPathComponent)", "Converted: \(dest.lastPathComponent)")
                    } else {
                        convertStatus = Loc.t("FFmpeg 转码退出码 \(proc.terminationStatus)", "FFmpeg exited with \(proc.terminationStatus)")
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    convertStatus = Loc.t("启动 FFmpeg 失败: \(error.localizedDescription)", "Failed to launch FFmpeg: \(error.localizedDescription)")
                }
            }
        }
    }

    private func playTone(freq: Double, idx: Int) {
        stopTone()
        let engine = AVAudioEngine()
        let sr = 48000.0
        var phase = 0.0
        let step = 2.0 * Double.pi * freq / sr
        let gain = Float(pow(10.0, (thresholdsDb[idx] - 18.0) / 20.0))

        let srcNode = AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let sample = Float(sin(phase)) * gain
                phase += step
                if phase > 2.0 * Double.pi { phase -= 2.0 * Double.pi }
                for buf in abl {
                    let ptr = buf.mData?.assumingMemoryBound(to: Float.self)
                    ptr?[frame] = sample
                }
            }
            return noErr
        }
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)!
        engine.attach(srcNode)
        engine.connect(srcNode, to: engine.mainMixerNode, format: fmt)
        try? engine.start()
        toneEngine = engine
        activeFreqIdx = idx
    }

    private func stopTone() {
        toneEngine?.stop()
        toneEngine = nil
        activeFreqIdx = nil
    }

    private func applyHearingCompensation() {
        stopTone()
        vm.settings.dsp.eqEnabled = true
        var mapped = [Float](repeating: 0, count: 10)
        mapped[0] = Float(thresholdsDb[0]) * 0.5
        for i in 1...9 {
            mapped[i] = Float(thresholdsDb[min(i - 1, 8)])
        }
        vm.settings.dsp.eqBands = mapped
        vm.saveAndSyncDsp()
        vm.selectedTab = .dsp
    }
}
