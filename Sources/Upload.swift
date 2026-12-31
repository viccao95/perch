import SwiftUI
import AppKit

enum Upload {
 static func key(_ host:String)->String {"perch.upload.destination."+host}
 static func valid(_ path:String)->Bool {
  let parts=path.split(separator:"/",omittingEmptySubsequences:false)
  return path.hasPrefix("/") && !parts.dropFirst().contains{["",".","..",".git"].contains(String($0))}
   && path.rangeOfCharacter(from:.controlCharacters)==nil
 }

 // File bytes travel directly from the local helper to SSH, never through a shell argument.
 static func transfer(_ urls:[URL],host:String,destination:String)throws {
  guard valid(destination),host==Workspace.hostName,!host.isEmpty,!urls.isEmpty,urls.allSatisfy({$0.isFileURL}),
        let script=Bundle.main.url(forResource:"upload",withExtension:"py") else{throw Problem(tr("请检查上传目录和 SSH 设置","Check the destination and SSH settings"))}
  let code=try Data(contentsOf:script).base64EncodedString()
  let input=try JSONEncoder().encode([destination]+urls.map(\.path))
  let source=Process(),remote=Process(),request=Pipe(),stream=Pipe(),reply=Pipe()
  TokenPython.configure(source,arguments:[script.path,"send"])
  source.standardInput=request;source.standardOutput=stream;source.standardError=FileHandle.nullDevice
  remote.executableURL=URL(fileURLWithPath:"/usr/bin/ssh")
  remote.arguments=["-T"]+Workspace.sshOptions+["-o","ConnectTimeout=8","-o","ServerAliveInterval=10","-o","ServerAliveCountMax=3",host,"python3 -I -B -c 'import base64;exec(base64.b64decode(\""+code+"\"))'"]
  remote.standardInput=stream;remote.standardOutput=reply;remote.standardError=FileHandle.nullDevice
  try remote.run()
  do {
   try source.run()
   try request.fileHandleForWriting.write(contentsOf:input)
   try request.fileHandleForWriting.close()
  }catch{
   if source.isRunning {source.terminate()}
   if remote.isRunning {remote.terminate()}
   throw error
  }
  let result=reply.fileHandleForReading.readDataToEndOfFile()
  remote.waitUntilExit();source.waitUntilExit()
  let codes=[remote.terminationStatus,source.terminationStatus]
  if codes.contains(17){throw Problem(tr("存在同名项目，未覆盖。请改名后重试。","Name conflict. Nothing was overwritten. Rename and retry."))}
  if codes.contains(13){throw Problem(tr("请检查目录是否存在及读写权限","Check that the directory exists and permissions allow access."))}
  guard codes==[0,0],result==Data("OK\n".utf8) else{
   throw Problem(tr("上传未确认，请核对连接、目录及文件类型","Upload unconfirmed. Check the connection, destination and file types."))
  }
 }
}

final class UploadState:ObservableObject {
 @Published var open=false
 @Published var busy=false
 @Published var message=""
 @Published var paths=[String]()
 @Published var target=UserDefaults.standard.string(forKey:Upload.key(Workspace.hostName)) ?? Workspace.path
 func configure(){
  guard !busy,var path=promptText(tr("上传目录","Upload folder"),Workspace.hostName+tr(" · 已存在的绝对路径"," · Existing absolute path"),target) else{return}
  while path.count>1 && path.hasSuffix("/") {path.removeLast()}
  guard Upload.valid(path) else{_=askLocal(tr("无效的上传目录","Invalid upload folder"),path);return}
  target=path;UserDefaults.standard.set(path,forKey:Upload.key(Workspace.hostName))
  paths=[];message=""
 }
 func drop(_ urls:[URL])->Bool {
  guard Workspace.current != nil,!busy,!urls.isEmpty,urls.allSatisfy({$0.isFileURL}) else{return false}
  DispatchQueue.main.async{self.confirm(urls)}
  return true
 }
 func choose(){
  let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=true;p.allowsMultipleSelection=true
  p.prompt=tr("选择","Choose")
  if p.runModal() == .OK {confirm(p.urls)}
 }
 func confirm(_ urls:[URL]){
  guard !busy,!urls.isEmpty,urls.allSatisfy({$0.isFileURL}),!Workspace.hostName.isEmpty else{return}
  open=true
  let host=Workspace.hostName,folder=target
  let names=urls.map(\.lastPathComponent)
  let summary=names.prefix(8).joined(separator:"\n")+(names.count>8 ? "\n…":"")
  let warning=tr("文件夹包含所有子目录，跳过隐藏项。不支持符号链接，不覆盖同名项目。","Includes subfolders. Hidden items are skipped. No symlinks or overwrites.")
  guard askLocal(tr("上传 \(names.count) 项到 \(host)？","Upload \(names.count) items to \(host)?"),folder+"\n\n"+summary+"\n\n"+warning,tr("上传","Upload")) else{return}
  busy=true;paths=[];message=tr("正在上传至 ","Uploading to ")+host
  DispatchQueue.global(qos:.userInitiated).async{
   let result=Result{try Upload.transfer(urls,host:host,destination:folder)}
   DispatchQueue.main.async{
    self.busy=false
    switch result{
    case .success:
     self.paths=names.map{folder+"/"+$0}
     self.message=tr("已上传 \(names.count) 项","Uploaded \(names.count) items")
    case .failure(let error):self.message=error.localizedDescription
    }
   }
  }
 }
}

struct UploadBar:View {
 @ObservedObject var upload:UploadState
 @State private var hovering=false
 var body:some View{
  VStack(alignment:.leading,spacing:5){
   HStack{
    Button{upload.choose()}label:{Label(tr("拖入文件或文件夹","Drop files or folders"),systemImage:"icloud.and.arrow.up")}.disabled(upload.busy)
    Spacer()
    if upload.busy {ProgressView().controlSize(.small)}
    else {Button{upload.configure()}label:{Image(systemName:"slider.horizontal.3")}.help(tr("修改上传目录","Change upload folder"))}
    Button{upload.open=false}label:{Image(systemName:"xmark")}.disabled(upload.busy)
   }
   Button{upload.configure()}label:{Text(Workspace.hostName+" · "+upload.target).lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary)}.disabled(upload.busy).help(upload.target)
   if !upload.message.isEmpty {
    HStack{
     Text(upload.message).font(.caption).foregroundStyle(upload.paths.isEmpty && !upload.busy ? Color.orange:Color.secondary)
     if !upload.paths.isEmpty {
      Spacer()
      Button(tr("复制路径","Copy path")){copyText(upload.paths.joined(separator:"\n"))}.foregroundStyle(Color.accentColor)
     }
    }
   }
  }.padding(9).background(Color.accentColor.opacity(hovering ? 0.16:0.06),in:RoundedRectangle(cornerRadius:9))
   .contentShape(Rectangle()).dropDestination(for:URL.self){urls,_ in
    upload.drop(urls)
   }isTargeted:{hovering=$0}
   .padding(.horizontal,8).padding(.vertical,5)
 }
}

struct UploadSlot:View {
 @ObservedObject var upload:UploadState
 var body:some View{
  if upload.open {UploadBar(upload:upload)}
 }
}
