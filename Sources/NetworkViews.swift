import SwiftUI
private extension CodexHealth {
 var value:String {score.map(String.init) ?? "—"}
 var tint:Color {
  if offline {return .red}
  if readFailed {return .orange}
  guard let score else{return .secondary}
  return score>=80 ? Color(red:0.02,green:0.66,blue:0.45):score>=60 ? .orange:.red
 }
 var title:String {
  if offline {return tr("本机离线","Mac offline")}
  if readFailed {return tr("会话读取失败","Session read failed")}
  guard let score else{return tr("等待会话活动","Waiting for activity")}
  if interrupted {return tr("记录到连接中断","Interruption recorded")}
  if latency==0 {return tr("线路有风险","Route at risk")}
  if score<80 {return tr("连接波动","Unstable connection")}
  return score>=90 ? tr("连接稳定","Stable connection"):tr("连接良好","Good connection")
 }
 var note:String {
  if offline {return tr("请检查系统网络连接","Check your Mac connection")}
  if readFailed {return tr("请检查会话或 SSH 连接","Check the session or SSH connection")}
  if score==nil {return tr("近 5 分钟缺少会话证据","No recent session evidence")}
  if interrupted {return tr("等待新回复，避免重复发送","Wait before resending")}
  if latency==0 {return tr("节点检测失败，留意新请求","Node check failed")}
  if incidents>0 {return tr("中断后已收到回复","Response after interruption")}
  return tr("已收到回复记录","Response recorded")
 }
 var scope:String {latency==nil && backup==nil ? tr("仅会话","Session only"):tr("会话与线路","Session + route")}
}

private struct HealthRing:View {
 let health:CodexHealth
 var mini=false
 var body:some View {
  let width:CGFloat=mini ? 2:7
  ZStack {
   Circle().stroke(health.tint.opacity(0.2),lineWidth:width)
   Circle().trim(from:0,to:CGFloat(health.score ?? 0)/100)
    .stroke(health.tint.gradient,style:StrokeStyle(lineWidth:width,lineCap:.round)).rotationEffect(.degrees(-90))
   Text(health.value).font(.system(size:mini ? 9:31,weight:.semibold,design:.rounded))
    .foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.75)
  }.frame(width:mini ? 22:74,height:mini ? 22:74).padding(mini ? 1:4)
 }
}

