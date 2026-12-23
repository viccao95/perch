import Foundation

@main struct QuotaTests {
    static func main() throws {
        func parse(_ json: String) throws -> [QuotaWindow] {
            try JSONDecoder().decode(QuotaReply.self, from: Data(json.utf8)).windows()
        }
        let weekly = try parse(#"{"rateLimits":{"secondary":{"usedPercent":14,"windowDurationMins":10080}}}"#)
        precondition(weekly.count == 1 && weekly[0].left == 86)
        let en = CommandLine.arguments.last == "en"
        precondition(weekly[0].label == (en ? "Weekly" : "每周"))
        precondition(weekly[0].reset == (en ? "Unavailable" : "暂未提供"))
        let rows = try parse(#"{"rateLimits":{"primary":{"usedPercent":95}},"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":8.8,"windowDurationMins":300},"secondary":{"usedPercent":31,"resetsAt":1800000000}}}}"#)
        precondition(rows.map(\.left) == [91, 69])
        precondition(rows[0].label == (en ? "5h" : "5 小时"))
        precondition(rows[1].reset != weekly[0].reset)
        let windows = try parse(#"{"rateLimits":{"primary":{"usedPercent":20,"windowDurationMins":300,"resetsAt":1800000000},"secondary":{"usedPercent":45,"windowDurationMins":10080,"resetsAt":1800100000}}}"#)
        precondition(longestWindow(windows)?.windowDurationMins == 10080)
        precondition(longestWindow(weekly) == nil)
        let edge = try parse(#"{"rateLimits":{"primary":{"usedPercent":101},"secondary":{"usedPercent":-9}}}"#)
        precondition(edge.map(\.left) == [0, 100])
        precondition((try? parse(#"{"rateLimits":{}}"#)) == nil)
        precondition(InterfaceLanguage.usesEnglish("system", preferred:["en-US"]))
        precondition(!InterfaceLanguage.usesEnglish("system", preferred:["zh-Hans-CN"]))
        precondition(InterfaceLanguage.usesEnglish("en", preferred:["zh-Hans"]))
        print("Quota and language checks passed", en ? "en" : "zh")
    }
}
