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
 @State var filter=""
 @State private var dropTarget=false
 var repo:Repo? {m.repos.first{$0.url==m.active}}
 var gitRows:[Repo] {m.repos.filter{!$0.branch.isEmpty}}
 var changeCount:Int {m.page==1 ? gitRows.reduce(0){$0+$1.changes.count} : repo?.changes.count ?? 0}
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
     icon("waveform.path.ecg",tr("工作流","Flow")){m.openFlow()}
     if m.page != 4,let e=last {dot(e)}
     Spacer(minLength:0)
     icon("chevron.down",tr("隐藏","Hide")){m.toggle()}
    }.padding(.vertical,14)
   } else {
    VStack(spacing:0){
     HStack(spacing:8){
      icon("sidebar.right",tr("收起","Collapse")){m.compact()}
      WorkspaceTitle(d:m.dev)
      if m.free {icon("rectangle.on.rectangle",tr("恢复吸附","Dock again")){m.free=false;m.position()}}
      if Workspace.current != nil {
       Button{m.upload.open.toggle()}label:{Image(systemName:"icloud.and.arrow.up").frame(width:22,height:26)}
        .help(tr("上传到开发机","Upload to remote")).accessibilityLabel(tr("上传到开发机","Upload to remote"))
      }
      Button{m.toolsVisible.toggle()}label:{
       Image(systemName:"square.grid.2x2").frame(width:26,height:26)
        .foregroundStyle(m.toolsVisible ? Color.accentColor:Color.secondary)
        .background(Color.accentColor.opacity(m.toolsVisible ? 0.11:0),in:RoundedRectangle(cornerRadius:7))
      }.accessibilityLabel(m.toolsVisible ? tr("收起工具栏","Hide tools"):tr("展开工具栏","Show tools")).help(m.toolsVisible ? tr("收起工具栏","Hide tools"):tr("展开工具栏","Show tools")).accessibilityIdentifier("perch.tools")
      Menu {
       Button(tr("添加项目…","Add project…")){m.add()}
       Button(tr("SSH 开发机与 GitHub / GitLab…","SSH & GitHub / GitLab…")){m.manualHost(true)}
       if m.page==4 {Button(tr("切换至本机","Switch to local")){m.manualHost(false)}}
       Divider()
       Button(tr("工作流","Flow")){m.useTool(5)}
       Button(tr("设置与更新…","Setup & Updates…")){m.showSetup()}
       Button(tr("隐藏 Perch","Hide Perch")){m.toggle()}
      }label:{Image(systemName:"ellipsis").frame(width:22,height:24)}
       .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(tr("更多","More"))
     }.padding(.horizontal,11).frame(height:44)
      .background(dropTarget ? Color.accentColor.opacity(0.12):Color.clear)
      .dropDestination(for:URL.self){urls,_ in
       m.upload.drop(urls)
      }isTargeted:{dropTarget=$0}
     UploadSlot(upload:m.upload)
     Divider()
     HStack(spacing:0){
     VStack(spacing:0){
     if m.waitingForRoute {
      VStack(spacing:9){
       Image(systemName:"arrow.triangle.2.circlepath").font(.title2)
       if m.nextRetry != nil {
        Text(m.dev.match).fontWeight(.medium).multilineTextAlignment(.center)
        Text(tr("正在自动重试","Retrying automatically")).foregroundStyle(.secondary)
        Button(tr("立即重试","Retry now")){m.nextRetry=Date()}.foregroundStyle(blue).accessibilityIdentifier("perch.route.retry")
       }else if m.awaitingSSH {
        Text(tr("正在匹配 SSH 对话…","Matching SSH chat…")).fontWeight(.medium)
       }else{
        Text(tr("等待可用的 Codex 对话","Waiting for a Codex chat")).fontWeight(.medium)
       }
       Text(tr("未匹配时可关闭上方的自动跟随，手动选择会话。","Turn off Auto-follow above to select a session manually.")).foregroundStyle(.secondary).multilineTextAlignment(.center)
      }.padding()
     }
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
         if !m.files && m.repos.isEmpty {
          Text(tr("当前目录及两层子目录中没有有效仓库","No valid repositories within two levels")).foregroundStyle(.secondary).padding(8)
         }
         ForEach(m.repos){r in
          if !m.files && !r.branch.isEmpty {GitPanel(place:Place(remote:false,path:r.id),site:r.site,branch:r.branch,count:r.changes.count,expanded:m.repos.count==1).padding(.horizontal,4);Divider()}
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
     if m.toolsVisible {
      Divider()
      ActivityStrip(dev:m.dev)
     }
     }
     if m.extra != 0 || (m.page != 3 && m.page != 4) || m.waitingForRoute {
      Divider()
      StatusBar(quota:m.quota,remote:m.remote,report:nil)
     }
    }
   }
  }.font(.system(size:12)).buttonStyle(.plain).controlSize(.small)
  .frame(maxWidth:.infinity,maxHeight:.infinity)
  .background(Color(nsColor:.windowBackgroundColor))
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
 Circle().fill(e.running ? Color.green:e.failed ? .red:Color.secondary).frame(width:7,height:7)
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
  let records=Entry.mergeRelay(live,history:m.feed?.entries ?? [])
  if !m.testStatus.isEmpty {Text(m.testStatus).font(.caption.monospacedDigit()).foregroundStyle(.secondary).padding(5).accessibilityIdentifier("perch.live.test")}
  CommandTimeline(records:records,local:true,empty:tr("暂无活动记录","No activity yet"),progress:m.feed?.progress ?? TurnProgress(),tokenSource:m.feed.map{.file($0.url)}).id(m.session?.path ?? m.feed?.url.path ?? m.active?.path ?? "")
 }
}

