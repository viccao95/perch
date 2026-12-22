import Foundation

enum InterfaceLanguage {
    static let key = "perch.language"
    static let choices = ["system", "zh-Hans", "en"]
    static let preference = UserDefaults.standard.string(forKey: key) ?? "system"
    static func usesEnglish(_ choice: String, preferred: [String]) -> Bool {
        let language = choices.contains(choice) && choice != "system" ? choice : preferred.first ?? "en"
        return !language.lowercased().hasPrefix("zh")
    }
    static let english = usesEnglish(preference, preferred: Locale.preferredLanguages)
    static let locale = Locale(identifier: english ? "en" : "zh-Hans")
    static let python = english ? "True" : "False"
}

func tr(_ chinese: String, _ english: String) -> String {
    InterfaceLanguage.english ? english : chinese
}
