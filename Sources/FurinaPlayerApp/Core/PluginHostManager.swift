import Foundation
import AVFoundation
import AudioToolbox
import AppKit
import SwiftUI

enum PluginFormat: String {
    case audioUnit = "AU / AUv3"
    case vst3 = "VST3"
}

struct DiscoveredAudioPlugin: Identifiable, Hashable {
    let id: String
    let name: String
    let manufacturer: String
    let format: PluginFormat
    let pathOrIdentifier: String
    let architectureInfo: String
    var componentSubType: UInt32 = 0
    var componentManufacturer: UInt32 = 0
    var componentType: UInt32 = 0
    var isEnabled: Bool = false
}

final class PluginHostManager: ObservableObject {
    @Published var discoveredPlugins: [DiscoveredAudioPlugin] = []
    @Published var rackPlugins: [DiscoveredAudioPlugin] = []
    @Published var isScanning: Bool = false

    func scanAllPlugins() {
        isScanning = true
        DispatchQueue.global(qos: .userInitiated).async {
            var results: [DiscoveredAudioPlugin] = []

            // 1. Scan macOS Native AudioUnits (AU / AUv3)
            let desc = AudioComponentDescription(
                componentType: kAudioUnitType_Effect,
                componentSubType: 0,
                componentManufacturer: 0,
                componentFlags: 0,
                componentFlagsMask: 0
            )
            let auComponents = AVAudioUnitComponentManager.shared().components(matching: desc)
            for comp in auComponents {
                let id = "au:\(comp.manufacturerName):\(comp.name):\(comp.audioComponentDescription.componentSubType)"
                let d = comp.audioComponentDescription
                results.append(DiscoveredAudioPlugin(
                    id: id,
                    name: comp.name,
                    manufacturer: comp.manufacturerName,
                    format: .audioUnit,
                    pathOrIdentifier: comp.name,
                    architectureInfo: "Native AUv3/AU",
                    componentSubType: d.componentSubType,
                    componentManufacturer: d.componentManufacturer,
                    componentType: d.componentType
                ))
            }

            // 2. Scan macOS VST3 Bundles (/Library/Audio/Plug-Ins/VST3 & ~/Library/Audio/Plug-Ins/VST3)
            let vstDirs = [
                "/Library/Audio/Plug-Ins/VST3",
                (NSHomeDirectory() as NSString).appendingPathComponent("Library/Audio/Plug-Ins/VST3")
            ]
            let fm = FileManager.default
            for dir in vstDirs {
                guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { continue }
                for entry in entries where entry.lowercased().hasSuffix(".vst3") {
                    let bundlePath = (dir as NSString).appendingPathComponent(entry)
                    let name = (entry as NSString).deletingPathExtension
                    let arch = Self.inspectVst3MachOArch(bundlePath: bundlePath, binaryName: name)
                    results.append(DiscoveredAudioPlugin(
                        id: "vst3:\(bundlePath)",
                        name: name,
                        manufacturer: "VST3 Bundle",
                        format: .vst3,
                        pathOrIdentifier: bundlePath,
                        architectureInfo: arch
                    ))
                }
            }

            DispatchQueue.main.async {
                self.discoveredPlugins = results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                self.isScanning = false
            }
        }
    }

    func addToRack(_ plugin: DiscoveredAudioPlugin) {
        if !rackPlugins.contains(where: { $0.id == plugin.id }) {
            var item = plugin
            item.isEnabled = true
            rackPlugins.append(item)
        }
    }

    func removeFromRack(_ plugin: DiscoveredAudioPlugin) {
        rackPlugins.removeAll { $0.id == plugin.id }
    }

    func toggleInRack(_ plugin: DiscoveredAudioPlugin) {
        if let idx = rackPlugins.firstIndex(where: { $0.id == plugin.id }) {
            rackPlugins[idx].isEnabled.toggle()
        }
    }

    func moveInRack(fromIndex: Int, direction: Int) {
        let target = fromIndex + direction
        guard rackPlugins.indices.contains(fromIndex), rackPlugins.indices.contains(target) else { return }
        rackPlugins.swapAt(fromIndex, target)
    }

    private var inspectorWindow: NSWindow?

    func openPluginEditor(_ plugin: DiscoveredAudioPlugin) {
        if plugin.format == .vst3 {
            let alert = NSAlert()
            alert.messageText = plugin.name
            alert.informativeText = "VST3 Bundle: \(plugin.pathOrIdentifier)\nArchitecture: \(plugin.architectureInfo)"
            alert.runModal()
            return
        }

        let desc = AudioComponentDescription(
            componentType: plugin.componentType,
            componentSubType: plugin.componentSubType,
            componentManufacturer: plugin.componentManufacturer,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        AVAudioUnit.instantiate(with: desc, options: []) { [weak self] unit, _ in
            DispatchQueue.main.async {
                guard let self = self, let unit = unit else { return }
                let params = unit.auAudioUnit.parameterTree?.allParameters ?? []
                let panelView = AudioUnitParameterSheetView(pluginName: plugin.name, parameters: params)
                let win = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
                    styleMask: [.titled, .closable, .resizable],
                    backing: .buffered,
                    defer: false
                )
                win.title = "\(plugin.name) — AU / AUv3 Parameters"
                win.contentViewController = NSHostingController(rootView: panelView)
                win.center()
                win.makeKeyAndOrderFront(nil)
                self.inspectorWindow = win
            }
        }
    }

    private static func inspectVst3MachOArch(bundlePath: String, binaryName: String) -> String {
        let macosDir = (bundlePath as NSString).appendingPathComponent("Contents/MacOS")
        let candidate = (macosDir as NSString).appendingPathComponent(binaryName)
        var binPath = candidate
        if !FileManager.default.fileExists(atPath: binPath),
           let files = try? FileManager.default.contentsOfDirectory(atPath: macosDir),
           let first = files.first {
            binPath = (macosDir as NSString).appendingPathComponent(first)
        }
        guard let fh = FileHandle(forReadingAtPath: binPath) else { return "Bundle" }
        defer { try? fh.close() }
        let header = fh.readData(ofLength: 4)
        guard header.count == 4 else { return "Unknown" }
        let magic = header.withUnsafeBytes { $0.load(as: UInt32.self) }
        switch magic {
        case 0xCAFEBABE, 0xBEBAFECA: return "Universal (x86_64+arm64)"
        case 0xFEEDFACF, 0xCFFAEDFE: return "64-bit Mach-O"
        default: return "Mach-O"
        }
    }
}

struct AudioUnitParameterSheetView: View {
    let pluginName: String
    let parameters: [AUParameter]
    @State private var values: [AUParameterAddress: Float] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(pluginName)
                .font(.system(size: 16, weight: .bold))
            if parameters.isEmpty {
                Text("This AudioUnit does not expose adjustable parameters.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(parameters, id: \.address) { param in
                            let val = Binding<Double>(
                                get: { Double(values[param.address] ?? param.value) },
                                set: { newVal in
                                    let f = Float(newVal)
                                    values[param.address] = f
                                    param.value = f
                                }
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(param.displayName).font(.system(size: 12, weight: .medium))
                                    Spacer()
                                    Text(String(format: "%.2f %@", values[param.address] ?? param.value, param.unitName ?? ""))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                                Slider(value: val, in: Double(param.minValue)...Double(max(param.maxValue, param.minValue + 0.001)))
                            }
                            .padding(8)
                            .background(Color.white.opacity(0.05))
                            .cornerRadius(8)
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(minWidth: 400, minHeight: 340)
        .preferredColorScheme(.dark)
    }
}
