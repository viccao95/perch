import SwiftUI
import AppKit

struct ContainerRow:Decodable,Identifiable {
 let id:String,name:String,image:String,state:String,status:String,ports:String,project:String,directory:String,configs:String
 var group:String {project.isEmpty ? tr("独立容器","Standalone"):project}
 var running:Bool {state=="running"}
}
struct ContainerTarget {
 let id:String,name:String,endpoint:String
 func command(_ remote:Bool,_ args:[String])throws->[String]{
  guard id.range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil, endpoint.hasPrefix("unix:///") else{throw Problem(tr("容器参数不可用","Container options unavailable"))}
  if remote {
   guard endpoint=="unix:///var/run/docker.sock" else{throw Problem(tr("远程引擎地址不匹配","Remote engine mismatch"))}
   return ["/usr/bin/docker","--host",endpoint]+args
  }
  guard let bin=["/usr/bin/docker","/usr/local/bin/docker","/opt/homebrew/bin/docker","/Applications/Docker.app/Contents/Resources/bin/docker"].first(where:{fm.isExecutableFile(atPath:$0)}) else{throw Problem(tr("未安装 Docker","Docker not installed"))}
  return [bin,"--host",endpoint]+args
 }
}
final class ContainerLogs:ObservableObject {
 @Published var text=""; @Published var status=""
 private var process:Process?
 private var buffer=Data()
 func stop(){
  if let p=process,p.isRunning {p.terminate()}
  process=nil
 }
 deinit{stop()}
 func start(_ remote:Bool,_ target:ContainerTarget){
  stop();buffer=Data();text=""
  let p=Process(),pipe=Pipe()
  do {
   if remote && Workspace.current==nil {throw Problem(tr("请先配置开发机","Configure a remote host first"))}
   let args=try target.command(remote,["logs","--tail","150","--follow",target.id])
   if remote {p.executableURL=URL(fileURLWithPath:"/usr/bin/ssh");p.arguments=["-T","-o","BatchMode=yes","-o","StrictHostKeyChecking=yes","-o","UpdateHostKeys=no","-o","ClearAllForwardings=yes","-o","ForwardAgent=no","-o","ForwardX11=no","-o","ControlPath=none","-o","ConnectTimeout=7","-o","ServerAliveInterval=10","-o","ServerAliveCountMax=2",Workspace.hostName,args.joined(separator:" ")]}
   else {p.executableURL=URL(fileURLWithPath:args[0]);p.arguments=Array(args.dropFirst())}
   p.standardOutput=pipe;p.standardError=pipe;p.standardInput=FileHandle.nullDevice
   try p.run();process=p;status=tr("跟随中","Following")
   DispatchQueue.global(qos:.utility).async{[weak self] in
    while true {
     let data=pipe.fileHandleForReading.availableData
     if data.isEmpty {break}
     DispatchQueue.main.sync{
      guard let self=self,self.process===p else{return}
      self.buffer.append(data)
      if self.buffer.count>131072 {self.buffer=Data(self.buffer.suffix(98304))}
     }
    }
    p.waitUntilExit()
    DispatchQueue.main.async{[weak self] in
     guard let self=self,self.process===p else{return}
     self.status=p.terminationStatus==0 ? tr("已结束","Ended"):tr("连接失败","Connection failed");self.process=nil
    }
   }
  }catch{status=error.localizedDescription}
 }
 func display(){
  let s=String(decoding:buffer,as:UTF8.self)
  if s != text {text=s}
 }
}
struct DockerLogPane:View{
 let remote:Bool,target:ContainerTarget
 @StateObject var log=ContainerLogs()
 @State var filter=""; @State var paused=false
 var body:some View{
  VStack(spacing:7){
   HStack{
    TextField(tr("筛选日志","Filter logs"),text:$filter).textFieldStyle(.roundedBorder)
    Button(paused ? tr("继续","Resume"):tr("暂停","Pause")){paused.toggle()}
    Button{paused=false;log.start(remote,target)}label:{Image(systemName:"arrow.clockwise")}.help(tr("重新连接","Reconnect"))
   }
   ScrollViewReader{reader in
    ScrollView{
     Text(verbatim:filter.isEmpty ? log.text:log.text.components(separatedBy:"\n").filter{$0.localizedCaseInsensitiveContains(filter)}.joined(separator:"\n"))
      .font(.system(size:11,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
     Color.clear.frame(height:1).id("end")
    }.padding(8).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:6))
     .onChange(of:log.text){_,_ in if !paused {reader.scrollTo("end",anchor:.bottom)}}
   }
   HStack{Circle().fill(paused ? Color.orange:log.status==tr("跟随中","Following") ? .green:.secondary).frame(width:6,height:6);Text(paused ? tr("显示已暂停","Display paused"):log.status);Spacer();Text(tr("最近 128 KiB","Latest 128 KiB"))}.foregroundStyle(.secondary)
  }.onAppear{log.start(remote,target)}.onDisappear{log.stop()}
   .onReceive(Timer.publish(every:0.3,on:.main,in:.common).autoconnect()){_ in if !paused {log.display()}}
 }
}
struct DockerPane:View{
 @EnvironmentObject var m:Model
 let place:Place
 @ObservedObject var dev:Developer
 @State var rows=[ContainerRow](); @State var stats=[String:[String]](); @State var endpoint=""; @State var query=""; @State var notice=""; @State var statError=""
 @State var fetching=false; @State var measuring=false; @State var working=false; @State var onlyRunning=false
 @State var detail:ContainerRow?
 @State var folded=Set<String>()
 @State var revision=0
 var ready:Bool { !m.autoProject || dev.match==(place.remote ? Workspace.hostName:tr("本机","Local")) }
 var filtered:[ContainerRow]{rows.filter{c in (!onlyRunning || c.running) && (query.isEmpty || [c.name,c.image,c.group,c.ports].contains{$0.localizedCaseInsensitiveContains(query)})}}
 func refresh(){
  guard ready,!fetching,!working else{return}
  fetching=true;let ticket=revision
  runAction(place,["op":"docker-list"]){result in
   fetching=false
   guard ticket==revision else{return}
   switch result {
   case .failure(let e):notice=e.localizedDescription;rows=[];detail=nil;endpoint="";stats=[:]
   case .success(let a):
    if endpoint != a.endpoint {stats=[:];detail=nil}
    endpoint=a.endpoint ?? "";rows=a.containers ?? [];notice=""
    if let c=detail {detail=rows.first{$0.id==c.id}}
    if !measuring && rows.contains(where:{$0.running}){
     measuring=true
     runAction(place,["op":"docker-stats","endpoint":endpoint]){r in
      measuring=false
      guard ticket==revision,endpoint==a.endpoint else{return}
      if case .success(let b)=r {stats=b.metrics ?? [:];statError=""}
      else{stats=[:];statError=tr("资源采集失败","Could not read metrics")}
     }
    }
   }
  }
 }
 func target(_ c:ContainerRow)->ContainerTarget{ContainerTarget(id:c.id,name:c.name,endpoint:endpoint)}
 func change(_ op:String,_ title:String,_ c:ContainerRow){
  guard !working,ready else{return}
  let snapshot=m.routeEpoch
  var msg=place.host+" · "+c.name+"\n"+String(c.id.prefix(12))
  if op=="rm"{msg+=tr("\n将删除容器及其可写层，保留命名卷。此操作不可撤销。","\nThis permanently deletes the container and its writable layer. Named volumes are preserved.")}
  if op=="deploy"{msg=place.host+" · "+c.project+"\n"+c.configs+tr("\n使用现有镜像重建整个 Compose 项目，包括当前筛选隐藏的服务。可能中断服务并丢失容器可写层。仅继续使用你信任的配置。","\nRecreate the entire Compose project using existing images, including filtered services. This may interrupt services and discard writable layers. Continue only with a trusted configuration.")}
  let a=NSAlert();a.messageText=title+"？";a.informativeText=msg
  a.addButton(withTitle:tr("取消","Cancel"));a.addButton(withTitle:title)
  guard a.runModal() == .alertSecondButtonReturn,ready,m.place==place,m.routeEpoch==snapshot,m.extra==7 else{return}
  revision+=1;working=true;notice=title+tr("中…","…")
  runAction(place,["op":"docker-"+op,"id":c.id,"state":c.state,"endpoint":endpoint,"project":c.project,"directory":c.directory,"configs":c.configs]){r in
   working=false
   if case .failure(let e)=r {_=askLocal(place.host+" · "+title+tr("失败"," failed"),e.localizedDescription)}
   refresh()
  }
 }
 @ViewBuilder func controls(_ c:ContainerRow)->some View {
  Button{detail=c}label:{Image(systemName:"text.alignleft")}.help(tr("实时日志","Live logs"))
  Button{
   guard ready,m.place==place else{return}
   m.shells.newTab(place,target(c));m.useTool(3)
  }label:{Image(systemName:"terminal")}.help(tr("进入容器 /bin/sh","Open /bin/sh")).disabled(!c.running)
  Menu{
   if c.running {
    Button(tr("重启容器","Restart container")){change("restart",tr("重启容器","Restart container"),c)}
    Button(tr("停止容器","Stop container")){change("stop",tr("停止容器","Stop container"),c)}
   }else if ["created","exited"].contains(c.state){Button(tr("启动容器","Start container")){change("start",tr("启动容器","Start container"),c)}}
   Button(tr("复制容器 ID","Copy container ID")){copyText(c.id)}
   if ["exited","created","dead"].contains(c.state){Button(tr("删除容器","Delete container"),role:.destructive){change("rm",tr("删除容器","Delete container"),c)}}
  }label:{Image(systemName:"ellipsis")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
 }
 func row(_ c:ContainerRow)->some View{
  VStack(alignment:.leading,spacing:4){
   HStack(spacing:9){
    Circle().fill(c.status.contains("unhealthy") ? Color.orange:c.running ? .green:.secondary).frame(width:7,height:7)
    Button{detail=c}label:{Text(c.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)}.help(c.name)
    Spacer(minLength:0);controls(c)
   }
   Text(c.image+" · "+c.status).lineLimit(1).help(c.image+" · "+c.status+"\n"+c.ports)
   if let v=stats[c.id],c.running,v.count==3 {
    HStack(spacing:8){Text("CPU "+v[0]);Text(v[1]);Spacer(minLength:0)}.lineLimit(1)
    Text(tr("网络 ↓ ↑  ","Net ↓ ↑  ")+v[2]).lineLimit(1)
   }
  }.font(.system(size:11)).foregroundStyle(.secondary).padding(.horizontal,4).padding(.vertical,7)
 }
 func group(_ key:String,_ items:[ContainerRow])->some View{
  VStack(spacing:0){
   HStack{
    Button{if folded.contains(key){folded.remove(key)}else{folded.insert(key)}}label:{
     HStack{Image(systemName:folded.contains(key) ? "chevron.right":"chevron.down").font(.caption2);Text(key).fontWeight(.semibold);Text(String(items.count)).foregroundStyle(.secondary);Spacer()}.contentShape(Rectangle())
    }
    if let c=items.first,!c.project.isEmpty,!c.configs.isEmpty {
     Menu{Button(tr("重新部署整个项目…","Redeploy entire project…")){change("deploy",tr("重新部署","Redeploy"),c)}}label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Compose · "+c.directory)
    }
   }.padding(6).background(Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:5))
   if !folded.contains(key){ForEach(items){c in row(c);Divider()}}
  }
 }
 var body:some View{
  VStack(spacing:9){
   HStack{
    Image(systemName:"shippingbox.fill").foregroundStyle(blue)
    Text("Docker").fontWeight(.semibold);Text(place.host).foregroundStyle(.secondary)
    Spacer()
    if fetching || working {ProgressView().controlSize(.small)}
    Button{refresh()}label:{Image(systemName:"arrow.clockwise")}.help(tr("刷新容器","Refresh containers"))
   }
   if !ready {Spacer();Text(tr("等待匹配当前对话 · ","Waiting for chat · ")+dev.match);Spacer()}
   else if let c=detail {
    HStack{Button{detail=nil}label:{Image(systemName:"chevron.left")};Text(c.name).lineLimit(1);Spacer();controls(c)}
    Text(c.status+"  "+c.ports).font(.caption).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
    DockerLogPane(remote:place.remote,target:target(c)).id(c.id)
   }else{
    HStack{
     TextField(tr("搜索容器、镜像、端口或项目","Find container, image, port or project"),text:$query).textFieldStyle(.roundedBorder)
     Toggle(tr("仅运行","Running"),isOn:$onlyRunning).toggleStyle(.checkbox)
    }
    HStack{
     Text(tr("\(rows.filter{$0.running}.count) 运行 · \(rows.count) 总计","\(rows.filter{$0.running}.count) running · \(rows.count) total"))
     Spacer();Text(statError.isEmpty ? (measuring ? tr("采集中","Sampling"):tr("CPU · 内存 · 网络","CPU · RAM · Net")):statError)
    }.font(.caption).foregroundStyle(.secondary)
    if !notice.isEmpty {Text(notice).textSelection(.enabled).foregroundStyle(.orange)}
    if filtered.isEmpty && !fetching && notice.isEmpty {Text(rows.isEmpty ? tr("暂无容器","No containers"):tr("没有匹配的容器","No matching containers")).foregroundStyle(.secondary).padding()}
    let groups=Dictionary(grouping:filtered,by:{$0.group})
    ScrollView{LazyVStack(spacing:5){ForEach(groups.keys.sorted(),id:\.self){key in group(key,groups[key] ?? [])}}}
   }
  }.padding(10).disabled(working)
   .onAppear{refresh()}.onChange(of:ready){_,v in if v {refresh()}else{revision+=1;detail=nil;rows=[];stats=[:]}}
   .onReceive(Timer.publish(every:7,on:.main,in:.common).autoconnect()){_ in if m.panel.isVisible {refresh()}}
 }
}