// Owned by the application, independent of the panel's visibility.
final class HealthMonitor:ObservableObject {
 @Published private(set) var signals:SessionSignals?
 @Published private(set) var interval:Int?
 @Published private(set) var probeResult:Bool?
 @Published private(set) var sampledAt:Date?
 private var history=[String:HealthHistory]()
 private var key=""
 private var locked=false
 private var input:FileHandle?
 private var reader:Task<Void,Never>?
 private var probe:Task<Void,Never>?
 private var lastRead=0,lastProbe=0,lastStat=0
 private weak var model:Model?
 var incidents:Int {history[key]?.incidents ?? 0}
 func start(_ owner:Model) {
  model=owner
  UserDefaults.standard.register(defaults:["perch.network.inspect":true,"perch.network.enabled":true,"perch.network.locked":true,"perch.network.probe":true])
  for (name,state) in [("com.apple.screenIsLocked",true),("com.apple.screenIsUnlocked",false)] {
   DistributedNotificationCenter.default().addObserver(forName:.init(name),object:nil,queue:.main){[weak self] _ in
    self?.locked=state;self?.lastRead=0;self?.tick()
   }
  }
  NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main){[weak self] _ in
   self?.lastRead=0;self?.tick()
  }
  owner.dev.healthUpdate={ [weak self] id,value in
   guard let self,self.key=="ssh/"+id,self.interval != nil else{return}
   self.receive(value)
  }
  Timer.scheduledTimer(withTimeInterval:1,repeats:true){[weak self] _ in self?.tick()}
  tick()
 }
 private func receive(_ value:SessionSignals) {
  let now=Date()
  history[key,default:HealthHistory()].add(value.minutes,now:Int(now.timeIntervalSince1970))
  signals=value
  sampledAt=now
 }
 @Published private(set) var recoveryNote=""
 private var working=false,armedAt=0.0,checkAfter=0.0
 private var lease:RecoveryLease?=UserDefaults.standard.data(forKey:"perch.recovery.lease").flatMap{try? JSONDecoder().decode(RecoveryLease.self,from:$0)}
 private var switchedKey="",confirmed=0.0
 private func recoveryTick(remote:Bool,online:Bool){
  let prefs=UserDefaults.standard,now=Date().timeIntervalSince1970
  let enabled=prefs.bool(forKey:"perch.recovery.enabled") && prefs.bool(forKey:"perch.network.enabled") &&
   prefs.bool(forKey:"perch.network.inspect") && prefs.bool(forKey:"perch.network.probe") &&
   (prefs.string(forKey:"perch.network.socket") ?? "").isEmpty
  if !enabled {armedAt=0}
  guard !remote,online,!working,interval != nil || !enabled else{return}
  let held=lease
  if let held {
   if key==switchedKey,confirmed==0,let reply=signals?.minutes.map(\.reply).max(),reply>held.started {
    confirmed=reply
    recoveryNote=tr("已收到新响应 · ","Response received · ")+held.node
   }
   guard held.shouldReturn(now:now,enabled:enabled,reply:confirmed),now>=checkAfter else{return}
  } else {
   guard enabled else{return}
   if armedAt==0 {armedAt=now;checkAfter=0;recoveryNote=""}
   guard now>=checkAfter,canSwitch(now) else{return}
  }
  working=true
  recoveryNote=tr("核对专用线路…","Checking dedicated route…")
  let chat=key
  DispatchQueue.global(qos:.utility).async {
   let api=try? Mihomo("")
   let conditions=RecoveryRoute.paths.map{"ProcessPath,"+$0}
   let result=api?.recover(lease:held,forceReturn:!enabled,conditions:conditions){
    DispatchQueue.main.sync {
     guard self.model?.page != 4,self.model?.quota.path.available==true,self.lease==held else{return false}
     if held != nil {return self.interval != nil || !enabled}
     return UserDefaults.standard.bool(forKey:"perch.recovery.enabled") && self.key==chat && self.interval != nil && self.armedAt>0 && self.canSwitch(Date().timeIntervalSince1970)
    }
   } ?? .unavailable
   DispatchQueue.main.async {
    let prefs=UserDefaults.standard
    let stamp=Date().timeIntervalSince1970
    self.working=false;self.checkAfter=stamp+60
    switch result {
    case .switched(let node):
     self.lease=RecoveryLease(node:node,started:stamp)
     self.switchedKey=chat;self.confirmed=0;self.lastRead=0
     prefs.set(stamp,forKey:"perch.recovery.last")
     self.recoveryNote=tr("已切换，等待会话响应 · ","Switched, awaiting response · ")+node
    case .restored:
     self.lease=nil;self.armedAt=stamp
     self.recoveryNote=tr("已恢复原策略","Original policy restored")
    case .manual:
     self.lease=nil
     self.recoveryNote=tr("保留手动选择","Keeping manual selection")
    case .waiting:self.recoveryNote=tr("主线未稳定，保留备用","Waiting for primary to stabilize")
    case .unchanged:self.recoveryNote=tr("未确认备用更好，未切换","No verified improvement")
    case .unavailable:self.recoveryNote=tr("专属规则或控制器未验证","Dedicated rules or controller unverified")
    }
    if let held=self.lease {prefs.set(try? JSONEncoder().encode(held),forKey:"perch.recovery.lease")}
    else {prefs.removeObject(forKey:"perch.recovery.lease")}
   }
  }
 }
 private func canSwitch(_ now:Double)->Bool {
  guard let signals,signals.active==true,signals.failed != true,let time=sampledAt,
        now-time.timeIntervalSince1970<16 else{return false}
  return RecoveryGate.ready(signals.transport ?? [],now:now,remote:false,online:true,after:armedAt,last:UserDefaults.standard.double(forKey:"perch.recovery.last"))
 }
 private func tick(){
  guard let m=model else{return}
  let remote=m.page==4
  let file=remote ? nil:m.session ?? m.feed?.url
  let id=remote ? m.dev.chosen?.id:file.map{String($0.deletingPathExtension().lastPathComponent.suffix(36))}
  let source=id.map{(remote ? "ssh/":"mac/")+$0} ?? ""
  let prefs=UserDefaults.standard,now=Int(Date().timeIntervalSince1970)
  let active=remote ? m.dev.progress.phase == .active : (signals?.active ?? (m.feed?.progress.phase == .active))
  let seconds=Sampling.interval(locked:locked,active:active,enabled:prefs.bool(forKey:"perch.network.enabled"),background:prefs.bool(forKey:"perch.network.locked"))
  if source != key || (seconds==nil) != (interval==nil) {
   reader?.cancel();reader=nil;input=nil;probe?.cancel();probe=nil
   signals=nil;sampledAt=nil;probeResult=nil;lastRead=0;key=source;armedAt=0
   if history.count>=32,history[key]==nil,let oldest=history.min(by:{$0.value.updated<$1.value.updated}) {history.removeValue(forKey:oldest.key)}
  }
  if interval != seconds {interval=seconds}
  recoveryTick(remote:remote,online:m.quota.path.available==true)
  guard let seconds,let id,UUID(uuidString:id) != nil else{return}
  if !remote,reader==nil,let script=Bundle.main.path(forResource:"bridge",ofType:"py") {
   reader=Task { @MainActor in await self.readLocal(script,id) }
  }
  let h=history[key]
  let retry = prefs.bool(forKey:"perch.network.probe") && signals?.failed==false &&
   h?.probeDue(now:now,remote:remote)==true
  if !retry {probe?.cancel();probe=nil}
  if !remote && !active && now-lastStat >= (locked ? 10:5),let file {
   lastStat=now
   if let date=try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
      date.timeIntervalSince1970>Double(lastRead) {lastRead=0}
  }
  if now-lastRead >= (retry ? min(seconds,15):seconds) || now<lastRead {
   if let writer=remote ? m.dev.healthInput:input {
    do {try writer.write(contentsOf:Data([1]));lastRead=now}
    catch {receive(SessionSignals(failed:true))}
   }
  }
  guard retry,probe==nil,h?.probeDue(now:now,last:lastProbe,remote:remote)==true,m.quota.path.available != false else{return}
  lastProbe=now
  probe=Task { @MainActor in
   let ok=await HTTPSCheck.check()
   guard !Task.isCancelled else{return}
   self.probe=nil;self.probeResult=ok
   if ok {self.history[self.key]?.answered(at:Double(now));self.lastRead=0}
  }
 }
 @MainActor private func readLocal(_ script:String,_ id:String) async {
  while !Task.isCancelled {
   let process=Process(),pipe=Pipe(),request=Pipe()
   TokenPython.configure(process,arguments:[script,"--health",id])
   process.standardInput=request;process.standardOutput=pipe;process.standardError=FileHandle.nullDevice
   let writer=request.fileHandleForWriting
   _=fcntl(writer.fileDescriptor,F_SETNOSIGPIPE,1)
   do {
    try process.run()
    input=writer;lastRead=0
    try await withTaskCancellationHandler {
     for try await line in pipe.fileHandleForReading.bytes.lines {
      guard !Task.isCancelled else{break}
      receive(try JSONDecoder().decode(SessionSignals.self,from:Data(line.utf8)))
     }
    } onCancel:{try? writer.close()}
   }catch{}
   try? writer.close()
   guard !Task.isCancelled else{return}
   input=nil;receive(SessionSignals(failed:true))
   do {try await Task.sleep(for:.seconds(10))}catch{return}
  }
 }
}

