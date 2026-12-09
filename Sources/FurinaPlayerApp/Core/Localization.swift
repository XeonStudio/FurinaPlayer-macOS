import Foundation

final class Loc {
    static var language: String = "zh-CN"

    static func t(_ zh: String, _ en: String) -> String {
        return language.hasPrefix("en") ? en : zh
    }
}
