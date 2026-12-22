import SwiftUI
import AppKit
struct Hit:Decodable,Identifiable {
 let path:String,number:Int,line:String
 var id:String{path+"\n"+String(number)}
}
struct Answer:Decodable {
 var agents:[AgentNode]?
 var endpoint:String?,containers:[ContainerRow]?,metrics:[String:[String]]?
 var error:String?,message:String?,hits:[Hit]?,branches:[String]?,changes:[Change]?,branch:String?,revision:String?,truncated:Bool?,hunks:Int?
}
func action(_ place:Place,_ args:[String:String])throws->Answer{
 guard let url=Bundle.main.url(forResource:args["op"]=="agents" ? "agents":args["op"]?.hasPrefix("docker-")==true ? "containers":"actions",withExtension:"py") else{throw Problem("组件缺失")}
 if place.remote && Workspace.current==nil {throw Problem("请先配置开发机")}
 var data=args;data["root"]=place.path
 if place.remote {data["workspace"]=Workspace.path}
 let input=try JSONEncoder().encode(data).base64EncodedString()
 var script=Data(("import json,base64\nrequest=json.loads(base64.b64decode('"+input+"'))\nremoteMode="+(place.remote ? "True":"False")+"\n").utf8)
 script.append(try Data(contentsOf:url))
 let p=Process(),writer=Pipe(),reader=Pipe()
 if place.remote {
  p.executableURL=URL(fileURLWithPath:"/usr/bin/ssh")
  p.arguments=["-T","-o","BatchMode=yes","-o","StrictHostKeyChecking=yes","-o","UpdateHostKeys=no","-o","ClearAllForwardings=yes","-o","ForwardAgent=no","-o","ForwardX11=no","-o","ConnectTimeout=7","-o","ControlPath=none",Workspace.hostName,"/usr/bin/python3 -I -B -"]
 }else{p.executableURL=URL(fileURLWithPath:"/usr/bin/python3");p.arguments=["-I","-B","-"]}
 p.standardInput=writer;p.standardOutput=reader;p.standardError=FileHandle.nullDevice
 try p.run()
 let payload=script
 DispatchQueue.global().async{try? writer.fileHandleForWriting.write(contentsOf:payload);try? writer.fileHandleForWriting.close()}
 DispatchQueue.global().asyncAfter(deadline:.now()+50){if p.isRunning {p.terminate()}}
 let raw=reader.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
 guard let value=try? JSONDecoder().decode(Answer.self,from:raw) else{throw Problem("操作未完成，请核对连接和实际文件状态")}
 if let e=value.error{throw Problem(e)}
 return value
}
func runAction(_ place:Place,_ args:[String:String],_ done:@escaping (Result<Answer,Error>)->Void){
 DispatchQueue.global(qos:.userInitiated).async{
  let answer=Result{try action(place,args)}
  DispatchQueue.main.async{done(answer)}
 }
}
func promptText(_ title:String,_ desc:String,_ initial:String="")->String?{
 let a=NSAlert(),field=NSTextField(frame:NSRect(x:0,y:0,width:285,height:25))
 field.stringValue=initial;a.messageText=title;a.informativeText=desc;a.accessoryView=field;a.addButton(withTitle:"确定");a.addButton(withTitle:"取消");a.window.initialFirstResponder=field
 return a.runModal() == .alertFirstButtonReturn ? field.stringValue:nil
}
extension Model {
 func openResult(_ place:Place,_ hit:Hit){
  guard self.place==place else{return}
  jumpLine=hit.number
  if place.remote{
   guard !dev.busy else{return}
   extra=0;dev.section=1;show(4)
   let rel=remoteRelative(place,hit.path)
   if dev.file != rel {dev.selectFile(rel)}
  }else{
   let root=URL(fileURLWithPath:place.path)
   extra=0;open(root.appendingPathComponent(hit.path),root)
  }
 }
 func useTool(_ index:Int){
  rail=false
  if index==1 || index==2 || index==3 || index==7 || index==8 {extra=index;position();return}
  extra=0
  if page==4 {dev.section=index==4 ? 2:index==5 ? 0:1;show(4)}
  else {show(index==4 ? 1:index==5 ? 3:0)}
 }
 func fileAction(_ place:Place,_ op:String,_ rel:String){
  let name=(rel as NSString).lastPathComponent
  if op=="rename" {
   let url=URL(fileURLWithPath:place.path).appendingPathComponent(rel)
   if place.remote ? dev.opened.values.flatMap({$0}).contains(where:{!$0.isEmpty && inside((Workspace.path+"/")+$0,url.path)}) : tabs.contains(where:{inside($0.path,url.path)}) {
    _=askLocal("请先关闭该路径中的文件",url.path);return
   }
  }
  guard let next=promptText(op=="rename" ? "重命名":op=="mkdir" ? "新建文件夹":"新建文件",place.label+"/"+rel,op=="rename" ? name:""),!next.isEmpty else{return}
  runAction(place,["op":op,"name":next,"path":rel]){result in
   if case .failure(let e)=result {_=askLocal("操作失败",e.localizedDescription)}
   if place.remote {self.dev.refreshFolder()}else{self.refresh()}
  }
 }
}
func remoteRelative(_ p:Place,_ rel:String)->String{
 String((p.path+"/"+rel).dropFirst((Workspace.path+"/").count))
}
struct FileMenu:View {
 @EnvironmentObject var m:Model
 let place:Place,rel:String,folder:Bool
 var body:some View{
  if folder {
   Button("新建文件…"){m.fileAction(place,"touch",rel)}
   Button("新建文件夹…"){m.fileAction(place,"mkdir",rel)}
  }
  if !rel.isEmpty {Button("重命名…"){m.fileAction(place,"rename",rel)}}
  Button("复制完整路径"){copyText(place.path+(rel.isEmpty ? "":"/"+rel))}
  Button("复制相对路径"){copyText(rel)}
 }
}
struct Lookup:View {
 @EnvironmentObject var m:Model
 let place:Place
 let content:Bool
 @State var query=""
 @State var results=[Hit]()
 @State var status=""
 @State var ticket=UUID()
 @FocusState var focused:Bool
 func search(){
  let t=UUID();ticket=t
  if query.isEmpty {results=[];status="";return}
  let input=query;status="搜索中…";results=[]
  DispatchQueue.main.asyncAfter(deadline:.now()+0.35){
   guard ticket==t else{return}
   runAction(place,["op":content ? "grep":"find","query":input]){r in
    guard ticket==t else{return}
    switch r{
    case .success(let a):results=a.hits ?? [];status="\(results.count) 项"+(a.truncated==true ? " · 已截断":"")
    case .failure(let e):status=e.localizedDescription
    }
   }
  }
 }
 var body:some View{
  VStack(alignment:.leading,spacing:9){
   Text(content ? "搜索代码":"快速打开").fontWeight(.semibold)
   Text(place.label).font(.caption).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
   TextField(content ? "输入代码片段":"输入文件名或相对路径",text:$query).textFieldStyle(.roundedBorder).focused($focused).onSubmit{if let h=results.first{m.openResult(place,h)}}.onChange(of:query){_,_ in search()}
   Text(status.isEmpty ? "忽略依赖和构建目录":status).font(.caption).foregroundStyle(.secondary)
   ScrollView{
    LazyVStack(alignment:.leading,spacing:1){
     ForEach(results){h in
      Button{m.openResult(place,h)}label:{
       VStack(alignment:.leading,spacing:3){
        HStack{Glyph(url:URL(fileURLWithPath:h.path));Text((h.path as NSString).lastPathComponent).lineLimit(1);Spacer();if content {Text("L\(h.number)").foregroundStyle(.secondary)}}
        Text(h.path).lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary)
        if content {Text(verbatim:h.line).font(.system(size:11,design:.monospaced)).lineLimit(2)}
       }.padding(5).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
      }.contextMenu{FileMenu(place:place,rel:h.path,folder:false)}
      Divider()
     }
    }
   }
  }.padding(10).onAppear{focused=true}
 }
}
struct GitPanel:View {
 @EnvironmentObject var m:Model
 let place:Place
 @State var info=Answer()
 @State var selected:Change?
 @State var cached=false
 @State var patch=Answer()
 @State var message=""
 @State var notice=""
 @State var busy=false
 @State var expanded=true
 @State var log=""
 @State var serial=0
 @State var showingLog=false
 var staged:[Change]{(info.changes ?? []).filter{$0.staged}}
 var pending:[Change]{(info.changes ?? []).filter{$0.code.last != " "}}
 func load(_ quiet:Bool=false){
  guard !busy else{return}
  serial+=1;let token=serial
  if !quiet {busy=true}
  runAction(place,["op":"inspect"]){result in
   guard token==serial else{return}
   busy=false
   switch result {
   case .success(let a):info=a
   case .failure(let e):notice=e.localizedDescription
   }
  }
 }
 func execute(_ op:String,_ c:Change?=nil,_ text:String="",_ hunk:Int=0){
  guard !busy else{return}
  let label=["commit":"提交","push":"推送到 origin","pull":"从 origin 快进拉取","switch":"切换分支","create":"创建并切换分支","revert":"放弃此文件未暂存的改动","hunk":"放弃第 \(hunk+1) 段未暂存改动","fetch":"获取 origin 更新"]
  if let title=label[op] {
   var details=place.label+"\n分支 "+(info.branch ?? "")+"\n"+text
   if let c=c {details+="\n"+c.path}
   if op=="commit"{details+="\n\n"+staged.map{$0.path}.joined(separator:"\n")}
   if op=="hunk" || op=="revert" {details+="\n此操作会永久丢弃选中的未暂存内容。"}
   guard askLocal(title+"？",details,title) else{return}
  }
  serial+=1;busy=true;notice="正在执行…"
  let rev=(op=="hunk" || op=="revert") ? patch.revision:info.revision
  let args=["op":op,"path":c?.path ?? "","text":text,"revision":rev ?? "","branch":info.branch ?? "","cached":cached ? "yes":"no","hunk":String(hunk)]
  runAction(place,args){r in
   busy=false
   switch r {
   case .failure(let e):notice=e.localizedDescription
   case .success(let a):
    if op=="diff" {patch=a;notice="";return}
    if op=="history" {log=a.message ?? "";showingLog=true;notice="";return}
    if op=="commit" {message=""}
    selected=nil;patch=Answer();notice=a.message ?? ""
    if place.remote {if m.remote.root==place.path || inside(place.path,m.remote.root){m.remote.query(quiet:true)}}else{m.refresh()}
    load()
   }
  }
 }
 func group(_ title:String,_ list:[Change],_ isIndex:Bool)->some View{
  VStack(alignment:.leading,spacing:2){
   Text(title+"  \(list.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top,6)
   ForEach(list){c in
    HStack(spacing:5){
     Button{
      cached=isIndex;selected=c;patch=Answer()
      serial+=1;busy=true;notice="读取差异…"
      runAction(place,["op":"diff","path":c.path,"cached":isIndex ? "yes":"no"]){res in
       busy=false
       switch res {case .success(let a):patch=a;notice="";case .failure(let e):notice=e.localizedDescription}
      }
     }label:{HStack{Text(c.path).lineLimit(1).truncationMode(.middle);Spacer();Text(c.code).font(.caption.monospaced()).foregroundStyle(.orange)}.contentShape(Rectangle())}.help(c.path)
     Button{execute(isIndex ? "unstage":"stage",c)}label:{Image(systemName:isIndex ? "minus":"plus").frame(width:22,height:22)}.help(isIndex ? "取消暂存":"暂存")
    }
   }
  }
 }
 var body:some View{
  VStack(alignment:.leading,spacing:6){
   HStack{
    Button{expanded.toggle()}label:{Image(systemName:expanded ? "chevron.down":"chevron.right")}
    Text((place.path as NSString).lastPathComponent).fontWeight(.semibold).lineLimit(1)
    Spacer()
    Label(info.branch ?? "…",systemImage:"arrow.triangle.branch").lineLimit(1).help(info.branch ?? "")
    Button{load()}label:{Image(systemName:"arrow.clockwise")}
    Menu{
     Button("提交历史"){execute("history")}
     Menu("切换分支"){ForEach(info.branches ?? [],id:\.self){b in Button(b){execute("switch",nil,b)}.disabled(b==info.branch)}}
     Button("新建分支…"){if let b=promptText("新建分支",place.label){execute("create",nil,b)}}
     Divider()
     Button("Fetch · 获取"){execute("fetch")}
     Button("Pull · 仅快进"){execute("pull")}
     Button("Push · 当前分支"){execute("push")}
    }label:{Image(systemName:"ellipsis")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
   }.help(place.label)
   if !notice.isEmpty {Text(notice).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)}
   if expanded{
    if showingLog {
     Button("‹ 返回变更"){showingLog=false}
     Text(verbatim:log).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
    } else if let c=selected {
     Button("‹ "+c.path){selected=nil;patch=Answer();notice=""}.lineLimit(2)
     Text(cached ? "已暂存差异":"工作区差异").font(.caption).foregroundStyle(.secondary)
     if let diff=patch.message {
      HStack{
       Button(cached ? "取消暂存":"暂存"){execute(cached ? "unstage":"stage",c)}.buttonStyle(.bordered)
       if !cached && c.code != "??" && patch.truncated != true && (patch.hunks ?? 0)>0 {
        Menu("放弃更改…"){
         Button("整个文件"){execute("revert",c)}
         ForEach(0..<(patch.hunks ?? 0),id:\.self){i in Button("第 \(i+1) 段"){execute("hunk",c,"",i)}}
        }
       }
      }
      if patch.truncated==true {Text("仅展示前 350 KB").foregroundStyle(.orange)}
      LazyVStack(alignment:.leading,spacing:2){
       ForEach(Array(diff.components(separatedBy:"\n").enumerated()),id:\.offset){_,s in
        Text(verbatim:s).font(.system(size:11,design:.monospaced)).foregroundStyle(s.hasPrefix("+") ? Color.green:s.hasPrefix("-") ? Color.red:s.hasPrefix("@@") ? Color.accentColor:.primary).textSelection(.enabled)
       }
      }
     }
    }else{
     HStack{
      TextField("提交说明",text:$message).textFieldStyle(.roundedBorder)
      Button{message="更新 "+staged.prefix(3).map{($0.path as NSString).lastPathComponent}.joined(separator:"、")+(staged.count>3 ? " 等 \(staged.count) 个文件":"")}label:{Image(systemName:"text.badge.plus")}.help("根据已暂存文件名生成提交说明").disabled(staged.isEmpty)
     }
     Button{execute("commit",nil,message)}label:{Label("提交已暂存 (\(staged.count))",systemImage:"checkmark").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).disabled(staged.isEmpty || message.isEmpty || info.truncated==true)
     if info.truncated==true {Text("超过 1000 个变更，已禁止从此处提交").foregroundStyle(.orange)}
     if !staged.isEmpty {group("已暂存",staged,true)}
     if !pending.isEmpty {group("更改",pending,false)}
     if info.changes?.isEmpty==true {Text("工作区干净").foregroundStyle(.secondary).padding(.vertical,4)}
    }
   }
  }.disabled(busy).padding(.vertical,6).onAppear{load()}.onReceive(Timer.publish(every:7,on:.main,in:.common).autoconnect()){_ in if selected==nil && !showingLog && expanded && NSApp.windows.contains(where:{$0.isVisible}) {load(true)}}
 }
}
func jump(_ view:NSTextView,_ line:Int){
 let source=view.string as NSString
 var i=0
 for _ in 1..<max(line,1) {
  if i>=source.length {break}
  i=NSMaxRange(source.lineRange(for:NSRange(location:i,length:0)))
 }
 let r=source.lineRange(for:NSRange(location:min(i,source.length),length:0))
 DispatchQueue.main.async {view.setSelectedRange(r);view.scrollRangeToVisible(r)}
}
struct ActivityStrip:View{
 @EnvironmentObject var m:Model
 @ObservedObject var dev:Developer
 var selected:Int{
  if m.extra != 0 {return m.extra}
  if m.page==4{return dev.section==0 ? 5:dev.section==2 ? 4:0}
  return m.page==1 ? 4:m.page==3 ? 5:m.page==2 ? 6:0
 }
 @State var hover = -1
 func tool(_ i:Int,_ symbol:String,_ title:String)->some View{
  Button{if i==6 {m.show(2)}else{m.useTool(i)}}label:{
   Image(systemName:symbol).font(.system(size:15,weight:.medium)).foregroundStyle(selected==i ? Color.primary:Color.secondary).frame(width:32,height:32)
    .background(Color.primary.opacity(selected==i ? 0.10:hover==i ? 0.06:0),in:RoundedRectangle(cornerRadius:7))
    .contentShape(Rectangle())
  }.help(title).accessibilityLabel(title).onHover{hover=$0 ? i:-1}
 }
 var body:some View{
  VStack(spacing:6){
   tool(0,"folder","文件")
   tool(1,"doc.text.magnifyingglass","快速打开 ⌘P")
   tool(2,"magnifyingglass","搜索代码 ⇧⌘F")
   tool(4,"arrow.triangle.branch","Git 变更")
   tool(7,"shippingbox","Docker 容器")
   if m.file != nil && m.page != 4 {tool(6,"square.and.pencil","编辑器")}
   Divider().padding(.horizontal,6)
   tool(8,"person.2","子 Agent · 当前会话")
   tool(5,"waveform.path.ecg","Agent 执行日志").overlay(alignment:.topTrailing){
    if m.page==4 ? dev.rows.contains(where:{$0.code==nil}) : !m.live.isEmpty {Circle().fill(.green).frame(width:7,height:7)}
   }
   tool(3,"terminal","交互终端 ⌘`")
   Spacer(minLength:0)
  }.padding(.vertical,8).frame(width:42).background(Color.primary.opacity(0.025))
 }
}
