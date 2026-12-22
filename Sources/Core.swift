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
 var site:RepositorySite?
 var name:String {url.lastPathComponent}
 init(_ u:URL){
  url=u
  guard fm.fileExists(atPath:u.appendingPathComponent(".git").path) else{return}
  let (hasOrigin,origin)=git(u,["config","--get","remote.origin.url"])
  if hasOrigin {site=RepositorySite(origin)}
  let (ok,s)=git(u,["-c","core.fsmonitor=false","status","--porcelain=v1","-z","-b","--no-renames","-uall"])
  guard ok else {branch=tr("Git 异常","Git error");return}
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
 guard info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? 0)<=2097152 else {throw NSError(domain:"File",code:1,userInfo:[NSLocalizedDescriptionKey:tr("仅支持 2 MB 以内的普通文本文件，跳过符号链接。","Only regular text files up to 2 MB are supported. Symlinks are skipped.")])}
 let d=try Data(contentsOf:u)
 guard !d.contains(0),let s=String(data:d,encoding:.utf8) else {throw CocoaError(.fileReadInapplicableStringEncoding)}
 return s
}
func saveFile(_ u:URL,_ original:String,_ next:String)throws {
 guard try loadFile(u).utf8.elementsEqual(original.utf8) else {throw NSError(domain:"File",code:2,userInfo:[NSLocalizedDescriptionKey:tr("文件在磁盘上已变化，已阻止覆盖。请复制你的修改后重新载入。","The file changed on disk. Saving was blocked. Copy your edits before reloading.")])}
 try Data(next.utf8).write(to:u,options:.atomic)
}
struct Trace:Equatable {
 var turn="", title="", step="", label=""
}
struct Entry:Identifiable {
 var id:String,time:String,output:String,cwd:String,status:String,elapsed:String
 let cmd:String,risk:CommandRisk?
 init(id:String,time:String,cmd:String,output:String,cwd:String,status:String,elapsed:String,trace:Trace=Trace(),started:Double?=nil){
  self.id=id;self.time=time;self.cmd=cmd;self.output=output;self.cwd=cwd
  self.status=status;self.elapsed=elapsed;self.trace=trace;self.started=started
  risk=CommandRisk.assess(cmd)
 }
 var trace=Trace()
 var started:Double?=nil
 var shortID:String {String(id.suffix(6))}
 var running:Bool {status=="LIVE" || status=="in_progress" || status==tr("已开始","Started")}
}
// Commands arrive newest first. A pinned call wins until it leaves the log.
struct CommandFocus {
 var pinned:String?
 var automatic:Bool {pinned == nil}
 mutating func resume(){pinned=nil}
 mutating func reconcile(_ entries:[Entry]){
  if let pinned,!entries.contains(where:{$0.id==pinned}) {resume()}
 }
 func current(_ entries:[Entry])->Entry? {
  if let pinned,let match=entries.first(where:{$0.id==pinned}) {return match}
  return entries.first(where:{$0.running}) ?? entries.first
 }
}
struct TraceGroup:Identifiable {
 let id:String,label:String
 var entries=[Entry]()
}
struct TraceTurn:Identifiable {
 let id:String,title:String
 var groups=[TraceGroup]()
 // Input is newest first. IDs, never command text or display labels, identify calls.
 static func make(_ entries:[Entry], query:String)->[TraceTurn] {
  var turns=[TraceTurn]()
  let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
  for e in entries {
   let t=e.trace
   guard q.isEmpty || [t.title,t.label,t.turn,t.step,e.id,e.cmd,e.output].contains(where:{$0.localizedCaseInsensitiveContains(q)}) else{continue}
   let key=t.turn.isEmpty ? "unknown":t.turn
   let label=t.title.isEmpty ? (t.turn.isEmpty ? tr("未关联轮次","Unassigned"):tr("对话轮次","Chat turn")):t.title
   let n=turns.firstIndex{$0.id==key} ?? turns.count
   if n==turns.count {turns.append(TraceTurn(id:key,title:label))}
   let step=key+"/"+t.step
   let g=turns[n].groups.firstIndex{$0.id==step} ?? turns[n].groups.count
   if g==turns[n].groups.count {turns[n].groups.append(TraceGroup(id:step,label:t.label))}
   turns[n].groups[g].entries.append(e)
  }
  return turns
 }
}
struct HistoryPoint {
 let at:Double, trace:Trace
}
extension Array where Element==HistoryPoint {
 func context(at start:Double,turn:String?=nil)->Trace? {
  last{$0.at<=start && (turn==nil || $0.trace.turn==turn)}?.trace
 }
}
final class Log {
 var points=[HistoryPoint]()
 private let clock:ISO8601DateFormatter = {
  let d=ISO8601DateFormatter();d.formatOptions=[.withInternetDateTime,.withFractionalSeconds];return d
 }()
 var current=Trace()
 private var traceByTurn=[String:Trace]()
 private var fallback=0
 private func context(_ b:Obj,_ i:Obj,_ kind:String,_ type:String) {
  let explicit=(b["turn_id"] ?? i["turn_id"]) as? String
  if type=="task_started" || (kind=="user_message" || kind=="UserMessage") && explicit==nil && !current.title.isEmpty {
   fallback+=1
   current=Trace(turn:explicit ?? "local-\(fallback)")
   task=""
  }
  if let id=explicit,id != current.turn {
   if traceByTurn[id] != nil {return}
   current=Trace(turn:id)
  }
  if ["user_message","UserMessage","agent_message","AgentMessage"].contains(kind) {
   let text=(i["content"] as? [Obj])?.compactMap{$0["text"] as? String}.last ?? i["message"] as? String ?? ""
   guard !text.hasPrefix("<environment_context>") else{return}
   let raw=text.components(separatedBy:"# My request:").last ?? text
   let title=String(raw.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ").prefix(200))
   if kind=="user_message" || kind=="UserMessage" {
    if current.turn.isEmpty {fallback+=1;current.turn="local-\(fallback)"}
    current.title=title;task=title
   }else if i["phase"] as? String=="commentary",!title.isEmpty {
    current.step=i["id"] as? String ?? "step-\(offset)-\(entries.last?.id ?? "")"
    current.label=title
   }
  }
  if !current.turn.isEmpty {traceByTurn[current.turn]=current}
  if traceByTurn.count>120 {
   let ids=Set(entries.map{$0.trace.turn}+[current.turn])
   traceByTurn=traceByTurn.filter{ids.contains($0.key)}
  }
 }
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
   if type=="task_started" {state=tr("任务已开始","Task started")}
   if type=="task_complete" {state=tr("任务完成","Task complete")}
   if type=="turn_aborted" {state=tr("已中断","Interrupted")}
   let i=b["item"] as? Obj ?? b
   let kind=i["type"] as? String ?? ""
   let before=current
   context(b,i,kind,type)
   let iso=a["timestamp"] as? String ?? ""
   if current != before || type=="task_complete" || type=="turn_aborted" {
    if let at=clock.date(from:iso)?.timeIntervalSince1970 {
     points.append(HistoryPoint(at:at,trace:type=="task_complete" || type=="turn_aborted" ? Trace():current))
     if points.count>320 {points.removeFirst(points.count-320)}
    }
   }
   guard ["CommandExecution","exec_command_end","exec_command_begin"].contains(kind) else{continue}
   let id=i["id"] as? String ?? i["call_id"] as? String ?? UUID().uuidString
   let previous=entries.first{$0.id==id}
   let turn=(b["turn_id"] ?? i["turn_id"]) as? String
   let start=(b["started_at_ms"] as? Double).map{$0/1000}
   let atStart=start.flatMap{points.context(at:$0,turn:turn)}
   let trace=previous?.trace ?? atStart ?? turn.map{traceByTurn[$0] ?? Trace(turn:$0)} ?? current
   let args=i["command"] as? [String] ?? []
   let cmd=args.count>=3 && ["sh","bash","zsh","dash","ksh"].contains((args[0] as NSString).lastPathComponent) && args[1].hasPrefix("-") && args[1].contains("c") ? args[2] : (args.isEmpty ? (i["command"] as? String ?? previous?.cmd ?? "") : args.joined(separator:" "))
   let code=i["exit_code"] as? Int
   let duration=i["duration"] as? Obj ?? [:]
   let seconds=(duration["secs"] as? Double ?? 0)+(duration["nanos"] as? Double ?? 0)/1e9
   let time=(start.map{Date(timeIntervalSince1970:$0)} ?? clock.date(from:iso))?.formatted(date:.omitted,time:.standard) ?? String(iso.dropFirst(11).prefix(8))
   let out=i["aggregated_output"] as? String ?? i["stdout"] as? String ?? ""
   entries.removeAll{$0.id==id}
   entries.append(Entry(id:id,time:time,cmd:String(cmd.prefix(16000)),output:String(out.suffix(64000)),cwd:pathURL(i["cwd"] as? String ?? root).path,status:code.map{String($0)} ?? (i["status"] as? String ?? tr("已开始","Started")),elapsed:String(format:"%.2fs",seconds),trace:trace))
   if entries.count>100 {entries.removeFirst()}
  }
 }
}
struct Feed {
 var url:URL,task:String,state:String,entries:[Entry],points:[HistoryPoint]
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
   if url==pinned || !log.task.isEmpty || !log.entries.isEmpty {result.append(Feed(url:url,task:log.task,state:log.state,entries:log.entries,points:log.points))}
   if result.count==8 {break}
  }
  return result
 }
}
