import SwiftUI
import AppKit
struct RemoteRepo:Codable,Identifiable {
 let path:String,web:String,branch:String,changes:[String]
 var id:String {path}
 var name:String {URL(fileURLWithPath:path).lastPathComponent}
}
struct Profile:Codable,Equatable {
 var host:String,root:String,title:String
}
func aliases()->[String]{
 let config=fm.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/config")
 let lines=(try? String(contentsOf:config,encoding:.utf8)) ?? ""
 return lines.components(separatedBy:.newlines).flatMap{line -> [String] in
  let parts=line.prefix{$0 != "#"}.split{$0==" " || $0=="\t" || $0=="="}
  guard parts.first?.lowercased()=="host" else{return []}
  return parts.dropFirst().map(String.init).filter{$0.range(of:"^[a-zA-Z0-9][a-zA-Z0-9_.-]*$",options:.regularExpression) != nil}
 }
}
func fetchRemote(_ profile:Profile)throws->[RemoteRepo]{
 guard aliases().contains(profile.host),profile.root.hasPrefix("/"),let url=Bundle.main.url(forResource:"discover",withExtension:"py") else{throw CocoaError(.fileReadInvalidFileName)}
 let p=Process(),out=Pipe()
 p.executableURL=URL(fileURLWithPath:"/usr/bin/ssh")
 let path=Data(profile.root.utf8).base64EncodedString()
 p.arguments=["-T"]+Workspace.sshOptions+["-o","ConnectTimeout=7","-o","ControlMaster=no","-o","ServerAliveInterval=5","-o","ServerAliveCountMax=2",profile.host,"python3 -I -B - "+path+" details "+Data((profile.host==Workspace.hostName && inside(profile.root,Workspace.path) ? Workspace.path:profile.root).utf8).base64EncodedString()]
 let f=Pipe()
 let script=Data(("perchEnglish="+InterfaceLanguage.python+"\n").utf8) + (try Data(contentsOf:url))
 p.standardInput=f;p.standardOutput=out;p.standardError=FileHandle.nullDevice
 try p.run()
 DispatchQueue.global().async {try? f.fileHandleForWriting.write(contentsOf:script);try? f.fileHandleForWriting.close()}
 DispatchQueue.global().asyncAfter(deadline:.now()+30){if p.isRunning {p.terminate()}}
 let data=out.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
 if p.terminationStatus != 0 {throw NSError(domain:"SSH",code:Int(p.terminationStatus),userInfo:[NSLocalizedDescriptionKey:p.terminationStatus==255 ? tr("SSH 连接失败，请核对 VPN、主机信任与密钥。","SSH connection failed. Check VPN, host trust and keys."):tr("远程目录不可用或 Git 检查超时。","Remote folder unavailable or Git timed out.")])}
 return try JSONDecoder().decode([RemoteRepo].self,from:data)
}
final class Connection:ObservableObject {
 @Published var host:String
 @Published var root:String=""
 @Published var repos=[RemoteRepo]()
 @Published var note=tr("尚未连接","Disconnected")
 @Published var running=false
 @Published var observed=""
 var generation=0
 var loaded:Profile?
 init(){
  host=Workspace.hostName
  root=Workspace.path
 }
 func reset(){
  generation+=1;running=false;repos=[];note=tr("尚未连接","Disconnected");loaded=nil
 }
 func follow(_ path:String){
  if host==Workspace.hostName,root==path,loaded != nil || running {return}
  host=Workspace.hostName;root=path;query()
 }
 func query(quiet:Bool=false){
  let p=Profile(host:host,root:root,title:observed)
  if quiet {guard !running else{return};generation+=1}else{reset()};let id=generation
  running=true;if !quiet {note=tr("正在读取远程仓库…","Loading remote repositories…")}
  DispatchQueue.global(qos:.utility).async {
   let result=Result{try fetchRemote(p)}
   DispatchQueue.main.async {
    guard self.generation==id else{return}
    self.running=false
    switch result {
    case .success(let rows):
     self.loaded=p;self.repos=rows
     self.note=rows.isEmpty ? tr("未在当前目录及两层子目录中发现仓库","No repositories found within two levels"):tr("已读取 \(rows.count) 个仓库 · ",rows.count==1 ? "Loaded 1 repository · ":"Loaded \(rows.count) repositories · ")+Date().formatted(date:.omitted,time:.standard)
    case .failure(let error):self.note=error.localizedDescription
    }
   }
  }
 }
}
struct RemotePane:View {
 @ObservedObject var c:Connection
 @EnvironmentObject var m:Model
 var body:some View {
  ScrollView{
   VStack(alignment:.leading,spacing:12){
    HStack{Label(tr("SSH 开发机","SSH host"),systemImage:"server.rack").fontWeight(.semibold);Spacer();Text(c.host==Workspace.hostName ? "Git":tr("只读","Read only")).foregroundStyle(.secondary)}
    Text(c.host+" · "+c.root).font(.caption).textSelection(.enabled)
    Button(tr("开发机设置…","Remote settings…")){editWorkspace()}
    Button{c.query()}label:{Label(tr("刷新 Git","Refresh Git"),systemImage:"arrow.clockwise").frame(maxWidth:.infinity)}.buttonStyle(.bordered).disabled(c.running || c.host.isEmpty || !c.root.hasPrefix("/"))
    Text(c.note).foregroundStyle(.secondary).textSelection(.enabled)
    Divider()
    ForEach(c.repos){r in RemoteRow(repo:r,single:c.repos.count==1,editable:c.host==Workspace.hostName && inside(r.path,Workspace.path))}
    Divider()
   }.padding(12)
  }
 }
}
struct RemoteRow:View {
 let repo:RemoteRepo
 let single:Bool
 let editable:Bool
 @State private var expanded=true
 var body:some View{
  VStack(alignment:.leading,spacing:7){
   Divider()
   if editable {GitPanel(place:Place(remote:true,path:repo.path),site:RepositorySite(repo.web),branch:repo.branch,count:repo.changes.count,expanded:single)}else{Button{expanded.toggle()}label:{HStack{Image(systemName:expanded ? "chevron.down":"chevron.right");Text(repo.name).fontWeight(.semibold);Spacer();Text(repo.changes.count==200 ? "200+":"\(repo.changes.count)")}}
   Label(repo.branch,systemImage:"arrow.triangle.branch").foregroundStyle(.secondary)}
   if !editable,let site=RepositorySite(repo.web) {RepositoryLinks(site:site,branch:repo.branch)}
   if !editable && expanded {
    Text(repo.path).textSelection(.enabled).font(.caption)
    ForEach(Array(repo.changes.enumerated()),id:\.offset){_,s in Text(verbatim:s).font(.system(size:11,design:.monospaced)).textSelection(.enabled)}
   }
  }
 }
}


struct RepositoryLinks:View {
 let site:RepositorySite
 let branch:String
 var body:some View {
  HStack(spacing:9){
   Link(site.github ? "GitHub":site.gitlab ? "GitLab":site.host,destination:site.base)
    .fontWeight(.medium).help(site.base.absoluteString)
   if site.github || site.gitlab {
   Link(site.github ? "PR":"MR",destination:site.reviews)
    .help(site.github ? tr("拉取请求","Pull requests"):tr("合并请求","Merge requests"))
   Link(site.github ? "Actions":tr("流水线","Pipelines"),destination:site.runs)
   }
   Spacer(minLength:0)
   Menu{
    Link(tr("仓库","Repository"),destination:site.base)
    if site.github || site.gitlab {
    if let url=site.branch(branch){Link(tr("当前分支","Current branch")+" · "+branch,destination:url)}
    Link(tr("问题","Issues"),destination:site.issues)
    }
   }label:{Image(systemName:"arrow.up.right.square")}
    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(site.host)
  }.font(.caption).foregroundStyle(Color.accentColor).lineLimit(1)
 }
}
