import Foundation

enum AppVersionInfo {
    static let shortVersion = "1.12.00.001"
    static let buildNumber = "1215"
    static let fullTag = "v1.12.00.001.1215"
    static var displayString: String {
        Loc.t(
            "FurinaPlayer macOS v1.12.00.001.1215（第 12 次迭代 · 0 项新增功能 · 1 项修复 · 12-15 编译）",
            "FurinaPlayer macOS v1.12.00.001.1215 (Iteration 12 · 0 Features · 1 Fix · Dec 15 Build)"
        )
    }
}
