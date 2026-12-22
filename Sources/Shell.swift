import SwiftUI
import AppKit
import WebKit

struct Place:Hashable {
 let remote:Bool,path:String
 var host:String {remote ? Workspace.hostName:"Mac"}
 var label:String {host+" · "+path}
 var key:String {host+"|"+path}
}
extension Model {
 var place:Place {
  if page==4 {return Place(remote:true,path:Workspace.path+(dev.workspace.isEmpty ? "":"/"+dev.workspace))}
  return Place(remote:false,path:active?.path ?? "")
 }
}
func spawnTerminal(_ place:Place,_ target:ContainerTarget?)throws->(pid_t,Int32) {
 if place.remote && Workspace.current==nil {throw Problem(tr("请先配置开发机","Configure a remote host first"))}
 let localShell=ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
 let destination=place.path.replacingOccurrences(of:"'",with:"'\\''")
 var args=place.remote ? ["/usr/bin/ssh","-tt","-o","BatchMode=yes","-o","StrictHostKeyChecking=yes","-o","UpdateHostKeys=no","-o","ForwardAgent=no","-o","ForwardX11=no","-o","ClearAllForwardings=yes","-o","ConnectTimeout=8","-o","ServerAliveInterval=10","-o","ServerAliveCountMax=3","-o","ControlPath=none",Workspace.hostName,"cd -- '"+destination+"' && exec \"$SHELL\" -i"] : [localShell,"-l"]
 if let t=target {
  let command=try t.command(place.remote,["exec","-it",t.id,"/bin/sh"])
  if place.remote {args[args.count-1]=command.joined(separator:" ")}else{args=command}
 }
 var env=ProcessInfo.processInfo.environment
 if target != nil {env["DOCKER_CONTEXT"]=nil;env["DOCKER_HOST"]=nil}
 env["TERM"]="xterm-256color";env["COLORTERM"]="truecolor";env["TERM_PROGRAM"]="Perch"
 var argv=args.map{strdup($0)}+[nil]
 var envp=env.map{strdup($0.key+"="+$0.value)}+[nil]
 defer{argv.forEach{free($0)};envp.forEach{free($0)}}
 var fd:Int32 = -1
 let pid=perchPTY(&fd,place.remote ? "/":place.path,&argv,&envp)
 guard pid>0 else{throw Problem(tr("无法打开伪终端","Could not open pseudo-terminal"))}
 return (pid,fd)
}
class WebShell:WKWebView {
 override func performKeyEquivalent(with event:NSEvent)->Bool {
  if event.modifierFlags.contains(.command),event.charactersIgnoringModifiers=="v" {
   if let s=NSPasteboard.general.string(forType:.string) {
    if !s.contains("\n") || askLocal(tr("向当前终端粘贴多行文本？","Paste multiple lines into this terminal?"),String(s.prefix(300)),tr("粘贴","Paste")) {
     callAsyncJavaScript("window.pasteText(value)",arguments:["value":s],in:nil,in:.page,completionHandler:nil)
    }
   }
   return true
  }
  return super.performKeyEquivalent(with:event)
 }
}
final class ShellTab:NSObject,ObservableObject,Identifiable,WKScriptMessageHandler,WKNavigationDelegate {
 let id=UUID(),place:Place,number:Int
 let web:WebShell
 private var fd:Int32 = -1,pid:pid_t=0
 private var source:DispatchSourceRead?
 private let writer=DispatchQueue(label:"perch.terminal.write")
 @Published var status=tr("加载中","Loading")
 var closed=false
 let target:ContainerTarget?
 init(_ place:Place,_ n:Int,_ target:ContainerTarget?){
  self.target=target
  self.place=place;number=n
  let cfg=WKWebViewConfiguration();cfg.websiteDataStore = .nonPersistent()
  cfg.preferences.javaScriptCanOpenWindowsAutomatically=false
  web=WebShell(frame:NSRect(x:0,y:0,width:520,height:400),configuration:cfg)
  super.init()
  cfg.userContentController.add(self,name:"pty");web.navigationDelegate=self
  guard let u=Bundle.main.url(forResource:"index",withExtension:"html",subdirectory:"Terminal") else{status=tr("资源缺失","Missing resources");return}
  web.loadFileURL(u,allowingReadAccessTo:u.deletingLastPathComponent())
 }
 func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
  decisionHandler(action.request.url?.isFileURL==true && action.navigationType == .other ? .allow:.cancel)
 }
 func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage){
  guard !closed,message.frameInfo.isMainFrame,let value=message.body as? Obj else{return}
  if value["ready"] != nil && pid==0 {start()}
  if let s=value["data"] as? String {send(s)}
  if let s=value["copy"] as? String {copyText(s)}
  if let cols=value["cols"] as? Int32,let rows=value["rows"] as? Int32,fd>=0 {perchSize(fd,cols,rows)}
 }
 func start(){
  do{
   (pid,fd)=try spawnTerminal(place,target);status=tr("运行中","Running")
   let descriptor=fd,child=pid
   let input=DispatchSource.makeReadSource(fileDescriptor:descriptor,queue:.main)
   input.setEventHandler{[weak self] in
    guard let self=self,self.fd>=0 else{return}
    var data=[UInt8](repeating:0,count:32768)
    let n=Darwin.read(descriptor,&data,data.count)
    if n<=0 {self.finish();return}
    let blob=Data(data.prefix(n)).base64EncodedString()
    self.web.evaluateJavaScript("window.putChunk('"+blob+"')",completionHandler:nil)
   }
   input.setCancelHandler{Darwin.close(descriptor)}
   source=input;input.resume()
   web.evaluateJavaScript("fit.fit();send({cols:term.cols,rows:term.rows});term.focus()",completionHandler:nil)
   DispatchQueue.global().async {
    var code:Int32=0
    while waitpid(child,&code,0)<0 && errno==EINTR {}
    DispatchQueue.main.async{[weak self] in self?.pid = -1;self?.status=tr("已退出 · ","Exited · ")+String(code>>8)}
   }
  }catch{status=error.localizedDescription}
 }
 func send(_ s:String){
  guard fd>=0 else{return}
  let f=dup(fd);guard f>=0 else{return}
  writer.async {
   defer{Darwin.close(f)}
   Data(s.utf8).withUnsafeBytes{ b in
    var i=0
    while i<b.count {let n=Darwin.write(f,b.baseAddress!.advanced(by:i),b.count-i);if n<=0{break};i+=n}
   }
  }
 }
 func finish(){source?.cancel();source=nil;fd = -1}
 func stop(){
  closed=true
  if pid>0 {kill(pid,SIGHUP)}
  finish();web.configuration.userContentController.removeScriptMessageHandler(forName:"pty");web.stopLoading()
 }
}
final class ShellPool:ObservableObject {
 @Published var tabs=[ShellTab]()
 @Published var selection=[Place:UUID]()
 var count=0
 func newTab(_ p:Place,_ target:ContainerTarget?=nil){
  guard p.path.hasPrefix("/") else{return}
  count+=1;let tab=ShellTab(p,count,target);tabs.append(tab);selection[p]=tab.id
 }
 func remove(_ t:ShellTab){
  guard t.status.hasPrefix(tr("已退出","Exited")) || askLocal(tr("关闭终端 \(t.number)？","Close terminal \(t.number)?"),t.place.label+tr("\n此操作会结束此终端的会话。","\nThis will end the terminal session."),tr("关闭","Close")) else{return}
  t.stop();tabs.removeAll{$0.id==t.id}
  selection[t.place]=tabs.last{$0.place==t.place}?.id
 }
}
struct TerminalHost:NSViewRepresentable {
 let tab:ShellTab
 func makeNSView(context:Context)->WebShell {tab.web}
 func updateNSView(_ view:WebShell,context:Context){}
}
struct LiveShell:View {
 @ObservedObject var tab:ShellTab
 var body:some View{
  VStack(spacing:0){
   TerminalHost(tab:tab).id(tab.id)
   HStack{
    Text(tab.status).foregroundStyle(.secondary);Spacer()
    Button("Ctrl C"){tab.send("\u{3}")}
    Button(tr("清屏","Clear")){tab.web.evaluateJavaScript("window.clearScreen()",completionHandler:nil)}
   }.padding(8)
  }
 }
}
struct ShellPane:View{
 @EnvironmentObject var m:Model
 @ObservedObject var pool:ShellPool
 let place:Place
 var body:some View{
  let list=pool.tabs.filter{$0.place==place}
  VStack(spacing:0){
   Text(place.label).lineLimit(1).truncationMode(.middle).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(10)
   HStack{
    ScrollView(.horizontal,showsIndicators:false){
     HStack{
      ForEach(list){t in
       HStack{Button(t.target?.name ?? "Shell \(t.number)"){pool.selection[place]=t.id}
        Button{pool.remove(t)}label:{Image(systemName:"xmark").font(.caption2)}
       }.padding(6).background(Color.primary.opacity(pool.selection[place]==t.id ? 0.1:0.025),in:RoundedRectangle(cornerRadius:5))
      }
     }
    }
    Button{pool.newTab(place)}label:{Image(systemName:"plus")}.help(tr("新建终端","New terminal"))
    Button{m.wide.toggle();m.position()}label:{Image(systemName:m.wide ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right")}.help(tr("切换宽度","Toggle width"))
   }.padding(8)
   if let t=list.first(where:{$0.id==pool.selection[place]}) ?? list.first {LiveShell(tab:t).id(t.id)}
   else{
    Spacer()
    Image(systemName:"terminal").font(.system(size:30)).foregroundStyle(.secondary)
    Button(place.remote ? tr("连接 \(Workspace.hostName)","Connect to \(Workspace.hostName)"):tr("打开本机终端","Open local terminal")){pool.newTab(place)}.buttonStyle(.bordered).disabled(place.path.isEmpty).padding()
    Text(tr("切换项目将保留此处的 Shell 会话","Shell sessions stay open when switching projects")).foregroundStyle(.secondary)
    Spacer()
   }
  }
 }
}
