import SwiftUI
import AppKit
struct Sidebar:View {
 @EnvironmentObject var m:Model
 @Environment(\.colorScheme) var scheme
 @State var filter=""
 var repo:Repo? {m.repos.first{$0.url==m.active}}
 var last:Entry? {m.live.first ?? m.feed?.entries.last}
 var body:some View {
  Group{
   if m.rail {
    VStack(spacing:10){
     icon("sidebar.right","展开"){m.rail=false;m.position()}
     Divider()
     icon(m.autoProject ? "link.circle.fill":"link.circle",m.autoProject ? "自动跟随已开启，点击关闭":"自动跟随已关闭，点击开启"){m.setAutomatic(!m.autoProject)}
      .foregroundStyle(m.autoProject ? Color.accentColor:Color.secondary)
     icon("folder","文件"){m.useTool(0)}
     icon("magnifyingglass","搜索"){m.useTool(1)}
     icon("shippingbox","Docker 容器"){m.useTool(7)}
     icon("terminal.fill","Shell"){m.useTool(3)}
     icon("arrow.triangle.branch","变更"){if m.page==4 {m.dev.section=2;m.show(4)}else{m.show(1)}}
      .overlay(alignment:.bottomTrailing){if m.page != 4,let n=repo?.changes.count,n>0 {Text("\(n)").font(.system(size:9)).padding(2).background(.orange,in:Capsule()).offset(x:6,y:6)}}
     if m.page != 4 && m.file != nil {icon("doc.text","编辑"){m.show(2)}}
     icon("server.rack","SSH 开发机"){m.manualHost(true)}
     icon("person.2","子 Agent · 当前会话"){m.useTool(8)}
     icon("terminal","终端"){if m.page==4 {m.dev.section=0;m.show(4)}else{m.show(3)}}
     if m.page != 4,let e=last {dot(e)}
     Spacer(minLength:0)
     icon("chevron.down","隐藏"){m.toggle()}
    }.padding(.vertical,14)
   } else {
    VStack(spacing:0){
     HStack(spacing:8){
      icon("sidebar.right","收起"){m.compact()}
      Text(m.page==4 ? "远程 · \(Workspace.hostName)":"本机 · "+(m.active?.lastPathComponent ?? "Perch")).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
       .frame(maxWidth:.infinity,alignment:.leading).frame(height:40)
       .overlay {PanelGrip().help("拖动标题栏移动窗口，松开后保持浮窗")}
      if m.free {icon("rectangle.on.rectangle","恢复吸附"){m.free=false;m.position()}}
      icon("server.rack","SSH 开发机与 GitLab"){m.manualHost(true)}
      icon("folder.badge.plus","添加项目"){m.add()}
      icon("minus","隐藏 ⌥⌘B"){m.toggle()}
     }.padding(.horizontal,10).frame(height:40)
     MatchBar(d:m.dev)
     Divider()
     HStack(spacing:0){
     VStack(spacing:0){
     if m.waitingForRoute {
      VStack(spacing:9){
       Image(systemName:"arrow.triangle.2.circlepath").font(.title2)
       Text("等待可用的 Codex 对话").fontWeight(.medium)
       Text("未匹配时可关闭上方的自动跟随，手动选择会话。").foregroundStyle(.secondary).multilineTextAlignment(.center)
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
       HStack{Image(systemName:"magnifyingglass");TextField("筛选项目或当前目录文件",text:$filter).textFieldStyle(.plain)
        if !filter.isEmpty {Button{filter=""}label:{Image(systemName:"xmark.circle.fill")}}
       }.foregroundStyle(.secondary).padding(6).background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:6)).padding(9)
      }
      if m.roots.isEmpty && !m.followingLocal {Spacer();Button("＋ 添加项目"){m.add()}.buttonStyle(.bordered);Spacer()}
      else {
       ScrollView{
        LazyVStack(alignment:.leading,spacing:2){
         ForEach(m.repos){r in
          if !m.files && !r.branch.isEmpty {GitPanel(place:Place(remote:false,path:r.id)).padding(.horizontal,4);Divider()}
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
        HStack{Image(systemName:"terminal");Text("终端").fontWeight(.medium);Spacer()
         if !m.live.isEmpty {Text("LIVE  \(m.live.count)").foregroundStyle(.green)}
         else {Text(m.session==nil ? "最近记录":"指定会话").foregroundStyle(.secondary)}
         Image(systemName:"chevron.up").font(.caption2)
        }
        if let e=last {
         HStack{dot(e);Text(e.cmd).lineLimit(1);Spacer();Text(e.elapsed).foregroundStyle(.secondary)}.font(.system(size:11,design:.monospaced))
         Text(verbatim:String(e.output.suffix(240))).font(.system(size:11,design:.monospaced)).lineLimit(2).truncationMode(.head).foregroundStyle(.secondary)
        }else{Text("等待 Codex 命令").foregroundStyle(.secondary)}
       }.padding(12).contentShape(Rectangle())
      }
     }
     }.frame(maxWidth:.infinity,maxHeight:.infinity)
     Divider()
     ActivityStrip(dev:m.dev)
     }
     Divider()
     if m.page==4 {DevStatus(d:m.dev).font(.caption).foregroundStyle(.secondary).frame(height:27)}else{HStack(spacing:5){
      Image(systemName:"arrow.triangle.branch");Text(repo?.branch.isEmpty==false ? repo!.branch:"本地").lineLimit(1)
      Spacer();Text("\(repo?.changes.count ?? 0) 项变更")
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
 @State var q=""; @State var selected:String?
 var body:some View {
  let records=m.live+(m.demo.map{[$0]} ?? [])+Array((m.feed?.entries ?? []).reversed())
  let rows=records.filter{q.isEmpty || $0.cmd.localizedCaseInsensitiveContains(q) || $0.output.localizedCaseInsensitiveContains(q)}
  let item=rows.first{$0.id==selected} ?? rows.first
  VStack(spacing:0){
   HStack{
    TextField("搜索命令或输出",text:$q).textFieldStyle(.roundedBorder)
    Button{selected=nil}label:{Image(systemName:"arrow.up.to.line")}.help("跟随最新命令")
    Menu{
     Button("测试实时输出（4 秒）"){selected=nil;q="";m.testStream()}.disabled(m.demoRunning || m.active==nil)
     if m.demo != nil {Button("清除测试记录"){m.demo=nil}}
     Button("启用项目实时追踪…"){m.setup(true)}
     Button("移除项目实时追踪…"){m.setup(false)}
     Divider()
     Button("跟随最近会话"){m.setAutomatic(false);m.session=nil;selected=nil}
     ForEach(m.feeds,id:\.url){f in Button(String(f.task.prefix(22))+" · "+f.url.lastPathComponent.suffix(10)){m.setAutomatic(false);m.session=f.url;selected=nil}}
    }label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
   }.padding(9)
   if let f=m.feed,!f.task.isEmpty {Text(f.task).lineLimit(2).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10).padding(.bottom,8).help(f.task)}
   if let e=item {
    GeometryReader{g in
     VStack(spacing:0){
      ScrollView{
       LazyVStack(spacing:1){
        ForEach(rows){r in
         Button{selected=r.id}label:{
          HStack{dot(r);Text(verbatim:r.cmd).lineLimit(1).truncationMode(.tail);Spacer(minLength:0);Text(r.status=="LIVE" ? "LIVE":r.elapsed).foregroundStyle(.secondary)}
           .padding(7).background(Color.primary.opacity(e.id==r.id ? 0.095:0),in:RoundedRectangle(cornerRadius:5)).contentShape(Rectangle())
         }.help(r.cmd)
        }
       }.padding(.horizontal,6)
      }.frame(height:g.size.height*0.36)
      Divider()
      HStack{Text(e.time);Text(e.status=="LIVE" ? "LIVE · "+e.elapsed:"exit "+e.status);Spacer();Button("复制命令"){copyText(e.cmd)};Button("复制输出"){copyText(e.output)}}.font(.system(size:11)).padding(9)
      ScrollViewReader{proxy in
       ScrollView{
        VStack(alignment:.leading,spacing:9){
         Text(verbatim:"$ "+e.cmd).foregroundStyle(Color.accentColor)
         Text(verbatim:e.output.isEmpty ? "等待输出…":e.output.replacingOccurrences(of:"\u{1b}\\[[0-9;]*m",with:"",options:.regularExpression))
         Color.clear.frame(height:1).id("end")
        }.textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(10)
       }.id(e.id).onChange(of:e.output){_,_ in if e.status=="LIVE" && selected==nil {proxy.scrollTo("end",anchor:.bottom)}}
      }.background(Color(nsColor:.textBackgroundColor))
     }.font(.system(size:11,design:.monospaced))
    }
   }else {Spacer();Text("暂无命令记录").foregroundStyle(.secondary);Spacer()}
  }.onChange(of:m.active){_,_ in selected=nil;q=""}.onChange(of:m.session){_,_ in selected=nil;q=""}
 }
}

struct DevStatus:View { @ObservedObject var d:Developer;var body:some View {Text("SSH  ·  对话匹配  "+d.match)} }

struct MatchBar:View {
 @EnvironmentObject var m:Model
 @ObservedObject var d:Developer
 var body:some View {
  HStack(spacing:7){
   if m.page==4 {Button("‹ 本机"){m.manualHost(false)}.fixedSize().help("手动切换到本机")}
   Text(m.autoProject ? d.match : (m.page==4 ? Workspace.hostName:"本机")).lineLimit(1).foregroundStyle(.secondary)
   Spacer(minLength:0)
   Toggle("自动跟随",isOn:Binding(get:{m.autoProject},set:{m.setAutomatic($0)}))
    .toggleStyle(.switch).controlSize(.small).fixedSize()
    .help(m.autoProject ? "已开启，跟随 Codex 当前对话":"已关闭，当前使用手动选择的会话")
  }.font(.system(size:11)).padding(.horizontal,12).frame(height:26).padding(.bottom,4)
 }
}
