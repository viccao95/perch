import Cocoa
import SwiftUI
import Network
import Combine

final class MacPath:ObservableObject {
 private let monitor=NWPathMonitor()
 @Published var available:Bool?
 func start(){
  monitor.pathUpdateHandler={ [weak self] path in
   self?.available=path.status == .satisfied ? true:path.status == .unsatisfied ? false:nil
  }
  monitor.start(queue:.main)
 }
 deinit {monitor.cancel()}
}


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
struct QuotaLimits: Decodable { let primary,secondary: QuotaWindow?; let planType:String? }
struct QuotaReply: Decodable {
    let accountId:String?
    func windows() throws -> [QuotaWindow] {
        guard let limits = rateLimitsByLimitId?["codex"] ?? rateLimits else { throw QuotaIssue.format }
        let rows = [limits.primary, limits.secondary].compactMap { $0 }
        guard !rows.isEmpty else { throw QuotaIssue.format }
        return rows
    }
    let rateLimits: QuotaLimits?
    let rateLimitsByLimitId: [String:QuotaLimits]?
}
enum QuotaIssue: Error {
    case missing, failed, timeout, network, service, signIn, limited, format

    // Never surface raw server messages. They can contain URLs or account details.
    static func rpc(_ error:[String:Any])->Self {
        let text=(error["message"] as? String ?? "").lowercased()
        let code=error["code"] as? Int
        func matches(_ pattern:String)->Bool { text.range(of:pattern,options:.regularExpression) != nil }
        if code==401 || matches(#"\b401\b|unauthorized|not logged in|login required|sign.in required|token expired"#) {return .signIn}
        if code==429 || matches(#"\b429\b|too many requests"#) {return .limited}
        if matches("timed out|timeout|deadline exceeded") {return .timeout}
        if (500...599).contains(code ?? 0) || matches(#"\b5\d\d\b|service unavailable"#) {return .service}
        if matches("network|connection|dns|sending request|offline") {return .network}
        return .failed
    }
    var message:String {
        switch self {
        case .missing:return tr("未找到 Codex CLI","Codex CLI not found")
        case .signIn:return tr("请重新登录 Codex","Sign in to Codex again")
        case .limited:return tr("请求过于频繁，请稍后刷新","Too many requests. Try later.")
        case .network:return tr("无法连接额度服务","Cannot reach usage service")
        case .timeout:return tr("额度查询超时","Usage request timed out")
        case .service:return tr("额度服务暂时不可用","Usage service unavailable")
        case .format:return tr("未读到可用的额度数据","No usable quota data")
        case .failed:return tr("额度刷新未完成","Usage refresh failed")
        }
    }
}
struct QuotaRecovery {
    private var offline=false
    mutating func reconnected(_ connected:Bool,automatic:Bool)->Bool {
        defer {offline = !connected}
        return automatic && offline && connected
    }
    private var attempt=0
    mutating func reset() {attempt=0}
    mutating func delay(for issue:QuotaIssue,automatic:Bool)->Int? {
        let delays=[10,30,60]
        guard automatic,[.timeout,.network,.service,.failed].contains(issue),attempt<delays.count else{return nil}
        defer {attempt+=1}
        return delays[attempt]
    }
}
struct CacheBreakdown:View {
    let input:Int
    let cached:Int?
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(tr("输入缓存命中率","Cached share of input"))
                Spacer()
                if let cached,input>0,(0...input).contains(cached) {
                    Text(String(format:"%.1f%%",100*Double(cached)/Double(input))).fontWeight(.semibold)
                } else { Text("—") }
            }
            if let cached,input>=0,(0...input).contains(cached) {
                GeometryReader { box in
                    Capsule().fill(Color.secondary.opacity(0.17)).overlay(alignment:.leading) {
                        Capsule().fill(Color.teal).frame(width:box.size.width * CGFloat(cached) / CGFloat(max(1,input)))
                    }
                }.frame(height:4)
                HStack {
                    Text(tr("命中 ","Cached ")+cached.formatted())
                    Spacer(minLength:4)
                    Text(tr("未命中 ","Uncached ")+(input-cached).formatted())
                }.foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
            }
        }.font(.system(size:11)).monospacedDigit()
    }
}

enum TokenPython {
    struct Failure: Error { let status: Int32 }
    static func issue(_ status: Int32, remote: Bool) -> String {
        if status == 69 {
            return remote ? tr("远程 Python 不可用","Remote Python unavailable")
                          : tr("本机 Python 不可用","Local Python unavailable")
        }
        if remote && status == 255 { return tr("SSH 连接失败","SSH connection failed") }
        return tr("Token 记录读取失败","Token read failed")
    }

