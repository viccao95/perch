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
 init(workspace u:URL){url=u}
 init(_ u:URL){
  guard RepositoryDiscovery.isRepo(u) else{self.init(workspace:u);return}
  self.init(validated:u)
 }
 init(validated u:URL){
  url=u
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
struct TurnProgress {
 enum Phase {case unknown,active,completed,aborted,failed}
 var trace=Trace()
 var phase=Phase.unknown
}
struct Entry:Identifiable {
 var id:String,time:String,output:String,cwd:String,status:String,elapsed:String
 let cmd:String,risk:CommandRisk?
 let detail:ActivityDetail?
 let kind:ActivityKind
 var skill:SkillEvidence?
 var batchKey:Int?
 var resultKey:Int?
 var observedDuring:String?
 var relayID:String?
 var processID:String?
 var childID:String?,childEvent:String?,childName:String?
 var finishedAt:Double?
 var omittedParts=0
 var returnTime=""
 var shortened=false
 var isModelCall:Bool {kind == .tool && id.hasPrefix("tool/") && detail?.source=="Codex"}
 var input:String {detail?.input ?? cmd}
 var noMatch:Bool {kind == .terminal && status=="1" && CommandRisk.endsWithSearch(cmd)}
 var failed:Bool {status != "0" && !running && !noMatch && !["0","completed","success","succeeded","recorded"].contains(status.lowercased())}
 var resultLabel:String {
  if processID != nil && status=="recorded" {return tr("未收到退出码","Exit unavailable")}
  if status==tr("等待记录","Awaiting history"){return status}
  if running {return elapsed.isEmpty ? "LIVE":"LIVE · "+elapsed}
  if noMatch {return "exit 1 · "+tr("未匹配","No match")}
  if detail==nil {return "exit "+status}
  return (failed ? tr("失败","Failed") : tr("已记录","Recorded"))+(elapsed.isEmpty ? "":" · "+elapsed)
 }
 init(id:String,time:String,cmd:String,output:String,cwd:String,status:String,elapsed:String,trace:Trace=Trace(),started:Double?=nil,detail:ActivityDetail?=nil){
  self.id=id;self.time=time;self.cmd=detail?.name ?? ActivityMask.text(cmd);self.output=detail?.output ?? ActivityMask.text(output);self.cwd=cwd
  self.status=status;self.elapsed=elapsed;self.trace=trace;self.started=started
  self.detail=detail
  kind=detail?.kind ?? .terminal
  risk=detail == nil ? CommandRisk.assess(cmd):detail?.risk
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
 private var snapshot:Entry?
 mutating func pin(_ row:Entry){
  pinned=row.id
  snapshot=row.kind == .terminal && row.running ? row:nil
 }
 mutating func resume(){pinned=nil;snapshot=nil}
 mutating func reconcile(_ entries:[Entry]){
  guard let pinned else{return}
  if let same=entries.first(where:{$0.id==pinned}) {
   if snapshot != nil {snapshot=same}
   return
  }
  guard let prior=snapshot else{resume();return}
  if let history=entries.first(where:{$0.relayID==pinned}) {pin(history);return}
  // The local relay may disappear before the completed event is appended.
  let candidates=entries.filter{!$0.running && $0.relayID==nil && $0.matchesRelay(prior)}
  if let nearest=candidates.min(by:{abs(($0.started ?? 0) - (prior.started ?? 0))<abs(($1.started ?? 0) - (prior.started ?? 0))}) {pin(nearest)}
 }
 func current(_ entries:[Entry],preferRunning:Bool=true)->Entry? {
  if let pinned {
   if let match=entries.first(where:{$0.id==pinned || $0.relayID==pinned}) {return match}
   if var waiting=snapshot {waiting.status=tr("等待记录","Awaiting history");return waiting}
  }
  if preferRunning,let running=entries.first(where:{$0.running}) {return running}
  return entries.first
 }
}
struct TraceGroup:Identifiable {
 let id:String,label:String
 var entries=[Entry]()
}
struct TraceTurn:Identifiable {
 let id:String,title:String
 var groups=[TraceGroup]()
 // Feeds arrive newest first. Render turns, steps and calls in chronological order.
 static func make(_ entries:[Entry], query:String,groupSteps:Bool=true)->[TraceTurn] {
  var turns=[TraceTurn]()
  var turnIndex=[String:Int](),stepIndex=[[String:Int]]()
  let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
  for e in entries.reversed() {
   let t=e.trace
   guard q.isEmpty || [t.title,t.label,t.turn,t.step,e.id,e.cmd,e.input,e.output,e.detail?.source ?? "",e.actionTitle,e.actionSource].contains(where:{$0.localizedCaseInsensitiveContains(q)}) else{continue}
   let key=t.turn.isEmpty ? "unknown":t.turn
   let label=t.title.isEmpty ? (t.turn.isEmpty ? tr("未关联轮次","Unassigned"):tr("对话轮次","Chat turn")):t.title
   let n=turnIndex[key] ?? turns.count
   if n==turns.count {turnIndex[key]=n;stepIndex.append([:]);turns.append(TraceTurn(id:key,title:label))}
   let step=key+"/"+(groupSteps ? t.step:"")
   let g=stepIndex[n][step] ?? turns[n].groups.count
   if g==turns[n].groups.count {stepIndex[n][step]=g;turns[n].groups.append(TraceGroup(id:step,label:t.label))}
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
 private var phase=TurnProgress.Phase.unknown
 var progress:TurnProgress {TurnProgress(trace:current,phase:phase)}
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
   if text.hasPrefix("<send_user_message_question_reply>") {
    current.title=tr("用户确认","User confirmation");task=current.title
    traceByTurn[current.turn]=current
    return
   }
   let raw=text.components(separatedBy:"# My request:").last ?? text
   let title=ActivityMask.text(String(raw.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ").prefix(200)))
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
 // Only paired public tool I/O. Never interpret the script or ingest message metadata.
 private var pendingTools=[String:Entry]()
 private func toolEvent(_ payload:Obj,_ timestamp:String) {
  guard let id=payload["call_id"] as? String,!id.isEmpty,let type=payload["type"] as? String else{return}
  let date=clock.date(from:timestamp)
  if type=="custom_tool_call_output" || type=="function_call_output" {
   guard let first=pendingTools.removeValue(forKey:id),let info=first.detail else{return}
   let raw=payload["output"]
   let parts=raw as? [Any]
   let texts=parts?.compactMap{($0 as? Obj)?["text"] as? String} ?? []
   let value=parts == nil ? raw as? String:texts.joined(separator:"\n")
   let result:String
   if let value {
    result=value.isEmpty ? tr("无文本返回","No text returned"):ActivityMask.pretty(value)
   } else {result=ActivityMask.pretty(raw)}
   let detail=ActivityDetail(kind:.tool,name:info.name,input:info.input,output:result,source:info.source)
   let elapsed=first.started.flatMap{start in date.map{String(format:"%.2fs",max(0,$0.timeIntervalSince1970-start))}} ?? ""
   let missing=type=="custom_tool_call_output" && result.hasPrefix("failed to spawn code-mode host ") && result.hasSuffix("host executable was not found")
   var entry=Entry(id:first.id,time:first.time,cmd:info.name,output:"",cwd:"",status:missing ? "host_missing":"recorded",elapsed:elapsed,trace:first.trace,started:first.started,detail:detail)
   entry.returnTime=date?.formatted(date:.omitted,time:.standard) ?? ""
   entry.omittedParts=(parts?.count ?? 0)-texts.count+(payload["omitted_parts"] as? Int ?? 0)
   entry.shortened=first.shortened || payload["shortened"] as? Bool==true || (value?.count ?? 0)>16000
   if let index=entries.lastIndex(where:{$0.id==first.id}) {entries[index]=entry}
   else {append(entry)}
   skillReturn(entry,result:result)
   if let value {trackStream(entry,value)}
   return
  }
  guard let name=payload["name"] as? String,
        (type=="custom_tool_call" && name=="exec") ||
        (type=="function_call" && ["wait","request_user_input_async","spawn_agent","followup_task","send_message","wait_agent","list_agents","interrupt_agent"].contains(name)) else{return}
  let raw=payload["input"] ?? payload["arguments"]
  let title=name=="exec" ? "exec"+Self.operation(raw as? String ?? ""):name
  let detail=ActivityDetail(kind:.tool,name:title,input:ActivityMask.pretty(raw),output:tr("等待返回…","Waiting for result…"),source:"Codex")
  var entry=Entry(id:"tool/"+id,time:date?.formatted(date:.omitted,time:.standard) ?? "",cmd:title,output:"",cwd:"",status:"in_progress",elapsed:"",trace:current,started:date?.timeIntervalSince1970,detail:detail)
  entry.shortened=payload["shortened"] as? Bool==true || ((raw as? String)?.count ?? 0)>16000
  pendingTools[id]=entry
  append(entry)
  if pendingTools.count>64 {finishTools()}
 }
 private struct Chunk:Decodable {
  let chunk_id:String,session_id:Int,output:String
 }
 // Only read literal commands from a single call. Never evaluate JavaScript.
 private func trackStream(_ call:Entry,_ value:String) {
  guard !call.shortened,value.contains("\"session_id\""),["exec · exec_command","exec · write_stdin"].contains(call.cmd) else{return}
  let parts=value.split(separator:"\n").compactMap{line -> Chunk? in
   guard line.first=="{" else{return nil}
   return try? JSONDecoder().decode(Chunk.self,from:Data(line.utf8))
  }
  guard parts.count==1,let part=parts.first,part.session_id>0 else{return}
  let pid=String(part.session_id)
  if call.cmd=="exec · write_stdin" {
   guard let i=entries.lastIndex(where:{$0.processID==pid && $0.running}),
         entries[i].trace.turn==call.trace.turn else{return}
   entries[i].output=ActivityMask.text(String((entries[i].output+part.output).suffix(64000)))
   return
  }
  guard !entries.contains(where:{$0.processID==pid && $0.running}),
        call.input.components(separatedBy:"tools.exec_command").count==2,
        let match=call.input.firstMatch(of:#/tools\.exec_command\(\s*\{\s*"?cmd"?\s*:\s*("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\x60[^\x60]*\x60)\s*[,}]/#) else{return}
  let literal=String(match.1)
  let cmd:String
  if literal.first=="\"" {
   guard let decoded=try? JSONDecoder().decode(String.self,from:Data(literal.utf8)) else{return}
   cmd=decoded
  } else {
   guard !literal.contains("\\"),!literal.contains("${") else{return}
   cmd=String(literal.dropFirst().dropLast())
  }
  var row=Entry(id:"stream/"+call.id,time:call.time,cmd:cmd,output:part.output,cwd:root,status:"LIVE",elapsed:"",trace:call.trace,started:call.started)
  row.processID=pid
  row.observedDuring=call.id
  append(row)
 }
 private static func operation(_ script:String)->String {
  guard let range=script.range(of:#"\btools\.[a-zA-Z0-9_]+"#,options:.regularExpression) else{return ""}
  return " · "+script[range].dropFirst(6).prefix(64)
 }
 private func finishTools(){
  guard !pendingTools.isEmpty else{return}
  let ids=Set(pendingTools.values.map{$0.id})
  for n in entries.indices where ids.contains(entries[n].id) {
   entries[n].status="interrupted"
   entries[n].output=tr("未记录返回值","No result recorded")
  }
  pendingTools.removeAll()
 }
 var availableSkills=[String]()
 var capacity=300
 var offset:UInt64=0,root="",task="",state="",entries=[Entry]()
 func read(_ u:URL){
  guard let f=try? FileHandle(forReadingFrom:u) else{return};defer{try? f.close()}
  guard let size=try? f.seekToEnd() else{return}
  if size<offset {
   offset=0;entries=[];points=[];current=Trace();phase = .unknown;pendingTools=[:];traceByTurn=[:]
   task="";state="";availableSkills=[];fallback=0
  }
  guard size>offset,(try? f.seek(toOffset:offset)) != nil else{return}
  var pending=Data()
  var remaining=size-offset
  while remaining>0 {
   autoreleasepool {
    let bytes=f.readData(ofLength:Int(min(remaining,1<<20)))
    guard !bytes.isEmpty else{remaining=0;return}
    remaining-=UInt64(bytes.count)
    // Search only the fresh chunk. Keep a partial record until its newline arrives.
    guard let end=bytes.range(of:Self.newline,options:.backwards)?.upperBound else{
     pending.append(bytes);return
    }
    let complete=pending.count+end
    if pending.isEmpty {ingest(bytes.prefix(end))}
    else {pending.append(bytes.prefix(end));ingest(pending)}
    pending=Data(bytes.dropFirst(end))
    offset+=UInt64(complete)
   }
  }
 }
 private static let newline=Data([10])
 func ingest(_ data:Data){
  var start=data.startIndex
  while start<data.endIndex {
   let end=data.range(of:Self.newline,in:start..<data.endIndex)?.lowerBound ?? data.endIndex
   let row=data[start..<end]
   start=end+1
   guard let a=try? JSONSerialization.jsonObject(with:Data(row)) as? Obj,let b=a["payload"] as? Obj else{continue}
   if a["type"] as? String=="session_meta",let s=b["cwd"] as? String {root=pathURL(s).resolvingSymlinksInPath().path}
   if ["response_item","perch_skill"].contains(a["type"] as? String ?? "") {
    let timestamp=a["timestamp"] as? String ?? ""
    if b["name"] as? String=="send_message_to_thread" || b["type"] as? String=="message" {
     skillMessage(b,date:clock.date(from:timestamp))
    }
    toolEvent(b,timestamp);continue
   }
   guard a["type"] as? String=="event_msg" else{continue}
   let type=b["type"] as? String ?? ""
   let eventTurn=b["turn_id"] as? String
   let ending=["turn_aborted","task_complete","turn_failed"].contains(type)
   if ending,let id=eventTurn,!current.turn.isEmpty,id != current.turn {continue}
   if type=="task_started" || ending {
    finishTools()
    for i in entries.indices where entries[i].processID != nil && entries[i].running {entries[i].status="recorded"}
   }
   if type=="task_started" {state=tr("任务已开始","Task started")}
   if type=="task_complete" {state=tr("任务完成","Task complete")}
   if type=="turn_aborted" {state=tr("已中断","Interrupted")}
   let i=b["item"] as? Obj ?? b
   let kind=i["type"] as? String ?? ""
   let before=current
   context(b,i,kind,type)
   if current.turn != before.turn {phase = .unknown}
   switch type {
   case "task_started":phase = .active
   case "task_complete":phase = .completed
   case "turn_failed":phase = .failed
   case "turn_aborted":phase = .aborted
   default:break
   }
   let iso=a["timestamp"] as? String ?? ""
   if current != before || ending {
    if let at=clock.date(from:iso)?.timeIntervalSince1970 {
     points.append(HistoryPoint(at:at,trace:ending ? Trace():current))
     if points.count>320 {points.removeFirst(points.count-320)}
    }
   }
   if kind=="UserMessage" || kind=="user_message" {
    let date=clock.date(from:iso)
    let text=(i["content"] as? [Obj])?.compactMap{$0["text"] as? String}.joined(separator:" ") ?? i["message"] as? String ?? ""
    if !text.hasPrefix("<") {skillRequest(text,delegated:false,trace:current,time:date?.formatted(date:.omitted,time:.standard) ?? "",started:date?.timeIntervalSince1970)}
   }
   let shell=["CommandExecution","exec_command_end","exec_command_begin"].contains(kind)
   let detail=type=="item_completed" && !shell ? ActivityDetail.parse(i):nil
   guard shell || detail != nil else{continue}
   let id=i["id"] as? String ?? i["call_id"] as? String ?? UUID().uuidString
   let previous=type=="exec_command_end" || type=="item_completed" ? entries.last{$0.id==id}:nil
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
   if let detail {
    let failed=(i["result"] as? Obj)?["isError"] as? Bool == true || (i["error"] != nil && !(i["error"] is NSNull))
    let elapsed=i["duration"] == nil ? "":String(format:"%.2fs",seconds)
    var entry=Entry(id:id,time:time,cmd:detail.name,output:"",cwd:"",status:failed ? "failed":(i["status"] as? String ?? "recorded"),elapsed:elapsed,trace:trace,started:start,detail:detail)
    if detail.kind == .file {entry.finishedAt=(b["completed_at_ms"] as? Double).map{$0/1000} ?? clock.date(from:iso)?.timeIntervalSince1970}
    if detail.kind == .agent,let child=i["agent_thread_id"] as? String,let id=UUID(uuidString:child) {
     entry.childID=id.uuidString.lowercased()
     entry.childEvent=i["kind"] as? String
     if let path=i["agent_path"] as? String,let name=path.split(separator:"/").last {
      entry.childName=ActivityMask.text(String(name.prefix(80)))
     }
    }
    if detail.kind == .mcp,let args=i["arguments"],let sorted=try? JSONSerialization.data(withJSONObject:args,options:[.sortedKeys,.fragmentsAllowed]) {
     entry.batchKey=sorted.hashValue
     // Compare all result fields, including text hidden by structuredContent.
     if !failed,let result=i["result"],!(result is NSNull),
        let bytes=try? JSONSerialization.data(withJSONObject:result,options:[.sortedKeys,.fragmentsAllowed]) {
      entry.resultKey=bytes.hashValue
     }
    }
    append(entry)
    continue
   }
   let out=i["aggregated_output"] as? String ?? i["stdout"] as? String ?? ""
   var command=Entry(id:id,time:time,cmd:String(RelayCommand.original(cmd).prefix(16000)),output:String(out.suffix(64000)),cwd:pathURL(i["cwd"] as? String ?? root).path,status:code.map{String($0)} ?? (i["status"] as? String ?? tr("已开始","Started")),elapsed:String(format:"%.2fs",seconds),trace:trace,started:start)
   if code != nil {
    command.finishedAt=(b["completed_at_ms"] as? Double).map{$0/1000} ?? (duration.isEmpty ? nil:start.map{$0+seconds})
   }
   let pid=(i["process_id"] as? String) ?? (i["process_id"] as? Int).map(String.init)
   if let index=entries.lastIndex(where:{row in
    guard row.processID != nil,row.running,row.trace.turn==command.trace.turn else{return false}
    return pid != nil ? row.processID==pid : command.matchesRelay(row)
   }) {
    let live=entries.remove(at:index)
    command.relayID=live.id
    command.observedDuring=live.observedDuring
    command.started=start ?? live.started
    if command.output.isEmpty {command.output=live.output}
   }
   append(command)
   if code==0 {skillRead(command)}
  }
 }
 private func append(_ entry:Entry) {
  var entry=entry
  // An interval is evidence of timing only. Never pick a parent among concurrent calls.
  if entry.observedDuring==nil,!entry.isModelCall,pendingTools.count==1,let call=pendingTools.values.first,
     !entry.trace.turn.isEmpty,entry.trace.turn==call.trace.turn,
     entry.trace.step==call.trace.step,(entry.started ?? .infinity)>=(call.started ?? 0) {
   entry.observedDuring=call.id
  }
  entries.removeAll{$0.id==entry.id}
  entries.append(entry)
  if entries.count>capacity {entries.removeFirst(entries.count-capacity)}
 }
}
enum SidebarCadence {
 static func canRefresh(waitingForRoute:Bool,remote:Bool)->Bool {
  !waitingForRoute && !remote
 }
 static func needsScan(flow:Bool,age:TimeInterval,offset:UInt64?,size:UInt64?)->Bool {
  guard flow,age<10,let offset,let size else{return true}
  return offset != size
 }
 static func interval(visible:Bool,focused:Bool,active:Bool,hasObserver:Bool)->TimeInterval {
  if !visible {return 2}
  if !focused {return 1}
  if !hasObserver {return 0.06}
  return active ? 0.2:0.4
 }
}
struct Feed {
 var url:URL,task:String,state:String,entries:[Entry],points:[HistoryPoint],progress:TurnProgress
 var offset:UInt64=0
}
final class Monitor {
 var logs=[URL:Log]()
 private var recent=[URL]()
 func scan(_ root:URL,_ pinned:URL?=nil,directory:URL?=nil)->[Feed] {
  let dir=directory ?? fm.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
  let key=URLResourceKey.contentModificationDateKey
  guard let files=fm.enumerator(at:dir,includingPropertiesForKeys:[key],options:[.skipsHiddenFiles]) else{return []}
  var list=[(URL,Date)]()
  for case let u as URL in files where u.pathExtension=="jsonl" {
   if let date=try? u.resourceValues(forKeys:[key]).contentModificationDate {list.append((u,date))}
  }
  var result=[Feed]()
  if let u=pinned,recent.first != u {
   recent.removeAll{$0==u};recent.insert(u,at:0)
   if recent.count>2 {
    let oldest=recent.removeLast()
    if let log=logs[oldest] {
     log.capacity=300
     if log.entries.count>300 {log.entries=Array(log.entries.suffix(300))}
    }
   }
  }
  if let u=pinned,let idx=list.firstIndex(where:{$0.0.path==u.path}) {list[idx].1=Date.distantFuture}
  let candidates=list.sorted(by:{$0.1>$1.1}).prefix(100)
  let keep=Set(candidates.map{$0.0})
  logs=logs.filter{keep.contains($0.key)}
  for (url,_) in candidates {
   let selected=url.path==pinned?.path
   if selected,let cached=logs[url],cached.capacity<3200,cached.offset>0 {logs[url]=nil}
   let log=logs[url] ?? Log()
   if logs[url]==nil {
    guard let f=try? FileHandle(forReadingFrom:url) else{continue}
    let first=f.readData(ofLength:524288).prefix(while:{$0 != 10});try? f.close()
    guard let a=try? JSONSerialization.jsonObject(with:Data(first)) as? Obj,let b=a["payload"] as? Obj,let s=b["cwd"] as? String else{continue}
    log.root=pathURL(s).resolvingSymlinksInPath().path;logs[url]=log
   }
   guard selected || inside(log.root,root.path) else{continue}
   log.capacity=selected || (log.capacity==3200 && recent.contains(url)) ? 3200:300
   // The session menu only needs a title. Catch up from the saved offset on selection.
   if selected || pinned==nil || log.task.isEmpty {log.read(url)}
   if log.entries.count>log.capacity {log.entries.removeFirst(log.entries.count-log.capacity)}
   if selected || !log.task.isEmpty || !log.entries.isEmpty {result.append(Feed(url:url,task:log.task,state:log.state,entries:log.entries,points:log.points,progress:log.progress,offset:log.offset))}
   if result.count==8 {break}
  }
  return result
 }
}
