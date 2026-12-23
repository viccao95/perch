import AppKit
import SwiftUI

// Keep one immutable target for the lifetime of every terminal and editor tab.
struct Workspace: Codable, Equatable {
 let host: String
 let root: String
 // Shared transport policy. Callers retain their own PTY and timeout choices.
 static let sshOptions = ["BatchMode=yes","StrictHostKeyChecking=yes","UpdateHostKeys=no",
                          "ForwardAgent=no","ForwardX11=no","ClearAllForwardings=yes","ControlPath=none"]
  .flatMap{["-o",$0]}
 static let key = "perch.workspace.v1"
 static func valid(_ host:String, _ path:String, known:[String]) -> Workspace? {
  let root = path.hasSuffix("/") ? String(path.dropLast()) : path
  guard known.contains(host), host.range(of:"^[a-zA-Z0-9][a-zA-Z0-9_.-]*$",options:.regularExpression) != nil,
        root.hasPrefix("/"), root.count > 1, !root.contains("//"), !root.hasSuffix("/"),
        root.rangeOfCharacter(from:.controlCharacters) == nil,
        !root.split(separator:"/").contains(where:{$0==".." || $0=="." || $0==".git"}) else{return nil}
  return Workspace(host:host,root:root)
 }
 static func saved() -> Workspace? {
  guard let bytes=UserDefaults.standard.data(forKey:key),
        let value=try? JSONDecoder().decode(Workspace.self,from:bytes) else{return nil}
  return valid(value.host,value.root,known:aliases())
 }
 static let current = saved()
 static var hostName:String {current?.host ?? ""}
 static var path:String {current?.root ?? ""}
 static var token:String {Data(path.utf8).base64EncodedString()}
}

struct WorkspaceSettings:View {
 let hosts=Array(Set(aliases())).sorted()
 @State private var host=Workspace.saved()?.host ?? ""
 @State private var path=Workspace.saved()?.root ?? ""
 @State private var note=""
 @State private var testing=false
 var profile:Workspace? {Workspace.valid(host,path,known:hosts)}
 var body:some View {
  VStack(alignment:.leading,spacing:12){
   Label(tr("SSH 工作区","SSH workspace"),systemImage:"server.rack").font(.headline)
   Picker(tr("主机别名","Host alias"),selection:$host){
    Text(tr("选择 ~/.ssh/config 中的 Host","Choose a Host from ~/.ssh/config")).tag("")
    ForEach(hosts,id:\.self){Text($0).tag($0)}
   }.disabled(testing)
   TextField(tr("绝对目录，例如 /srv/example","Absolute path, e.g. /srv/example"),text:$path).textFieldStyle(.roundedBorder).disabled(testing)
   Text(hosts.isEmpty ? tr("未找到别名，请先在 ~/.ssh/config 添加 Host。","No aliases found. Add a Host to ~/.ssh/config first."):tr("请选择真实目录，不能使用根目录、符号链接或上级路径。仅保存在这台 Mac，重启 Perch 生效。","Choose an existing folder. Root, symlinks and parent traversal are blocked. Saved only on this Mac. Restart Perch to apply.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
   Text(note).font(.caption).lineLimit(3)
   HStack{
    Button(tr("测试连接","Test connection")){
     guard let p=profile else{return}
     testing=true;note=tr("正在只读检查目录和 Git…","Checking folder and Git (read only)…")
     DispatchQueue.global(qos:.utility).async{
      let result=Result{try fetchRemote(Profile(host:p.host,root:p.root,title:""))}
      DispatchQueue.main.async{
       testing=false
       switch result {
       case .success(let rows): note=tr("连接成功 · 找到 ","Connected · Found ")+String(rows.count)+tr(" 个仓库"," repositories")
       case .failure(let error):note=error.localizedDescription
       }
      }
     }
    }.disabled(testing || profile==nil)
    Spacer()
    Button(tr("清除","Clear")){UserDefaults.standard.removeObject(forKey:Workspace.key);host="";path="";note=tr("已清除，重启后停用远程连接。","Cleared. Restart to disable remote access.")}.disabled(testing)
    Button(tr("保存","Save")){
     guard let profile,let data=try? JSONEncoder().encode(profile) else{return}
     UserDefaults.standard.set(data,forKey:Workspace.key)
     path=profile.root;note=tr("已保存，请退出并重新打开 Perch。","Saved. Quit and reopen Perch.")
    }.disabled(testing || profile==nil).buttonStyle(.borderedProminent)
   }
  }.padding(6).frame(width:380,height:220)
 }
}
func editWorkspace(){
 let alert=NSAlert()
 alert.messageText=tr("Perch · 开发机设置","Perch · Remote settings")
 alert.accessoryView=NSHostingView(rootView:WorkspaceSettings())
 alert.accessoryView?.frame.size=NSSize(width:380,height:220)
 alert.addButton(withTitle:tr("关闭","Close"))
 alert.runModal()
}