private final class HTTPSCheck:NSObject,URLSessionTaskDelegate {
 func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
 static func check() async -> Bool {
  let config=URLSessionConfiguration.ephemeral
  config.httpCookieStorage=nil;config.urlCredentialStorage=nil;config.urlCache=nil
  config.timeoutIntervalForResource=6
  let session=URLSession(configuration:config,delegate:HTTPSCheck(),delegateQueue:nil)
  defer{session.invalidateAndCancel()}
  var request=URLRequest(url:URL(string:"https://chatgpt.com/")!)
  request.httpMethod="HEAD"
  return (try? await session.data(for:request).1) is HTTPURLResponse
 }
}

struct NetworkButton:View {
 @EnvironmentObject var model:Model
 @ObservedObject var monitor:HealthMonitor
 let remote:Bool
 @ObservedObject var path:MacPath
 @AppStorage("perch.network.group") private var group=""
 @AppStorage("perch.network.socket") private var socket=""
 @AppStorage("perch.network.inspect") private var inspect=true
 @State private var open=false
 @State private var sample:NetworkSnapshot?
 @State private var ledger=NetworkLedger()
 @State private var failed=false
 @State private var change:String?
 @State private var now=Int(Date().timeIntervalSince1970)
 var body:some View {
  let signals=monitor.signals
  let health=CodexHealth(events:signals?.minutes ?? [],remote:remote,sample:inspect ? sample:nil,now:now,offline:path.available==false,readFailed:signals?.failed==true)
  let label=tr("Codex 网络健康","Codex network")+" · "+health.value+" · "+health.title
  Button{open.toggle()}label:{HealthRing(health:health,mini:true)}
   .fixedSize().help(label).accessibilityLabel(label).accessibilityIdentifier("perch.network")
   .popover(isPresented:$open){
    HealthCard(health:health,remote:remote,signals:signals,sample:sample,ledger:ledger,change:change,failed:failed,available:path.available,interval:monitor.interval,incidents:monitor.incidents,checked:monitor.sampledAt,reachable:monitor.probeResult,recoveryNote:monitor.recoveryNote)
   }
   .task {
    if model.showNetwork {
     do {try await Task.sleep(for:.seconds(1))} catch{return}
     if model.showNetwork {model.showNetwork=false;open=true}
    }
    while !Task.isCancelled {
     now=Int(Date().timeIntervalSince1970)
     do {try await Task.sleep(for:.seconds(5))} catch{return}
    }
   }
   .task(id:open && !remote && inspect ? [group,socket]:nil) {
    ledger=NetworkLedger()
    change=nil
    if !inspect {sample=nil;return}
    guard open,!remote else{return}
    let preference=group,endpoint=socket
    sample=nil
    while !Task.isCancelled {
     let next=await Task.detached(priority:.utility){try? NetworkSnapshot.read(preference:preference,socket:endpoint)}.value
     guard !Task.isCancelled else{return}
     if let next {
      if let old=sample?.selected,let new=next.selected,new != old {change=old+" → "+new}
      ledger.add(next)
     } else {ledger=NetworkLedger();change=nil}
     sample=next
     failed=next==nil
     do {try await Task.sleep(for:.seconds(5))} catch{return}
    }
   }
 }
}