struct FollowLatest:View {
 let active:Bool
 var filtered=false
 let resume:()->Void
 var body:some View {
  Button(action:resume){
   HStack(spacing:4){
    Image(systemName:active ? "waveform":"arrow.down.to.line")
    Text(active ? tr("跟随中","Following"):tr("跟随最新","Follow latest"))
   }.font(.system(size:11,weight:.medium)).fixedSize()
    .padding(.horizontal,7).frame(height:23)
    .foregroundStyle(active ? Color.secondary:Color.white)
    .background(active ? Color.secondary.opacity(0.1):blue,in:RoundedRectangle(cornerRadius:6))
  }.buttonStyle(.plain).accessibilityIdentifier("perch.follow.latest")
   .help(filtered ? tr("清除筛选并跟随最新命令","Clear filters and follow the latest command"):tr("跟随最新命令并滚动到输出末尾","Follow the latest command and scroll to the end"))
 }
}
struct CommandTimeline:View {
 @EnvironmentObject var m:Model
 let records:[Entry],local:Bool,empty:String
 var progress=TurnProgress()
 var tokenSource:TokenSource?
 var sampleTokens:TokenReport?
 @AppStorage("perch.tokenizer") private var tokenizer="auto"
 @StateObject private var reader=TokenReader()
 private var usage:TokenReport? {sampleTokens ?? reader.report}
 var quietDelay:Duration = .seconds(300)
 @State private var quiet:FlowSummary.OutputWatch?
 @State private var chosenChild:String?
 @State private var q=""
 @State private var limit=240
 @State private var searchOpen=false
 @State private var filtersOpen=false
 @State private var stepsOpen=false
 private var scope:String {m.place.key+"|"+(local ? m.session?.path ?? m.feed?.url.path ?? "":m.dev.chosen?.id ?? "")}
 private var teamTurn:String? {
  get {m.subtasks.scope==scope ? m.subtasks.turn:nil}
  nonmutating set {chosenChild=nil;m.subtasks=SubtaskSelection(scope:scope,turn:newValue)}
 }
 @State private var focus=CommandFocus()
 @State private var disclosure=[String:Bool]()
 @State private var reset=0
 @State private var risksOnly=false
 @State private var kind:ActivityKind?=CommandLine.arguments.contains("--show-skill") ? .skill:nil
 @Environment(\.colorScheme) private var appearance
 @AppStorage("perch.activity.developer") private var developer=false
 @State private var workflow=CommandLine.arguments.contains("--show-flow")
 private var compact:Bool {!developer && q.isEmpty && kind==nil && !risksOnly}
 private func header(_ key:String,_ label:String,_ rows:[Entry],_ expanded:Bool,_ level:Int)->some View {
  let live=rows.contains{$0.running}
  let risks=rows.compactMap{$0.risk}
  let failures=rows.filter{$0.failed}.count
  return Button{
   withAnimation(.easeOut(duration:0.13)){disclosure[key] = !expanded}
  }label:{
   HStack(spacing:5){
    Image(systemName:expanded ? "chevron.down":"chevron.right").font(.system(size:9,weight:.semibold)).frame(width:10)
    Image(systemName:level==0 ? "bubble.left":"list.bullet.indent").font(.system(size:11))
    Text(verbatim:label).fontWeight(level==0 ? .semibold:.regular).lineLimit(1)
    Spacer(minLength:0)
    if live {Text("LIVE").font(.caption2).foregroundStyle(.green)}
    if let top=risks.max(by:{$0.level.rawValue<$1.level.rawValue}) {
     Label(String(risks.count),systemImage:top.symbol).font(.caption2).foregroundStyle(top.tint)
      .fixedSize().help(tr("风险活动","Flagged activities")+" · "+String(risks.count))
    }
    if failures>0 {Label(String(failures),systemImage:"exclamationmark.circle").font(.caption2).foregroundStyle(.red).fixedSize().help(tr("执行失败或中断","Failed or interrupted")+" · "+String(failures))}
    Text(String(rows.count)).monospacedDigit().font(.caption).foregroundStyle(.secondary)
   }.padding(.horizontal,5).frame(height:26).contentShape(Rectangle())
  }.buttonStyle(.plain).help(label+" · "+key)
 }
 private func inspect(_ e:Entry)->some View {
  VStack(spacing:0){
      HStack(spacing:5){
       if let skill=e.skill {
        Label(skill.name,systemImage:"book.closed").lineLimit(1)
        Spacer()
        Text(skill.status).foregroundStyle(blue)
       } else {
       if developer {Text("#"+e.shortID).help(e.id).textSelection(.enabled)}
       else {Text(e.running ? tr("实时输出","Live output"):e.kind.label).fontWeight(.medium).lineLimit(1)}
       Button {
        workflow.toggle()
       } label:{
        Text(workflow ? tr("详情","Details"):tr("流程","Flow")).fixedSize()
         .foregroundStyle(blue).padding(.horizontal,5).padding(.vertical,3)
         .background(blue.opacity(0.1),in:RoundedRectangle(cornerRadius:4))
       }.buttonStyle(.plain).help(tr("查看模型请求、执行记录与回传","Inspect request, execution and return"))
       if developer && !workflow && !e.time.isEmpty {Text(e.time).lineLimit(1).layoutPriority(-1)}
       if !e.running || developer {Text(e.resultLabel).lineLimit(1)}
       Spacer(minLength:0)
       if !workflow {
       Button{copyText(e.input)}label:{Image(systemName:"doc.on.doc")}.help(tr("复制输入","Copy input"))
       Button{copyText(e.output)}label:{Image(systemName:"doc.on.clipboard")}.help(tr("复制输出","Copy output"))
       }
       }
      }.font(.system(size:11)).padding(9)
      if let risk=e.risk {RiskNotice(risk:risk).padding(.horizontal,6).padding(.bottom,4)}
      if workflow || e.skill != nil {WorkflowInspector(selection:e,records:records,following:focus.automatic,reset:reset).id(e.id)}
      else if let detail=e.detail {ActivityInspector(entry:e,detail:detail,following:focus.automatic,reset:reset).id(e.id)}
      else {
      ScrollViewReader{proxy in
       ScrollView{
        VStack(alignment:.leading,spacing:9){
         Text(verbatim:"$ "+e.cmd).foregroundStyle(e.risk?.tint ?? Color.accentColor)
         Text(verbatim:e.output.isEmpty ? tr("等待输出…","Waiting for output…"):e.output.replacingOccurrences(of:"\u{1b}\\[[0-9;]*m",with:"",options:.regularExpression))
         Color.clear.frame(height:1).id("end")
        }.textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(10)
       }.id(e.id).environment(\.colorScheme,developer ? .dark:appearance)
        .onChange(of:e.id,initial:true){_,_ in if focus.automatic {proxy.scrollTo("end",anchor:.bottom)}}
        .onChange(of:reset){_,_ in if focus.automatic {proxy.scrollTo("end",anchor:.bottom)}}
        .onChange(of:e.output){_,_ in if focus.automatic {proxy.scrollTo("end",anchor:.bottom)}}
      }.background(developer ? Color(red:0.13,green:0.15,blue:0.18):Color(nsColor:.textBackgroundColor))
      }
  }.font(.system(size:11,design:.monospaced))
 }
 private func team(_ group:AgentGroup,_ turn:String)->some View {
  let open=teamTurn==turn
  return VStack(alignment:.leading,spacing:4){
   Button{
    focus.resume()
    teamTurn=open ? nil:turn
   }label:{
    HStack(spacing:8){
     Image(systemName:"person.2").foregroundStyle(blue)
     VStack(alignment:.leading,spacing:3){
      Text(tr("子任务","Subtasks")).fontWeight(.semibold)
      Text(group.summary).font(.system(size:11)).foregroundStyle(.secondary)
     }
     Spacer()
     Image(systemName:open ? "chevron.down":"chevron.right").font(.caption)
    }.padding(7).contentShape(Rectangle())
   }.buttonStyle(.plain).accessibilityIdentifier("perch.team."+String(turn.suffix(8)))
   if open {
    if let id=chosenChild,group.ids.contains(id) {
     Button(tr("查看本轮全部子任务","Show all subtasks")){chosenChild=nil}.font(.caption)
     AgentBranch(branches:[id],dev:m.dev).id(id)
    }else{AgentBranch(branches:group.ids,dev:m.dev).id(turn)}
   }
  }.background(blue.opacity(0.045),in:RoundedRectangle(cornerRadius:9))
 }
 @ViewBuilder private func linearRows(_ rows:[Entry],_ turn:String,_ focused:String?) -> some View {
  let group=AgentGroup(rows)
  if group.ids.isEmpty {
   ForEach(ActivityBatch.make(rows,compact:compact)){item in batch(item,focused)}
  } else {
   let anchor=rows.first{$0.childID != nil}?.id
   let simple=rows.filter{row in
    if row.childID != nil {return row.id==anchor || focus.pinned==row.id || row.failed || row.risk != nil}
    return !(compact && row.id != focus.pinned && !row.running && row.isModelCall && !row.failed && row.risk==nil && ["spawn_agent","wait_agent","list_agents"].contains(row.cmd))
   }
   ForEach(ActivityBatch.make(simple,compact:compact)){item in
    if item.id==anchor {team(group,turn).id("team/"+turn)}
    if item.id != anchor || focus.pinned==anchor || item.rows.first?.failed==true || item.rows.first?.risk != nil {batch(item,focused)}
   }
  }
 }
 @ViewBuilder private func commandRow(_ r:Entry,_ focused:String?,repeated:Bool=false)->some View {
  let open = !developer && teamTurn==nil && (focus.pinned==r.id || (focus.automatic && r.running && r.kind == .terminal && focused==r.id))
  let hint:String = (r.risk.map{$0.summary+"\n"} ?? "")+r.time+" · "+r.id+"\n"+r.cmd
  let identifier = r.running && r.kind == .terminal ? "perch.live-command":"perch.activity"
  Button{
   teamTurn=nil
   if !developer && focus.pinned==r.id {focus.resume()} else {focus.pin(r)}
  }label:{
   ActivityLine(row:r,developer:developer,selected:focused==r.id,pinned:focus.pinned==r.id,repeated:repeated)
  }.id(r.id).buttonStyle(.plain).accessibilityIdentifier(identifier).help(hint)
  if open {
   inspect(r).frame(height:workflow || r.skill != nil ? 390:r.detail != nil ? 245:205)
    .background(Color.primary.opacity(0.035),in:RoundedRectangle(cornerRadius:8))
  }
 }
 @ViewBuilder private func batch(_ batch:ActivityBatch,_ focused:String?)->some View {
  if let first=batch.rows.first {
   if batch.rows.count==1 {commandRow(first,focused)}
   else {
    let key="repeat/"+batch.id
    let open=disclosure[key] ?? batch.children.contains{$0.id==focus.pinned}
    let contains=batch.children.contains{$0.id==focused}
    Button{
     disclosure[key] = !open
     if first.kind == .mcp && focus.automatic && !open && !contains,let last=batch.rows.last {focus.pin(last)}
    }label:{
     ActivityLine(row:first,developer:developer,selected:contains && !open,pinned:contains && !open && !focus.automatic,count:batch.rows.count,open:open,anyFailed:batch.rows.contains{$0.failed},last:batch.rows.last)
    }.buttonStyle(.plain).help(first.cmd).accessibilityIdentifier("perch.batch."+first.shortID)
    if open {
     ForEach(batch.children){r in commandRow(r,focused,repeated:true).padding(.leading,10)}
    }
   }
  }
 }
 private func branch(_ group:TraceGroup,_ focused:String?,_ isLatest:Bool)->some View {
  let hasStep = !group.label.isEmpty
  let expanded = !hasStep || (disclosure[group.id] ?? (!q.isEmpty || isLatest || group.entries.contains{$0.running || $0.id==focused || $0.failed}))
  return VStack(alignment:.leading,spacing:0){
   if hasStep {header(group.id,group.label,group.entries,expanded,1).foregroundStyle(.secondary)}
   if expanded {
    VStack(alignment:.leading,spacing:1){
     ForEach(ActivityBatch.make(group.entries)){grouped in
      batch(grouped,focused)
     }
    }.padding(.leading,7).overlay(alignment:.leading){Rectangle().fill(Color.secondary.opacity(0.24)).frame(width:1)}.padding(.leading,hasStep ? 10:3)
   }
  }.padding(.leading,9)
 }
 private func tree(_ turns:[TraceTurn],_ focused:String?,earlier:Int=0)->some View {
  ScrollViewReader{proxy in
   ScrollView{
    LazyVStack(alignment:.leading,spacing:2){
     if earlier>0 {
      Button{limit=max(limit,records.count-earlier)+240}label:{
       let older=records.suffix(earlier)
       let flagged=older.contains{$0.risk != nil || $0.failed}
       Label(tr("加载更早的活动","Load earlier activity")+" · "+String(earlier),systemImage:flagged ? "exclamationmark.triangle":"chevron.up")
        .font(.caption).foregroundStyle(flagged ? Color.orange:blue).frame(maxWidth:.infinity).padding(.vertical,6)
      }.buttonStyle(.plain).accessibilityIdentifier("perch.earlier")
     }
     ForEach(turns){turn in
      let rows=turn.groups.flatMap{$0.entries}
      let latest=turn.id==turns.last?.id
      let expanded=disclosure[turn.id] ?? (!q.isEmpty || latest || teamTurn==turn.id || rows.contains{$0.running || $0.id==focused})
      let partial=earlier>0 && turn.id==turns.first?.id && records[records.count-earlier].trace.turn==rows.first?.trace.turn
      header(turn.id,(partial ? tr("部分 · ","Partial · "):"")+turn.title,rows,expanded,0)
      if let report=usage,let pair=report.turns.last(where:{$0.id==turn.id}) {TokenLine(pair:pair,report:report)}
      if expanded {
       if developer {
        ForEach(turn.groups){group in
         branch(group,focused,latest && group.id==turn.groups.last?.id)
        }
       } else {
        linearRows(rows,turn.id,focused)
       }
      }
     }
     Color.clear.frame(height:1).id("latest")
    }.padding(.horizontal,6)
   }
   .onChange(of:reset,initial:true){_,_ in
    if focus.automatic && teamTurn==nil {proxy.scrollTo("latest",anchor:.bottom)}
    else if !developer,let turn=teamTurn {proxy.scrollTo("team/"+turn,anchor:.top)}
    else if !developer,let id=focus.pinned {proxy.scrollTo(id,anchor:.top)}
   }
   .onChange(of:focus.pinned){_,id in if let id,!developer {proxy.scrollTo(id,anchor:.top)}}
   .onChange(of:teamTurn){_,turn in
    if let turn {proxy.scrollTo("team/"+turn,anchor:.top)}
   }
   .onChange(of:developer){_,_ in if let focused,!focus.automatic {proxy.scrollTo(focused,anchor:.center)}}
   .onChange(of:workflow){_,_ in if focus.automatic && teamTurn==nil {proxy.scrollTo("latest",anchor:.bottom)}}

  }
 }
 private func reveal(_ row:Entry,asFailure:Bool=false){
  stepsOpen=true
  if kind != nil || !q.isEmpty || risksOnly {
   kind=nil;q="";risksOnly=false
   DispatchQueue.main.async {showEvidence(row,asFailure:asFailure)}
   return
  }
  showEvidence(row,asFailure:asFailure)
 }
 private func showEvidence(_ row:Entry,asFailure:Bool){
  let turn=row.trace.turn.isEmpty ? "unknown":row.trace.turn
  disclosure=[turn:true]
  focus.resume()
  teamTurn=asFailure || row.childID==nil ? nil:turn
  if !asFailure,let id=row.childID {
   chosenChild=id;m.subtasks.children=[id]
  }else{
   workflow=true
   focus.pin(row)
  }
  reset+=1
 }
 private func noticeButton(_ notice:FlowSummary.Notice)->some View {
  let tint:Color=notice.informational ? blue:.orange
  return Button{reveal(notice.row)}label:{
     HStack(spacing:7){
      Image(systemName:notice.informational ? "info.circle":"exclamationmark.triangle.fill").foregroundStyle(tint)
      VStack(alignment:.leading,spacing:2){
       Text(verbatim:notice.title).fontWeight(.semibold).lineLimit(2)
       if notice.missingLine {
        Text(tr("回传记录中未见错误原文","Error line absent from return")).foregroundStyle(.secondary)
       }else{Text(verbatim:notice.row.cmd).foregroundStyle(.secondary).lineLimit(1)}
      }
      Spacer(minLength:0)
      Image(systemName:"chevron.right").foregroundStyle(.secondary)
     }.font(.system(size:11.5)).padding(8).background(tint.opacity(0.12),in:RoundedRectangle(cornerRadius:8))
    }.buttonStyle(.plain).padding(.horizontal,7).padding(.top,4).accessibilityIdentifier("perch.notice")
 }

