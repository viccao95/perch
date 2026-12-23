import SwiftUI

struct AgentUpdate:Decodable {
 let at:Int
 let text:String
}
struct AgentNode:Decodable,Identifiable {
 let id,parent,name,role,model,task,state:String
 let depth,updated:Int
 let events:[AgentUpdate]
 let reply:String?
 let commands:[RecordedCommand]?
 var badge:String {
  ["active":tr("执行中","Running"),"quiet":tr("暂无新进展","No recent activity"),"done":tr("已完成","Completed"),"stopped":tr("已中断","Interrupted"),"failed":tr("失败","Failed"),"closed":tr("已关闭","Closed")][state] ?? tr("状态未知","Unknown")
 }
 var tint:Color {
  switch state {
  case "active":return blue
  case "done":return .green
  case "failed":return .red
  case "stopped","quiet":return .orange
  default:return .secondary
  }
 }
}
struct SubtaskSelection {
 var scope=""
 var turn:String?
 var children=Set<String>()
}
struct AgentBranch:View{
 let branches:[String]
 @EnvironmentObject var m:Model
 @ObservedObject var dev:Developer
 var thread:String? {
  if m.autoProject {
   switch m.currentRoute {
   case .local(let id) where m.page != 4 && dev.match==tr("本机","Local"):return id
   case .remote(let id) where m.page==4 && dev.chosen?.id.lowercased()==id:return id
   default:return nil
   }
  }
  if m.page==4 {return dev.chosen?.id}
  guard let suffix=(m.session ?? m.feed?.url)?.deletingPathExtension().lastPathComponent.suffix(36),let uuid=UUID(uuidString:String(suffix)) else{return nil}
  return uuid.uuidString.lowercased()
 }
 var body:some View {
  if let id=thread {
   AgentList(place:m.place,thread:id,branches:branches).id(m.place.key+"|"+id)
  }else{
   VStack(spacing:10){
    Image(systemName:"person.2").font(.title)
    Text(tr("等待匹配当前会话","Waiting for a session")).fontWeight(.medium)
    Text(tr("请打开一个 Codex 对话，或关闭自动匹配并在执行日志里选择会话。","Open a Codex chat or turn off Auto-follow and select a session in the activity log.")).multilineTextAlignment(.center)
   }.foregroundStyle(.secondary).padding()
  }
 }
}
struct RecordedCommand:Decodable {
 let id,cmd,output:String
 let code:Int?
 let at:Int
}
final class AgentStreams:ObservableObject {
 @Published var sources=[String:Developer]()
 private var running=Set<String>()
 private var active=true
 func resume(){active=true}
 func sync(_ rows:[AgentNode],_ open:Set<String>,_ remote:Bool){
  guard active,remote else{return}
  let candidates=rows.filter{!["done","failed","stopped","closed"].contains($0.state)}
  let chosen=candidates.filter{open.contains($0.id)} + candidates.filter{!open.contains($0.id) && $0.state=="active"}.prefix(4)
  let desired=Set(chosen.map{$0.id})
  for key in running.subtracting(desired) {
   sources[key]?.stop()
   if !open.contains(key) {sources[key]=nil}
  }
  for item in chosen where !running.contains(item.id) {
   let source=sources[item.id] ?? Developer()
   sources[item.id]=source
   source.listen(ThreadInfo(id:item.id,title:item.name,cwd:""))
  }
  running=desired
  for key in Array(sources.keys) where !desired.contains(key) && !open.contains(key){sources[key]=nil}
 }
 func stop(){
  active=false
  for v in sources.values {v.stop()}
  sources.removeAll();running.removeAll()
 }
 deinit{for v in sources.values {v.stop()}}
}
struct ChildTerminal:View {
 @EnvironmentObject var m:Model
 let agent:AgentNode,place:Place
 @ObservedObject var stream:Developer
 @State private var local=[Entry]()
 @State private var focus=CommandFocus()
 @State private var jump=0
 @State private var follow=true
 func sample(){
  guard !place.remote,m.panel?.isVisible==true else{return}
  let fresh=readLive(URL(fileURLWithPath:place.path),agent.id,exact:true)
  if !fresh.isEmpty || !local.isEmpty {local=fresh}
 }
 var live:[Entry] {
  if !place.remote {return local}
  return stream.rows.compactMap{p in
   guard let id=p.id,let cmd=p.cmd else{return nil}
   return Entry(id:"pipe-"+id,time:"",cmd:cmd,output:p.output ?? "",cwd:p.cwd ?? "",status:p.code.map{tr("退出 ","Exit ")+String($0)} ?? "LIVE",elapsed:String(format:"%.1fs",p.elapsed ?? 0))
  }
 }
 var history:[Entry] {
  (agent.commands ?? []).map{h in
   Entry(id:"log-"+h.id,time:Date(timeIntervalSince1970:Double(h.at)).formatted(date:.omitted,time:.standard),cmd:RelayCommand.original(h.cmd),output:h.output,cwd:"",status:tr("记录","History"),elapsed:h.code.map{tr("退出 ","Exit ")+String($0)} ?? "")
  }
 }
 var body:some View {
  let packets=live
  let commands=packets+history
  let selected=focus.current(commands)
  VStack(alignment:.leading,spacing:7){
   HStack{
    Image(systemName:"terminal")
    Text(tr("终端","Terminal")).fontWeight(.medium)
    Spacer()
    if place.remote && !["done","closed","stopped","failed"].contains(agent.state) {
     Text(stream.stream).font(.caption).lineLimit(1).help(stream.stream)
    }
    if !place.remote {Button(tr("配置 Hook","Configure hook")){m.setup(true)}.font(.caption)}
   }
   if let e=selected {
    if !e.cwd.isEmpty {Text(verbatim:e.cwd).font(.caption).lineLimit(1).truncationMode(.head).help(e.cwd)}
    if e.status==tr("记录","History") {Text(tr("会话记录 ","Session log ")+e.elapsed).font(.caption).foregroundStyle(.secondary)}
    HStack{
     Menu {
      Button(tr("跟随最新命令","Follow latest command")){focus.resume();follow=true;jump+=1}
      ForEach(commands){cmd in
       Button((cmd.risk == nil ? "" : "⚠︎ ")+cmd.status+"  "+String(cmd.cmd.prefix(45))){focus.pinned=cmd.id}
      }
     }label:{Label(String(commands.count),systemImage:focus.automatic ? "terminal":"pin.fill").lineLimit(1)}.menuStyle(.borderlessButton)
     FollowLatest(active:focus.automatic){focus.resume();follow=true;jump+=1}
     Text(e.status).lineLimit(1).foregroundStyle(e.status=="LIVE" ? Color.green:.secondary)
     Text(e.time.isEmpty ? e.elapsed:e.time).monospacedDigit().lineLimit(1)
    }.font(.caption)
    if let risk=e.risk {RiskNotice(risk:risk)}
    ScrollViewReader{proxy in
     ScrollView{
      VStack(alignment:.leading,spacing:6){
       Text(verbatim:"$ "+e.cmd).foregroundStyle(e.risk?.tint ?? Color(red:0.52,green:0.88,blue:0.81))
       Text(verbatim:e.output.isEmpty ? (e.status=="LIVE" ? tr("等待输出…","Waiting for output…"):tr("暂无记录的输出","No output recorded")):e.output).foregroundStyle(.white)
       Color.clear.frame(height:1).id("bottom")
      }.frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).font(.system(size:11,design:.monospaced)).padding(8)
     }.frame(height:115).background(Color(red:0.09,green:0.1,blue:0.13),in:RoundedRectangle(cornerRadius:7))
      .onChange(of:jump){_,_ in proxy.scrollTo("bottom",anchor:.bottom)}
      .onChange(of:e.id){_,_ in if follow {proxy.scrollTo("bottom",anchor:.bottom)}}
      .onChange(of:e.output,initial:true){_,_ in if follow {proxy.scrollTo("bottom",anchor:.bottom)}}
    }
    HStack{
     Button(follow ? tr("暂停滚动","Pause scrolling"):tr("跟随滚动","Follow output")){follow.toggle();if follow {jump+=1}}
     Spacer()
     Button{copyText(e.cmd)}label:{Image(systemName:"doc.on.doc")}.help(tr("复制命令","Copy command"))
     Button{copyText(e.output)}label:{Image(systemName:"doc.on.clipboard")}.help(tr("复制输出","Copy output"))
    }.font(.caption).buttonStyle(.plain)
   }else{
    Text(place.remote ? (["done","failed","stopped","closed"].contains(agent.state) ? tr("没有可读取的终端记录。","No terminal history available."):tr("等待转发。已开始的命令可能只有结束后的记录。","Waiting for the relay. Commands already running may only appear after completion.")):tr("实时输出需项目已信任 Hook。未转发时显示可读取的会话记录。","Live output requires a trusted project hook. Otherwise, Perch shows available session history.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
   }
  }.onAppear{sample()}
   .onChange(of:commands.map(\.id)){_,_ in focus.reconcile(commands)}
   .onReceive(Timer.publish(every:0.25,on:.main,in:.common).autoconnect()){_ in sample()}
 }
}

struct AgentList:View{
 @StateObject private var streams=AgentStreams()
 @StateObject private var idle=Developer()
 @State private var pending=false
 @State private var monitoring=false
 @EnvironmentObject var m:Model
 let place:Place,thread:String,branches:[String]
 @State private var rows=[AgentNode]()
 private var selectionScope:String {place.key+"|"+(place.remote ? thread:m.session?.path ?? m.feed?.url.path ?? "")}
 private var expanded:Set<String> {
  get {m.subtasks.scope==selectionScope ? m.subtasks.children:[]}
  nonmutating set {if m.subtasks.scope != selectionScope {m.subtasks=SubtaskSelection(scope:selectionScope)};m.subtasks.children=newValue}
 }
 @State private var busy=false
 @State private var truncated=false
 @State private var failure=""
 @State private var last:Date?
 func refresh(){
  guard monitoring else{return}
  guard !busy else{pending=true;return}
  busy=true
  runAction(place,["op":"agents","thread":thread,"branches":branches.joined(separator:","),"selected":expanded.sorted().joined(separator:",")]){result in
   busy=false
   defer{if pending {pending=false;refresh()}}
   switch result {
   case .success(let a):
    guard monitoring else{return}
    rows=a.agents ?? [];streams.sync(rows,expanded,place.remote);truncated=a.truncated==true;failure="";last=Date()
   case .failure(let err):
    failure=err.localizedDescription
   }
  }
 }
 func card(_ a:AgentNode)->some View{
  let open=expanded.contains(a.id)
  return VStack(alignment:.leading,spacing:6){
   Button{
    if open {expanded.remove(a.id)}else{expanded.insert(a.id)}
    streams.sync(rows,expanded,place.remote)
    refresh()
   }label:{
    VStack(alignment:.leading,spacing:6){
     HStack{
      Image(systemName:open ? "chevron.down":"chevron.right").font(.caption2)
      Text(verbatim:ActivityMask.text(a.name)).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
      Spacer(minLength:4)
      Circle().fill(a.tint).frame(width:6,height:6)
      Text(tr("当前 · ","Now · ")+a.badge).font(.caption)
     }
     if !a.task.isEmpty {Text(verbatim:ActivityMask.text(a.task)).lineLimit(open ? nil:2).multilineTextAlignment(.leading)}
     if !open,let event=a.events.first {Text(verbatim:ActivityMask.text(event.text)).lineLimit(2).foregroundStyle(.secondary).multilineTextAlignment(.leading)}
     HStack{
      Text(verbatim:ActivityMask.text([a.role,a.model].filter{!$0.isEmpty}.joined(separator:" · "))).lineLimit(1)
      Spacer()
      if a.updated>0 {Text(Date(timeIntervalSince1970:Double(a.updated)),style:.relative);Text(tr("前","ago"))}
     }.font(.caption).foregroundStyle(.secondary)
    }.contentShape(Rectangle())
   }.buttonStyle(.plain).accessibilityIdentifier("perch.child."+String(a.id.suffix(8)))
   if open {
    if let reply=a.reply,!reply.isEmpty {
     Text(tr("最新答复","Latest reply")).fontWeight(.medium)
     Text(verbatim:ActivityMask.text(reply)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
    }
    Divider()
    HStack{
     Text(tr("父会话 ","Parent ")+String(a.parent.suffix(8))).lineLimit(1)
     Spacer()
     Button(tr("复制 ID","Copy ID")){copyText(a.id)}
    }.font(.caption).foregroundStyle(.secondary)
    ChildTerminal(agent:a,place:place,stream:streams.sources[a.id] ?? idle).id(a.id)
    Divider()
    DisclosureGroup(tr("活动记录","Activity history")){
    if a.events.isEmpty {Text(tr("暂无可读取的活动记录","No activity available")).foregroundStyle(.secondary)}
    ForEach(a.events.indices,id:\.self){i in
     let event=a.events[i]
     HStack(alignment:.top){
      if event.at>0 {Text(Date(timeIntervalSince1970:Double(event.at)).formatted(date:.omitted,time:.standard)).monospacedDigit().font(.caption).foregroundStyle(.secondary)}
      Text(verbatim:ActivityMask.text(event.text)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
     }
    }
    }
   }
  }.padding(8).background(Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:8)).padding(.leading,CGFloat(min(6,a.depth-1)*12))
 }
 var body:some View{
  VStack(alignment:.leading,spacing:6){
   if !failure.isEmpty {Text(verbatim:ActivityMask.text(failure)).foregroundStyle(.orange).lineLimit(3)}
   if rows.isEmpty && failure.isEmpty {
    Text(last==nil ? tr("读取子任务…","Loading subtasks…"):tr("等待子任务记录…","Waiting for subtask records…")).foregroundStyle(.secondary)
   }
   ForEach(rows){item in card(item)}
   if truncated || branches.count>64 {Text(tr("仅显示前 64 个或 12 层","Limited to 64 tasks or 12 levels")).font(.caption)}
  }.font(.system(size:12)).padding(.horizontal,4)
   .onChange(of:branches){_,_ in refresh()}
   .onAppear{monitoring=true;streams.resume();refresh()}.onDisappear{monitoring=false;streams.stop()}
   .onReceive(Timer.publish(every:place.remote ? 2:1,on:.main,in:.common).autoconnect()){_ in
    if m.panel?.isVisible == true {
     if !monitoring {monitoring=true;streams.resume()}
     refresh()
    }else if monitoring {monitoring=false;streams.stop()}
   }
 }
}
