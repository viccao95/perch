import SwiftUI
private extension CodexHealth {
 var value:String {score.map(String.init) ?? "—"}
 var tint:Color {
  if offline {return .red}
  guard let score else{return .secondary}
  return score>=80 ? Color(red:0.02,green:0.66,blue:0.45):score>=60 ? .orange:.red
 }
 var title:String {
  if offline {return tr("本机离线","Mac offline")}
  guard let score else{return tr("等待会话活动","Waiting for activity")}
  if interrupted {return tr("记录到连接中断","Interruption recorded")}
  if latency==0 {return tr("线路有风险","Route at risk")}
  if score<80 {return tr("连接波动","Unstable connection")}
  return score>=90 ? tr("连接稳定","Stable connection"):tr("连接良好","Good connection")
 }
 var note:String {
  if offline {return tr("请检查系统网络连接","Check your Mac connection")}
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

struct NetworkButton:View {
 @EnvironmentObject var model:Model
 let events:[HealthMinute]
 let remote:Bool
 let inFlow:Bool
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
  let health=CodexHealth(events:events,remote:remote,sample:inspect ? sample:nil,now:now,offline:path.available==false)
  let label=tr("Codex 网络健康","Codex network")+" · "+health.value+" · "+health.title
  Button{open.toggle()}label:{HealthRing(health:health,mini:true)}
   .fixedSize().help(label).accessibilityLabel(label).accessibilityIdentifier("perch.network")
   .popover(isPresented:$open){
    HealthCard(health:health,remote:remote,inFlow:inFlow,sample:sample,ledger:ledger,change:change,failed:failed,available:path.available)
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
 var inFlow=true
 var sample:NetworkSnapshot?
 var ledger=NetworkLedger()
 var change:String?
 var failed=false
 var available:Bool?
 @AppStorage("perch.network.group") private var group=""
 @AppStorage("perch.network.socket") private var socket=""
 @AppStorage("perch.network.inspect") private var inspect=true
 @State private var breakdown=false
 @State private var details=false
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
     Text(health.title).font(.system(size:17,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.8)
     Text(inFlow ? health.note:tr("打开活动页查看会话评分","Open Flow for a score")).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
     Text(health.score==nil ? tr("暂不评分","Not scored"):tr("估算 · 覆盖 \(health.coverage)%","Estimate · \(health.coverage)% coverage"))
      .font(.system(size:11)).foregroundStyle(.secondary)
    }
    Spacer(minLength:0)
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