 @ViewBuilder private func overview(_ summary:FlowSummary,glance:Bool)->some View {
  ActivityOverview(inspect:{row in
   reveal(row,asFailure:summary.ended && summary.failures.contains{$0.id==row.id})
  },summary:summary,developer:$developer,pinned:focus.pinned,glance:glance)
   .onChange(of:developer){_,_ in teamTurn=nil;disclosure=[:];reset+=1}
  if compact,summary.ended,let index=summary.failures.firstIndex(where:{$0.id==focus.pinned}) {
   HStack(spacing:10){
    Image(systemName:"exclamationmark.circle.fill").foregroundStyle(.red)
    Text("\(tr("失败记录","Failure"))  \(summary.failed-index) / \(summary.failed)").monospacedDigit()
    Spacer()
    Button{if index+1<summary.failed {reveal(summary.failures[index+1],asFailure:true)}}label:{
     Image(systemName:"chevron.up").frame(width:24,height:20)
    }.disabled(index+1>=summary.failed).help(tr("上一条失败记录","Previous failure")).accessibilityIdentifier("perch.failure.previous")
    Button{if index>0 {reveal(summary.failures[index-1],asFailure:true)}}label:{
     Image(systemName:"chevron.down").frame(width:24,height:20)
    }.disabled(index==0).help(tr("下一条失败记录","Next failure")).accessibilityIdentifier("perch.failure.next")
   }.font(.system(size:12,weight:.medium)).padding(.horizontal,10).padding(.vertical,4).background(Color.red.opacity(0.06))
  }else if compact,let notice=summary.notice {
   noticeButton(notice)
  }else if compact,let watch=summary.watch,watch==quiet,let row=summary.current {
   noticeButton(.init(row:row,title:tr("可见输出 5 分钟未变化","Visible output unchanged for 5 min"),informational:true))
  }
 }

