import AppKit
import SwiftUI
import SQLite3

struct ThreadInfo:Codable,Identifiable {
 let id:String,title:String,cwd:String
}
struct RemoteNode:Codable,Identifiable {
 let name:String,folder:Bool
 var id:String {name}
}
struct Packet:Decodable {
 var health:SessionSignals?
 var activity:Data?
 var turn:String?,step:String?,label:String?,start:Double?
 var entry:Entry? {
  guard let id,let cmd else{return nil}
  let t=start.map{Date(timeIntervalSince1970:$0).formatted(date:.omitted,time:.standard)} ?? ""
  return Entry(id:id,time:t,cmd:cmd,output:output ?? "",cwd:cwd ?? "",status:code.map(String.init) ?? "LIVE",elapsed:String(format:"%.1fs",elapsed ?? 0),trace:Trace(turn:turn ?? "",title:turn.map{tr("对话轮次 · ","Turn · ")+String($0.suffix(6))} ?? "",step:step ?? "",label:ActivityMask.text(label ?? "")),started:start)
 }
 var rows:[ThreadInfo]?,items:[RemoteNode]?,rev:String?,text:String?,error:String?
 var more:Bool?,syncing:Bool?,ready:Bool?,id:String?,cmd:String?,output:String?,elapsed:Double?,code:Int?,cwd:String?
}
struct Problem:LocalizedError {
 let errorDescription:String?
 init(_ s:String){errorDescription=s}
}
enum SSH32 {
 static func process(_ op:String)->Process {
  let p=Process()
  guard Workspace.current != nil, let url=Bundle.main.url(forResource:"bridge",withExtension:"py"),
        let script=try? Data(contentsOf:url) else{p.executableURL=URL(fileURLWithPath:"/usr/bin/false");return p}
  let runner="/usr/bin/python3 -I -B -c 'import base64;perchEnglish="+InterfaceLanguage.python+";exec(base64.b64decode(\""+script.base64EncodedString()+"\"))' "+Workspace.token+" "
  p.executableURL=URL(fileURLWithPath:"/usr/bin/ssh")
  p.arguments=["-T"]+Workspace.sshOptions+["-o","ConnectTimeout=6","-o","ControlMaster=no","-o","ServerAliveInterval=5","-o","ServerAliveCountMax=2",Workspace.hostName,runner+op]
  p.standardError=FileHandle.nullDevice
  return p
 }
 static func request(_ op:String,_ args:[String:String]=[:])throws->Packet {
  let p=process(op),input=Pipe(),output=Pipe()
  p.standardInput=input;p.standardOutput=output
  let data=try JSONEncoder().encode(args)
  try p.run()
  DispatchQueue.global().asyncAfter(deadline:.now()+22){if p.isRunning {p.terminate()}}
  DispatchQueue.global().async {
   try? input.fileHandleForWriting.write(contentsOf:data);try? input.fileHandleForWriting.close()
  }
  let result=output.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
  guard let message=try? JSONDecoder().decode(Packet.self,from:result) else{throw Problem(tr("SSH 请求失败，请检查 \(Workspace.hostName) 连接及转发脚本。","SSH request failed. Check the connection to \(Workspace.hostName) and the relay."))}
  if let error=message.error {throw Problem(error)}
  guard p.terminationStatus==0 else{throw Problem(tr("远程操作失败，请刷新确认磁盘内容。","Remote operation failed. Refresh to verify the file on disk."))}
  return message
 }
}
final class Developer:ObservableObject {
 @Published var showDiff=false
 @Published var section=0
 @Published var workspace=""
 struct Draft {let path:String, text:String, base:String, rev:String}
 @Published var drafts=[String:Draft]()
 var fileTicket=0
 var saving=false
 var hasDrafts:Bool {dirty || !drafts.isEmpty}
 @Published var opened=[String:[String]]()
 var lastFile=[String:String]()
 var visibleTabs:[String] {opened[workspace] ?? []}
 func park(){
  guard !file.isEmpty else{return}
  if dirty {drafts[file]=Draft(path:file,text:text,base:base,rev:revision)}
  showDiff=false;file="";text="";base="";revision="";hint=""
 }
 func selectFile(_ path:String){
  guard !busy,!path.isEmpty,path != file else{return}
  park()
  if let v=drafts.removeValue(forKey:path){
   activate(path,v.text,v.base,v.rev)
   hint=tr("已恢复未保存的草稿","Unsaved draft restored")
  }else{transfer("read",path)}
 }
 func activate(_ path:String,_ body:String,_ original:String,_ rev:String){
  if !visibleTabs.contains(path){opened[workspace,default:[]].append(path)}
  lastFile[workspace]=path
  file=path;text=body;base=original;revision=rev
  dir=path.split(separator:"/").dropLast().joined(separator:"/")
 }
 func closeTab(_ path:String){
  guard !busy else{return}
  let modified=path==file ? dirty : drafts[path] != nil
  guard !modified || askLocal(tr("放弃远程文件草稿？","Discard remote draft?"),path,tr("放弃","Discard")) else{return}
  opened[workspace]?.removeAll{$0==path}
  if lastFile[workspace]==path {lastFile[workspace]=nil}
  if path==file {park()}
  drafts[path]=nil
  if file.isEmpty {if let next=visibleTabs.last {selectFile(next)}else{transfer("list",dir)}}
 }
 func follow(_ relative:String){
  guard !saving else{return}
  park()
  fileTicket+=1;busy=false;nodes=[];dir=relative;workspace=relative;hint=""
  if let path=lastFile[relative]{selectFile(path)}else{transfer("list",relative)}
 }
 @Published var sessions=[ThreadInfo]()
 @Published var chosen:ThreadInfo?
 @Published var rows=[Packet]()
 @Published var history=[Entry]()
 @Published var progress=TurnProgress()
 var healthInput:FileHandle?
 var healthUpdate:((String,SessionSignals)->Void)?
 var timeline:[Entry] {
  Entry.mergeRelay(rows.compactMap{$0.entry},history:history)
 }
 @Published var stream=tr("未监听","Not listening")
 @Published var nodes=[RemoteNode]()
 @Published var dir=""
 @Published var file=""
 @Published var text=""
 @Published var base=""
 @Published var busy=false
 @Published var hint=""
 @Published var match=tr("等待识别","Waiting for a match")
 var indexedAt=Date.distantPast
 var indexCallbacks=[([ThreadInfo]?)->Void]()
 func cachedSession(_ id:String,at now:Date=Date())->ThreadInfo? {
  guard now.timeIntervalSince(indexedAt)<20 else{return nil}
  return sessions.first{$0.id.lowercased()==id}
 }
 var dirty:Bool {!text.utf8.elementsEqual(base.utf8)}
 var revision="",epoch=0,watch:Process?
 func index(_ done:@escaping ([ThreadInfo]?)->Void) {
  indexCallbacks.append(done)
  guard indexCallbacks.count==1 else{return}
  DispatchQueue.global(qos:.utility).async {
   let rows=try? SSH32.request("index").rows
   DispatchQueue.main.async {
    if let list=rows {self.sessions=list;self.indexedAt=Date()}
    let pending=self.indexCallbacks;self.indexCallbacks.removeAll()
    for callback in pending {callback(rows)}
   }
  }
 }
 func stop(){
  epoch+=1
  rows.removeAll{$0.code==nil}
  if let p=watch,p.isRunning {p.terminate()}
  watch=nil;healthInput=nil;stream=tr("监听已停止","Stopped listening")
 }
 func disconnect(){stop();chosen=nil;rows=[];history=[];progress=TurnProgress()}
 func listen(_ info:ThreadInfo){
  guard UUID(uuidString:info.id) != nil else{return}
  if chosen?.id==info.id && watch?.isRunning==true {return}
  stop()
  if chosen?.id != info.id {rows=[];history=[];progress=TurnProgress()}
  chosen=info;stream=tr("正在连接…","Connecting…")
  let ticket=epoch,p=SSH32.process("watch "+info.id+(info.cwd.isEmpty ? "":" activity")),out=Pipe()
  let healthPipe=Pipe()
  p.standardInput=healthPipe;p.standardOutput=out;watch=p
  healthInput=healthPipe.fileHandleForWriting
  _=fcntl(healthPipe.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
  do{try p.run()}catch{watch=nil;healthInput=nil;healthUpdate?(info.id,SessionSignals(failed:true));stream=tr("SSH 启动失败","Could not start SSH");return}
  DispatchQueue.global(qos:.userInitiated).async {
   let log=Log()
   var data=Data()
   while true {
    let chunk=out.fileHandleForReading.availableData
    if chunk.isEmpty {break}
    data.append(chunk)
    while let i=data.firstIndex(of:10){
     let line=data[..<i]
     defer {data.removeSubrange(...i)}
     if let msg=try? JSONDecoder().decode(Packet.self,from:line){
      if let data=msg.activity {log.ingest(data)}
      // Ingest bounded batches in order. Publish only a caught-up snapshot.
      if msg.more==true {continue}
      let snapshot=msg.activity != nil || msg.more==false ? (log.entries,log.progress):nil
      DispatchQueue.main.async {
       guard self.epoch==ticket else{return}
       if let health=msg.health {self.healthUpdate?(info.id,health);return}
       let loading=tr("正在同步历史…","Syncing history…")
       let ready=tr("已监听 · 等待命令","Listening · Waiting for commands")
       if let snapshot {
        self.progress=snapshot.1;self.history=snapshot.0
        if self.stream==loading {self.stream=ready}
        return
       }
       if msg.ready==true {self.stream=msg.syncing==true ? loading:ready}
       if let error=msg.error {self.stream=error}
       if let id=msg.id {
        if let idx=self.rows.firstIndex(where:{$0.id==id}){self.rows[idx]=msg}
        else {self.rows.insert(msg,at:0)}
        if self.rows.count>50 {self.rows.removeLast()}
        let n=self.rows.filter{$0.code==nil}.count
        self.stream=n==0 ? tr("已监听 · 等待命令","Listening · Waiting for commands"):tr("LIVE · \(n) 条执行中","LIVE · \(n) running")
       }
      }
     }
    }
   }
   p.waitUntilExit()
   DispatchQueue.main.async {
    guard self.epoch==ticket else{return}
    self.watch=nil;self.healthInput=nil;self.healthUpdate?(info.id,SessionSignals(failed:true));self.rows.removeAll{$0.code==nil}
    self.stream=tr("SSH 已断开，5 秒后重试","SSH disconnected, retry in 5s")
    DispatchQueue.main.asyncAfter(deadline:.now()+5){
     guard self.epoch==ticket,self.watch==nil else{return}
     self.listen(info)
    }
   }
  }
 }
 func refreshFolder(){
  guard !busy,file.isEmpty else{return}
  let ticket=fileTicket,path=dir
  DispatchQueue.global(qos:.utility).async {
   let list=try? SSH32.request("files",["op":"list","path":path]).items
   DispatchQueue.main.async {
    guard self.fileTicket==ticket,self.file.isEmpty,let list=list else{return}
    self.nodes=list
   }
  }
 }
 func transfer(_ op:String,_ path:String){
  guard !busy else{return}
  var args=["op":op,"path":path]
  let sent=text
  if op=="save" {
   guard file==path,!path.isEmpty,dirty,askLocal(tr("保存到 \(Workspace.hostName)？","Save to \(Workspace.hostName)?"),(Workspace.path+"/")+file,tr("保存","Save")) else{return}
   args["text"]=sent;args["rev"]=revision
  }
  fileTicket+=1;let serial=fileTicket;guard !saving else{return}
  saving=op=="save";busy=true;hint=tr("连接 \(Workspace.hostName)…","Connecting to \(Workspace.hostName)…")
  let payload=args
  DispatchQueue.global(qos:.userInitiated).async {
   let answer=Result{try SSH32.request("files",payload)}
   DispatchQueue.main.async {
    guard self.fileTicket==serial else{return}
    self.saving=false;self.busy=false
    switch answer {
    case .failure(let e):self.hint=e.localizedDescription
    case .success(let v):
     self.hint=""
     if let list=v.items {self.nodes=list;self.dir=path}
     if let rev=v.rev {
      self.revision=rev
      if let body=v.text {self.activate(path,body,body,rev)}
      else {self.base=sent;self.hint=tr("已保存到 \(Workspace.hostName)","Saved to \(Workspace.hostName)")}
     }
    }
   }
  }
 }
 func back(){
  guard !busy else{return}
  park();lastFile[workspace]=nil;nodes=[];transfer("list",dir)
 }
}
func localIndex(_ title:String)->[(URL,URL)]?{
 let home=fm.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
 var db:OpaquePointer?
 guard sqlite3_open_v2(home.appendingPathComponent("state_5.sqlite").path,&db,SQLITE_OPEN_READONLY,nil)==SQLITE_OK else{sqlite3_close(db);return nil}
 defer{sqlite3_close(db)}
 var rows=[(URL,URL)]()
 for label in [title]{
  var st:OpaquePointer?
  guard sqlite3_prepare_v2(db,"SELECT cwd,rollout_path FROM threads WHERE archived=0 AND id=?1 LIMIT 2",-1,&st,nil)==SQLITE_OK else{return nil}
  defer{sqlite3_finalize(st)}
  sqlite3_bind_text(st,1,label,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
  while true {
   let r=sqlite3_step(st);if r==SQLITE_DONE {break}
   guard r==SQLITE_ROW,let a=sqlite3_column_text(st,0),let b=sqlite3_column_text(st,1) else{return nil}
   let cwd=pathURL(String(cString:a)).resolvingSymlinksInPath(),log=pathURL(String(cString:b)).resolvingSymlinksInPath()
   guard inside(log.path,home.appendingPathComponent("sessions").path) else{return nil}
   rows.append((cwd,log))
  }
 }
 return rows
}
enum DesktopRoute:Equatable {
 case local(String), remote(String), unknown
 static func parse(_ route:String)->DesktopRoute {
  guard let c=URLComponents(string:route),c.scheme==nil,c.host==nil else{return .unknown}
  let parts=c.path.split(separator:"/")
  guard parts.count==2,parts[0]=="local",let uuid=UUID(uuidString:String(parts[1])) else{return .unknown}
  let id=uuid.uuidString.lowercased()
  let hosts=(c.queryItems ?? []).filter{$0.name=="hostId"}
  if hosts.isEmpty {return .local(id)}
  guard hosts.count==1,let host=hosts[0].value else{return .unknown}
  switch host {
  case "local":return .local(id)
  case "remote-ssh-discovered:"+Workspace.hostName where Workspace.current != nil:return .remote(id)
  default:return .unknown
  }
 }
 // Query only the desktop's active route. Never use the last modified chat as a proxy.
 static func decode(_ data:Data)->DesktopRoute {
  struct Saved:Decodable {let route:String}
  let decoder=JSONDecoder()
  if let route=try? decoder.decode(String.self,from:data){return parse(route)}
  if let saved=try? decoder.decode(Saved.self,from:data){return parse(saved.route)}
  return .unknown
 }
 static func current()->DesktopRoute? {
  let url=fm.homeDirectoryForCurrentUser.appendingPathComponent(".codex/.codex-global-state.sqlite")
  var db:OpaquePointer?
  defer{sqlite3_close(db)}
  guard sqlite3_open_v2(url.path,&db,SQLITE_OPEN_READONLY,nil)==SQLITE_OK else{return nil}
  var st:OpaquePointer?
  defer{sqlite3_finalize(st)}
  guard sqlite3_prepare_v2(db,"SELECT value FROM settings WHERE key='desktop-last-route-v1' LIMIT 2",-1,&st,nil)==SQLITE_OK,sqlite3_step(st)==SQLITE_ROW,let raw=sqlite3_column_text(st,0) else{return nil}
  let data=Data(bytes:raw,count:Int(sqlite3_column_bytes(st,0)))
  guard sqlite3_step(st)==SQLITE_DONE else{return .unknown}
  return decode(data)
 }
}
extension Model {
 func pollRoute(){
  guard autoProject else{return}
  guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.openai.codex").isEmpty else{
   if currentRoute != nil {routeEpoch+=1;dev.disconnect();currentRoute=nil;dev.match=tr("等待 Codex","Waiting for Codex")}
   return
  }
  guard !checkingRoute,!dev.saving else{return}
  checkingRoute=true;let generation=routeEpoch
  DispatchQueue.global(qos:.utility).async {
   let route=DesktopRoute.current()
   DispatchQueue.main.async {
    self.checkingRoute=false
    guard self.autoProject && self.routeEpoch==generation && !self.dev.saving else{return}
    if self.diagnostic && self.probes<1200 {
     self.probes+=1
     let state="mode=\(self.status) page=\(self.page) match=\(self.dev.match) remote=\(self.dev.chosen?.id.suffix(6) ?? "-") local=\(self.session?.deletingPathExtension().lastPathComponent.suffix(6) ?? "-") ssh=\(self.dev.stream) visible=\(self.panel.isVisible) section=\(self.dev.section) files=\(self.dev.nodes.count) gitCount=\(self.remote.repos.count) localRoots=\(self.repos.count)"
     if state != self.lastProbe {
      self.lastProbe=state
      try? Data(state.utf8).write(to:streamDir.appendingPathComponent("route-check.txt"),options:.atomic)
     }
    }
    guard let r=route else{
     self.misses+=1
     if self.misses==6 {self.applyRoute(.unknown)}
     return
    }
    self.misses=0
    if self.currentRoute != r || (self.nextRetry.map{$0 <= Date()} ?? false) {self.applyRoute(r)}
   }
  }
 }
 func attachProject(_ f:ThreadInfo, section:Int){
  let base=Workspace.path
  let path=(f.cwd as NSString).standardizingPath
  guard inside(path,base), !dev.saving else{dev.match=tr("目录不可用","Directory unavailable");return}
  let relative=path==base ? "":String(path.dropFirst(base.count+1))
  dev.section=section
  if dev.workspace != relative || (dev.file.isEmpty && dev.nodes.isEmpty) {dev.follow(relative)}
  else if section==1 {dev.refreshFolder()}
  remote.follow(path)
  dev.listen(f)
  page=4;position()
 }
 func applyRoute(_ r:DesktopRoute) {
  guard !dev.saving else{return}
  let section=page==4 ? dev.section : (page==1 ? 2 : page==3 ? 0:1)
  switch r {case .remote:break;default:remote.reset()}
  dev.fileTicket+=1;dev.busy=false
  if r != currentRoute {retries=0;if extra != 7 {extra=0}}
  currentRoute=r;routeEpoch+=1;let ticket=routeEpoch
  nextRetry=nil
  dev.disconnect()
  session=nil;live=[];feeds=[]
  func unavailable(_ message:String){
   self.retries=min(5,self.retries+1)
   self.dev.match=message
   self.nextRetry=Date().addingTimeInterval([1.5,3,6,15,30][self.retries-1])
  }
  switch r {
  case .unknown:
   dev.match=tr("待选择对话","Select a chat");return
  case .local(let id):
   automaticRemote=false
   guard let rows=localIndex(id),rows.count==1,let (cwd,log)=rows.first else{unavailable(tr("本机索引未找到此对话","Chat not found in the local index"));return}
   let sameRoot=active==cwd && page != 4
   retries=0;active=cwd;session=log;dev.match=tr("本机","Local")
   files=section != 2;page=section==2 ? 1:section==1 ? 0:3
   if !sameRoot {repos=[]};if extra==0 {refresh()};position()
  case .remote(let id):
   guard UUID(uuidString:id) != nil else{return}
   dev.match=tr("匹配中","Matching");automaticRemote=true
   if retries==0,let f=dev.cachedSession(id){
    dev.match=Workspace.hostName;attachProject(f,section:section);return
   }
   DispatchQueue.global(qos:.utility).async {
    let rows=try? SSH32.request("index "+id).rows
    DispatchQueue.main.async {
     guard self.routeEpoch==ticket,self.currentRoute==r,self.autoProject else{return}
     if self.dev.saving {self.currentRoute=nil;return}
     guard let rows else{unavailable(tr("SSH 会话索引读取失败","Could not read the SSH chat index"));return}
     guard rows.count==1,let f=rows.first,f.id.lowercased()==id else{
      unavailable(tr("当前远程工作区未找到此对话","Chat not found in this SSH workspace"));return
     }
     self.retries=0
     if !self.dev.sessions.isEmpty {
      self.dev.sessions=[f]+self.dev.sessions.filter{$0.id != id}.prefix(299)
     }
     self.dev.match=Workspace.hostName
     self.attachProject(f,section:section)
    }
   }
  }
 }
}
struct DevPane:View {
 @EnvironmentObject var m:Model
 @ObservedObject var d:Developer
 var body:some View{
  VStack(spacing:7){
   if d.section==1 || d.section==2 {Text(Workspace.path+(d.workspace.isEmpty ? "":"/"+d.workspace)).font(.caption).lineLimit(1).truncationMode(.middle).help(d.workspace).textSelection(.enabled)}
   if d.match==tr("匹配中","Matching") || d.match==tr("索引更新中","Updating index") {Spacer();ProgressView(tr("正在切换项目…","Switching projects…"));Spacer()}else if d.section==0 {terminal}
   else if d.section==1 {files}
   else {RemotePane(c:m.remote)}
   if d.section != 0 {Divider();StatusBar(quota:m.quota,remote:m.remote,report:nil)}
  }.padding(.horizontal,d.section==0 ? 0:8).padding(.top,7)
  .onAppear{if d.sessions.isEmpty && d.match != tr("匹配中","Matching") {d.index{_ in}};m.position()}
  .onChange(of:d.section){_,s in if s==1 && d.nodes.isEmpty && d.file.isEmpty {d.transfer("list",d.dir)};m.position()}
  .onChange(of:d.file){_,_ in m.position()}
 }
 var terminal:some View {

  return VStack(alignment:.leading,spacing:0){
   HStack(spacing:6){
    Menu{
     if let s=d.chosen {Button(tr("复制会话编号 · ","Copy session ID · ")+String(s.id.suffix(6))){copyText(s.id)}}
     Button(tr("刷新远程会话","Refresh remote sessions")){d.index{_ in}}
     Divider()
     ForEach(d.sessions){s in Button(String(s.title.prefix(35))+" · "+String(s.id.suffix(6))){m.setAutomatic(false);d.match=tr("手动选择","Manual");m.attachProject(s,section:0)}}
    }label:{Text(d.chosen?.title ?? tr("选择开发机对话","Select remote chat")).lineLimit(1)}.menuStyle(.borderlessButton)
    Text(d.stream).lineLimit(1).foregroundStyle(d.stream.hasPrefix("LIVE") ? Color.green:.secondary).help(d.stream)
    if d.watch != nil || d.stream.contains(tr("重试","retry")) {Button(tr("停止","Stop")){d.stop()}}
    else if let s=d.chosen {Button(tr("重连","Reconnect")){d.listen(s)}}
   }.font(.caption).padding(.horizontal,10).padding(.bottom,6)
   Divider()
   CommandTimeline(records:d.timeline,local:false,empty:d.chosen==nil ? tr("选择开发机对话查看活动","Select a remote chat"):d.stream,progress:d.progress,tokenSource:d.watch == nil ? nil:d.chosen.map{.ssh($0.id)})
    .id(d.chosen?.id ?? "")
  }
 }
 var files:some View{
  VStack(alignment:.leading,spacing:8){
   if !d.visibleTabs.isEmpty {
    ScrollViewReader{scroll in
     ScrollView(.horizontal,showsIndicators:false){
      HStack(spacing:3){
       ForEach(d.visibleTabs,id:\.self){path in
        HStack(spacing:5){
         if path==d.file ? d.dirty : d.drafts[path] != nil {Circle().fill(.orange).frame(width:6,height:6)}
         Button((path as NSString).lastPathComponent){d.selectFile(path)}.lineLimit(1)
         Button{d.closeTab(path)}label:{Image(systemName:"xmark").font(.caption2)}
        }.padding(6).background(Color.primary.opacity(path==d.file ? 0.10:0.03),in:RoundedRectangle(cornerRadius:5)).help(path).id(path)
       }
      }
     }.onChange(of:d.file,initial:true){_,path in scroll.scrollTo(path)}
    }.disabled(d.busy)
   }
   if !d.hint.isEmpty {Text(d.hint).textSelection(.enabled).foregroundStyle(.orange)}
   if d.file.isEmpty{
    HStack{
     Button{d.transfer("list",d.dir.split(separator:"/").dropLast().joined(separator:"/"))}label:{Image(systemName:"arrow.up")}.disabled(d.dir.isEmpty)
     Text(d.dir.isEmpty ? tr("工作区","Workspace"):d.dir).lineLimit(1).truncationMode(.head)
     Spacer()
     Menu{FileMenu(place:Place(remote:true,path:Workspace.path),rel:d.dir,folder:true)}label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
     Button{d.transfer("list",d.dir)}label:{Image(systemName:"arrow.clockwise")}
    }.disabled(d.busy)
    ScrollView{
     LazyVStack(alignment:.leading,spacing:0){
      ForEach(d.nodes){node in
       Button{
        let path=d.dir.isEmpty ? node.name:d.dir+"/"+node.name
        if node.folder {d.transfer("list",path)}else{d.selectFile(path)}
       }label:{
        HStack{Image(systemName:node.folder ? "folder":"doc.text").frame(width:18);Text(node.name).lineLimit(1);Spacer()}.frame(height:25).contentShape(Rectangle())
       }.disabled(d.busy).contextMenu{FileMenu(place:Place(remote:true,path:Workspace.path),rel:d.dir.isEmpty ? node.name:d.dir+"/"+node.name,folder:node.folder)}
      }
     }
    }
   }else{
    HStack{
     Button{d.back()}label:{Image(systemName:"chevron.left")}.disabled(d.busy)
     Text(d.file).lineLimit(1).truncationMode(.head).help(d.file)
     Spacer()
     EditorMode(diff:$d.showDiff)
     Button(tr("保存到开发机","Save to remote")){d.transfer("save",d.file)}.buttonStyle(.borderedProminent).disabled(!d.dirty || d.busy)
    }
    if d.showDiff {
     SavedDiff(place:Place(remote:true,path:Workspace.path),path:d.file,dirty:d.dirty).id(d.file)
    }else{RemoteEditor(text:$d.text,path:d.file,model:m).id(d.file)}
   }
  }
 }
}
struct RemoteEditor:NSViewRepresentable {
 @Binding var text:String
 let path:String
 let model:Model
 class Handler:NSObject,NSTextViewDelegate{
  let owner:RemoteEditor
  let regex:NSRegularExpression?
  init(_ v:RemoteEditor){owner=v;regex=Syntax.pattern(URL(fileURLWithPath:v.path))}
  func textDidChange(_ n:Notification){
   guard let v=n.object as? NSTextView else{return}
   owner.text=v.string;Syntax.paint(v,regex)
  }
 }
 func makeCoordinator()->Handler{Handler(self)}
 func makeNSView(context:Context)->NSScrollView{
  let scroll=NSTextView.scrollableTextView(),v=scroll.documentView as! NSTextView
  v.isRichText=false;v.allowsUndo=true;v.font = .monospacedSystemFont(ofSize:12,weight:.regular)
  v.isAutomaticQuoteSubstitutionEnabled=false;v.isAutomaticDashSubstitutionEnabled=false;v.isAutomaticTextReplacementEnabled=false;v.isAutomaticSpellingCorrectionEnabled=false
  v.textContainerInset=NSSize(width:8,height:9);v.string=text;v.delegate=context.coordinator;Syntax.paint(v,context.coordinator.regex)
  v.usesFindBar=true;if model.jumpLine>0 {jump(v,model.jumpLine);model.jumpLine=0}
  return scroll
 }
 func updateNSView(_ scroll:NSScrollView,context:Context){}
}