struct HealthCard:View {
 let health:CodexHealth
 let remote:Bool
 var signals:SessionSignals?
 var sample:NetworkSnapshot?
 var ledger=NetworkLedger()
 var change:String?
 var failed=false
 var available:Bool?
 var interval:Int?
 var incidents=0
 var checked:Date?
 var reachable:Bool?
 var recoveryNote=""
 @AppStorage("perch.recovery.enabled") private var automatic=false
 @State private var dedicated:Bool?
 @AppStorage("perch.network.enabled") private var enabled=true
 @AppStorage("perch.network.locked") private var background=true
 @AppStorage("perch.network.probe") private var probe=true
 @AppStorage("perch.network.group") private var group=""
 @AppStorage("perch.network.socket") private var socket=""
 @AppStorage("perch.network.inspect") private var inspect=true
 @State private var breakdown=false
 @State var details=false
 @State private var editing=false
 @State private var draft=""

 private var route:String {
  if remote {return tr("SSH · 仅会话","SSH · Session only")}
  guard let name=sample?.selected else{return tr("仅会话","Session only")}
  let latency=health.delay.map{"\($0) ms"} ?? (health.latency==0 ? tr("不可用","Unavailable"):"—")
  return name+" · "+latency
 }

 var body:some View {
  VStack(spacing:16){
   HStack {
    Text(tr("Codex 网络健康","Codex network")).font(.system(size:13,weight:.semibold))
    Spacer()
    Text(remote ? Workspace.hostName:tr("本机","Mac")).foregroundStyle(.secondary).lineLimit(1)
   }
   HStack(spacing:14){
    Button{details=false;breakdown.toggle()}label:{HealthRing(health:health)}
     .accessibilityLabel(tr("健康指数","Health score")+" "+health.value)
     .help(tr("查看评分依据","Score breakdown"))
    VStack(alignment:.leading,spacing:4){
     Text(enabled ? health.title:tr("监测已暂停","Monitoring paused")).font(.system(size:17,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.8)
     Text(enabled ? health.note:tr("在详情中开启持续监测","Enable monitoring in Details")).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
     Text(health.score==nil ? tr("暂不评分","Not scored"):tr("估算 · 覆盖 \(health.coverage)%","Estimate · \(health.coverage)% coverage"))
      .font(.system(size:11)).foregroundStyle(.secondary)
    }
    Spacer(minLength:0)
   }
   if !remote,let closed=signals?.closed {
    let restored=(signals?.opened ?? 0)>closed
    let time=Date(timeIntervalSince1970:closed).formatted(date:.omitted,time:.standard)
    HStack {
     Image(systemName:"bell.badge")
     Text(restored ? tr("桌面推送已恢复","Desktop push recovered"):tr("桌面推送中断","Desktop push interrupted"))
     Spacer()
     Text(time).monospacedDigit()
    }.foregroundStyle(restored ? Color.secondary:.orange)
     .help(tr("独立于模型连接，不计入评分。时间为断开时刻。","Time of disconnect. Desktop notifications do not affect the model score."))
   }
   if breakdown {reasons}
   VStack(spacing:7) {
    HStack(spacing:3) {
     ForEach(health.bars,id:\.minute){bar in
      let problem=max(bar.retry,bar.failure)
      let state=problem>bar.reply ? tr("中断","Interrupted"):problem>0 ? tr("恢复","Recovered"):bar.reply>0 ? tr("收到回复","Response"):tr("无记录","No signal")
      let time=Date(timeIntervalSince1970:Double(bar.minute)*60).formatted(date:.omitted,time:.shortened)
      Capsule().fill(problem>bar.reply ? Color.red:problem>0 ? .orange:bar.reply>0 ? .mint:.secondary.opacity(0.18))
       .frame(height:15).help(time+" · "+state).accessibilityLabel(time+" · "+state)
     }
    }
    HStack {Text(tr("30 分钟前","30 min ago"));Spacer();Text(tr("现在","Now"))}.foregroundStyle(.secondary).font(.system(size:10))
   }
   Divider()
   Button{breakdown=false;details.toggle()}label:{
    HStack(spacing:5){
     Image(systemName:remote ? "server.rack":"network")
     Text(route).lineLimit(1).truncationMode(.middle)
     Spacer()
     Text(tr("详情","Details")).foregroundStyle(.secondary)
     Image(systemName:details ? "chevron.down":"chevron.right").font(.system(size:10))
    }.contentShape(Rectangle())
   }.accessibilityIdentifier("perch.network.details")
   if details {
    VStack(alignment:.leading,spacing:7){
     Toggle(tr("持续监测","Continuous monitoring"),isOn:$enabled)
     if enabled {
      Toggle(tr("锁屏时继续","Continue while locked"),isOn:$background)
      if !remote {
       Toggle(tr("异常时探测 HTTPS","Check HTTPS on interruption"),isOn:$probe)
        .help(tr("仅向 chatgpt.com 发送匿名 HEAD 请求。不调用模型或切换节点。","Anonymous HEAD to chatgpt.com only. No model calls or route changes."))
       if probe,let reachable {
        LabeledContent(tr("上次 HTTPS 探测","Last HTTPS check"),value:reachable ? tr("收到响应","Responded"):tr("无响应","No response"))
       }
      }
      if !remote && (automatic || (probe && inspect && socket.isEmpty)) {
       Toggle(tr("Codex 自动切线","Codex auto-switch"),isOn:$automatic)
        .disabled(!automatic && dedicated != true)
        .accessibilityIdentifier("perch.network.recover")
        .task {
         guard checked != nil,inspect,socket.isEmpty else{return}
         dedicated=await Task.detached(priority:.utility){
          (try? Mihomo("").route(conditions:RecoveryRoute.paths.map{"ProcessPath,"+$0})) != nil
         }.value
        }
       Text(!recoveryNote.isEmpty ? recoveryNote:dedicated==true ? tr("仅限专属组 · 美国优先 · 冷却 5 分钟","Dedicated group only · US first · 5 min cooldown"):tr("尚未验证 Codex 专属分流，不切换共享线路。","Dedicated route unverified. Shared routes stay unchanged."))
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
      }
      if let interval,let checked {
       LabeledContent(tr("最近采样","Last sample"),value:checked.formatted(date:.omitted,time:.standard)+" · "+String(interval)+"s")
      }
      LabeledContent(tr("本会话中断 · 24 小时内","Interruptions · up to 24h"),value:String(incidents))
       .help(tr("仅统计运行期间观察到的记录，退出应用后清除。","Observed for this chat while running. Cleared on quit."))
     }
    }.toggleStyle(.switch).controlSize(.small)
    if let signals,!health.readFailed {
     LabeledContent(tr("重试记录","Retry evidence"),value:signals.diagnostics ? tr("会话与诊断","Session + logs"):tr("仅会话","Session only"))
    }
    if remote {if !breakdown {reasons}
     Text(tr("只使用开发机会话记录，不计入 Mac 线路。","Remote session evidence only. Mac routes are excluded.")).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
    } else {
     LabeledContent(tr("系统网络","Mac network"),value:available.map{$0 ? tr("已连接","Connected"):tr("离线","Offline")} ?? "—")
     Toggle(tr("读取本机代理信息","Read local proxy data"),isOn:$inspect).toggleStyle(.switch).controlSize(.small)
     if inspect {
      HStack {
       Text(socket.isEmpty ? tr("自动检测 · Clash Verge","Auto · Clash Verge"):"Mihomo").foregroundStyle(.secondary)
       Spacer()
       Button(tr("设置…","Configure…")){draft=socket;editing.toggle()}.foregroundStyle(Color.accentColor)
      }
     }
     if inspect && editing {
      Text(tr("仅填写自己的 Mihomo Unix 套接字绝对路径。留空恢复自动检测。","Use your own Mihomo Unix socket path. Leave blank for auto detection.")).fixedSize(horizontal:false,vertical:true)
      TextField("/path/to/mihomo.sock",text:$draft).textFieldStyle(.roundedBorder)
      HStack {
       Button(tr("取消","Cancel")){editing=false}
       Spacer()
       Button(tr("应用","Apply")){
        if socket != draft {group="";socket=draft}
        editing=false
       }.disabled(!draft.isEmpty && !NetworkSnapshot.validSocketPath(draft))
      }.buttonStyle(.bordered)
     } else if inspect,let sample {
      if !sample.policies.isEmpty {
       Picker(tr("观察策略组","Observe group"),selection:$group) {
        Text(tr("自动识别","Automatic")).tag("")
        if !group.isEmpty && !sample.policies.contains(group) {Text(tr("原策略组不可用","Group unavailable")).tag(group)}
        ForEach(sample.policies,id:\.self){Text($0).tag($0)}
       }.pickerStyle(.menu).help(tr("只影响 Perch 展示，不切换节点","Display only. Does not switch nodes."))
      }
      ScrollView {NetworkCard(sample:sample,ledger:ledger,change:change)}.frame(width:302,height:230)
     } else {
      Text(!inspect ? tr("已关闭代理读取，会话评分仍可用。","Proxy reading is off. Session scoring still works."):failed ? tr("未检测到可读取的代理接口。无需安装代理，会话评分仍可用。","No readable proxy controller. Session scoring works without a proxy."):tr("正在读取线路…","Reading routes…"))
       .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
     }
    }
   }
  }.buttonStyle(.plain).font(.system(size:12)).foregroundStyle(.primary).padding(18).frame(width:details && !remote ? 338:288)
 }
 private var reasons:some View {
  VStack(alignment:.leading,spacing:6){
   if health.score != nil {
    Text(health.scope).bold()
    LabeledContent(tr("最近响应","Response"),value:health.interrupted ? "0 / 40":"40 / 40")
    LabeledContent(tr("稳定性","Stability"),value:"\(health.stability) / 30")
    LabeledContent(tr("节点延迟","Latency"),value:health.latency.map{"\($0) / 20"} ?? "—")
    LabeledContent(tr("备用线路","Backup"),value:health.backup.map{"\($0) / 10"} ?? "—")
   }
   Text(tr("覆盖率表示参与评分的权重。灰色表示无记录，缺失项不计分。","Coverage is the share of weights used. Gray means no record. Missing factors are excluded."))
    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
  }.padding(10).background(Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:10))
 }
}