 @ViewBuilder private var sessionMenu:some View {
  if local {Menu{
   Button(tr("测试实时输出（4 秒）","Test live output (4s)")){m.testStream()}.disabled(m.demoRunning || m.active==nil)
   Button(tr("启用项目实时追踪…","Enable live tracking…")){m.setup(true)}
   Button(tr("移除项目实时追踪…","Remove live tracking…")){m.setup(false)}
   Divider()
   Button(tr("跟随最近会话","Follow recent session")){m.setAutomatic(false);m.session=nil;focus.resume()}
   ForEach(m.feeds,id:\.url){f in Button("\(f.task.prefix(22)) · \(f.url.lastPathComponent.suffix(10))"){m.setAutomatic(false);m.session=f.url;focus.resume()}}
  }label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()}
 }

 private func controls(_ summary:FlowSummary)->some View {
  HStack(spacing:9){
   if !developer {
    if summary.hasOverview && compact && !searchOpen && !filtersOpen && focus.automatic && teamTurn==nil {
     Button{stepsOpen=false}label:{Image(systemName:"chevron.up").frame(width:22,height:20)}
      .accessibilityLabel(tr("收起执行过程","Hide steps")).help(tr("收起执行过程","Hide steps"))
    }else{Text(tr("活动","Activity")).font(.system(size:11,weight:.medium)).foregroundStyle(.secondary).fixedSize()}
    Button{searchOpen.toggle();if !searchOpen {q=""}}label:{Image(systemName:"magnifyingglass")}.help(tr("搜索活动","Search activities"))
    Button{filtersOpen.toggle()}label:{Image(systemName:filtersOpen || kind != nil || risksOnly ? "line.3.horizontal.decrease.circle.fill":"line.3.horizontal.decrease.circle")}.help(tr("筛选活动","Filter activities")).accessibilityIdentifier("perch.filters")
    Spacer(minLength:0)
   }
   if developer {TextField(tr("搜索","Search"),text:$q).textFieldStyle(.roundedBorder).help(tr("搜索任务、工具、输入输出或 ID","Find task, tool, input, output or ID"))}
   if developer || filtersOpen || risksOnly {Button{teamTurn=nil;risksOnly.toggle();focus.resume();disclosure=[:];reset+=1}label:{
    Image(systemName:risksOnly ? "exclamationmark.triangle.fill":"exclamationmark.triangle")
     .foregroundStyle(risksOnly ? Color.orange:Color.secondary)
     .frame(width:22,height:22).contentShape(Rectangle())
   }.buttonStyle(.plain).help(risksOnly ? tr("显示所有命令","Show all commands"):tr("只看风险活动","Show flagged activities only"))}
   FollowLatest(active:focus.automatic && teamTurn==nil && q.isEmpty && !risksOnly && kind==nil,filtered:!q.isEmpty || risksOnly || kind != nil){
    teamTurn=nil;searchOpen=false;filtersOpen=false;if !developer {workflow=false};focus.resume();disclosure=[:];q="";risksOnly=false;kind=nil;reset+=1
   }
   sessionMenu
  }.buttonStyle(.plain).padding(.horizontal,10).padding(.vertical,6)
 }

