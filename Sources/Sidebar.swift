import SwiftUI
import AppKit
extension CommandRisk {
 var tint:Color {level == .high ? .red : .orange}
 var symbol:String {level == .high ? "exclamationmark.triangle.fill":"exclamationmark.triangle"}
}
struct RiskNotice:View {
 let risk:CommandRisk
 var body:some View {
  Label(risk.summary,systemImage:risk.symbol)
   .font(.system(size:11,weight:.medium)).foregroundStyle(risk.tint)
   .lineLimit(2).fixedSize(horizontal:false,vertical:true)
   .padding(.horizontal,8).padding(.vertical,5).frame(maxWidth:.infinity,alignment:.leading)
   .background(risk.tint.opacity(0.10),in:RoundedRectangle(cornerRadius:5))
   .accessibilityLabel(risk.summary).help(risk.summary)
 }
}
struct Sidebar:View {
 @EnvironmentObject var m:Model
 @Environment(\.colorScheme) var scheme
 @State var filter=""
 var repo:Repo? {m.repos.first{$0.url==m.active}}
 var gitRows:[Repo] {m.repos.filter{!$0.branch.isEmpty}}
 var changeCount:Int {m.page==1 && m.followingLocal ? gitRows.reduce(0){$0+$1.changes.count} : repo?.changes.count ?? 0}
 var branchLabel:String {
  if m.page==1 && m.followingLocal && !gitRows.isEmpty {
   return gitRows.count==1 ? gitRows[0].branch:tr("\(gitRows.count) 个仓库","\(gitRows.count) repos")
  }
  return repo?.branch.isEmpty==false ? repo!.branch:tr("本地","Local")
 }
 var last:Entry? {m.live.first ?? m.feed?.entries.last}
 var body:some View {
  Group{
   if m.rail {
    VStack(spacing:10){
     icon("sidebar.right",tr("展开","Expand")){m.rail=false;m.position()}
     Divider()
     icon(m.autoProject ? "link.circle.fill":"link.circle",m.autoProject ? tr("自动跟随已开启，点击关闭","Auto-follow on. Click to disable."):tr("自动跟随已关闭，点击开启","Auto-follow off. Click to enable.")){m.setAutomatic(!m.autoProject)}
      .foregroundStyle(m.autoProject ? Color.accentColor:Color.secondary)
     icon("folder",tr("文件","Files")){m.useTool(0)}
     icon("magnifyingglass",tr("搜索","Search")){m.useTool(1)}
     icon("shippingbox",tr("Docker 容器","Docker containers")){m.useTool(7)}
     icon("terminal.fill","Shell"){m.useTool(3)}
     icon("arrow.triangle.branch",tr("变更","Changes")){if m.page==4 {m.dev.section=2;m.show(4)}else{m.show(1)}}
      .overlay(alignment:.bottomTrailing){if m.page != 4,changeCount>0 {Text("\(changeCount)").font(.system(size:9)).padding(2).background(.orange,in:Capsule()).offset(x:6,y:6)}}
     if m.page != 4 && m.file != nil {icon("doc.text",tr("编辑","Edit")){m.show(2)}}
     icon("server.rack",tr("SSH 开发机","SSH host")){m.manualHost(true)}
     icon("person.2",tr("子 Agent · 当前会话","Subagents · Current chat")){m.useTool(8)}
     icon("terminal",tr("终端","Terminal")){if m.page==4 {m.dev.section=0;m.show(4)}else{m.show(3)}}
     if m.page != 4,let e=last {dot(e)}
     Spacer(minLength:0)
     icon("chevron.down",tr("隐藏","Hide")){m.toggle()}
    }.padding(.vertical,14)
   } else {
    VStack(spacing:0){
     HStack(spacing:8){
      icon("sidebar.right",tr("收起","Collapse")){m.compact()}
      Text(m.page==4 ? tr("远程 · \(Workspace.hostName)","Remote · \(Workspace.hostName)"):tr("本机 · ","Local · ")+(m.active?.lastPathComponent ?? "Perch")).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
       .frame(maxWidth:.infinity,alignment:.leading).frame(height:40)
       .overlay {PanelGrip().help(tr("拖动标题栏移动窗口，松开后保持浮窗","Drag the title bar to detach the window"))}
      if m.free {icon("rectangle.on.rectangle",tr("恢复吸附","Dock again")){m.free=false;m.position()}}
      icon("server.rack",tr("SSH 开发机与 GitHub / GitLab","SSH & GitHub / GitLab")){m.manualHost(true)}
      icon("folder.badge.plus",tr("添加项目","Add project")){m.add()}
      icon("minus",tr("隐藏 ⌥⌘B","Hide ⌥⌘B")){m.toggle()}
     }.padding(.horizontal,10).frame(height:40)
     MatchBar(d:m.dev)
     Divider()
     HStack(spacing:0){
     VStack(spacing:0){
     if m.waitingForRoute {
      VStack(spacing:9){
       Image(systemName:"arrow.triangle.2.circlepath").font(.title2)
       Text(tr("等待可用的 Codex 对话","Waiting for a Codex chat")).fontWeight(.medium)
       Text(tr("未匹配时可关闭上方的自动跟随，手动选择会话。","Turn off Auto-follow above to select a session manually.")).foregroundStyle(.secondary).multilineTextAlignment(.center)
      }.padding()
     }
     else if m.extra==8 {AgentPane(dev:m.dev)}
     else if m.extra==7 {DockerPane(place:m.place,dev:m.dev).id(m.place.key)}
     else if m.extra==3 {ShellPane(pool:m.shells,place:m.place)}
     else if m.extra>0 {Lookup(place:m.place,content:m.extra==2).id(m.place.key+String(m.extra))}
     else if m.page==4 {DevPane(d:m.dev)}
     else if m.page==2 {DocumentPane()}
     else if m.page==3 {TerminalPane()}
     else {
      if m.files && !m.repos.isEmpty {
       HStack{Image(systemName:"magnifyingglass");TextField(tr("筛选项目或当前目录文件","Filter projects or files"),text:$filter).textFieldStyle(.plain)
        if !filter.isEmpty {Button{filter=""}label:{Image(systemName:"xmark.circle.fill")}}
       }.foregroundStyle(.secondary).padding(6).background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:6)).padding(9)
      }
      if m.roots.isEmpty && !m.followingLocal {Spacer();Button(tr("＋ 添加项目","＋ Add project")){m.add()}.buttonStyle(.bordered);Spacer()}
      else {
       ScrollView{
        LazyVStack(alignment:.leading,spacing:2){
         ForEach(m.repos){r in
          if !m.files && !r.branch.isEmpty {GitPanel(place:Place(remote:false,path:r.id),site:r.site).padding(.horizontal,4);Divider()}
          else if !m.files || filter.isEmpty || r.name.localizedCaseInsensitiveContains(filter) {Project(r:r)}
          else {
           let kids=(try? fm.contentsOfDirectory(at:r.url,includingPropertiesForKeys:nil)) ?? []
           ForEach(kids.filter{$0.lastPathComponent != ".git" && $0.lastPathComponent.localizedCaseInsensitiveContains(filter)},id:\.self){u in Node(url:u,root:r.url,depth:0,folder:u.hasDirectoryPath && u.resolvingSymlinksInPath().path==u.path)}
          }
         }
        }.padding(7)
       }
      }
      Divider()
      Button{m.show(3)}label:{
       VStack(alignment:.leading,spacing:7){
        HStack{Image(systemName:"terminal");Text(tr("终端","Terminal")).fontWeight(.medium);Spacer()
         if !m.live.isEmpty {Text("LIVE  \(m.live.count)").foregroundStyle(.green)}
         else {Text(m.session==nil ? tr("最近记录","Recent activity"):tr("指定会话","Selected session")).foregroundStyle(.secondary)}
         Image(systemName:"chevron.up").font(.caption2)
        }
        if let e=last {
         HStack{dot(e);if let risk=e.risk {Image(systemName:risk.symbol).foregroundStyle(risk.tint).help(risk.summary)};Text(verbatim:e.cmd).foregroundStyle(e.risk?.tint ?? Color.primary).lineLimit(1);Spacer();Text(e.elapsed).foregroundStyle(.secondary)}.font(.system(size:11,design:.monospaced))
         Text(verbatim:String(e.output.suffix(240))).font(.system(size:11,design:.monospaced)).lineLimit(2).truncationMode(.head).foregroundStyle(.secondary)
        }else{Text(tr("等待 Codex 命令","Waiting for Codex commands")).foregroundStyle(.secondary)}
       }.padding(12).contentShape(Rectangle())
      }
     }
     }.frame(maxWidth:.infinity,maxHeight:.infinity)
     Divider()
     ActivityStrip(dev:m.dev)
     }
     Divider()
     if m.page==4 {DevStatus(d:m.dev).font(.caption).foregroundStyle(.secondary).frame(height:27)}else{HStack(spacing:5){
      Image(systemName:"arrow.triangle.branch");Text(branchLabel).lineLimit(1)
      Spacer();Text(tr("\(changeCount) 项变更","\(changeCount) changes"))
      if m.anyDirty {Circle().fill(.orange).frame(width:6)}
     }.font(.system(size:11)).foregroundStyle(.secondary).padding(.horizontal,12).frame(height:27)}
    }
   }
  }.font(.system(size:12)).buttonStyle(.plain).controlSize(.small)
  .frame(maxWidth:.infinity,maxHeight:.infinity)
  .background(Color(white:scheme == .dark ? 0.105:0.97))
  .clipShape(RoundedRectangle(cornerRadius:12))
  .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(.primary.opacity(0.12)))
  .onChange(of:m.active){_,_ in filter=""}
  .onChange(of:m.page){_,page in if page != 4 {m.refresh()}}
  .onChange(of:m.file){_,u in if u==nil && m.page==2 {m.show(0)}}
 }
 func tab(_ n:Int,_ label:String,_ image:String)->some View {
  Button{m.show(n)}label:{
   HStack(spacing:4){Image(systemName:image).font(.system(size:11));Text(label).lineLimit(1)}
    .frame(maxWidth:.infinity).frame(height:27).background(Color.primary.opacity(m.page==n ? 0.09:0),in:RoundedRectangle(cornerRadius:6)).contentShape(Rectangle())
  }.foregroundStyle(m.page==n ? Color.primary:.secondary)
 }
 func icon(_ image:String,_ help:String,_ action:@escaping ()->Void)->some View {
  Button(action:action){Image(systemName:image).font(.system(size:14)).frame(width:20,height:22).contentShape(Rectangle())}.help(help)
 }
}
func dot(_ e:Entry)->some View {
 Circle().fill(e.status=="LIVE" ? Color.green:e.status=="0" ? Color.secondary:.red).frame(width:7,height:7)
}
func copyText(_ s:String){NSPasteboard.general.clearContents();NSPasteboard.general.setString(s,forType:.string)}
struct TerminalPane:View {
 @EnvironmentObject var m:Model
 var body:some View {
  let live=m.live.map{ value in
   var item=value
   if let session=m.session,let feed=m.feed,feed.url==session,let start=value.started {item.trace=feed.points.context(at:start) ?? Trace()}
   return item
  }
  let records=live+(m.demo.map{[$0]} ?? [])+Array((m.feed?.entries ?? []).reversed())
  CommandTimeline(records:records,local:true,empty:tr("暂无命令记录","No commands yet")).id(m.session?.path ?? m.active?.path ?? "")
 }
}

