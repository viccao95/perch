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
 p.arguments=["-T","-o","BatchMode=yes","-o","StrictHostKeyChecking=yes","-o","ClearAllForwardings=yes","-o","ForwardAgent=no","-o","ForwardX11=no","-o","UpdateHostKeys=no","-o","ConnectTimeout=7","-o","ControlMaster=no","-o","ControlPath=none","-o","ServerAliveInterval=5","-o","ServerAliveCountMax=2",profile.host,"python3 -I -B - "+path+" details"]
 let f=try FileHandle(forReadingFrom:url);defer{try? f.close()}
 p.standardInput=f;p.standardOutput=out;p.standardError=FileHandle.nullDevice
 try p.run()
 DispatchQueue.global().asyncAfter(deadline:.now()+30){if p.isRunning {p.terminate()}}
 let data=out.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
 if p.terminationStatus != 0 {throw NSError(domain:"SSH",code:Int(p.terminationStatus),userInfo:[NSLocalizedDescriptionKey:p.terminationStatus==255 ? "SSH 连接失败，请核对 VPN、主机信任与密钥。":"远程目录不可用或 Git 检查超时。"])}
 return try JSONDecoder().decode([RemoteRepo].self,from:data)
}
final class Connection:ObservableObject {
 @Published var host:String
 @Published var root:String=""
 @Published var repos=[RemoteRepo]()
 @Published var note="尚未连接"
 @Published var running=false
 @Published var observed=""
 var generation=0
 var loaded:Profile?
 init(){
  let ud=UserDefaults.standard
  let saved=ud.data(forKey:"remoteBinding").flatMap{try? JSONDecoder().decode(Profile.self,from:$0)}
  host=saved?.host ?? (aliases().contains("perch-dev") ? "perch-dev":aliases().first ?? "")
  root=saved?.root ?? (host=="perch-dev" ? "/srv/perch-workspace":"")
 }
 func reset(){
  generation+=1;running=false;repos=[];note="尚未连接";loaded=nil
 }
 func follow(_ path:String){
  if host=="perch-dev",root==path,loaded != nil || running {return}
  host="perch-dev";root=path;query()
 }
 func query(quiet:Bool=false){
  let p=Profile(host:host,root:root,title:observed)
  if quiet {guard !running else{return};generation+=1}else{reset()};let id=generation
  running=true;if !quiet {note="正在读取远程仓库…"}
  DispatchQueue.global(qos:.utility).async {
   let result=Result{try fetchRemote(p)}
   DispatchQueue.main.async {
    guard self.generation==id else{return}
    self.running=false
    switch result {
    case .success(let rows):
     self.loaded=p;self.repos=rows
     self.note=rows.isEmpty ? "此目录和直属子目录没有仓库":"已读取 \(rows.count) 个仓库 · "+Date().formatted(date:.omitted,time:.standard)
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
    HStack{Label("SSH 开发机",systemImage:"server.rack").fontWeight(.semibold);Spacer();Text(c.host=="perch-dev" ? "Git":"只读").foregroundStyle(.secondary)}
    if m.autoProject && m.dev.chosen != nil {
     Text(c.host+" · "+c.root).font(.caption).textSelection(.enabled)
    }else{
    Picker("主机",selection:$c.host){ForEach(aliases(),id:\.self){h in Text(h).tag(h)}}.disabled(c.running)
     .onChange(of:c.host){_,_ in if !c.running {c.root="";c.reset()}}
    TextField("远程项目绝对路径",text:$c.root).textFieldStyle(.roundedBorder).disabled(c.running).onChange(of:c.root){_,_ in if c.loaded?.root != c.root && !c.running {c.reset()}}
    }
    Button{c.query()}label:{Label("刷新 Git",systemImage:"arrow.clockwise").frame(maxWidth:.infinity)}.buttonStyle(.bordered).disabled(c.running || c.host.isEmpty || !c.root.hasPrefix("/"))
    Text(c.note).foregroundStyle(.secondary).textSelection(.enabled)
    Divider()
    ForEach(c.repos){r in RemoteRow(repo:r,editable:c.host=="perch-dev" && inside(r.path,"/srv/perch-workspace"))}
    Divider()
   }.padding(12)
  }
 }
}
struct RemoteRow:View {
 let repo:RemoteRepo
 let editable:Bool
 @State private var expanded=true
 var body:some View{
  VStack(alignment:.leading,spacing:7){
   Divider()
   if editable {GitPanel(place:Place(remote:true,path:repo.path))}else{Button{expanded.toggle()}label:{HStack{Image(systemName:expanded ? "chevron.down":"chevron.right");Text(repo.name).fontWeight(.semibold);Spacer();Text(repo.changes.count==200 ? "200+":"\(repo.changes.count)")}}
   Label(repo.branch,systemImage:"arrow.triangle.branch").foregroundStyle(.secondary)}
   if let u=URL(string:repo.web),let h=u.host,["https","http"].contains(u.scheme ?? ""),u.user==nil,u.password==nil {
    Text(h).font(.caption).foregroundStyle(.secondary)
    HStack{Link("仓库",destination:u);Link("合并请求",destination:u.appendingPathComponent("-/merge_requests"));Link("流水线",destination:u.appendingPathComponent("-/pipelines"))}.foregroundStyle(Color.accentColor)
   }
   if !editable && expanded {
    Text(repo.path).textSelection(.enabled).font(.caption)
    ForEach(Array(repo.changes.enumerated()),id:\.offset){_,s in Text(verbatim:s).font(.system(size:11,design:.monospaced)).textSelection(.enabled)}
   }
  }
 }
}