 @ViewBuilder private func results(_ turns:[TraceTurn],_ item:Entry?,earlier:Int)->some View {
  if !developer && kind == .agent && q.isEmpty && !risksOnly {
   ScrollView{AgentBranch(branches:[],dev:m.dev).padding(6)}
  }else if let e=item {
   if !developer {tree(turns,teamTurn==nil ? e.id:nil,earlier:earlier).id(kind).font(.system(size:12))} else {
   GeometryReader{g in
    VStack(spacing:0){
     tree(turns,e.id).id(kind).font(.system(size:12)).frame(height:g.size.height*((workflow || e.skill != nil) ? 0.23:0.58))
     Divider()
     inspect(e)
    }.font(.system(size:11,design:.monospaced))
   }
   }
  }else {Spacer();Text(risksOnly ? tr("没有匹配的风险活动","No matching flagged activities") : q.isEmpty && kind==nil ? empty:tr("没有匹配的活动","No matching activities")).foregroundStyle(.secondary).multilineTextAlignment(.center).padding();Spacer()}
 }

 @ViewBuilder private func flowHeader(_ summary:FlowSummary,glance:Bool)->some View {
   overview(summary,glance:glance)
   if let report=usage {
    if let last=report.turns.last,glance || !records.contains(where:{$0.trace.turn==last.id}) {
     HStack(spacing:0){
      Text(tr("本轮","Turn")).font(.caption2).padding(.leading,10)
      TokenLine(pair:last,report:report)
     }
    }
   }else if tokenSource != nil {
    if let failure=reader.failure {
     Button(failure+tr(" · 重试"," · Retry")){reader.start(tokenSource)}.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary).frame(height:25)
    }else{Text(tr("正在核对 Token…","Counting tokens…")).font(.caption).foregroundStyle(.secondary).frame(height:25)}
   }
 }
 private func recentActivity(_ summary:FlowSummary)->some View {
  VStack(alignment:.leading,spacing:0){
    Button{stepsOpen=true}label:{
     HStack{
      Text(tr("查看执行过程","Show steps")).fontWeight(.medium)
      Spacer()
      Text(String(summary.total)).monospacedDigit().foregroundStyle(.secondary)
      Image(systemName:"chevron.right").font(.caption)
     }.frame(height:36).contentShape(Rectangle())
    }.buttonStyle(.plain).foregroundStyle(blue).accessibilityIdentifier("perch.steps")
   if !summary.recentSteps.isEmpty {
    Divider()
    Text(tr("最近活动","Recent activity")).font(.caption.weight(.medium)).foregroundStyle(.secondary).padding(.vertical,8)
    ForEach(summary.recentSteps){step in
     Button{reveal(step,asFailure:step.failed)}label:{
      HStack(spacing:6){
       Image(systemName:step.running ? "waveform":step.failed ? "exclamationmark.circle":step.kind.icon)
        .foregroundStyle(step.running ? blue:step.failed ? .orange:.secondary)
       Text(verbatim:TurnVerification.classify(step) == .test ? tr("运行测试","Run tests"):step.actionTitle).lineLimit(1).truncationMode(.middle)
       Spacer(minLength:0)
       Text(step.resultLabel).foregroundStyle(.secondary).lineLimit(1).fixedSize()
      }.font(.system(size:11.5)).frame(height:25).contentShape(Rectangle())
     }.buttonStyle(.plain).help(step.cmd)
    }
   }
   if let live=summary.current,live.running,live.kind == .terminal,!live.output.isEmpty {
    Text(verbatim:String(live.output.suffix(2048).split(separator:"\n").suffix(5).joined(separator:"\n")))
     .font(.system(size:11,design:.monospaced)).textSelection(.enabled).lineLimit(7).truncationMode(.head)
     .padding(8).frame(maxWidth:.infinity,alignment:.leading).background(Color.secondary.opacity(0.06),in:RoundedRectangle(cornerRadius:7)).padding(.top,6)
   }
  }.padding(.horizontal,14).padding(.bottom,10)
 }
 var body:some View {
  let summary=FlowSummary(records,progress:progress,showNotice:compact)
  let glance=summary.hasOverview && compact && !stepsOpen && focus.automatic && teamTurn==nil && !searchOpen && !filtersOpen
  let window:[Entry]=glance ? []:compact && teamTurn==nil ? ActivityPresentation.recent(records,limit:limit,pinned:focus.pinned):records
  let presented=compact ? ActivityPresentation.linear(window,pinned:focus.pinned):records
  let filtered=ActivityPresentation.ofKind(kind,in:risksOnly ? presented.filter{$0.risk != nil}:presented)
  let turns=TraceTurn.make(filtered,query:q,groupSteps:developer)
  let rows:[Entry]=q.isEmpty ? filtered:Array(turns.flatMap{$0.groups}.flatMap{$0.entries}.reversed())
  let item=focus.current(rows,preferRunning:false)
  VStack(spacing:0){
   if glance {
    ScrollView {
     VStack(spacing:0){
      flowHeader(summary,glance:true)
      recentActivity(summary)
     }
    }
   }else{
   flowHeader(summary,glance:false)
   controls(summary)
   if !developer && searchOpen {TextField(tr("搜索活动","Search activities"),text:$q).textFieldStyle(.roundedBorder).padding(.horizontal,8)}
   if developer || filtersOpen || kind != nil {ActivityFilter(kind:$kind,rows:records)}
   Divider().onChange(of:kind){_,_ in teamTurn=nil;focus.resume();disclosure=[:];reset+=1}
   results(turns,item,earlier:records.count-window.count)
   }
   Divider()
   StatusBar(quota:m.quota,remote:m.remote,report:usage)
  }.onChange(of:tokenSource,initial:true){_,source in reader.start(source)}
   .onChange(of:tokenizer){_,_ in reader.start(tokenSource)}
   .onDisappear{reader.stop()}
   .task(id:summary.watch){
    quiet=nil
    guard let watch=summary.watch else{return}
    do {try await Task.sleep(for:quietDelay)} catch {return}
    if !Task.isCancelled {quiet=watch}
   }
   .onChange(of:q){_,_ in teamTurn=nil;focus.resume();disclosure=[:];reset+=1}
   .onChange(of:focus.automatic ? nil:records.map(\.id)){_,_ in focus.reconcile(records)}
   .onChange(of:focus.automatic ? nil:item?.output){_,_ in
    if let item,item.running,item.id==focus.pinned {focus.pin(item)}
   }
   .onChange(of:item?.id){_,_ in
    if focus.automatic,teamTurn==nil,let item {
     let turn=item.trace.turn.isEmpty ? "unknown":item.trace.turn
     disclosure[turn]=true;disclosure[turn+"/"+item.trace.step]=true;reset+=1
    }
   }
 }
}

