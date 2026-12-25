import Carbon.HIToolbox
import SwiftUI
import AppKit
func askLocal(_ title:String,_ body:String,_ action:String?=nil)->Bool {
 let a=NSAlert();a.messageText=title;a.informativeText=body;a.addButton(withTitle:action ?? tr("好","OK"))
 if action != nil {a.addButton(withTitle:tr("取消","Cancel"))}
 return a.runModal() == .alertFirstButtonReturn
}
let blue=Color(red:0.16,green:0.44,blue:0.94)
class Model:NSObject, ObservableObject,NSApplicationDelegate,NSWindowDelegate {
 var panel:SidePanel!,tray:NSStatusItem!,axApp:AXUIElement?,axWindow:AXUIElement?,axObserver:AXObserver?,hot:EventHotKeyRef?
 let quota=QuotaMonitor()
 let network=HealthMonitor()
 let updates=UpdateCenter()
 var guide:NSWindow?
 let shells=ShellPool()
 // Keep expansion independent of lazy row lifetimes and transient route changes.
 @Published var subtasks=SubtaskSelection()
 @Published var toolsVisible=false
 @Published var extra=0
 @Published var wide=false
 var jumpLine=0
 let dev=Developer()
 @Published var currentRoute:DesktopRoute?
 @Published var nextRetry:Date?
 var awaitingSSH:Bool {
  if autoProject,case .remote=currentRoute {return true}
  return false
 }
 var routeEpoch=0,retries=0,misses=0,probes=0,checkingRoute=false,lastProbe=""
 let diagnostic=CommandLine.arguments.contains("--check-startup")
 let remote=Connection()
 var automaticRemote=false
 var lastFocused=false
 var initialPlacement=true
 var missingSince:Date?
 var waitingForRoute:Bool {
  guard autoProject else{return false}
  switch currentRoute {
  case .local:return page==4 || session==nil
  case .remote(let id):return page != 4 || dev.chosen?.id.lowercased() != id
  default:return true
  }
 }
 var axPID:pid_t=0,positioning=false,hidden=false,hotOK=false,status=tr("等待 Codex","Waiting for Codex"),lastTitle=""
 var left=UserDefaults.standard.bool(forKey:"dockOnLeft")
 @Published var autoProject = !UserDefaults.standard.bool(forKey:"pin")
 var keepVisible = !UserDefaults.standard.bool(forKey:"hideWhenInactive")
 func setAutomatic(_ value:Bool){
  guard autoProject != value else{return}
  routeEpoch+=1;nextRetry=nil;currentRoute=nil
  autoProject=value
  UserDefaults.standard.set(!value,forKey:"pin")
  dev.match=value ? tr("匹配中","Matching"):tr("手动选择","Manual")
  if value {pollRoute()} else if panel != nil {refresh()}
 }
 func manualHost(_ remoteHost:Bool){
  if remoteHost && Workspace.current==nil {editWorkspace();return}
  if (page==4) != remoteHost {setAutomatic(false)}
  if !remoteHost {dev.disconnect()}
  show(remoteHost ? 4:0)
 }
 var theme=UserDefaults.standard.integer(forKey:"theme"),sideWidth=UserDefaults.standard.object(forKey:"sideWidth") as? Int ?? 300
 @Published var rail=false
 @Published var free=false
 @Published var page=0
 @Published var roots=[URL](); @Published var repos=[Repo](); @Published var active:URL?; @Published var feeds=[Feed](); @Published var session:URL?
 @Published var file:URL?; @Published var text=""; @Published var base=""; @Published var diff=""; @Published var showDiff=false; @Published var external=false; @Published var tick=0; @Published var files=true
 @Published var tabs=[URL]()
 @Published var live=[Entry]()
 @Published var demoRunning=false
 @Published var testStatus=""
 func testStream(){
  guard let root=active,!demoRunning,let relay=Bundle.main.url(forResource:"relay",withExtension:"py") else{return}
  let proc=Process()
  let command=tr("for step in 1 2 3 4; do echo \"实时输出 $step / 4\"; sleep 1; done","for step in 1 2 3 4; do echo \"Live output $step / 4\"; sleep 1; done")
  proc.currentDirectoryURL=root
  TokenPython.configure(proc,arguments:[relay.path,"run","/bin/zsh","perch-test",command])
  proc.standardOutput=FileHandle.nullDevice
  proc.standardError=FileHandle.nullDevice
  proc.terminationHandler={ p in
   DispatchQueue.main.async {
    let ok=p.terminationStatus==0 && self.testStatus.contains("/ 4")
    self.testStatus=ok ? tr("实时输出测试通过","Live output verified"):
     p.terminationStatus==69 ? tr("本机 Python 不可用","Local Python unavailable"):
     tr("未收到实时输出","No live output received")
    self.demoRunning=false
    DispatchQueue.main.asyncAfter(deadline:.now()+4){
     if !self.demoRunning {self.testStatus=""}
    }
   }
  }
  do {
   try proc.run()
   demoRunning=true
   testStatus=tr("正在测试实时输出…","Testing live output…")
   Timer.scheduledTimer(withTimeInterval:0.2,repeats:true){[weak self] timer in
    guard let self,self.demoRunning else{timer.invalidate();return}
    if let line=readLive(root,"perch-test",exact:true).first(where:{$0.id=="live-\(proc.processIdentifier)"})?.output.split(separator:"\n").last {
     self.testStatus=String(line)
    }
   }
  }catch{_=askLocal(tr("无法启动测试","Could not start test"),error.localizedDescription)}
 }
 var buffers=[URL:Buffer](),views=[URL:NSScrollView]()
 var anyDirty:Bool {tabs.contains{changed($0)}}
 func applicationWillTerminate(_ notification:Notification){shells.tabs.forEach{$0.stop()};dev.stop();if (try? String(contentsOf:flag,encoding:.utf8))==String(getpid()){try? fm.removeItem(at:flag)}}
 let worker=DispatchQueue(label:"local.watch",qos:.utility),monitor=Monitor()
 var busy=false
 var dirty:Bool {!text.utf8.elementsEqual(base.utf8)}
 var feed:Feed? {session == nil ? feeds.first:feeds.first{$0.url==session}}
 var showNetwork=CommandLine.arguments.contains("--show-network")
 private var relayEvents:DispatchSourceFileSystemObject?
 private var lastRelayRead=0.0
 private var lastRouteRead=0.0,lastPosition=0.0,lastRefresh=0.0,lastScan=0.0
 var sidebarTimer:Timer?
 private func updateLive(){
   let now=ProcessInfo.processInfo.systemUptime
   guard now-lastRelayRead>=0.08 else{return}
   lastRelayRead=now
   guard self.panel?.isVisible==true,self.page != 4,self.extra==0,let root=self.active else{return}
   let items=readLive(root,self.session?.lastPathComponent)
   if let url=self.session, !items.isEmpty || !self.live.isEmpty {
    // Sync the selected transcript before assigning a new command to a progress step.
    if items.map({$0.id}) != self.live.map({$0.id}) {
     self.live=[]
     self.worker.async {
      let log=self.monitor.logs[url] ?? Log()
      log.read(url)
      guard inside(log.root,root.path) else{return}
      self.monitor.logs[url]=log
      let fresh=Feed(url:url,task:log.task,state:log.state,entries:log.entries,points:log.points,progress:log.progress,offset:log.offset)
      DispatchQueue.main.async {
       guard self.session==url,self.active==root,self.page != 4 else{return}
       self.feeds.removeAll{$0.url==url};self.feeds.insert(fresh,at:0)
       self.live=readLive(root,url.lastPathComponent)
      }
     }
     return
    }
   }
   // A quiet command only needs a new elapsed label once per second.
   if !items.elementsEqual(live,by:{$0.id==$1.id && $0.output==$1.output && $0.elapsed.prefix(while:{$0 != "."})==$1.elapsed.prefix(while:{$0 != "."})}) {live=items}
  }
 // One fallback timer. Window notifications and atomic relay writes still wake us immediately.
 private func pulse(){
  let now=ProcessInfo.processInfo.systemUptime
  if !hidden && (now-lastPosition>=0.8 || axObserver==nil) {lastPosition=now;position()}
  let visible=panel.isVisible && !hidden
  let active = !live.isEmpty || (page==4 ? dev.progress.phase == .active:feed?.progress.phase == .active)
  let delay=SidebarCadence.interval(visible:visible,focused:lastFocused,active:active,hasObserver:axObserver != nil)
  if now-lastRouteRead>=0.18 {
   lastRouteRead=now
   pollRoute()
   if visible && (relayEvents==nil || !live.isEmpty || now-lastRelayRead>=1) {updateLive()}
  }
  if visible && extra==0 && now-lastRefresh >= (page==4 || !lastFocused ? 6:2) {
   lastRefresh=now
   if page != 4 {
    // A quiet local Flow only needs periodic Git and session-menu reconciliation.
    let flow=page==3 && followingLocal && file==nil
    let size=flow ? session.flatMap{(try? fm.attributesOfItem(atPath:$0.path)[.size] as? NSNumber)?.uint64Value}:nil
    if SidebarCadence.needsScan(flow:flow,age:now-lastScan,offset:feed?.offset,size:size) {refresh()}
   }
   else if dev.chosen != nil {
    if dev.section==2 && remote.loaded != nil {remote.query(quiet:true)}
    if dev.section==1 {dev.refreshFolder()}
   }
  }
  let timer=Timer.scheduledTimer(withTimeInterval:delay,repeats:false){[weak self] _ in self?.pulse()}
  timer.tolerance=delay*0.1
  sidebarTimer=timer
 }
 func applicationDidFinishLaunching(_ notification:Notification){
  prepareStream()
  let fd=Darwin.open(streamDir.path,O_EVTONLY|O_CLOEXEC|O_NOFOLLOW)
  if fd>=0 {
   let events=DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:.write,queue:.main)
   events.setEventHandler{[weak self] in self?.updateLive()}
   events.setCancelHandler{Darwin.close(fd)}
   relayEvents=events;events.resume()
  }
  let paths=UserDefaults.standard.stringArray(forKey:"roots") ?? []
  roots=paths.map{URL(fileURLWithPath:$0).resolvingSymlinksInPath()}.filter{fm.fileExists(atPath:$0.path)}
  active=roots.first
  if CommandLine.arguments.contains("--show-git") {page=1;files=false;rail=false}
  if CommandLine.arguments.contains("--show-activity") {page=3;files=false;rail=false}
  boot()
  pulse()
  network.start(self)
  startSetup()
  if CommandLine.arguments.contains("--request-accessibility") {
   let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
   _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
  }
  if CommandLine.arguments.contains("--check-startup") {
   for delay in [2.0,8.0,20.0] {
    DispatchQueue.main.asyncAfter(deadline:.now()+delay){
     let repositories=self.repos.filter{!$0.branch.isEmpty}
     let github=repositories.filter{$0.site?.github==true}
     let gitState="local=\(self.followingLocal) gitView=\(self.page==1) repositories=\(repositories.count) github=\(github.count) githubChanges=\(github.reduce(0){$0+$1.changes.count})"
     let activity=self.feed?.entries ?? []
     let counts=Dictionary(grouping:activity,by:\.kind).mapValues(\.count)
     let batches=ActivityBatch.make(activity).filter{$0.rows.count>=2}.count
     let activityState="batches=\(batches) activityView=\(self.page==3) entries=\(activity.count) mcp=\(counts[.mcp] ?? 0) tools=\(counts[.tool] ?? 0) skill=\(counts[.skill] ?? 0)"
     let summary="\(activityState) \(gitState) pid=\(getpid()) ax=\(AXIsProcessTrusted()) observer=\(self.axObserver != nil) window=\(self.axWindow != nil) mode=\(self.status) visible=\(self.panel.isVisible) width=\(Int(self.panel.frame.width)) shortcut=\(self.hotOK) targets=\(NSRunningApplication.runningApplications(withBundleIdentifier:"com.openai.codex").count)"
     try? Data(summary.utf8).write(to:streamDir.appendingPathComponent("startup.txt"),options:.atomic)
    }
   }
  }
 }
 func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
  if !hidden && !free {position()}
  return false
 }
 func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {canLeave() ? .terminateNow:.terminateCancel}
 func canLeave()->Bool {if dev.saving {return false};if shells.tabs.contains(where:{!$0.status.hasPrefix(tr("已退出","Exited"))}) && !askLocal(tr("关闭全部终端？","Close all terminals?"),tr("将结束 ","This will end ")+String(shells.tabs.count)+tr(" 个终端会话。"," terminal sessions."),tr("退出","Quit")){return false};if dev.hasDrafts && !askLocal(tr("放弃开发机草稿？","Discard remote draft?"),((dev.dirty ? [dev.file]:[])+dev.drafts.values.map{$0.path}).joined(separator:"\n"),tr("放弃","Discard")){return false};return !anyDirty || askLocal(tr("放弃未保存的修改？","Discard unsaved changes?"),tabs.filter{changed($0)}.map{$0.path}.joined(separator:"\n"),tr("放弃修改","Discard changes"))}
 var followingLocal:Bool {if case .local=currentRoute {return autoProject && session != nil};return false}
 func refresh(){
  guard !busy,SidebarCadence.canRefresh(waitingForRoute:waitingForRoute,remote:page==4) else{return}
  busy=true;lastScan=ProcessInfo.processInfo.systemUptime
  let paths=roots,root=active,current=file,pinned=session,follow=followingLocal,gitView=page==1
  worker.async {
   let chosen=follow ? root.map{[$0]} ?? []:paths
   var seen=Set<String>()
   var rs=[Repo]()
   for u in chosen {
    if !gitView && (!follow || RepositoryDiscovery.isRepo(u)) {
     rs.append(Repo(u));continue
    }
    let found=RepositoryDiscovery.roots(u,includeParent:follow)
    if gitView {
     for dir in (found.isEmpty ? [u]:found) where seen.insert(dir.path).inserted {rs.append(Repo(dir))}
    } else {
     // Preserve the chat's file tree and terminal working directory.
     var workspace=Repo(u)
     for dir in found where inside(dir.path,u.path) {
      let relative=String(dir.path.dropFirst(u.path.count+1))
      let repo=Repo(dir)
      workspace.changes += repo.changes.map{Change(code:$0.code,path:relative+"/"+$0.path)}
     }
     rs.append(workspace)
    }
   }
   let repositories=rs
   let fs=root.map{self.monitor.scan($0,pinned)} ?? []
   let disk=current.flatMap{try? loadFile($0)}
   DispatchQueue.main.async {
    self.busy=false
    guard paths==self.roots,root==self.active,pinned==self.session,follow==self.followingLocal,gitView==(self.page==1) else{self.refresh();return}
    if self.repos != repositories {self.repos=repositories}
    if !self.feeds.elementsEqual(fs,by:{$0.url==$1.url && $0.offset==$1.offset && $0.entries.count==$1.entries.count}) {self.feeds=fs}
    if self.page==0 {self.tick+=1}
    if current != nil && self.file==current {
     if let d=disk,!self.dirty,!self.base.utf8.elementsEqual(d.utf8){self.base=d;self.text=d}
     self.external=disk == nil || !(disk?.utf8.elementsEqual(self.base.utf8) ?? false)
    }
   }
  }
 }
 func select(_ u:URL?){
  if active != u {setAutomatic(false);active=u;session=nil;feeds=[];live=[]}
  UserDefaults.standard.set(roots.map{$0.path},forKey:"roots");refresh()
 }
 @objc func add(){
  let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=false;p.allowsMultipleSelection=true;p.prompt=tr("添加项目","Add project")
  guard p.runModal() == .OK else{return}
  for v in p.urls {
   let u=v.resolvingSymlinksInPath()
   let repos=RepositoryDiscovery.roots(u,includeParent:false)
   let group = !fm.fileExists(atPath:u.appendingPathComponent(".git").path) && !repos.isEmpty && askLocal(tr("发现 \(repos.count) 个子仓库","Found \(repos.count) nested repositories"),tr("可分别显示每个仓库的分支与变更。取消则只打开所选目录。","Show branches and changes for each repository separately. Cancel to open only the selected folder."),tr("分别添加","Add separately"))
   for r in group ? repos:[u] where !roots.contains(r) {roots.append(r)}
  }
  setAutomatic(false);files=true;select(roots.last);show(0)
 }
 func open(_ u:URL,_ root:URL,_ patch:Bool=false){
  guard inside(u.resolvingSymlinksInPath().path,root.path) else{return}
  stash()
  if var b=buffers[u] {b.patch=patch;activate(u,b);return}
  do {
   let s = !fm.fileExists(atPath:u.path) && patch ? "" : try loadFile(u)
   let b=Buffer(root:root,text:s,base:s,patch:patch)
   tabs.append(u);buffers[u]=b;activate(u,b)
  } catch {_=askLocal(tr("无法打开","Could not open"),error.localizedDescription)}
 }
 func reload(_ u:URL){
  guard !dirty || askLocal(tr("放弃未保存的修改？","Discard unsaved changes?"),u.path,tr("放弃修改","Discard changes")) else{return}
  do{let s=try loadFile(u);base=s;text=s;external=false;stash()}catch{_=askLocal(tr("无法重新载入","Could not reload"),error.localizedDescription)}
 }
 func getDiff(){
  guard let u=file,let root=buffers[u]?.root else{return}
  diff=tr("正在读取…","Loading…")
  worker.async {
   let args=["diff","--no-ext-diff","--no-textconv","--no-color"]
   let staged=git(root,args+["--cached","--",u.path]).1
   let pending=git(root,args+["--",u.path]).1
   DispatchQueue.main.async {
    guard self.file==u else{return}
    self.diff=(staged.isEmpty ? "":tr("已暂存\n","Staged\n")+staged)+(pending.isEmpty ? "":tr("工作区\n","Working tree\n")+pending)
    if self.diff.isEmpty {self.diff=self.repos.first{$0.url==root}?.changes.contains{$0.code=="??" && root.appendingPathComponent($0.path).path==u.path} == true ? "+ "+self.base.replacingOccurrences(of:"\n",with:"\n+ ") : tr("没有已跟踪的差异","No tracked changes")}
   }
  }
 }
 @objc func save(){
  if extra != 0 {return};if page==4 {if dev.section==1 && dev.dirty {dev.transfer("save",dev.file)};return}
  guard page==2,let u=file,dirty else{return}
  do {try saveFile(u,base,text);base=text;external=false;refresh()}catch{_=askLocal(tr("未保存","Unsaved"),error.localizedDescription)}
 }
 func run(_ r:Repo,_ args:[String]){
  worker.async {
   let (ok,msg)=git(r.url,args)
   DispatchQueue.main.async {if !ok {_=askLocal(tr("Git 操作失败","Git operation failed"),msg)};self.refresh()}
  }
 }
}
struct Tree:View {
 @EnvironmentObject var m:Model
 let url:URL,root:URL,depth:Int
 @State var expanded=false
 var body:some View {
  let _=m.tick
  let kids=((try? fm.contentsOfDirectory(at:url,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey])) ?? []).filter{![".git",".DS_Store"].contains($0.lastPathComponent)}.sorted{a,b in a.hasDirectoryPath != b.hasDirectoryPath ? a.hasDirectoryPath:a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending}
  ForEach(kids,id:\.self){u in
   let folder=u.hasDirectoryPath && (try? u.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true
   Node(url:u,root:root,depth:depth,folder:folder)
  }
 }
}
struct Node:View {
 @EnvironmentObject var m:Model
 let url:URL,root:URL,depth:Int,folder:Bool
 @State var expanded=false
 var body:some View {
  Button{if folder{expanded.toggle()}else{m.open(url,root)}}label:{
   HStack(spacing:6){
    if folder {Image(systemName:expanded ? "chevron.down":"chevron.right").font(.system(size:10)).frame(width:12);Image(systemName:expanded ? "folder.fill":"folder").foregroundStyle(Color.cyan)}else{Glyph(url:url)}
    Text(url.lastPathComponent).lineLimit(1);Spacer()
    if let c=m.repos.first(where:{$0.url==root})?.changes.first(where:{$0.path==String(url.path.dropFirst(root.path.count+1))}) {Text(c.code.trimmingCharacters(in:.whitespaces)).font(.caption.monospaced()).foregroundStyle(c.code.contains("M") ? Color.orange:.mint)}
   }.padding(.leading,CGFloat(depth*13+8)).frame(height:24).contentShape(Rectangle())
  }.contextMenu{FileMenu(place:Place(remote:false,path:root.path),rel:String(url.path.dropFirst(root.path.count+1)),folder:folder)}.background(m.file==url ? blue.opacity(0.13):Color.clear).help(url.path)
  if expanded {AnyView(Tree(url:url,root:root,depth:depth+1))}
 }
}
struct Project:View {
 @EnvironmentObject var m:Model
 let r:Repo
 @State var expanded=true; @State var message=""
 var body:some View {
  HStack(spacing:6){
   Button{expanded.toggle();if !m.followingLocal {m.select(r.url)}}label:{Image(systemName:expanded ? "chevron.down":"chevron.right").frame(width:12)}
   Button{m.select(r.url);expanded=true}label:{Text(r.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)}
   Spacer()
   if !r.branch.isEmpty {Image(systemName:"arrow.triangle.branch");Text(r.branch).lineLimit(1).frame(maxWidth:72)}
   Text("\(r.changes.count)").font(.caption).padding(.horizontal,5).background(.quaternary,in:Capsule())
   Menu{
    FileMenu(place:Place(remote:false,path:r.id),rel:"",folder:true)
    Button(tr("在 Finder 中显示","Show in Finder")){NSWorkspace.shared.open(r.url)}
    if !m.followingLocal {Button(tr("从列表移除","Remove from list")){if m.tabs.contains(where:{m.buffers[$0]?.root==r.url}){_=askLocal(tr("请先关闭此项目的标签页","Close the tabs for this project first"),r.id)}else{m.roots.removeAll{$0==r.url};m.select(m.roots.first)}}}
   }label:{Image(systemName:"ellipsis")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
  }.padding(7).background(m.active==r.url ? blue.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:6)).help(r.id)
  if expanded {
   if m.files {Tree(url:r.url,root:r.url,depth:0)}
   else if r.branch.isEmpty {Button(tr("查看项目文件 →","Browse project files →")){m.show(0);m.select(r.url)}.padding(9).foregroundStyle(blue)}
   else {
    TextField(tr("提交说明","Commit message"),text:$message).textFieldStyle(.roundedBorder).padding(.top,5)
    Button{
     let names=r.changes.filter{$0.staged}.map{$0.path}.joined(separator:"\n")
     if askLocal(tr("提交 ","Commit all staged changes in ")+r.name+tr(" 的全部暂存内容？","?"),names+"\n\n"+message,tr("提交","Commit")){m.run(r,["commit","-m",message]);message=""}
    }label:{Label(tr("提交已暂存","Commit staged"),systemImage:"checkmark").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).disabled(message.isEmpty || !r.changes.contains{$0.staged}).padding(.vertical,5)
    if r.changes.isEmpty {Text(tr("工作区干净","Working tree clean")).foregroundStyle(.secondary).padding(8)}
    ForEach(r.changes){c in
     let u=r.url.appendingPathComponent(c.path)
     HStack(spacing:5){
      Button{m.open(u,r.url,true)}label:{HStack{Text(u.lastPathComponent).lineLimit(1);Spacer();Text(c.code).font(.system(.caption,design:.monospaced)).foregroundStyle(c.code.contains("D") ? Color.red:blue)}.contentShape(Rectangle())}
      Button{m.open(u,r.url)}label:{Image(systemName:"pencil")}.help(tr("编辑文件","Edit file"))
      Button{m.run(r,c.staged ? ["reset","-q","--",c.path]:["add","--",c.path])}label:{Image(systemName:c.staged ? "minus":"plus")}.help(c.staged ? tr("取消暂存","Unstage"):tr("暂存","Stage"))
     }.padding(.horizontal,7).frame(height:26).help(c.path)
    }
   }
   Divider().padding(.vertical,5)
  }
 }
}
struct Editor:NSViewRepresentable {
 let u:URL
 let model:Model
 @Binding var text:String
 class Delegate:NSObject,NSTextViewDelegate {
  var parent:Editor
  let regex:NSRegularExpression?
  var pending:DispatchWorkItem?
  init(_ e:Editor){parent=e;regex=Syntax.pattern(e.u)}
  func textDidChange(_ n:Notification){if let v=n.object as? NSTextView {guard parent.model.file==parent.u else{return}
   parent.text=v.string
   pending?.cancel()
   let next=DispatchWorkItem{[weak v,weak self] in if let v=v {Syntax.paint(v,self?.regex)}}
   pending=next;DispatchQueue.main.asyncAfter(deadline:.now()+0.09,execute:next)}}
 }
 func makeCoordinator()->Delegate {Delegate(self)}
 func makeNSView(context:Context)->NSScrollView {
  if let cached=model.views[u] { (cached.documentView as? NSTextView)?.delegate=context.coordinator;return cached }
  let s=NSScrollView(),v=CodeText(frame:NSRect(x:0,y:0,width:600,height:300))
  s.hasVerticalScroller=true;s.autohidesScrollers=true;s.documentView=v
  v.isVerticallyResizable=true;v.isHorizontallyResizable=false;v.autoresizingMask=[.width]
  v.maxSize=NSSize(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
  v.textContainer?.containerSize=NSSize(width:600,height:CGFloat.greatestFiniteMagnitude)
  v.textContainer?.widthTracksTextView=true
  v.backgroundColor = .textBackgroundColor;v.textColor = .textColor
  model.views[u]=s
  v.isRichText=false;v.isAutomaticQuoteSubstitutionEnabled=false;v.isAutomaticDashSubstitutionEnabled=false;v.isAutomaticTextReplacementEnabled=false;v.isAutomaticSpellingCorrectionEnabled=false;v.isContinuousSpellCheckingEnabled=false;v.allowsUndo=true;v.usesFindBar=true
  v.font = .monospacedSystemFont(ofSize:13,weight:.regular);v.textContainerInset=NSSize(width:45,height:12);v.delegate=context.coordinator
  return s
 }
 func updateNSView(_ s:NSScrollView,context:Context){
  let v=s.documentView as! NSTextView
  if !v.string.utf8.elementsEqual(text.utf8){v.string=text;v.undoManager?.removeAllActions();Syntax.paint(v,context.coordinator.regex)}
  if model.jumpLine>0 {jump(v,model.jumpLine);model.jumpLine=0}
 }
}
struct DocumentPane:View {
 @EnvironmentObject var m:Model
 var body:some View {
  VStack(spacing:0){
   if let u=m.file {
    Tabs()
    HStack {
     Image(systemName:"doc.text").foregroundStyle(blue)
     Text(u.deletingLastPathComponent().lastPathComponent+"  ›  "+u.lastPathComponent).fontWeight(.medium).lineLimit(1).help(u.path)
     if m.dirty {Circle().fill(.orange).frame(width:7,height:7)}
     Spacer()
     Picker("",selection:$m.showDiff){Text(tr("编辑","Edit")).tag(false);Text(tr("差异","Diff")).tag(true)}.labelsHidden().pickerStyle(.segmented).frame(width:115).onChange(of:m.showDiff){_,b in if b {m.getDiff()}}
     Button{if m.showDiff {m.getDiff()}else{m.reload(u)}}label:{Image(systemName:"arrow.clockwise")}.help(tr("重新载入","Reload"))
     Button(tr("保存","Save")){m.save()}.keyboardShortcut("s").disabled(!m.dirty).buttonStyle(.borderedProminent)
    }.padding(10)
    if m.dirty {Button(tr("放弃修改并重新载入","Discard changes and reload")){m.reload(u)}.buttonStyle(.link).padding(4)}
    if m.external {Text(tr("磁盘上的文件已更改或移除，保存前请核对。","The file changed or was removed on disk. Review it before saving.")).foregroundStyle(.orange).padding(6)}
    Divider()
    if m.showDiff {
     ScrollView([.horizontal,.vertical]){
      LazyVStack(alignment:.leading,spacing:2){
       ForEach(Array(m.diff.components(separatedBy:"\n").enumerated()),id:\.offset){_,line in
        Text(verbatim:line).foregroundStyle(line.hasPrefix("+") ? Color.green:line.hasPrefix("-") ? Color.red:line.hasPrefix("@@") ? blue:Color.primary).textSelection(.enabled)
       }
      }.font(.system(size:12,design:.monospaced)).padding()
     }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }else {Editor(u:u,model:m,text:$m.text).id(u)}
   }else{
    VStack(spacing:13){
     Image(systemName:"square.split.2x1").font(.system(size:36,weight:.light)).foregroundStyle(blue)
     Text(m.active?.lastPathComponent ?? "Perch").font(.title2.bold())
     Text(tr("选择文件开始编辑，或从变更列表查看差异","Select a file to edit or a change to view its diff")).foregroundStyle(.secondary)
     HStack{Button(tr("添加项目…","Add project…")){m.add()};Button(tr("浏览文件","Browse files")){m.files=true}.buttonStyle(.borderedProminent).disabled(m.active==nil)}
    }.frame(maxWidth:.infinity,maxHeight:.infinity)
   }
  }.background(Color(nsColor:.textBackgroundColor))
 }
}

@main struct Perch {
 static func main(){
  if CommandLine.arguments.contains("--version") {
   guard let version=Installer.version(Bundle.main.bundleURL) else{exit(1)}
   print(version);return
  }
  if CommandLine.arguments.contains("--check-quota") {
   do {
    let snapshot=try queryQuota()
    let rows=snapshot.rows
    print("Cycle data available=\(snapshot.usage != nil), models=\(snapshot.usage?.models.count ?? 0)")
    print("Codex usage OK, windows=\(rows.count), inRange=\(rows.allSatisfy{(0...100).contains($0.left)})")
    exit(0)
   } catch { print("Codex usage unavailable");exit(1) }
  }
  if Bundle.main.bundleURL.path.hasPrefix("/Volumes/"),Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Applications").resolvingSymlinksInPath().path=="/Applications" {
   _=NSApplication.shared
   _=askLocal(tr("请先安装 Perch","Install Perch first"),tr("把 Perch 拖到“应用程序”，再从那里打开并授权。","Drag Perch to Applications, then open it there before granting access."))
   return
  }
  let app=NSApplication.shared,model=Model()
  app.setActivationPolicy(.accessory);app.delegate=model
  let bar=NSMenu()
  func menu(_ name:String,_ items:[(String,Selector,String)]){
   let item=NSMenuItem();bar.addItem(item);let sub=NSMenu(title:name);item.submenu=sub
   for (title,sel,key) in items {let i=sub.addItem(withTitle:title,action:sel,keyEquivalent:key);if name==tr("文件","File") {i.target=model}}
  }
  menu("Perch",[(tr("退出","Quit"),#selector(NSApplication.terminate(_:)),"q")])
  menu(tr("文件","File"),[(tr("保存","Save"),#selector(Model.save),"s"),(tr("添加项目","Add project"),#selector(Model.add),"o"),(tr("关闭标签","Close tab"),#selector(Model.closeCurrent),"w")])
  menu(tr("编辑","Edit"),[(tr("撤销","Undo"),Selector(("undo:")),"z"),(tr("重做","Redo"),Selector(("redo:")),"Z"),(tr("剪切","Cut"),#selector(NSText.cut(_:)),"x"),(tr("复制","Copy"),#selector(NSText.copy(_:)),"c"),(tr("粘贴","Paste"),#selector(NSText.paste(_:)),"v"),(tr("全选","Select All"),#selector(NSText.selectAll(_:)),"a")])
  app.mainMenu=bar
  withExtendedLifetime(model){app.run()}
 }
}
extension Model {
 @objc func closeCurrent(){
  if extra==3,let tab=shells.tabs.first(where:{$0.id==shells.selection[place]}) {shells.remove(tab)}
  else if extra != 0 {extra=0;position()}
  else if page==4 && dev.section==1 && !dev.file.isEmpty {dev.closeTab(dev.file)}
  else if let u=file,page==2 {close(u)}else{compact()}
 }
}