struct FollowLatest:View {
 let active:Bool
 var filtered=false
 let resume:()->Void
 var body:some View {
  Button(action:resume){
   HStack(spacing:4){
    Image(systemName:active ? "waveform":"arrow.up.to.line")
    Text(active ? tr("跟随中","Following"):tr("跟随最新","Follow latest"))
   }.font(.system(size:11,weight:.medium)).fixedSize()
    .padding(.horizontal,7).frame(height:23)
    .foregroundStyle(active ? Color.secondary:Color.white)
    .background(active ? Color.secondary.opacity(0.1):blue,in:RoundedRectangle(cornerRadius:6))
  }.buttonStyle(.plain)
   .help(filtered ? tr("清除筛选并跟随最新命令","Clear filters and follow the latest command"):tr("跟随最新命令并滚动到输出末尾","Follow the latest command and scroll to the end"))
 }
}
struct CommandTimeline:View {
 @EnvironmentObject var m:Model
 let records:[Entry],local:Bool,empty:String
 @State private var q=""
 @State private var focus=CommandFocus()
 @State private var disclosure=[String:Bool]()
 @State private var reset=0
 @State private var risksOnly=false
 private func header(_ key:String,_ label:String,_ rows:[Entry],_ expanded:Bool,_ level:Int)->some View {
  let live=rows.contains{$0.running}
  let risks=rows.compactMap{$0.risk}
  let failures=rows.filter{!$0.running && $0.status != "0" && $0.status != "completed"}.count
  return Button{
   withAnimation(.easeOut(duration:0.13)){disclosure[key] = !expanded}
  }label:{
   HStack(spacing:5){
    Image(systemName:expanded ? "chevron.down":"chevron.right").font(.system(size:9,weight:.semibold)).frame(width:10)
    Image(systemName:level==0 ? "bubble.left":"terminal").font(.system(size:11))
    Text(verbatim:label).fontWeight(level==0 ? .semibold:.regular).lineLimit(1)
    Spacer(minLength:0)
    if live {Text("LIVE").font(.caption2).foregroundStyle(.green)}
    if let top=risks.max(by:{$0.level.rawValue<$1.level.rawValue}) {
     Label(String(risks.count),systemImage:top.symbol).font(.caption2).foregroundStyle(top.tint)
      .fixedSize().help(tr("有风险的命令","Flagged commands")+" · "+String(risks.count))
    }
    if failures>0 {Label(String(failures),systemImage:"exclamationmark.circle").font(.caption2).foregroundStyle(.red).fixedSize().help(tr("执行失败或中断","Failed or interrupted")+" · "+String(failures))}
    Text(String(rows.count)).monospacedDigit().font(.caption).foregroundStyle(.secondary)
   }.padding(.horizontal,5).frame(height:26).contentShape(Rectangle())
  }.buttonStyle(.plain).help(label+" · "+key)
 }
 private func commandRow(_ r:Entry,_ focused:String?)->some View {
  let statusColor:Color = r.running ? .green : (r.status=="0" || r.status=="completed" ? .secondary : .red)
  let prefix = r.risk.map{$0.summary+"\n"} ?? ""
  let hint = prefix + r.time+" · "+r.id+"\n"+r.cmd
  return Button{focus.pinned=r.id}label:{
       HStack(spacing:5){
        Image(systemName:r.running ? "terminal.fill":"terminal").foregroundStyle(statusColor)
        if let risk=r.risk {Image(systemName:risk.symbol).foregroundStyle(risk.tint).accessibilityLabel(risk.summary)}
        if focus.pinned==r.id {Image(systemName:"pin.fill").foregroundStyle(blue).help(tr("已固定此命令","Pinned command"))}
        Text(verbatim:r.cmd).foregroundStyle(r.risk?.tint ?? Color.primary).lineLimit(1).truncationMode(.tail)
        Spacer(minLength:0)
        Text(r.running ? "LIVE":r.elapsed).monospacedDigit().font(.caption).foregroundStyle(r.running ? Color.green:.secondary)
       }.padding(.horizontal,6).frame(height:25).background(focused==r.id ? blue.opacity(0.13):Color.clear,in:RoundedRectangle(cornerRadius:5)).contentShape(Rectangle())
      }.buttonStyle(.plain).help(hint)
 }
 private func branch(_ group:TraceGroup,_ focused:String?,_ isFirst:Bool)->some View {
  let hasStep = !group.label.isEmpty
  let expanded = !hasStep || (disclosure[group.id] ?? (!q.isEmpty || isFirst || group.entries.contains{$0.running || $0.id==focused || ($0.status != "0" && $0.status != "completed")}))
  return VStack(alignment:.leading,spacing:0){
   if hasStep {header(group.id,group.label,group.entries,expanded,1).foregroundStyle(.secondary)}
   if expanded {
    VStack(alignment:.leading,spacing:1){
     ForEach(group.entries){r in
      commandRow(r,focused)
     }
    }.padding(.leading,7).overlay(alignment:.leading){Rectangle().fill(Color.secondary.opacity(0.24)).frame(width:1)}.padding(.leading,hasStep ? 10:3)
   }
  }.padding(.leading,9)
 }
 private func tree(_ turns:[TraceTurn],_ focused:String?)->some View {
  ScrollViewReader{proxy in
   ScrollView{
    LazyVStack(alignment:.leading,spacing:2){
     Color.clear.frame(height:0).id("top")
     ForEach(turns){turn in
      let rows=turn.groups.flatMap{$0.entries}
      let first=turn.id==turns.first?.id
      let expanded=disclosure[turn.id] ?? (!q.isEmpty || first || rows.contains{$0.running || $0.id==focused})
      header(turn.id,turn.title,rows,expanded,0)
      if expanded {
       ForEach(turn.groups){group in
        branch(group,focused,first && group.id==turn.groups.first?.id)
       }
      }
     }
    }.padding(.horizontal,6)
   }.onChange(of:reset){_,_ in proxy.scrollTo("top",anchor:.top)}
  }
 }
 var body:some View {
  let turns=TraceTurn.make(risksOnly ? records.filter{$0.risk != nil}:records,query:q)
  let ids=Set(turns.flatMap{$0.groups}.flatMap{$0.entries}.map{$0.id})
  let rows=records.filter{ids.contains($0.id)}
  let item=focus.current(rows)
  VStack(spacing:0){
   HStack{
    TextField(tr("搜索","Search"),text:$q).textFieldStyle(.roundedBorder).help(tr("搜索任务、命令、输出或 ID","Find task, command, output or ID"))
    Button{risksOnly.toggle();focus.resume();disclosure=[:];reset+=1}label:{
     Image(systemName:risksOnly ? "exclamationmark.triangle.fill":"exclamationmark.triangle")
      .foregroundStyle(risksOnly ? Color.orange:Color.secondary)
      .frame(width:22,height:22).contentShape(Rectangle())
    }.buttonStyle(.plain).help(risksOnly ? tr("显示所有命令","Show all commands"):tr("只看风险命令","Show flagged commands only"))
    FollowLatest(active:focus.automatic && q.isEmpty && !risksOnly,filtered:!q.isEmpty || risksOnly){
     focus.resume();disclosure=[:];q="";risksOnly=false;reset+=1
    }
    if local {Menu{
     Button(tr("测试实时输出（4 秒）","Test live output (4s)")){focus.resume();q="";risksOnly=false;m.testStream()}.disabled(m.demoRunning || m.active==nil)
     if m.demo != nil {Button(tr("清除测试记录","Clear test history")){m.demo=nil}}
     Button(tr("启用项目实时追踪…","Enable live tracking…")){m.setup(true)}
     Button(tr("移除项目实时追踪…","Remove live tracking…")){m.setup(false)}
     Divider()
     Button(tr("跟随最近会话","Follow recent session")){m.setAutomatic(false);m.session=nil;focus.resume()}
     ForEach(m.feeds,id:\.url){f in Button(String(f.task.prefix(22))+" · "+f.url.lastPathComponent.suffix(10)){m.setAutomatic(false);m.session=f.url;focus.resume()}}
    }label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()}
   }.padding(9)
   if let e=item {
    GeometryReader{g in
     VStack(spacing:0){
      tree(turns,e.id).font(.system(size:12)).frame(height:g.size.height*0.48)
      Divider()
      HStack(spacing:5){
       Text("#"+e.shortID).help(e.id).textSelection(.enabled)
       if !e.time.isEmpty {Text(e.time).lineLimit(1)}
       Text(e.running ? "LIVE · "+e.elapsed:"exit "+e.status).lineLimit(1)
       Spacer(minLength:0)
       Button{copyText(e.cmd)}label:{Image(systemName:"doc.on.doc")}.help(tr("复制命令","Copy command"))
       Button{copyText(e.output)}label:{Image(systemName:"doc.on.clipboard")}.help(tr("复制输出","Copy output"))
      }.font(.system(size:11)).padding(9)
      if let risk=e.risk {RiskNotice(risk:risk).padding(.horizontal,6).padding(.bottom,4)}
      ScrollViewReader{proxy in
       ScrollView{
        VStack(alignment:.leading,spacing:9){
         Text(verbatim:"$ "+e.cmd).foregroundStyle(e.risk?.tint ?? Color.accentColor)
         Text(verbatim:e.output.isEmpty ? tr("等待输出…","Waiting for output…"):e.output.replacingOccurrences(of:"\u{1b}\\[[0-9;]*m",with:"",options:.regularExpression))
         Color.clear.frame(height:1).id("end")
        }.textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(10)
       }.id(e.id)
        .onChange(of:e.id,initial:true){_,_ in if focus.automatic {proxy.scrollTo("end",anchor:.bottom)}}
        .onChange(of:reset){_,_ in if focus.automatic {proxy.scrollTo("end",anchor:.bottom)}}
        .onChange(of:e.output){_,_ in if focus.automatic {proxy.scrollTo("end",anchor:.bottom)}}
      }.background(Color(nsColor:.textBackgroundColor))
     }.font(.system(size:11,design:.monospaced))
    }
   }else {Spacer();Text(risksOnly ? tr("没有匹配的风险命令","No matching flagged commands") : q.isEmpty ? empty:tr("没有匹配的命令","No matching commands")).foregroundStyle(.secondary).multilineTextAlignment(.center).padding();Spacer()}
  }.onChange(of:q){_,_ in focus.resume();disclosure=[:];reset+=1}
   .onChange(of:records.map(\.id)){_,_ in focus.reconcile(records)}
   .onChange(of:item?.id){_,_ in
    if focus.automatic && q.isEmpty && !risksOnly,let item {
     let turn=item.trace.turn.isEmpty ? "unknown":item.trace.turn
     disclosure[turn]=true;disclosure[turn+"/"+item.trace.step]=true;reset+=1
    }
   }
 }
}

struct DevStatus:View { @ObservedObject var d:Developer;var body:some View {Text(tr("SSH  ·  对话匹配  ","SSH  ·  Chat  ")+d.match)} }

struct MatchBar:View {
 @EnvironmentObject var m:Model
 @ObservedObject var d:Developer
 var body:some View {
  HStack(spacing:7){
   if m.page==4 {Button(tr("‹ 本机","‹ Local")){m.manualHost(false)}.fixedSize().help(tr("手动切换到本机","Switch to local"))}
   Text(m.autoProject ? d.match : (m.page==4 ? Workspace.hostName:tr("本机","Local"))).lineLimit(1).foregroundStyle(.secondary)
   Spacer(minLength:0)
   Toggle(tr("自动跟随","Auto-follow"),isOn:Binding(get:{m.autoProject},set:{m.setAutomatic($0)}))
    .toggleStyle(.switch).controlSize(.small).fixedSize()
    .help(m.autoProject ? tr("已开启，跟随 Codex 当前对话","On, following the active Codex chat"):tr("已关闭，当前使用手动选择的会话","Off, using the selected session"))
  }.font(.system(size:11)).padding(.horizontal,12).frame(height:26).padding(.bottom,4)
 }
}