struct WorkspaceTitle:View {
 @EnvironmentObject var m:Model
 @ObservedObject var d:Developer
 var body:some View {
  let remote=m.waitingForRoute ? m.awaitingSSH:m.page==4
  let title=remote ? Workspace.hostName:(m.active?.lastPathComponent ?? "Perch")
  HStack(spacing:6){
   Image(systemName:remote ? "server.rack":"desktopcomputer").foregroundStyle(.secondary)
   Text(title).font(.system(size:13,weight:.semibold)).lineLimit(1).truncationMode(.middle)
   Text(remote ? "SSH":tr("本机","Local")).foregroundStyle(.secondary).font(.caption).fixedSize()
   Spacer(minLength:0)
  }.frame(maxWidth:.infinity).frame(height:40).overlay {PanelGrip().help(tr("拖动标题栏移动窗口，松开后保持浮窗","Drag the title bar to detach the window"))}
  Button{m.setAutomatic(!m.autoProject)}label:{
   Image(systemName:m.autoProject ? "location.fill":"location.slash")
    .foregroundStyle(m.autoProject ? Color.accentColor:Color.secondary).frame(width:24,height:26)
  }.help((m.autoProject ? tr("自动跟随 · ","Following · "):tr("手动选择 · ","Manual · "))+d.match)
   .accessibilityLabel(tr("自动跟随对话","Follow active chat")).accessibilityValue(m.autoProject ? tr("开","On"):tr("关","Off"))
 }
}

