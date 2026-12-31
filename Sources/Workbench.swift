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
 guard let url=Bundle.main.url(forResource:args["op"]=="agents" ? "agents":args["op"]?.hasPrefix("docker-")==true ? "containers":"actions",withExtension:"py") else{throw Problem(tr("组件缺失","Missing component"))}
 if place.remote && Workspace.current==nil {throw Problem(tr("请先配置开发机","Configure a remote host first"))}
 var data=args;data["root"]=place.path
 if place.remote {data["workspace"]=Workspace.path}
 let input=try JSONEncoder().encode(data).base64EncodedString()
 var script=Data(("import json,base64\nperchEnglish="+InterfaceLanguage.python+"\nrequest=json.loads(base64.b64decode('"+input+"'))\nremoteMode="+(place.remote ? "True":"False")+"\n").utf8)
 script.append(try Data(contentsOf:url))
 let p=Process(),writer=Pipe(),reader=Pipe()
 if place.remote {
  p.executableURL=URL(fileURLWithPath:"/usr/bin/ssh")
  p.arguments=["-T"]+Workspace.sshOptions+["-o","ConnectTimeout=7",Workspace.hostName,"/usr/bin/python3 -I -B -"]
 }else{TokenPython.configure(p,arguments:["-"])}
 p.standardInput=writer;p.standardOutput=reader;p.standardError=FileHandle.nullDevice
 try p.run()
 let payload=script
 DispatchQueue.global().async{try? writer.fileHandleForWriting.write(contentsOf:payload);try? writer.fileHandleForWriting.close()}
 DispatchQueue.global().asyncAfter(deadline:.now()+50){if p.isRunning {p.terminate()}}
 let raw=reader.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
 guard let value=try? JSONDecoder().decode(Answer.self,from:raw) else{throw Problem(tr("操作未完成，请核对连接和实际文件状态","Operation incomplete. Check the connection and file state."))}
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
 field.stringValue=initial;a.messageText=title;a.informativeText=desc;a.accessoryView=field;a.addButton(withTitle:tr("确定","OK"));a.addButton(withTitle:tr("取消","Cancel"));a.window.initialFirstResponder=field
 return a.runModal() == .alertFirstButtonReturn ? field.stringValue:nil
}
extension Model {
 func editChange(_ place:Place,_ name:String){
  jumpLine=0
  if place.remote {
   guard !dev.busy,inside(place.path,Workspace.path) else{return}
   dev.showDiff=false
   dev.section=1;show(4)
   dev.selectFile(remoteRelative(place,name))
  }else{
   let root=URL(fileURLWithPath:place.path)
   open(root.appendingPathComponent(name),root)
  }
 }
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
  if index==1 || index==2 || index==3 || index==7 {extra=index;position();return}
  extra=0
  if page==4 {dev.section=index==4 ? 2:index==5 ? 0:1;show(4)}
  else {show(index==4 ? 1:index==5 ? 3:0)}
 }
 func fileAction(_ place:Place,_ op:String,_ rel:String){
  let name=(rel as NSString).lastPathComponent
  if op=="rename" {
   let url=URL(fileURLWithPath:place.path).appendingPathComponent(rel)
   if place.remote ? dev.opened.values.flatMap({$0}).contains(where:{!$0.isEmpty && inside((Workspace.path+"/")+$0,url.path)}) : tabs.contains(where:{inside($0.path,url.path)}) {
    _=askLocal(tr("请先关闭该路径中的文件","Close files under this path first"),url.path);return
   }
  }
  guard let next=promptText(op=="rename" ? tr("重命名","Rename"):op=="mkdir" ? tr("新建文件夹","New folder"):tr("新建文件","New file"),place.label+"/"+rel,op=="rename" ? name:""),!next.isEmpty else{return}
  runAction(place,["op":op,"name":next,"path":rel]){result in
   if case .failure(let e)=result {_=askLocal(tr("操作失败","Operation failed"),e.localizedDescription)}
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
   Button(tr("新建文件…","New file…")){m.fileAction(place,"touch",rel)}
   Button(tr("新建文件夹…","New folder…")){m.fileAction(place,"mkdir",rel)}
  }
  if !rel.isEmpty {Button(tr("重命名…","Rename…")){m.fileAction(place,"rename",rel)}}
  Button(tr("复制完整路径","Copy full path")){copyText(place.path+(rel.isEmpty ? "":"/"+rel))}
  Button(tr("复制相对路径","Copy relative path")){copyText(rel)}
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
  let input=query;status=tr("搜索中…","Searching…");results=[]
  DispatchQueue.main.asyncAfter(deadline:.now()+0.35){
   guard ticket==t else{return}
   runAction(place,["op":content ? "grep":"find","query":input]){r in
    guard ticket==t else{return}
    switch r{
    case .success(let a):results=a.hits ?? [];status=tr("\(results.count) 项","\(results.count) results")+(a.truncated==true ? tr(" · 已截断"," · Truncated"):"")
    case .failure(let e):status=e.localizedDescription
    }
   }
  }
 }
 var body:some View{
  VStack(alignment:.leading,spacing:9){
   Text(content ? tr("搜索代码","Search code"):tr("快速打开","Quick open")).fontWeight(.semibold)
   Text(place.label).font(.caption).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
   TextField(content ? tr("输入代码片段","Enter code snippet"):tr("输入文件名或相对路径","Enter filename or relative path"),text:$query).textFieldStyle(.roundedBorder).focused($focused).onSubmit{if let h=results.first{m.openResult(place,h)}}.onChange(of:query){_,_ in search()}
   Text(status.isEmpty ? tr("忽略依赖和构建目录","Skip dependencies and build folders"):status).font(.caption).foregroundStyle(.secondary)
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
 let site:RepositorySite?
 let branch:String
 let count:Int
 @State var info=Answer()
 @State var selected:Change?
 @State var cached=false
 @State var patch=Answer()
 @State var message=""
 @State var notice=""
 @State var busy=false
 @State var expanded:Bool
 @State var log=""
 @State var serial=0
 @State var showingLog=false
 var changeLabel:String {
  if let changes=info.changes {return String(changes.count)+(info.truncated==true ? "+":"")}
  return place.remote && count==200 ? "200+":String(count)
 }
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
   case .success(let a):if info.revision==nil {notice=""};info=a
   case .failure(let e):info=Answer();notice=e.localizedDescription
   }
  }
 }
 func execute(_ op:String,_ c:Change?=nil,_ text:String="",_ hunk:Int=0){
  guard !busy else{return}
  let label=["commit":tr("提交","Commit"),"push":tr("推送到 origin","Push to origin"),"pull":tr("从 origin 快进拉取","Fast-forward from origin"),"switch":tr("切换分支","Switch branch"),"create":tr("创建并切换分支","Create and switch branch"),"revert":tr("放弃此文件未暂存的改动","Discard unstaged changes in this file"),"hunk":tr("放弃第 \(hunk+1) 段未暂存改动","Discard unstaged hunk \(hunk+1)"),"fetch":tr("获取 origin 更新","Fetch from origin")]
  if let title=label[op] {
   var details=place.label+tr("\n分支 ","\nBranch ")+(info.branch ?? "")+"\n"+text
   if let c=c {details+="\n"+c.path}
   if op=="commit"{details+="\n\n"+staged.map{$0.path}.joined(separator:"\n")}
   if op=="hunk" || op=="revert" {details+=tr("\n此操作会永久丢弃选中的未暂存内容。","\nThis permanently discards the selected unstaged changes.")}
   guard askLocal(title+"？",details,title) else{return}
  }
  serial+=1;busy=true;notice=tr("正在执行…","Working…")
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
      serial+=1;busy=true;notice=tr("读取差异…","Loading diff…")
      runAction(place,["op":"diff","path":c.path,"cached":isIndex ? "yes":"no"]){res in
       busy=false
       switch res {case .success(let a):patch=a;notice="";case .failure(let e):notice=e.localizedDescription}
      }
     }label:{HStack{Text(c.path).lineLimit(1).truncationMode(.middle);Spacer();Text(c.code).font(.caption.monospaced()).foregroundStyle(.orange)}.contentShape(Rectangle())}.help(c.path)
     Button{execute(isIndex ? "unstage":"stage",c)}label:{Image(systemName:isIndex ? "minus":"plus").frame(width:22,height:22)}.help(isIndex ? tr("取消暂存","Unstage"):tr("暂存","Stage"))
    }
   }
  }
 }
 var body:some View{
  VStack(alignment:.leading,spacing:6){
   HStack{
    Button{
     expanded.toggle()
     if expanded {load()} else {info=Answer()}
    }label:{
     HStack(spacing:5){
      Image(systemName:expanded ? "chevron.down":"chevron.right").font(.caption)
      VStack(alignment:.leading,spacing:2){
       Text((place.path as NSString).lastPathComponent).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
       Label(info.branch ?? branch,systemImage:"arrow.triangle.branch").font(.caption).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
      }
      Spacer(minLength:0)
      Text(changeLabel).font(.caption.monospacedDigit()).padding(.horizontal,5).background(.quaternary,in:Capsule()).fixedSize()
     }.contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityValue(expanded ? tr("已展开","Expanded"):tr("已折叠","Collapsed"))
    if expanded {
    Button{load()}label:{Image(systemName:"arrow.clockwise")}.buttonStyle(.plain)
    Menu{
     Button(tr("提交历史","Commit history")){execute("history")}
     Menu(tr("切换分支","Switch branch")){ForEach(info.branches ?? [],id:\.self){b in Button(b){execute("switch",nil,b)}.disabled(b==info.branch)}}
     Button(tr("新建分支…","New branch…")){if let b=promptText(tr("新建分支","New branch"),place.label){execute("create",nil,b)}}
     Divider()
     Button(tr("Fetch · 获取","Fetch")){execute("fetch")}
     Button(tr("Pull · 仅快进","Pull · Fast-forward only")){execute("pull")}
     Button(tr("Push · 当前分支","Push · Current branch")){execute("push")}
    }label:{Image(systemName:"ellipsis")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
   }.help(place.label)
   if !notice.isEmpty {Text(notice).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)}
   if expanded,info.revision != nil{
    if let site {RepositoryLinks(site:site,branch:info.branch ?? "")}
    if showingLog {
     Button(tr("‹ 返回变更","‹ Changes")){showingLog=false}
     Text(verbatim:log).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
    } else if let c=selected {
     Button("‹ "+c.path){selected=nil;patch=Answer();notice=""}.lineLimit(2)
     HStack{
      Text(cached ? tr("已暂存差异","Staged diff"):tr("工作区差异","Working tree diff")).font(.caption).foregroundStyle(.secondary)
      Spacer(minLength:2)
      if c.code.last != "D" && !(cached && c.code.first=="D") {
       Button{m.editChange(place,c.path)}label:{Label(tr("编辑文件","Edit file"),systemImage:"pencil")}
        .fixedSize().buttonStyle(.bordered).accessibilityIdentifier("perch.git.edit")
      }
     }
     if let diff=patch.message {
      HStack{
       Button(cached ? tr("取消暂存","Unstage"):tr("暂存","Stage")){execute(cached ? "unstage":"stage",c)}.buttonStyle(.bordered)
       if !cached && c.code != "??" && patch.truncated != true && (patch.hunks ?? 0)>0 {
        Menu(tr("放弃更改…","Discard changes…")){
         Button(tr("整个文件","Whole file")){execute("revert",c)}
         ForEach(0..<(patch.hunks ?? 0),id:\.self){i in Button(tr("第 \(i+1) 段","Hunk \(i+1)")){execute("hunk",c,"",i)}}
        }
       }
      }
      if patch.truncated==true {Text(tr("仅展示前 350 KB","Showing first 350 KB")).foregroundStyle(.orange)}
      LazyVStack(alignment:.leading,spacing:2){
       ForEach(Array(diff.components(separatedBy:"\n").enumerated()),id:\.offset){_,s in
        Text(verbatim:s).font(.system(size:11,design:.monospaced)).foregroundStyle(s.hasPrefix("+") ? Color.green:s.hasPrefix("-") ? Color.red:s.hasPrefix("@@") ? Color.accentColor:.primary).textSelection(.enabled)
       }
      }
     }
    }else{
     HStack{
      TextField(tr("提交说明","Commit message"),text:$message).textFieldStyle(.roundedBorder)
      Button{message=tr("更新 ","Update ")+staged.prefix(3).map{($0.path as NSString).lastPathComponent}.joined(separator:"、")+(staged.count>3 ? tr(" 等 \(staged.count) 个文件"," and others (\(staged.count) files)"):"")}label:{Image(systemName:"text.badge.plus")}.help(tr("根据已暂存文件名生成提交说明","Generate message from staged filenames")).disabled(staged.isEmpty)
     }
     Button{execute("commit",nil,message)}label:{Label(tr("提交已暂存 (\(staged.count))","Commit staged (\(staged.count))"),systemImage:"checkmark").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).disabled(staged.isEmpty || message.isEmpty || info.truncated==true)
     if info.truncated==true {Text(tr("超过 1000 个变更，已禁止从此处提交","Over 1,000 changes. Commit disabled here.")).foregroundStyle(.orange)}
     if !staged.isEmpty {group(tr("已暂存","Staged"),staged,true)}
     if !pending.isEmpty {group(tr("更改","Changes"),pending,false)}
     if info.changes?.isEmpty==true {Text(tr("工作区干净","Working tree clean")).foregroundStyle(.secondary).padding(.vertical,4)}
    }
   }
  }.disabled(busy).padding(.vertical,6).onAppear{if expanded {load()}}.onReceive(Timer.publish(every:7,on:.main,in:.common).autoconnect()){_ in if selected==nil && !showingLog && expanded && NSApp.windows.contains(where:{$0.isVisible}) {load(true)}}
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
   Image(systemName:symbol).font(.system(size:15,weight:.medium)).foregroundStyle(selected==i ? Color.accentColor:Color.secondary).frame(width:32,height:32)
    .background(selected==i ? Color.accentColor.opacity(0.11):Color.primary.opacity(hover==i ? 0.06:0),in:RoundedRectangle(cornerRadius:7))
    .contentShape(Rectangle())
  }.accessibilityIdentifier("perch.tool.\(i)").help(title).accessibilityLabel(title).onHover{hover=$0 ? i:-1}
 }
 var body:some View{
  VStack(spacing:6){
   tool(5,"waveform.path.ecg",tr("工作流","Flow")).overlay(alignment:.topTrailing){
    if m.page==4 ? dev.rows.contains(where:{$0.code==nil}) : !m.live.isEmpty {Circle().fill(.green).frame(width:7,height:7)}
   }
   tool(0,"folder",tr("文件","Files"))
   tool(1,"doc.text.magnifyingglass",tr("快速打开 ⌘P","Quick open ⌘P"))
   tool(2,"magnifyingglass",tr("搜索代码 ⇧⌘F","Search code ⇧⌘F"))
   tool(4,"arrow.triangle.branch",tr("Git 变更","Git changes"))
   tool(7,"shippingbox",tr("Docker 容器","Docker containers"))
   if m.file != nil && m.page != 4 {tool(6,"square.and.pencil",tr("编辑器","Editor"))}
   Divider().padding(.horizontal,6)
   tool(3,"terminal",tr("交互终端 ⌘`","Interactive terminal ⌘`"))
   Spacer(minLength:0)
  }.padding(.vertical,8).frame(width:42).background(Color.primary.opacity(0.025))
 }
}
