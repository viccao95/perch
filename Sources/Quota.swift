import Cocoa
import SwiftUI

struct QuotaWindow: Decodable {
    let usedPercent: Double
    let windowDurationMins: Int?
    let resetsAt: Double?
    var left: Int { 100 - Int(max(0, min(100, usedPercent)).rounded()) }
    var label: String {
        guard let m = windowDurationMins else { return tr("当前周期","Current window") }
        if m == 10080 { return tr("每周","Weekly") }
        if m % 1440 == 0 { return tr("\(m/1440) 天", "\(m/1440)d") }
        if m % 60 == 0 { return tr("\(m/60) 小时", "\(m/60)h") }
        return tr("\(m) 分钟", "\(m) min")
    }
    var reset: String {
        guard let t = resetsAt else { return tr("暂未提供","Unavailable") }
        let f = DateFormatter()
        f.locale = InterfaceLanguage.locale
        f.dateFormat = tr("M 月 d 日 HH:mm","MMM d, HH:mm")
        return f.string(from: Date(timeIntervalSince1970:t))
    }
}
struct QuotaLimits: Decodable { let primary,secondary: QuotaWindow? }
struct QuotaReply: Decodable {
    func windows() throws -> [QuotaWindow] {
        guard let limits = rateLimitsByLimitId?["codex"] ?? rateLimits else { throw QuotaIssue.failed }
        let rows = [limits.primary, limits.secondary].compactMap { $0 }
        guard !rows.isEmpty else { throw QuotaIssue.failed }
        return rows
    }
    let rateLimits: QuotaLimits?
    let rateLimitsByLimitId: [String:QuotaLimits]?
}
enum QuotaIssue: Error { case missing, failed }
func queryQuota() throws -> [QuotaWindow] {
    let candidates = [
        "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
        "/Applications/Codex.app/Contents/Resources/codex",
        "/opt/homebrew/bin/codex", "/usr/local/bin/codex"
    ]
    guard let cli = candidates.first(where: FileManager.default.isExecutableFile(atPath:)) else { throw QuotaIssue.missing }
    let p = Process(), input = Pipe(), output = Pipe()
    p.executableURL = URL(fileURLWithPath:cli)
    p.arguments = ["app-server","--listen","stdio://"]
    p.currentDirectoryURL = FileManager.default.temporaryDirectory
    p.standardInput = input
    p.standardOutput = output
    p.standardError = FileHandle.nullDevice
    try p.run()
    let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline:.now()+25,execute:timeout)
    defer {
        timeout.cancel()
        try? input.fileHandleForWriting.close()
        if p.isRunning { p.terminate() }
        p.waitUntilExit()
    }
    func send(_ line:String) throws {
        try input.fileHandleForWriting.write(contentsOf:Data((line+"\n").utf8))
    }
    try send(#"{"method":"initialize","id":1,"params":{"clientInfo":{"name":"perch","version":"1.0"}}}"#)
    var buf = Data()
    while true {
        let chunk = output.fileHandleForReading.availableData
        if chunk.isEmpty { throw QuotaIssue.failed }
        buf.append(chunk)
        while let i = buf.firstIndex(of:10) {
            let line = Data(buf[..<i])
            buf.removeSubrange(...i)
            guard let obj = (try? JSONSerialization.jsonObject(with:line)) as? [String:Any],
                  let id = obj["id"] as? Int else { continue }
            guard let result = obj["result"] as? [String:Any] else { throw QuotaIssue.failed }
            if id == 1 {
                try send(#"{"method":"initialized","params":{}}"#)
                try send(#"{"method":"account/rateLimits/read","id":2}"#)
            } else if id == 2 {
                let r = try JSONDecoder().decode(QuotaReply.self,from:JSONSerialization.data(withJSONObject:result))
                return try r.windows()
            }
        }
    }
}
final class QuotaMonitor: NSObject {
    private weak var item: NSStatusItem?
    private weak var usageView: NSHostingView<QuotaCard>?
    private weak var refreshItem: NSMenuItem?
    private var card: QuotaCard { QuotaCard(rows: rows, last: last, error: errorText, busy: busy) }
    private var refreshTitle: String {
        busy ? tr("正在刷新…","Refreshing…") : tr("立即刷新额度","Refresh usage")
    }
    private var showPercent: Bool {
        !UserDefaults.standard.bool(forKey: "quota.hidePercent")
    }
    private var automatic: Bool {
        !UserDefaults.standard.bool(forKey: "quota.manualOnly")
    }
    var rows = [QuotaWindow]()
    var last: Date?
    var busy = false
    var errorText: String?
    func start(_ item: NSStatusItem) {
        self.item = item
        item.button?.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        Timer.scheduledTimer(withTimeInterval:900,repeats:true) { [weak self] _ in self?.poll() }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(wake(_:)),name:NSWorkspace.didWakeNotification,object:nil)
        render()
        poll()
    }
    private func poll() {
        if automatic { refresh() }
    }
    @objc func wake(_ note:Notification) {
        DispatchQueue.main.asyncAfter(deadline:.now()+6) { self.poll() }
    }
    @objc func refresh() {
        guard !busy else { return }
        busy = true
        render()
        DispatchQueue.global(qos:.utility).async {
            let result = Result { try queryQuota() }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let rows):
                    self.rows = rows
                    self.last = Date()
                    self.errorText = nil
                case .failure(let error):
                    self.errorText = error as? QuotaIssue == .missing ? tr("未找到 Codex CLI","Codex CLI not found") : tr("刷新失败，请检查网络和登录状态","Check your connection and Codex sign-in")
                }
                self.render()
            }
        }
    }
    private func render() {
        if let usageView {
            usageView.rootView = card
            usageView.frame.size = usageView.fittingSize
            refreshItem?.title = refreshTitle
            refreshItem?.action = busy ? nil : #selector(refresh)
            refreshItem?.menu?.update()
        }
        guard let item, let button = item.button else { return }
        let value = rows.map(\.left).min().map { "\($0)%" } ?? (busy ? "…" : "—")
        let visible = showPercent && (automatic || last != nil || busy || errorText != nil)
        item.length = visible ? NSStatusItem.variableLength : NSStatusItem.squareLength
        button.imagePosition = visible ? .imageLeading : .imageOnly
        button.title = visible ? " " + value + (errorText == nil ? "" : " !") : ""
        button.toolTip = "Perch · " + (errorText ?? tr("Codex 剩余额度 ","Codex remaining ") + value)
        button.setAccessibilityLabel(button.toolTip)
    }

    @objc private func togglePercent() {
        UserDefaults.standard.set(showPercent, forKey: "quota.hidePercent")
        render()
    }
    @objc private func toggleAuto() {
        UserDefaults.standard.set(automatic, forKey: "quota.manualOnly")
        render()
        poll()
    }
    @objc private func dashboard() {
        NSWorkspace.shared.open(URL(string:"https://chatgpt.com/codex/settings/usage")!)
    }
    func append(to menu: NSMenu) {
        let card = NSHostingView(rootView: self.card)
        usageView = card
        card.frame.size = card.fittingSize
        let header = NSMenuItem()
        header.view = card
        menu.addItem(header)
        let refreshItem = menu.addItem(withTitle: refreshTitle,
                                       action: busy ? nil : #selector(refresh), keyEquivalent:"r")
        self.refreshItem = refreshItem
        refreshItem.target = self
        menu.addItem(withTitle: tr("查看用量面板","Open usage dashboard"), action:#selector(dashboard), keyEquivalent:"").target = self
        menu.addItem(.separator())
    }
    func addSettings(to menu: NSMenu) {
        let percent = menu.addItem(withTitle: tr("菜单栏显示剩余百分比","Show remaining % in menu bar"), action:#selector(togglePercent), keyEquivalent:"")
        percent.target = self
        percent.state = showPercent ? .on : .off
        let auto = menu.addItem(withTitle: tr("每 15 分钟刷新额度","Refresh usage every 15 minutes"), action:#selector(toggleAuto), keyEquivalent:"")
        auto.target = self
        auto.state = automatic ? .on : .off
    }
}

struct QuotaCard: View {
    let rows: [QuotaWindow]
    let last: Date?
    let error: String?
    let busy: Bool

    private func updated(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = InterfaceLanguage.locale
        formatter.dateFormat = tr("MM/dd HH:mm","MMM d, HH:mm")
        return formatter.string(from: date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("Codex · 账户额度","Codex usage")).fontWeight(.semibold)
                Spacer()
                if busy {
                    Text(tr("正在刷新…","Refreshing…")).foregroundStyle(.secondary)
                } else if let last {
                    Text(tr("更新于 ","Updated ") + updated(last))
                        .foregroundStyle(.secondary).font(.system(size: 11))
                }
            }
            if let error {
                Label(error, systemImage:"exclamationmark.triangle").foregroundStyle(.orange).font(.system(size:12))
            } else if rows.isEmpty && !busy {
                Text(tr("点按下方刷新额度","Refresh below to check usage")).foregroundStyle(.secondary)
            }
            ForEach(rows.indices, id: \.self) { i in
                let row = rows[i]
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(row.label)
                        Spacer()
                        Text(tr("剩余 \(row.left)%","\(row.left)% left")).fontWeight(.semibold)
                        Text(tr("已用 \(100-row.left)%","\(100-row.left)% used")).foregroundStyle(.secondary)
                    }
                    GeometryReader { box in
                        Capsule().fill(Color.secondary.opacity(0.17)).overlay(alignment:.leading) {
                            Capsule().fill(row.left <= 10 ? Color.red : .orange)
                                .frame(width: box.size.width * CGFloat(row.left) / 100)
                        }
                    }.frame(height: 5)
                    Text(tr("重置时间  ","Resets  ") + row.reset).foregroundStyle(.secondary).font(.system(size:11))
                }
            }
            if rows.count > 1 {
                Text(tr("菜单栏取各周期最低剩余比例","Menu bar shows the lowest remaining %")).font(.system(size:11)).foregroundStyle(.secondary)
            }
        }
        .font(.system(size:13)).monospacedDigit()
        .padding(.horizontal, 17).padding(.vertical, 10)
        .frame(width: 300).fixedSize()
    }
}