    // Probe inside the child so neither Xcode nor a failed probe blocks the UI or reads the payload.
    static func configure(_ process: Process, arguments: [String],
                          primary: String = "/usr/bin/python3",
                          fallback: String = "/Library/Developer/CommandLineTools/usr/bin/python3") {
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        let launch = """
        for python in "$1" "$2"; do
            if "$python" -I -B -c 'import sqlite3, gzip, json' </dev/null >/dev/null 2>&1; then
                shift 2
                exec "$python" -I -B "$@"
            fi
        done
        exit 69
        """
        process.arguments = ["-c", launch, "perch-tokens", primary, fallback] + arguments
    }
}

struct CycleUsage: Decodable {
    var cached:Int? = nil
    let input, output: Int
    let models: [String:Int]
    let partial: Bool
    var total: Int { input + output }

    static func read(_ account:String?, _ user:String?, _ window:QuotaWindow?) throws -> CycleUsage? {
        guard let account, let user, let duration=window?.windowDurationMins, duration>0,
              let end=window?.resetsAt, end>Date().timeIntervalSince1970,
              let script=Bundle.main.url(forResource:"cycle",withExtension:"py") else {return nil}
        let p=Process(), input=Pipe(), output=Pipe()
        TokenPython.configure(p, arguments:[script.path])
        p.standardInput=input; p.standardOutput=output; p.standardError=FileHandle.nullDevice
        let params:[String:Any]=["account":account,"user":user,"start":end-Double(duration)*60,"end":end]
        let data=try JSONSerialization.data(withJSONObject:params)
        try p.run()
        let timeout=DispatchWorkItem {if p.isRunning {p.terminate()}}
        DispatchQueue.global().asyncAfter(deadline:.now()+20,execute:timeout)
        defer {timeout.cancel();try? input.fileHandleForWriting.close()}
        try input.fileHandleForWriting.write(contentsOf:data)
        try input.fileHandleForWriting.close()
        let bytes=output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus==0 else{throw TokenPython.Failure(status:p.terminationStatus)}
        let result=try JSONDecoder().decode(Self.self,from:bytes)
        guard result.input>=0,result.output>=0,result.input<=Int.max-result.output,!result.models.isEmpty else{return nil}
        return result
    }
}
struct QuotaSnapshot {
    let rows:[QuotaWindow]
    let plan:String?
    let usage:CycleUsage?
    var cycleIssue:String? = nil
}
func longestWindow(_ rows:[QuotaWindow])->QuotaWindow? {
    rows.filter{$0.resetsAt != nil && ($0.windowDurationMins ?? 0)>0}
        .max{($0.windowDurationMins ?? 0)<($1.windowDurationMins ?? 0)}
}
func codexCLI(applications:[URL],exists:(String)->Bool)->String? {
    let candidates = applications.flatMap { folder in
        ["ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
         "Codex.app/Contents/Resources/codex"].map {folder.appendingPathComponent($0).path}
    } + ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
    return candidates.first(where:exists)
}
func queryQuota() throws -> QuotaSnapshot {
    let fm=FileManager.default
    let apps=[URL(fileURLWithPath:"/Applications"),fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    guard let cli=codexCLI(applications:apps,exists:fm.isExecutableFile(atPath:)) else {throw QuotaIssue.missing}
    let p = Process(), input = Pipe(), output = Pipe()
    p.executableURL = URL(fileURLWithPath:cli)
    p.arguments = ["app-server","--listen","stdio://"]
    p.currentDirectoryURL = FileManager.default.temporaryDirectory
    p.standardInput = input
    p.standardOutput = output
    p.standardError = FileHandle.nullDevice
    try p.run()
    let deadline=DispatchTime.now()+25
    let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline:deadline,execute:timeout)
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
    var user:String?
    var buf = Data()
    while true {
        let chunk = output.fileHandleForReading.availableData
        if chunk.isEmpty { throw DispatchTime.now() >= deadline ? QuotaIssue.timeout : QuotaIssue.failed }
        buf.append(chunk)
        while let i = buf.firstIndex(of:10) {
            let line = Data(buf[..<i])
            buf.removeSubrange(...i)
            guard let obj = (try? JSONSerialization.jsonObject(with:line)) as? [String:Any],
                  let id = obj["id"] as? Int else { continue }
            if let error=obj["error"] as? [String:Any] {
                // Older servers can omit the optional account identity method.
                if id != 3 || error["code"] as? Int != -32601 {throw QuotaIssue.rpc(error)}
            }
            if id == 3 {
                user = (obj["result"] as? [String:Any])?["userId"] as? String
                try send(#"{"method":"account/rateLimits/read","id":2}"#)
                continue
            }
            guard let result = obj["result"] as? [String:Any] else { throw QuotaIssue.failed }
            if id == 1 {
                try send(#"{"method":"initialized","params":{}}"#)
                try send(#"{"method":"account/read","id":3,"params":{"refreshToken":false}}"#)
            } else if id == 2 {
                guard let r = try? JSONDecoder().decode(QuotaReply.self,from:JSONSerialization.data(withJSONObject:result)) else {throw QuotaIssue.format}
                let rows=try r.windows()
                var usage:CycleUsage?
                var issue:String?
                do { usage=try CycleUsage.read(r.accountId,user,longestWindow(rows)) }
                catch { issue=TokenPython.issue((error as? TokenPython.Failure)?.status ?? 1,remote:false) }
                let plan=r.rateLimitsByLimitId?["codex"]?.planType ?? r.rateLimits?.planType
                return QuotaSnapshot(rows:rows,plan:plan,usage:usage,cycleIssue:issue)
            }
        }
    }
}
final class QuotaMonitor: NSObject, ObservableObject {
    let path=MacPath()
    private var pathObserver:AnyCancellable?
    private var recovery=QuotaRecovery()
    private var pending:Timer?
    private weak var item: NSStatusItem?
    private weak var usageView: NSHostingView<QuotaCard>?
    private weak var refreshItem: NSMenuItem?
    private var plan:String?
    private var cycle:CycleUsage?
    private var cycleIssue:String?
    var card: QuotaCard { QuotaCard(rows: rows, last: last, error: errorText, busy: busy,plan:plan,cycle:cycle,cycleIssue:cycleIssue,retryAt:pending?.fireDate,onRefresh:{[weak self] in self?.refresh()}) }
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
        pathObserver=path.$available.compactMap{$0}.removeDuplicates().sink{[weak self] available in
            guard let self else{return}
            let enabled=self.automatic
            if self.recovery.reconnected(available,automatic:enabled) {self.refresh()}
        }
        path.start()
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
    private func cancelRetry() {
        pending?.invalidate()
        pending=nil
        recovery.reset()
    }
    @objc func refresh() {
        guard !busy else {return}
        cancelRetry()
        request()
    }
    private func request() {
        guard !busy else{return}
        busy=true
        render()
        DispatchQueue.global(qos:.utility).async {
            let result=Result {try queryQuota()}
            DispatchQueue.main.async {self.finish(result,automatic:self.automatic)}
        }
    }
    func finish(_ result:Result<QuotaSnapshot,Error>,automatic:Bool) {
        busy=false
        switch result {
        case .success(let snapshot):
            cancelRetry()
            rows=snapshot.rows
            cycle=snapshot.usage
            cycleIssue=snapshot.cycleIssue
            plan=snapshot.plan
            last=Date()
            errorText=nil
        case .failure(let error):
            let issue=error as? QuotaIssue ?? .failed
            if issue == .signIn {
                rows=[];cycle=nil;plan=nil;cycleIssue=nil;last=nil
            }
            errorText=issue.message
            if let delay=recovery.delay(for:issue,automatic:automatic) {
                let timer=Timer(timeInterval:Double(delay),repeats:false){[weak self] _ in
                    guard let self else{return}
                    self.pending=nil
                    if self.automatic {self.request()}
                }
                pending=timer
                RunLoop.main.add(timer,forMode:.common)
            }
        }
        render()
    }
    var remaining:String {
        if let value=rows.map(\.left).min() {return "\(value)%"+(errorText==nil ? "":" !")}
        return busy ? "…" : errorText==nil ? "—":"!"
    }
    private func render() {
        objectWillChange.send()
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
        cancelRetry()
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
    @objc private func chooseTokenizer(_ item:NSMenuItem) {
        guard let value=item.representedObject as? String else{return}
        UserDefaults.standard.set(value,forKey:"perch.tokenizer")
        item.menu?.items.forEach{$0.state = $0 === item ? .on:.off}
    }
    func addSettings(to menu: NSMenu) {
        let selector=menu.addItem(withTitle:tr("本地估算词表","Token estimator"),action:nil,keyEquivalent:"")
        let choices=NSMenu()
        selector.submenu=choices
        let current=UserDefaults.standard.string(forKey:"perch.tokenizer") ?? "auto"
        for mode in ["auto","o200k","cl100k"] {
            let title=mode=="auto" ? tr("按模型自动选择","Automatic by model"):mode+"_base"
            let option=choices.addItem(withTitle:title,action:#selector(chooseTokenizer(_:)),keyEquivalent:"")
            option.representedObject=mode
            option.target=self
            option.state = mode==current ? .on:.off
        }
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
    var plan:String?
    var cycle:CycleUsage?
    var cycleIssue:String? = nil
    var retryAt:Date?
    var onRefresh:(()->Void)?
    private func compact(_ n:Int)->String {
        if n>=1000000 {return String(format:"%.2fM",Double(n)/1000000)}
        if n>=1000 {return String(format:"%.1fK",Double(n)/1000)}
        return String(n)
    }
    @ViewBuilder private var breakdown:some View {
        if let window=longestWindow(rows) {
            Divider()
            HStack {
                Text(tr("本机 · ","This Mac · ")+window.label)
                Spacer()
                if let cycle {
                    Text(cycle.total.formatted()+" tokens").fontWeight(.semibold)
                } else {
                    Text(cycleIssue ?? tr("暂无用量记录","No records")).foregroundStyle(.secondary)
                }
            }.lineLimit(1).minimumScaleFactor(0.84)
            if let cycle {
                HStack {
                    Text(tr("输入 ","Input ")+compact(cycle.input))
                    Spacer()
                    Text(tr("输出 ","Output ")+compact(cycle.output))
                }.font(.system(size:11)).foregroundStyle(.secondary)
                CacheBreakdown(input:cycle.input,cached:cycle.cached)
                let ranked=cycle.models.keys.sorted{cycle.models[$0,default:0]>cycle.models[$1,default:0]}
                ForEach(Array(ranked.prefix(4)),id:\.self){name in
                    HStack {
                        Text(name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(compact(cycle.models[name,default:0]))
                    }.font(.system(size:12))
                }
                if ranked.count>4 {
                    HStack {
                        Text(tr("其他模型","Other models"))
                        Spacer()
                        Text(compact(ranked.dropFirst(4).reduce(0){$0+cycle.models[$1,default:0]}))
                    }.font(.system(size:12))
                }
                Text(cycle.partial ? tr("记录不完整 · 仅供参考","Partial records · for reference") : tr("仅统计本机记录，非套餐扣费量","Local records only · not billed usage"))
                    .font(.system(size:11)).foregroundStyle(.secondary)
            }
        }
    }

    private func updated(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = InterfaceLanguage.locale
        formatter.dateFormat = tr("MM/dd HH:mm","MMM d, HH:mm")
        return formatter.string(from: date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(plan.map{"Codex · "+$0.capitalized} ?? tr("Codex · 账户额度","Codex usage")).fontWeight(.semibold).lineLimit(1)
                Spacer()
                if busy {
                    Text(tr("正在刷新…","Refreshing…")).foregroundStyle(.secondary)
                } else if let last {
                    Text((error==nil ? tr("更新于 ","Updated "):tr("上次成功 ","Last OK ")) + updated(last))
                        .foregroundStyle(.secondary).font(.system(size: 11))
                }
                if let onRefresh {
                    Button(action:onRefresh){Image(systemName:"arrow.clockwise").frame(width:22,height:22)}
                        .buttonStyle(.plain).disabled(busy)
                        .accessibilityLabel(tr("刷新额度","Refresh usage")).help(tr("刷新额度","Refresh usage"))
                        .accessibilityIdentifier("perch.quota.refresh")
                }
            }
            if let error,!busy {
                Label(error, systemImage:"exclamationmark.triangle").foregroundStyle(.orange).font(.system(size:12))
                if let retryAt {
                    HStack(spacing:4) {
                        Text(tr("自动重试倒计时","Retry in"))
                        Text(retryAt,style:.timer)
                    }.font(.caption).foregroundStyle(.secondary)
                }
            } else if rows.isEmpty && !busy {
                Text(tr("点按刷新按钮查看额度","Refresh to check usage")).foregroundStyle(.secondary)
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
            breakdown
            if rows.count > 1 {
                Text(tr("菜单栏取各周期最低剩余比例","Menu bar shows the lowest remaining %")).font(.system(size:11)).foregroundStyle(.secondary)
            }
        }
        .font(.system(size:13)).monospacedDigit()
        .padding(.horizontal, 17).padding(.vertical, 10)
        .frame(width: 300).fixedSize()
    }
}