struct StatusBar:View {
 @EnvironmentObject var m:Model
 @ObservedObject var quota:QuotaMonitor
 @ObservedObject var remote:Connection
 let report:TokenReport?
 @State private var usageOpen=false
 private var git:String {
  if m.page==4 {
   let repos=remote.repos
   guard !repos.isEmpty else{return "SSH · Git"}
   let name=repos.count==1 ? repos[0].branch:tr("\(repos.count) 个仓库","\(repos.count) repos")
   return name+" · "+String(repos.reduce(0){$0+$1.changes.count})
  }
  let rows=m.repos.filter{!$0.branch.isEmpty && ((m.page==1) || $0.url==m.active)}
  guard !rows.isEmpty else{return tr("本机","Local")}
  let name=rows.count==1 ? rows[0].branch:tr("\(rows.count) 个仓库","\(rows.count) repos")
  return name+" · "+String(rows.reduce(0){$0+$1.changes.count})
 }
 var body:some View {
  HStack(spacing:5){
   Button{usageOpen.toggle()}label:{
    Label(quota.remaining,systemImage:"chart.bar").fixedSize()
   }.help(tr("Codex 剩余额度","Codex remaining")).accessibilityIdentifier("perch.quota")
    .popover(isPresented:$usageOpen){quota.card.padding(8)}
   NetworkButton(monitor:m.network,remote:m.page==4,path:quota.path).id(m.page==4)
   if let report {TokenLine(pair:report.session,report:report).layoutPriority(1)}
   Spacer(minLength:0)
   Button{m.useTool(4)}label:{
    HStack(spacing:4){
     Image(systemName:"arrow.triangle.branch")
     Text(git).lineLimit(1).truncationMode(.middle)
    }
   }.help(git).accessibilityIdentifier("perch.status.git")
   if m.anyDirty {Circle().fill(.orange).frame(width:6,height:6)}
  }.font(.system(size:11)).monospacedDigit().buttonStyle(.plain).foregroundStyle(.secondary)
   .padding(.horizontal,10).frame(height:31)
 }
}
