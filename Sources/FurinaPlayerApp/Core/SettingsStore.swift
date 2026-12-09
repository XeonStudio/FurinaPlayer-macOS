import Foundation

final class SettingsStore {
    static let shared = SettingsStore()

    let appSupportFolder: URL
    let settingsFileURL: URL
    let databaseFileURL: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        self.appSupportFolder = base.appendingPathComponent("FurinaPlayer", isDirectory: true)
        try? FileManager.default.createDirectory(at: appSupportFolder, withIntermediateDirectories: true)
        self.settingsFileURL = appSupportFolder.appendingPathComponent("settings.json")
        self.databaseFileURL = appSupportFolder.appendingPathComponent("library.db")
    }

    func load() -> AppSettingsModel {
        guard let data = try? Data(contentsOf: settingsFileURL),
              let decoded = try? JSONDecoder().decode(AppSettingsModel.self, from: data) else {
            return AppSettingsModel()
        }
        return decoded
    }

    func save(_ model: AppSettingsModel) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(model) {
            try? data.write(to: settingsFileURL, options: .atomic)
        }
    }
}