struct NetworkCard:View {
 let sample:NetworkSnapshot
 let ledger:NetworkLedger
 let change:String?
 private func size(_ bytes:Int64)->String {
  ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
 }
 var body:some View {
  VStack(alignment:.leading,spacing:9){
   HStack {
    Label(tr("本机网络","Mac network"),systemImage:"network").font(.headline)
    Spacer()
    Text(tr("只读 · 每 5 秒","Read only · 5s")).foregroundStyle(.secondary)
   }
   Divider()
   Text(tr("OpenAI 活跃连接","Active OpenAI connections")).bold()
   if sample.routes.isEmpty {Text(tr("暂无连接","No active connections")).foregroundStyle(.secondary)}
   ForEach(sample.routes.keys.sorted().prefix(5),id:\.self){name in
    HStack {
     Text(name).lineLimit(1).truncationMode(.middle)
     Spacer()
     Text(String(sample.routes[name] ?? 0)).bold()
    }
   }
   if sample.routes.count>5 {Text(tr("仅显示前 5 条线路","Showing first 5 routes")).foregroundStyle(.secondary)}
   if let oldest=sample.oldest {
    HStack {Text(tr("最长连接","Longest active"));Text(oldest,style:.timer)}
     .foregroundStyle(.secondary)
   }
   Divider()
   Text(tr("新连接策略","New connection policy")).bold()
   if let selected=sample.selected {
    Label(selected,systemImage:"arrow.triangle.branch").foregroundStyle(Color.accentColor).lineLimit(1)
    if let change {Text(change).foregroundStyle(.secondary).lineLimit(2)}
    Group {
     ForEach(sample.nodes.prefix(8),id:\.name){node in
      HStack {
       Image(systemName:node.alive == nil ? "questionmark.circle":node.alive == true ? "checkmark.circle.fill":"exclamationmark.triangle.fill")
        .foregroundStyle(node.alive == nil ? Color.secondary:node.alive == true ? .green:.orange)
        .accessibilityLabel(node.alive == nil ? tr("未知","Unknown"):node.alive == true ? tr("可用","Available"):tr("不可用","Unavailable"))
       Text(node.name).lineLimit(1).truncationMode(.middle)
       Spacer()
       Text(node.alive == false ? tr("不可用","Unavailable"):node.delay.map{"\($0) ms"} ?? "—").foregroundStyle(.secondary)
      }
     }
     if sample.nodes.count>8 {Text(tr("仅显示前 8 个节点","Showing first 8 nodes")).foregroundStyle(.secondary)}
     Text(tr("延迟来自代理上次检测","Latency from the last proxy check")).foregroundStyle(.secondary)
    }
   } else {Text(tr("未识别唯一线路，请选择观察策略组","No unique route. Select a group to observe")).foregroundStyle(.secondary)}
   Divider()
   HStack {
    Text(tr("打开期间的代理流量","Proxy traffic while open")).bold()
    Spacer()
    Text(size(ledger.total)).bold()
   }
   ForEach(ledger.services.sorted{$0.value > $1.value},id:\.key){key,bytes in
    HStack {
     Text(key=="Other" ? tr("其他","Other"):key).frame(width:54,alignment:.leading)
     ProgressView(value:Double(bytes),total:Double(max(1,ledger.total))).controlSize(.small)
     Text(size(bytes)).frame(width:75,alignment:.trailing)
    }
   }
   Text(tr("仅本机，按域名估算，可能漏计短连接。","Mac only. Domain estimates may miss brief connections."))
    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
  }.font(.system(size:12)).monospacedDigit().padding(15).frame(width:302)
   .foregroundStyle(.primary)
 }
}
