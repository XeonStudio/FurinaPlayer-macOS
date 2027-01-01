import Foundation

enum AppVersionInfo {
    static let shortVersion = "1.15.01.000"
    static let buildNumber = "1223"
    static let fullTag = "v1.15.01.000.1223"
    static var displayString: String {
        Loc.t(
            "FurinaPlayer macOS v1.15.01.000.1223（第 15 次迭代 · 1 项新增功能 · 0 项修复 · 12-23 编译）",
            "FurinaPlayer macOS v1.15.01.000.1223 (Iteration 15 · 1 Feature · 0 Fixes · Dec 23 Build)"
        )
    }
}
