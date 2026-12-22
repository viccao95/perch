import Foundation

let fm = FileManager.default
typealias Obj = [String:Any]
func pathURL(_ s:String)->URL { s.hasPrefix("file://") ? URL(string:s) ?? URL(fileURLWithPath:s) : URL(fileURLWithPath:s) }
func inside(_ path:String,_ root:String)->Bool { path == root || path.hasPrefix(root + "/") }
struct Change:Identifiable,Equatable,Decodable {
 let code:String, path:String
 var id:String {path}
 var staged:Bool { !" ?!".contains(code.first ?? " ") }
}
struct Repo:Identifiable,Equatable {
 let url:URL
 var id:String {url.path}
 var branch="", changes=[Change]()
 var name:String {url.lastPathComponent}
 init(_ u:URL){
  url=u
  guard fm.fileExists(atPath:u.appendingPathComponent(".git").path) else{return}
  let (ok,s)=git(u,["status","--porcelain=v1","-z","-b","--no-renames","-uall"])
  guard ok else {branch="Git 异常";return}
  for v in s.components(separatedBy:"\0") where v.utf8.count>=3 {
   if v.hasPrefix("## ") {branch=String(v.dropFirst(3)).components(separatedBy:"...")[0].replacingOccurrences(of:"No commits yet on ",with:"")}
   else {changes.append(Change(code:String(v.prefix(2)),path:String(v.dropFirst(3))))}
  }
 }
}
func git(_ root:URL,_ args:[String])->(Bool,String){
 let p=Process(),pipe=Pipe()
 p.executableURL=URL(fileURLWithPath:"/usr/bin/git")
 p.arguments=["--no-optional-locks","--literal-pathspecs","-C",root.path]+args
 p.standardOutput=pipe;p.standardError=pipe;p.standardInput=FileHandle.nullDevice
 do {try p.run();let d=pipe.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit();return (p.terminationStatus==0,String(decoding:d,as:UTF8.self))}
 catch{return(false,error.localizedDescription)}
}
func loadFile(_ u:URL)throws->String {
 let info=try u.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
 guard info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? 0)<=2097152 else {throw NSError(domain:"File",code:1,userInfo:[NSLocalizedDescriptionKey:"仅支持 2 MB 以内的普通文本文件，跳过符号链接。"])}
 let d=try Data(contentsOf:u)
 guard !d.contains(0),let s=String(data:d,encoding:.utf8) else {throw CocoaError(.fileReadInapplicableStringEncoding)}
 return s
}
func saveFile(_ u:URL,_ original:String,_ next:String)throws {
 guard try loadFile(u).utf8.elementsEqual(original.utf8) else {throw NSError(domain:"File",code:2,userInfo:[NSLocalizedDescriptionKey:"文件在磁盘上已变化，已阻止覆盖。请复制你的修改后重新载入。"])}
 try Data(next.utf8).write(to:u,options:.atomic)
}
struct Entry:Identifiable {
 var id:String,time:String,cmd:String,output:String,cwd:String,status:String,elapsed:String
}
final class Log {
 var offset:UInt64=0,root="",task="",state="",entries=[Entry]()
 func read(_ u:URL){
  guard let f=try? FileHandle(forReadingFrom:u) else{return};defer{try? f.close()}
  try? f.seek(toOffset:offset)
  let data=f.readDataToEndOfFile()
  guard let end=data.lastIndex(of:10) else{return}
  offset+=UInt64(end+1)
  for row in data[..<end].split(separator:10) {
   guard let a=try? JSONSerialization.jsonObject(with:Data(row)) as? Obj,let b=a["payload"] as? Obj else{continue}
   if a["type"] as? String=="session_meta",let s=b["cwd"] as? String {root=pathURL(s).resolvingSymlinksInPath().path}
   guard a["type"] as? String=="event_msg" else{continue}
   let type=b["type"] as? String ?? ""
   if type=="task_started" {state="任务已开始"}
   if type=="task_complete" {state="任务完成"}
   if type=="turn_aborted" {state="已中断"}
   let i=b["item"] as? Obj ?? b
   let kind=i["type"] as? String ?? ""
   if kind=="UserMessage" || kind=="user_message" {
    let msg=(i["content"] as? [Obj])?.compactMap{$0["text"] as? String}.last ?? i["message"] as? String ?? ""
    if !msg.hasPrefix("<environment_context>"){task=String((msg.components(separatedBy:"# My request:").last ?? msg).trimmingCharacters(in:.whitespacesAndNewlines).prefix(200))}
   }
   guard ["CommandExecution","exec_command_end","exec_command_begin"].contains(kind) else{continue}
   let args=i["command"] as? [String] ?? []
   let cmd=args.count>=3 && args[1].contains("c") ? args.last! : args.joined(separator:" ")
   let id=i["id"] as? String ?? i["call_id"] as? String ?? UUID().uuidString
   let code=i["exit_code"] as? Int
   let duration=i["duration"] as? Obj ?? [:]
   let seconds=(duration["secs"] as? Double ?? 0)+(duration["nanos"] as? Double ?? 0)/1e9
   let iso=a["timestamp"] as? String ?? ""
   let date=ISO8601DateFormatter(); date.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
   let time=date.date(from:iso)?.formatted(date:.omitted,time:.standard) ?? String(iso.dropFirst(11).prefix(8))
   let out=i["aggregated_output"] as? String ?? i["stdout"] as? String ?? ""
   entries.removeAll{$0.id==id}
   entries.append(Entry(id:id,time:time,cmd:String(cmd.prefix(16000)),output:String(out.suffix(64000)),cwd:pathURL(i["cwd"] as? String ?? root).path,status:code.map{String($0)} ?? (i["status"] as? String ?? "已开始"),elapsed:String(format:"%.2fs",seconds)))
   if entries.count>100 {entries.removeFirst()}
  }
 }
}
struct Feed {
 var url:URL,task:String,state:String,entries:[Entry]
}
final class Monitor {
 var logs=[URL:Log]()
 func scan(_ root:URL,_ pinned:URL?=nil)->[Feed] {
  let dir=fm.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
  let key=URLResourceKey.contentModificationDateKey
  guard let files=fm.enumerator(at:dir,includingPropertiesForKeys:[key],options:[.skipsHiddenFiles]) else{return []}
  var list=[(URL,Date)]()
  for case let u as URL in files where u.pathExtension=="jsonl" {
   if let date=try? u.resourceValues(forKeys:[key]).contentModificationDate {list.append((u,date))}
  }
  var result=[Feed]()
  if let u=pinned,let idx=list.firstIndex(where:{$0.0.path==u.path}) {list[idx].1=Date.distantFuture}
  for (url,_) in list.sorted(by:{$0.1>$1.1}).prefix(100) {
   let log=logs[url] ?? Log()
   if logs[url]==nil {
    guard let f=try? FileHandle(forReadingFrom:url) else{continue}
    let first=f.readData(ofLength:524288).prefix(while:{$0 != 10});try? f.close()
    guard let a=try? JSONSerialization.jsonObject(with:Data(first)) as? Obj,let b=a["payload"] as? Obj,let s=b["cwd"] as? String else{continue}
    log.root=pathURL(s).resolvingSymlinksInPath().path;logs[url]=log
   }
   guard inside(log.root,root.path) else{continue}
   log.read(url)
   if !log.task.isEmpty || !log.entries.isEmpty {result.append(Feed(url:url,task:log.task,state:log.state,entries:log.entries))}
   if result.count==8 {break}
  }
  return result
 }
}
