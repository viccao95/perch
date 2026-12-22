import Carbon.HIToolbox
import SwiftUI
import AppKit
func askLocal(_ title:String,_ body:String,_ action:String?=nil)->Bool {
 let a=NSAlert();a.messageText=title;a.informativeText=body;a.addButton(withTitle:action ?? "好")
 if action != nil {a.addButton(withTitle:"取消")}
 return a.runModal() == .alertFirstButtonReturn
}
let blue=Color(red:0.16,green:0.44,blue:0.94)
class Model:NSObject, ObservableObject,NSApplicationDelegate,NSWindowDelegate {
 var panel:SidePanel!,tray:NSStatusItem!,axApp:AXUIElement?,axWindow:AXUIElement?,axObserver:AXObserver?,hot:EventHotKeyRef?
 let shells=ShellPool()
 @Published var extra=0
 @Published var wide=false
 var jumpLine=0
 let dev=Developer()
 @Published var currentRoute:DesktopRoute?
 var nextRetry:Date?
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
 var axPID:pid_t=0,positioning=false,hidden=false,hotOK=false,counter=0,status="等待 Codex",lastTitle=""
 var left=UserDefaults.standard.bool(forKey:"dockOnLeft")
 @Published var autoProject = !UserDefaults.standard.bool(forKey:"pin")
 var keepVisible = !UserDefaults.standard.bool(forKey:"hideWhenInactive")
 func setAutomatic(_ value:Bool){
  guard autoProject != value else{return}
  routeEpoch+=1;nextRetry=nil;currentRoute=nil
  autoProject=value
  UserDefaults.standard.set(!value,forKey:"pin")
  dev.match=value ? "匹配中":"手动选择"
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
 @Published var demo:Entry?
 @Published var demoRunning=false
 func testStream(){
  guard let root=active,!demoRunning,let relay=Bundle.main.url(forResource:"relay",withExtension:"py") else{return}
  setAutomatic(false);session=nil;demo=nil
  let proc=Process(),pipe=Pipe()
  let command="for step in 1 2 3 4; do echo \"实时输出 $step / 4\"; sleep 1; done; echo 测试完成"
  proc.currentDirectoryURL=root;proc.executableURL=URL(fileURLWithPath:"/usr/bin/python3")
  proc.arguments=["-I",relay.path,"run","/bin/zsh","perch-test",command]
  proc.standardOutput=pipe;proc.standardError=pipe
  proc.terminationHandler={ p in
   let output=String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
   DispatchQueue.main.async {
    self.demoRunning=false
    if root==self.active {self.demo=Entry(id:"test",time:"测试",cmd:command,output:output,cwd:root.path,status:String(p.terminationStatus),elapsed:"测试")}
   }
  }
  do {try proc.run();demoRunning=true}catch{_=askLocal("无法启动测试",error.localizedDescription)}
 }
 var buffers=[URL:Buffer](),views=[URL:NSScrollView]()
 var anyDirty:Bool {tabs.contains{changed($0)}}
 func applicationWillTerminate(_ notification:Notification){shells.tabs.forEach{$0.stop()};dev.stop();if (try? String(contentsOf:flag,encoding:.utf8))==String(getpid()){try? fm.removeItem(at:flag)}}
 let worker=DispatchQueue(label:"local.watch",qos:.utility),monitor=Monitor()
 var busy=false
 var dirty:Bool {!text.utf8.elementsEqual(base.utf8)}
 var feed:Feed? {session == nil ? feeds.first:feeds.first{$0.url==session}}
 func applicationDidFinishLaunching(_ notification:Notification){
  prepareStream()
  Timer.scheduledTimer(withTimeInterval:0.2,repeats:true){[weak self] _ in
   guard let self=self,self.panel?.isVisible==true,self.page != 4,self.extra==0,let root=self.active else{return}
   let items=readLive(root,self.session?.lastPathComponent)
   if !items.isEmpty || !self.live.isEmpty {self.live=items}
  }
  let paths=UserDefaults.standard.stringArray(forKey:"roots") ?? []
  roots=paths.map{URL(fileURLWithPath:$0).resolvingSymlinksInPath()}.filter{fm.fileExists(atPath:$0.path)}
  active=roots.first
  boot()
  startFollowing()
  if CommandLine.arguments.contains("--request-accessibility") {
   let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
   _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
  }
  if CommandLine.arguments.contains("--check-startup") {
   for delay in [2.0,8.0,20.0] {
    DispatchQueue.main.asyncAfter(deadline:.now()+delay){
     let summary="mode=\(self.status) visible=\(self.panel.isVisible) width=\(Int(self.panel.frame.width)) shortcut=\(self.hotOK) targets=\(NSRunningApplication.runningApplications(withBundleIdentifier:"com.openai.codex").count)"
     try? Data(summary.utf8).write(to:streamDir.appendingPathComponent("startup.txt"),options:.atomic)
    }
   }
  }
  Timer.scheduledTimer(withTimeInterval:6,repeats:true){[weak self] _ in
   guard let self=self,self.panel.isVisible,self.page==4,self.extra==0,self.dev.chosen != nil else{return}
   if self.dev.section==2 && self.remote.loaded != nil {self.remote.query(quiet:true)}
   if self.dev.section==1 {self.dev.refreshFolder()}
  }
  Timer.scheduledTimer(withTimeInterval:2,repeats:true){[weak self] _ in
   if let self=self,self.panel.isVisible,self.page != 4,self.extra==0 {self.refresh()}
  }
 }
 func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
  if !hidden && !free {position()}
  return false
 }
 func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {canLeave() ? .terminateNow:.terminateCancel}
 func canLeave()->Bool {if dev.saving {return false};if shells.tabs.contains(where:{!$0.status.hasPrefix("已退出")}) && !askLocal("关闭全部终端？","将结束 "+String(shells.tabs.count)+" 个终端会话。","退出"){return false};if dev.hasDrafts && !askLocal("放弃开发机草稿？",((dev.dirty ? [dev.file]:[])+dev.drafts.values.map{$0.path}).joined(separator:"\n"),"放弃"){return false};return !anyDirty || askLocal("放弃未保存的修改？",tabs.filter{changed($0)}.map{$0.path}.joined(separator:"\n"),"放弃修改")}
 var followingLocal:Bool {if case .local=currentRoute {return autoProject && session != nil};return false}
 func refresh(){
  if busy{return};busy=true
  let paths=roots,root=active,current=file,pinned=session,follow=followingLocal,gitView=page==1
  worker.async {
   var chosen=paths
   if follow,let u=root {
    chosen=[u]
    if gitView {
     var ancestor=u
     while ancestor.path != "/" && !fm.fileExists(atPath:ancestor.appendingPathComponent(".git").path) {
      let parent=ancestor.deletingLastPathComponent()
      if parent.path==ancestor.path {break}
      ancestor=parent
     }
     if fm.fileExists(atPath:ancestor.appendingPathComponent(".git").path) {chosen=[ancestor]}
     else {
      let children=(try? fm.contentsOfDirectory(at:u,includingPropertiesForKeys:[.isSymbolicLinkKey],options:.skipsHiddenFiles)) ?? []
      let gitRoots=children.filter{(try? $0.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==false && fm.fileExists(atPath:$0.appendingPathComponent(".git").path)}
      if !gitRoots.isEmpty {chosen=gitRoots.sorted{$0.path<$1.path}}
     }
    }
   }
   let rs=chosen.map(Repo.init)
   let fs=root.map{self.monitor.scan($0,pinned)} ?? []
   let disk=current.flatMap{try? loadFile($0)}
   DispatchQueue.main.async {
    self.busy=false
    guard paths==self.roots,root==self.active,pinned==self.session,follow==self.followingLocal,gitView==(self.page==1) else{self.refresh();return}
    if self.repos != rs {self.repos=rs}
    self.feeds=fs;self.tick+=1
    if current != nil && self.file==current {
     if let d=disk,!self.dirty,!self.base.utf8.elementsEqual(d.utf8){self.base=d;self.text=d}
     self.external=disk == nil || !(disk?.utf8.elementsEqual(self.base.utf8) ?? false)
    }
   }
  }
 }
 func select(_ u:URL?){
  if active != u {setAutomatic(false);active=u;session=nil;feeds=[];live=[];demo=nil}
  UserDefaults.standard.set(roots.map{$0.path},forKey:"roots");refresh()
 }
 @objc func add(){
  let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=false;p.allowsMultipleSelection=true;p.prompt="添加项目"
  guard p.runModal() == .OK else{return}
  for v in p.urls {
   let u=v.resolvingSymlinksInPath()
   let kids=(try? fm.contentsOfDirectory(at:u,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? []
   let repos=kids.filter{fm.fileExists(atPath:$0.appendingPathComponent(".git").path)}
   let group = !fm.fileExists(atPath:u.appendingPathComponent(".git").path) && !repos.isEmpty && askLocal("发现 \(repos.count) 个子仓库","可分别显示每个仓库的分支与变更。取消则只打开所选目录。","分别添加")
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
  } catch {_=askLocal("无法打开",error.localizedDescription)}
 }
 func reload(_ u:URL){
  guard !dirty || askLocal("放弃未保存的修改？",u.path,"放弃修改") else{return}
  do{let s=try loadFile(u);base=s;text=s;external=false;stash()}catch{_=askLocal("无法重新载入",error.localizedDescription)}
 }
 func getDiff(){
  guard let u=file,let root=buffers[u]?.root else{return}
  diff="正在读取…"
  worker.async {
   let args=["diff","--no-ext-diff","--no-textconv","--no-color"]
   let staged=git(root,args+["--cached","--",u.path]).1
   let pending=git(root,args+["--",u.path]).1
   DispatchQueue.main.async {
    guard self.file==u else{return}
    self.diff=(staged.isEmpty ? "":"已暂存\n"+staged)+(pending.isEmpty ? "":"工作区\n"+pending)
    if self.diff.isEmpty {self.diff=self.repos.first{$0.url==root}?.changes.contains{$0.code=="??" && root.appendingPathComponent($0.path).path==u.path} == true ? "+ "+self.base.replacingOccurrences(of:"\n",with:"\n+ ") : "没有已跟踪的差异"}
   }
  }
 }
 @objc func save(){
  if extra != 0 {return};if page==4 {if dev.section==1 && dev.dirty {dev.transfer("save",dev.file)};return}
  guard page==2,let u=file,dirty else{return}
  do {try saveFile(u,base,text);base=text;external=false;refresh()}catch{_=askLocal("未保存",error.localizedDescription)}
 }
 func run(_ r:Repo,_ args:[String]){
  worker.async {
   let (ok,msg)=git(r.url,args)
   DispatchQueue.main.async {if !ok {_=askLocal("Git 操作失败",msg)};self.refresh()}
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
    Button("在 Finder 中显示"){NSWorkspace.shared.open(r.url)}
    if !m.followingLocal {Button("从列表移除"){if m.tabs.contains(where:{m.buffers[$0]?.root==r.url}){_=askLocal("请先关闭此项目的标签页",r.id)}else{m.roots.removeAll{$0==r.url};m.select(m.roots.first)}}}
   }label:{Image(systemName:"ellipsis")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
  }.padding(7).background(m.active==r.url ? blue.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:6)).help(r.id)
  if expanded {
   if m.files {Tree(url:r.url,root:r.url,depth:0)}
   else if r.branch.isEmpty {Button("查看项目文件 →"){m.show(0);m.select(r.url)}.padding(9).foregroundStyle(blue)}
   else {
    TextField("提交说明",text:$message).textFieldStyle(.roundedBorder).padding(.top,5)
    Button{
     let names=r.changes.filter{$0.staged}.map{$0.path}.joined(separator:"\n")
     if askLocal("提交 "+r.name+" 的全部暂存内容？",names+"\n\n"+message,"提交"){m.run(r,["commit","-m",message]);message=""}
    }label:{Label("提交已暂存",systemImage:"checkmark").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).disabled(message.isEmpty || !r.changes.contains{$0.staged}).padding(.vertical,5)
    if r.changes.isEmpty {Text("工作区干净").foregroundStyle(.secondary).padding(8)}
    ForEach(r.changes){c in
     let u=r.url.appendingPathComponent(c.path)
     HStack(spacing:5){
      Button{m.open(u,r.url,true)}label:{HStack{Text(u.lastPathComponent).lineLimit(1);Spacer();Text(c.code).font(.system(.caption,design:.monospaced)).foregroundStyle(c.code.contains("D") ? Color.red:blue)}.contentShape(Rectangle())}
      Button{m.open(u,r.url)}label:{Image(systemName:"pencil")}.help("编辑文件")
      Button{m.run(r,c.staged ? ["reset","-q","--",c.path]:["add","--",c.path])}label:{Image(systemName:c.staged ? "minus":"plus")}.help(c.staged ? "取消暂存":"暂存")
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
     Picker("",selection:$m.showDiff){Text("编辑").tag(false);Text("差异").tag(true)}.labelsHidden().pickerStyle(.segmented).frame(width:115).onChange(of:m.showDiff){_,b in if b {m.getDiff()}}
     Button{if m.showDiff {m.getDiff()}else{m.reload(u)}}label:{Image(systemName:"arrow.clockwise")}.help("重新载入")
     Button("保存"){m.save()}.keyboardShortcut("s").disabled(!m.dirty).buttonStyle(.borderedProminent)
    }.padding(10)
    if m.dirty {Button("放弃修改并重新载入"){m.reload(u)}.buttonStyle(.link).padding(4)}
    if m.external {Text("磁盘上的文件已更改或移除，保存前请核对。").foregroundStyle(.orange).padding(6)}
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
     Text("选择文件开始编辑，或从变更列表查看差异").foregroundStyle(.secondary)
     HStack{Button("添加项目…"){m.add()};Button("浏览文件"){m.files=true}.buttonStyle(.borderedProminent).disabled(m.active==nil)}
    }.frame(maxWidth:.infinity,maxHeight:.infinity)
   }
  }.background(Color(nsColor:.textBackgroundColor))
 }
}

@main struct Perch {
 static func main(){
  let app=NSApplication.shared,model=Model()
  app.setActivationPolicy(.accessory);app.delegate=model
  let bar=NSMenu()
  func menu(_ name:String,_ items:[(String,Selector,String)]){
   let item=NSMenuItem();bar.addItem(item);let sub=NSMenu(title:name);item.submenu=sub
   for (title,sel,key) in items {let i=sub.addItem(withTitle:title,action:sel,keyEquivalent:key);if name=="文件" {i.target=model}}
  }
  menu("Perch",[("退出",#selector(NSApplication.terminate(_:)),"q")])
  menu("文件",[("保存",#selector(Model.save),"s"),("添加项目",#selector(Model.add),"o"),("关闭标签",#selector(Model.closeCurrent),"w")])
  menu("编辑",[("撤销",Selector(("undo:")),"z"),("重做",Selector(("redo:")),"Z"),("剪切",#selector(NSText.cut(_:)),"x"),("复制",#selector(NSText.copy(_:)),"c"),("粘贴",#selector(NSText.paste(_:)),"v"),("全选",#selector(NSText.selectAll(_:)),"a")])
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
