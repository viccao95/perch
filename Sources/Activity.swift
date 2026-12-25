import Foundation

enum ActivityKind:String,CaseIterable {
 case terminal,mcp,tool,skill,file,agent
 var label:String {
  switch self {
  case .terminal:return tr("终端","Terminal")
  case .mcp:return "MCP"
  case .tool:return tr("工具","Tools")
  case .skill:return "Skill"
  case .file:return tr("文件","Files")
  case .agent:return tr("子 Agent","Agents")
  }
 }
 var icon:String {
  switch self {
  case .terminal:return "terminal"
  case .mcp:return "point.3.connected.trianglepath.dotted"
  case .tool:return "wrench"
  case .skill:return "book.closed"
  case .file:return "doc.text"
  case .agent:return "person.2"
  }
 }
}

// Mask before search, presentation and clipboard access. Never write a second raw event log.
enum ActivityMask {
 private static let keys=try! NSRegularExpression(pattern:#"(?i)authorization|password|passwd|secret|credential|cookie|token|api[_-]?key|private[_-]?key|access[_-]?key|session[_-]?key|^headers$|^env(ironment)?$|^encrypted_content$"#)
 private static let patterns:[NSRegularExpression]=[
  #"(?is)-----BEGIN [A-Z ]*PRIVATE KEY-----.*?(?:-----END [A-Z ]*PRIVATE KEY-----|\z)"#,
  #"(?im)\b(?:authorization|proxy-authorization|set-cookie|cookie)\s*:\s*[^\r\n]+"#,
  #"(?i)\b(?:bearer|basic)\s+[a-z0-9._~+/=-]+"#,
  #"(?i)(?<![\w.-])(?:[\w.-]{0,80}(?:password|passwd|token|secret|credential|api[_-]?key|access[_-]?key|private[_-]?key)|authorization|cookie)["']?\s*(?:[:=]\s*|\s+)(?:"[^"\n]*"|'[^'\n]*'|[^\s,;}]+)"#,
  #"(?i)https?://[^/\s@]+@"#,
  #"(?i)\b(?:gh[pousr]_|github_pat_|sk-|xox[baprs]-)[a-z0-9_-]{8,}"#,
  #"(?i)\b(?:https?|wss)://[^\s"'<>?]+\?[^\s"'<>]+"#
 ].map{try! NSRegularExpression(pattern:$0)}
 static func text(_ value:String)->String {
  guard !value.isEmpty else{return value}
  var s=value
  for regex in patterns {
   s=regex.stringByReplacingMatches(in:s,range:NSRange(s.startIndex...,in:s),withTemplate:"[redacted]")
  }
  return s
 }
 private static func clean(_ value:Any,_ depth:Int)->Any {
  if depth>10 {return "…"}
  if let obj=value as? Obj {
   var result=Obj()
   for key in obj.keys.sorted().prefix(100) {
    let sensitive=keys.firstMatch(in:key,range:NSRange(key.startIndex...,in:key)) != nil
    if sensitive {result[key]="[redacted]"}
    else if ["data","image_url","base64","blob","encryptedContent"].contains(key),let v=obj[key] as? String,v.utf8.count>512 {result[key]="[binary omitted]"}
    else if let v=obj[key] {result[text(key)]=clean(v,depth+1)}
   }
   if obj.count>100 {result["…"]="truncated"}
   return result
  }
  if let list=value as? [Any] {
   var values=list.prefix(80).map{clean($0,depth+1)}
   if list.count>80 {values.append("…")}
   return values
  }
  if let s=value as? String {
   if s.hasPrefix("data:") || (s.utf8.count>1024 && s.prefix(1024).allSatisfy({$0.isLetter || $0.isNumber || "+/=".contains($0)})) {return "[binary omitted]"}
   let bounded=String(s.prefix(16000))
   if (s.first=="{" || s.first=="["),s.utf8.count<16000,let json=try? JSONSerialization.jsonObject(with:Data(s.utf8)) {return clean(json,depth+1)}
   return text(bounded)+(bounded==s ? "":"…")
  }
  return value
 }
 static func pretty(_ value:Any?)->String {
  guard let value,!(value is NSNull) else{return tr("未提供","Not provided")}
  let safe=clean(value,0)
  if let s=safe as? String {return s}
  guard let data=try? JSONSerialization.data(withJSONObject:safe,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes,.fragmentsAllowed]) else{return "—"}
  return String(decoding:data.prefix(32000),as:UTF8.self)+(data.count>32000 ? "\n…":"")
 }
}

struct ActivityDetail {
 let kind:ActivityKind
 let name:String
 let input:String
 let output:String
 let source:String
 var risk:CommandRisk? {
  guard kind == .mcp else{return nil}
  let op=name.lowercased().split(separator:".").last.map(String.init) ?? ""
  if op.hasPrefix("delete_") || op.hasPrefix("destroy_") || (op=="update_ref" && input.contains("\"force\" : true")) {
   return CommandRisk(level:.high,reason:tr("可能删除资源或覆盖远程历史","May delete resources or overwrite remote history"))
  }
  if ["create_","update_","merge_","send_","publish_","deploy_","remove_"].contains(where:op.hasPrefix){
   return CommandRisk(level:.caution,reason:tr("可能更改外部数据","May change external data"))
  }
  return nil
 }
 static func parse(_ item:Obj)->ActivityDetail? {
  let type=item["type"] as? String ?? ""
  var name="",source="",kind=ActivityKind.tool
  var input:Any?,output:Any?
  switch type {
  case "McpToolCall":
   guard let tool=item["tool"] as? String else{return nil}
   name=tool;source=item["server"] as? String ?? "MCP";kind = .mcp
   input=item["arguments"]
   let result=item["result"] as? Obj
   output=[item["error"],result?["structuredContent"],result?["content"],item["result"]].compactMap{$0}.first{!($0 is NSNull)}
  case "FileChange":
   kind = .file
   name=tr("文件变更","File changes")
   input=item["changes"]
   output=item.filter{["status","stdout","stderr"].contains($0.key)}
  case "SubAgentActivity":
   kind = .agent
   let event=item["kind"] as? String ?? "—"
   let verbs=["started":tr("已启动","started"),"completed":tr("已完成","completed"),"interacted":tr("交互","interaction")]
   name=tr("子 Agent · ","Agent · ")+(verbs[event] ?? event)
   input=item.filter{["agent_path","agent_thread_id","model"].contains($0.key)}
   output=item["result"] ?? item["status"]
  case "ImageView":
   name=tr("查看图片","View image");input=item["path"]
  case "Extension":
   guard let op=item["kind"] as? String else{return nil}
   if op=="web.search" {name=tr("网页搜索","Web search");input=item["query"] ?? item["action"];output=item["results"]}
   else if op=="image_gen.generation" {
    name=tr("生成图片","Generate image");input=item["revisedPrompt"] ?? item["revised_prompt"]
    output=item.filter{["status","failure"].contains($0.key)}
   }else{return nil}
  default:return nil
  }
  if item["omitted"] as? Bool==true {
   input=tr("记录过大，已省略","Large record omitted")
   output=input
  }
  return ActivityDetail(kind:kind,name:ActivityMask.text(String(name.prefix(200))),input:ActivityMask.pretty(input),output:ActivityMask.pretty(output),source:ActivityMask.text(String(source.prefix(120))))
 }
 static func skillRead(_ cmd:String)->Bool {
  guard cmd.contains("SKILL.md") else{return false}
  return cmd.range(of:#"(?:^|[;&|\n])\s*(?:/[\w/]+/)?(?:cat|head|tail|sed|less|more)\s+[^;\n|&]*?(?:^|[/\s"'])SKILL\.md(?:[\s"';|&]|$)"#,options:.regularExpression) != nil
 }
}

struct ActivityBatch:Identifiable {
 var rows:[Entry]
 var children=[Entry]()
 var id:String {rows.first!.id}
 static func sameQuery(_ row:Entry,_ other:Entry)->Bool {
  row.kind == .mcp && other.kind == .mcp &&
  row.trace.turn==other.trace.turn && row.trace.step==other.trace.step &&
  row.cmd==other.cmd && row.detail?.source==other.detail?.source &&
  row.batchKey != nil && row.batchKey==other.batchKey
 }
 static func readPath(_ row:Entry)->String? {
  guard row.kind == .terminal,row.status=="0",row.risk==nil,row.cmd.hasPrefix("cat "),row.cmd.utf8.count<16000 else{return nil}
  let path=row.cmd.dropFirst(4)
  guard !path.isEmpty,!path.hasPrefix("-"),!path.hasSuffix("SKILL.md"),
        path.allSatisfy({$0.isLetter || $0.isNumber || "_./-".contains($0)}) else{return nil}
  return String(path)
 }
 static func related(_ a:Entry,_ b:Entry)->Bool {
  guard a.kind == .terminal,b.kind == .terminal,a.status=="0",b.status=="0",a.risk==nil,b.risk==nil,
        !a.cwd.isEmpty,a.cwd==b.cwd,!a.trace.turn.isEmpty,a.trace.turn==b.trace.turn,a.trace.step==b.trace.step else{return false}
  if a.cmd==b.cmd,["pwd","git status","git status -sb","git status --short","git status --porcelain","git rev-parse HEAD"].contains(a.cmd) {return true}
  return readPath(a) != nil && readPath(b) != nil
 }
 static func make(_ entries:[Entry],compact:Bool=false)->[ActivityBatch] {
  var groups=[ActivityBatch]()
  for row in entries {
   var index=groups.count-1
   if compact,index>=0,let prev=groups[index].rows.last,related(row,prev) {
    if groups[index].children.isEmpty {groups[index].children=[prev]}
    groups[index].children.append(row)
    groups[index].rows.append(row)
    continue
   }
   // A wait polls an existing operation. Keep it in the expanded batch without counting it as a new MCP call.
   if row.kind == .mcp {
    while index>=0,let call=groups[index].rows.first,call.kind == .tool,call.cmd=="wait",
          !compact || (!call.running && !call.failed && call.risk==nil),
          call.trace.turn==row.trace.turn,call.trace.step==row.trace.step {index-=1}
   }
   if index>=0,let prev=groups[index].rows.last,sameQuery(row,prev),
      !compact || (!row.failed && !prev.failed && !row.running && !prev.running && row.risk==nil && prev.risk==nil) {
    let waits=groups[(index+1)...].flatMap{$0.rows}
    groups.removeLast(waits.count)
    if groups[index].children.isEmpty {groups[index].children=groups[index].rows}
    groups[index].children.append(contentsOf:waits)
    groups[index].children.append(row)
    groups[index].rows.append(row)
   } else {groups.append(ActivityBatch(rows:[row]))}
  }
  return groups
 }
}

extension Entry {
 func matchesRelay(_ packet:Entry)->Bool {
  guard kind == .terminal,let start=started,let time=packet.started else{return false}
  if packet.running && !running && time > (finishedAt ?? start) {return false}
  return cmd==packet.cmd && abs(time-start)<3 &&
    (packet.trace.turn.isEmpty || trace.turn.isEmpty || trace.turn==packet.trace.turn)
 }
 // Pair relay records one-to-one with the nearest completed shell event.
 static func mergeRelay(_ packets:[Entry],history:[Entry])->[Entry] {
  guard !packets.isEmpty else{return Array(history.reversed())}
  var remaining=packets
  var merged=[Entry]()
  for var event in history.reversed() {
   if event.detail==nil,let start=event.started {
    let candidates=remaining.indices.filter{event.matchesRelay(remaining[$0])}
    // A later identical command may already be live when the earlier result arrives.
    let completed=candidates.filter{!remaining[$0].running}
    let matches=completed.isEmpty ? candidates:completed
    if let i=matches.min(by:{abs((remaining[$0].started ?? 0)-start)<abs((remaining[$1].started ?? 0)-start)}) {
     let packet=remaining.remove(at:i)
     event.relayID=packet.id
     if event.processID != nil {
      event.status=packet.status
      event.elapsed=packet.elapsed
     }
     if packet.output.count>event.output.count {event.output=packet.output}
    }
   }
   merged.append(event)
  }
  // Keep transcript order even when some history events carry no timestamp.
  for packet in remaining.sorted(by:{($0.started ?? 0)<($1.started ?? 0)}) {
   if packet.running {merged.insert(packet,at:0);continue}
   let position=merged.firstIndex{!$0.running && ($0.started ?? .infinity)<(packet.started ?? 0)}
   merged.insert(packet,at:position ?? merged.count)
  }
  return merged
 }
}

// Decode only the complete command emitted by our shlex.join hooks. Never run it.
enum RelayCommand {
 private static let prefix=try! NSRegularExpression(pattern:#"\A(?:/Library/Developer/CommandLineTools)?/usr/bin/python3 -I (?:'[^']+/Perch\.app/Contents/Resources/relay\.py'|/[\w./-]+/Perch\.app/Contents/Resources/relay\.py) run-hook /bin/(?:zsh|bash|sh) [a-fA-F0-9-]{36} "#)
 private static let remote=try! NSRegularExpression(pattern:#"\A/usr/bin/python3 -I -B /[\w./-]+/\.local/share/(?:perch|codex-companion)/bridge\.py (?:[A-Za-z0-9+/]+=* )?relay-hook [a-fA-F0-9-]{36} "#)
 static func original(_ text:String)->String {
  guard text.hasPrefix("/usr/bin/python3 -I ") || text.hasPrefix("/Library/Developer/CommandLineTools/usr/bin/python3 -I ") else{return text}
  let pattern=text.hasPrefix("/usr/bin/python3 -I -B ") ? remote:prefix
  guard let match=pattern.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
        let range=Range(match.range,in:text) else{return text}
  let argument=String(text[range.upperBound...])
  if argument.count>=2,argument.first=="'",argument.last=="'" {
   let parts=argument.dropFirst().dropLast().components(separatedBy:"'\"'\"'")
   guard !parts.contains(where:{$0.contains("'")}) else{return text}
   return parts.joined(separator:"'")
  }
  return argument.range(of:#"\A[a-zA-Z0-9_@%+=:,./-]+\z"#,options:.regularExpression) != nil ? argument:text
 }
}

// Projection only. Preserve the raw records for search, pinning and the flow inspector.
enum ActivityPresentation {
 static func ofKind(_ kind:ActivityKind?,in rows:[Entry])->[Entry] {
  guard let kind else{return rows}
  guard kind == .mcp else{return rows.filter{$0.kind==kind}}
  // Keep the original batch context, never unrelated waits.
  let batches=ActivityBatch.make(Array(rows.reversed()))
  var selected=[Entry]()
  for batch in batches where batch.rows.first?.kind == .mcp {
   let key=selected.count
   for var row in batch.children.isEmpty ? batch.rows:batch.children {
    row.batchKey=key
    selected.append(row)
   }
  }
  return selected.reversed()
 }
 // Only window the unfiltered timeline. Keep pinned and live records reachable.
 static func recent(_ rows:[Entry],limit:Int,pinned:String?)->[Entry] {
  guard rows.count>limit else{return rows}
  let boundary=rows[limit-1].trace.turn
  let last=rows.lastIndex{
   $0.running || $0.id==pinned || (pinned != nil && $0.relayID==pinned) ||
   ($0.trace.turn==boundary && ($0.childID != nil || $0.failed || $0.risk != nil))
  }
  return Array(rows.prefix(max(limit,(last ?? -1)+1)))
 }
 static func linear(_ rows:[Entry],pinned:String?)->[Entry] {
  let intervals=Set(rows.lazy.filter{$0.kind == .terminal || $0.kind == .mcp}.compactMap{$0.observedDuring})
  return rows.filter{row in
   !(row.isModelCall && intervals.contains(row.id) && row.id != pinned &&
     !row.failed && !row.running && row.risk==nil &&
     (row.cmd=="exec" || row.cmd=="exec · exec_command" || row.cmd.hasPrefix("exec · mcp__")))
  }
 }
}

extension Entry {
 var glance:String {
  if kind == .terminal,let line=output.suffix(1024).split(separator:"\n").last {
   return String(line.prefix(160))
  }
  if !trace.label.isEmpty {return trace.label}
  return running ? tr("等待结果…","Waiting for result…"):resultLabel
 }
 var actionTitle:String {
  switch kind {
  case .skill:
   guard let skill else{return cmd}
   let action=skill.injected ? tr("注入技能指令","Inject instructions"):skill.readIDs.isEmpty ? tr("指定技能","Request skill"):tr("读取技能指令","Read skill instructions")
   return action+" · "+skill.name
  case .mcp:
   let op=cmd.split(separator:".").last.map(String.init) ?? cmd
   switch op {
   case "fetch_workflow_run_jobs","list_jobs_for_workflow_run":return tr("查询工作流任务","Check workflow jobs")
   case "fetch_commit_workflow_runs","list_workflow_runs":return tr("查询工作流运行记录","List workflow runs")
   case "get_pull_request","fetch_pull_request":return tr("查看拉取请求","Inspect pull request")
   case "fetch_commit","get_commit":return tr("查看提交","View commit")
   case "get_issue","fetch_issue":return tr("查看议题","Inspect issue")
   default:return op.replacingOccurrences(of:"_",with:" ")
   }
  case .terminal:
   guard risk==nil,cmd.rangeOfCharacter(from:CharacterSet(charactersIn:";&|<>$\u{60}\n"))==nil else{return cmd}
   let words=cmd.split(whereSeparator:{$0.isWhitespace})
   let modifiers:Set<Substring>=["-h","--help","help","--version","--dry-run","--list-tests","list","--show-bin-path","--describe-type"]
   guard words.dropFirst().allSatisfy({!modifiers.contains($0)}) else{return cmd}
   let op=words.prefix(2).joined(separator:" ")
   switch op {
   case "swift test":return tr("运行 Swift 测试","Run Swift tests")
   case "swift build":return tr("构建 Swift 项目","Build Swift project")
   case "git status":return tr("检查工作区状态","Check working tree")
   case "git diff":return tr("查看代码差异","Inspect changes")
   case "git log":return tr("查看提交记录","Review commits")
   case "git fetch":return tr("获取远程更新","Fetch remote updates")
   case "npm test","pnpm test","yarn test","bash Tests/verify.sh":return tr("运行项目测试","Run project tests")
   default:break
   }
   if words.count==2,words[0]=="cat",!words[1].hasPrefix("-"){
    return tr("读取文件","Read file")+" · "+(String(words[1]) as NSString).lastPathComponent
   }
   if words.first=="ls" {return tr("列出目录内容","List directory")}
   if words.first=="pwd" {return tr("查看当前目录","Show working directory")}
   if words.first=="printf" || words.first=="echo" {return tr("打印终端输出","Print terminal output")}
   return cmd
  case .tool:
   if status=="host_missing" {return tr("执行组件缺失，命令未启动","Execution host missing · Tool did not start")}
   switch cmd {
   case "exec · exec_command":return tr("调用终端","Invoke terminal")
   case "exec · write_stdin":return tr("与终端进程交互","Interact with process")
   case "exec · apply_patch":return tr("应用文件补丁","Apply patch")
   case "wait","wait_agent":return tr("等待任务返回","Wait for result")
   case "spawn_agent":return tr("启动子任务","Start subagent")
   case "request_user_input_async":return tr("请求用户确认","Request user input")
   default:return cmd
   }
  case .agent:
   switch childEvent {
   case "started":return tr("启动子任务","Start subtask")
   case "completed":return tr("子任务已完成","Subtask completed")
   case "interacted":return tr("继续子任务","Continue subtask")
   default:return cmd
   }
  case .file:return cmd
  }
 }
 var mcpService:String {
  let source=detail?.source ?? ""
  if source=="codex_apps",let separator=cmd.firstIndex(of:"."),separator != cmd.startIndex {
   let app=String(cmd[..<separator])
   return app=="github" ? "GitHub":app
  }
  return source.isEmpty || source=="MCP" || source=="codex_apps" ? cmd:source
 }
 var actionSource:String {
  switch kind {
  case .terminal:
   let title=actionTitle
   if title != cmd,cmd.hasPrefix("swift test"),let line=output.suffix(2048).split(separator:"\n").last,
      line.range(of:#"^\d+ tests? passed$"#,options:.regularExpression) != nil {
    return kind.label+" · "+cmd+" · "+line
   }
   return kind.label+" · "+(title==cmd ? resultLabel:cmd)
  case .skill:return "Skill · "+(skill?.status ?? cmd)
  case .mcp:return mcpService+" · MCP"
  case .file:
   if let changes=try? JSONSerialization.jsonObject(with:Data(input.utf8)) as? Obj,let path=changes.keys.sorted().first {
    return kind.label+" · "+(path as NSString).lastPathComponent+(changes.count>1 ? " +\(changes.count-1)":"")
   }
   return kind.label
  case .agent:return kind.label+" · "+resultLabel
  case .tool:return kind.label+" · "+cmd
  }
 }
}

// Inputs are one turn's records, in display order. A later interaction reopens a child.
struct AgentGroup {
 var ids=[String]()
 var finished=0
 var failed=0
 init(_ rows:[Entry]) {
  var states=[String:String]()
  for row in rows {
   guard let child=row.childID else{continue}
   if states[child]==nil {ids.append(child)}
   states[child]=row.childEvent ?? "unknown"
  }
  finished=states.values.filter{$0=="completed"}.count
  failed=states.values.filter{["failed","stopped","aborted"].contains($0)}.count
 }
 var summary:String {
  let total=String(ids.count)
  let completed=String(finished)
  return tr("共 "+total+" 个 · 已完成 "+completed,total+" total · "+completed+" completed") +
   (failed>0 ? tr(" · 异常 "," · Failed ")+String(failed):"")
 }
}

// Newest first, already scoped to one turn by FlowSummary.
struct TurnVerification {
 enum Check:String,CaseIterable {
  case edit,test,build,commit
  var label:String {
   switch self {
   case .edit:return tr("文件修改","File edit")
   case .test:return tr("测试","Tests")
   case .build:return tr("独立构建","Build")
   case .commit:return tr("Git 提交","Git commit")
   }
  }
 }
 private var latest=[Check:Entry]()
 private(set) var history=[Entry]()
 private var previousFailure:Entry?
 var retryFailure:Entry? {test?.running==true ? previousFailure:nil}
 var recovered:Bool {test?.status=="0" && previousFailure != nil && !noTests}
 struct TestCase {
  enum State {case passed,failed,recovered,running}
  let id:String,name:String,state:State
 }
 var cases:[TestCase] {
  guard let test,!stale else{return []}
  let swift=test.cmd.contains("swift test")
  guard swift || test.cmd.contains(" -m unittest") else{return []}
  func recent(_ row:Entry)->[TestCase] {
   var result=[TestCase](),seen=Set<String>()
   for line in row.output.suffix(4096).split(whereSeparator:{$0.isNewline}).reversed() {
    let suite:String,name:String,state:TestCase.State
    if !swift {
     guard let m=line.wholeMatch(of:#/(\w+) \(([\w.]+)\) \.\.\. *(ok|FAIL|ERROR)?/#) else{continue}
     name=String(m.1);suite=String(m.2)
     state=m.3==nil ? .running:m.3=="ok" ? .passed:.failed
    }else if let m=line.wholeMatch(of:#/Test Case '-\[([\w.]+) (\w+)\]' (passed|failed|started)(?: \([\d.]+ seconds?\))?\.?/#) {
     suite=String(m.1);name=String(m.2)
     state=m.3=="passed" ? .passed:m.3=="failed" ? .failed:.running
    }else if let progress=Self.progress(line),let split=progress.path.lastIndex(of:"/") {
     suite=String(progress.path[..<split]);name=String(progress.path[progress.path.index(after:split)...]);state = .running
    }else{continue}
    let id=suite+"/"+name
    guard seen.insert(id).inserted else{continue}
    if state == .running && (!row.running || !result.isEmpty) {continue}
    result.append(TestCase(id:id,name:name,state:state))
    if result.count==3 {break}
   }
   return result
  }
  let current=recent(test)
  let failures=Set((previousFailure.map(recent) ?? []).filter{$0.state == .failed}.map(\.id))
  return current.reversed().map{item in
   item.state == .passed && failures.contains(item.id) ? TestCase(id:item.id,name:item.name,state:.recovered):item
  }
 }
 private static func progress(_ line:Substring)->(step:Int,total:Int,path:Substring)? {
  guard let m=line.wholeMatch(of:#/\[(\d+)/(\d+)\] Testing (.+)/#),
        let step=Int(m.1),let total=Int(m.2),step>0,step<=total else{return nil}
  return (step,total,m.3)
 }
 var testProgress:(step:Int,total:Int)? {
  guard let test,test.running,test.cmd.contains("swift test") else{return nil}
  for line in test.output.suffix(2048).split(whereSeparator:{$0.isNewline}).reversed() {
   if let value=Self.progress(line) {return (value.step,value.total)}
  }
  return nil
 }
 private var outdated=Set<Check>()
 subscript(_ check:Check)->Entry? {latest[check]}
 var edit:Entry? {self[.edit]}
 var test:Entry? {self[.test]}
 var build:Entry? {self[.build]}
 var commit:Entry? {self[.commit]}
 var stale:Bool {outdated.contains(.test)}
 func isPrior(_ check:Check)->Bool {outdated.contains(check)}
 static func count(_ row:Entry)->Int? {
  guard row.status=="0" else{return nil}
  for line in row.output.suffix(3000).split(separator:"\n").reversed() {
   let words=line.split(whereSeparator:{$0.isWhitespace})
   if line.hasPrefix("no tests ran") || line.hasPrefix("no tests collected") || line.hasPrefix("No tests found") {return 0}
   if words.count>=3,["Ran","Executed"].contains(words[0]),["test","tests"].contains(words[2]) {return Int(words[1])}
   if words.count==3,["test","tests"].contains(words[1]),words[2]=="passed" {return Int(words[0])}
  }
  return nil
 }
 var noTests:Bool {test.flatMap(Self.count)==0}
 var title:String? {
  if stale {return tr("最新改动待复测","Latest edit needs a retest")}
  if build?.failed==true {return tr("构建失败","Build failed")}
  if commit?.failed==true {return tr("提交失败","Commit failed")}
  guard let test else {
   if edit != nil {return tr("最新改动未见测试","No test observed after edit")}
   if build?.status=="0" {return tr("构建命令成功","Build succeeded")}
   if commit?.status=="0" {return tr("提交命令成功","Commit command succeeded")}
   return nil
  }
  if test.running {return tr("正在运行测试","Running tests")}
  if test.failed {return tr("测试失败","Tests failed")}
  if noTests {return tr("未运行测试用例","No tests ran")}
  if recovered {return tr("测试重试通过","Test retry passed")}
  return tr("测试命令成功","Test command succeeded")
 }
 static func classify(_ row:Entry)->Check? {
  if row.kind == .file {return !row.failed && !row.running ? .edit:nil}
  guard row.kind == .terminal,!row.cmd.hasPrefix("cat "),!row.cmd.hasPrefix("git status"),row.running || Int(row.status) != nil,
        row.cmd.utf8.count<16000,!row.cmd.contains("[redacted]") else{return nil}
  var raw=row.cmd[...]
  if raw.hasPrefix("env ") {raw=raw.dropFirst(4)}
  // Only strip plain assignments. Never expand shell expressions.
  while let space=raw.firstIndex(of:" "),raw[..<space].contains("="),
        raw[..<space].wholeMatch(of:#/[A-Za-z_]\w*=(?:[\w./:+-]|\$PATH|\$\{PATH\})*/#) != nil {
   raw=raw[space...].drop(while:{$0==" "})
  }
  if raw.contains(" -c "),let wrapped=raw.wholeMatch(of:#/(?:/bin/)?(?:sh|bash|zsh) -c '([^']+)'/#) {
   raw=wrapped.1
  }
  guard raw.rangeOfCharacter(from:CharacterSet(charactersIn:";&|<>$\u{60}\n\\#"))==nil else{return nil}
  var args=raw.split(whereSeparator:{$0.isWhitespace})
  guard let first=args.first else{return nil}
  if first.hasPrefix("/") {args[0]=first.split(separator:"/").last ?? first}
  guard let exe=args.first,["swift","npm","pnpm","yarn","bash","python","python3","pytest","go","cargo","git"].contains(exe),
        !args.dropFirst().contains(where:{["-h","--help","help","--version","--dry-run","--list-tests","--list","--show-bin-path","--collect-only","--co","--no-run","list","--describe-type"].contains($0)}) else{return nil}
  switch args.prefix(2).joined(separator:" ") {
  case "swift test","npm test","pnpm test","yarn test","bash Tests/verify.sh","cargo test","go test":return .test
  case "swift build","cargo build","go build","yarn build","pnpm build":return .build
  case "npm run" where args.dropFirst(2).first=="build":return .build
  case "git commit":return .commit
  default:break
  }
  if exe=="pytest" {return .test}
  if exe=="python" || exe=="python3" {
   var rest=args.dropFirst()
   if rest.first=="-B" {rest=rest.dropFirst()}
   if rest.first=="-m",let module=rest.dropFirst().first,module=="unittest" || module=="pytest" {return .test}
  }
  return nil
 }
 init(_ rows:[Entry]){
  for row in rows.reversed() {
   guard let check=Self.classify(row) else{continue}
   if check == .edit {outdated.formUnion(latest.keys)}
   if let saved=edit?.finishedAt,let start=row.started,check != .edit,start<saved {
    outdated.insert(check)
   }else{outdated.remove(check)}
   latest[check]=row
   history.append(row)
  }
  if let test,!test.cwd.isEmpty,
     let prior=history.last(where:{$0.id != test.id && $0.kind == .terminal && $0.cmd==test.cmd && $0.cwd==test.cwd}),prior.failed {
   previousFailure=prior
  }
 }
}

// Project only the newest turn. A pinned inspector never freezes the overview.
struct FlowSummary {
 struct Notice {
  let row:Entry
  let title:String
  var count=1
  var missingLine=false
  var informational=false
 }
 struct Resource:Identifiable {
  let id:String,name:String,row:Entry
  var count=1
  var operation:String {
   let action=["fetch_workflow_run_jobs","list_jobs_for_workflow_run","fetch_commit_workflow_runs","list_workflow_runs"].contains(String(row.cmd.split(separator:".").last ?? "")) ? tr("查询 CI","Check CI"):row.actionTitle
   return action+(count>1 ? " ×\(count)":"")
  }
 }
 // Elapsed ticks alone are not evidence of new output.
 struct OutputWatch:Equatable {
  let turn:String,id:String,started:Double?,output:String
 }
 var watch:OutputWatch? {
  guard !ended,let row=current,row.kind == .terminal,row.status=="LIVE" else{return nil}
  return OutputWatch(turn:row.trace.turn,id:row.id,started:row.started,output:row.output)
 }
 var hasOverview:Bool {
  !skills.isEmpty || !agents.isEmpty || !servers.isEmpty || !verification.cases.isEmpty
 }
 let recentSteps:[Entry]
 let verification:TurnVerification
 let current:Entry?
 let total:Int
 let notice:Notice?
 let phase:TurnProgress.Phase
 let skills:[Entry]
 var agents=[Resource](),servers=[Resource]()
 var commands=0,changes=0,completed=0
 private(set) var failures=[Entry]()
 var failed:Int {failures.count}
 let context:String
 var testResult:String?
 let lastResult:String
 let lastShell:Entry?
 var target:Entry? {ended ? failures.first ?? lastShell ?? current:current}
 var ended:Bool {phase == .completed || phase == .aborted || phase == .failed}
 init(_ records:[Entry],progress:TurnProgress=TurnProgress(),showNotice:Bool=true) {
  let unassigned=records.first?.running==true && records.first?.trace.turn.isEmpty==true
  let trace=unassigned ? Trace():progress.trace
  let turn=trace.turn.isEmpty ? records.first?.trace.turn ?? "":trace.turn
  let rows:[Entry]
  if turn.isEmpty {rows=Array(records.prefix(1))}
  else if records.indices.allSatisfy({records[$0].trace.turn==turn}) {rows=records}
  else {rows=records.indices.compactMap{records[$0].trace.turn==turn ? records[$0]:nil}}
  recentSteps=Array(rows.lazy.filter{$0.kind == .terminal || $0.kind == .file}.prefix(3).reversed())
  verification=TurnVerification(rows)
  phase=unassigned ? .unknown:progress.phase
  context=trace.label
  lastShell=rows.first{$0.kind == .terminal && !$0.running}
  if phase == .completed,!verification.stale,verification.build?.failed != true,verification.commit?.failed != true,
     let test=verification.test,let n=TurnVerification.count(test),n>0,
     !rows.prefix(while:{$0.id != test.id}).contains(where:{$0.failed}) {
   testResult=tr("\(n) 项测试通过",n==1 ? "1 test passed":"\(n) tests passed")
  }
  if let shell=lastShell {
   let line=shell.output.suffix(1024).split(separator:"\n").last.map{String($0.prefix(150))} ?? ""
   let text=line.isEmpty || testResult != nil ? shell.cmd:line
   lastResult=tr("最后命令","Last command")+" · "+shell.resultLabel+" · "+text
  }else{lastResult=trace.title}
  total=turn.isEmpty ? 0:rows.count
  var running:Entry?,wrapper:Entry?,skillRows=[Entry]()
  var seen=Set<String>(),indexes=[String:Int]()
  for row in rows {
   if running==nil,row.running {
    if !row.isModelCall {running=row}
    else if wrapper==nil {wrapper=row}
   }
   if row.skill != nil {skillRows.append(row)}
   if row.failed {failures.append(row)}
   switch row.kind {
   case .terminal:commands+=1
   case .file:changes+=1
   case .agent:
    guard let id=row.childID,seen.insert(id).inserted else{continue}
    agents.append(Resource(id:id,name:row.childName ?? String(id.suffix(6)),row:row))
    if row.childEvent=="completed" {completed+=1}
    if ["failed","aborted","stopped"].contains(row.childEvent ?? "") && !row.failed {failures.append(row)}
   case .mcp:
    let name=row.mcpService,key=name+"\u{0}"+row.cmd
    if let index=indexes[key] {servers[index].count+=1}
    else {indexes[key]=servers.count;servers.append(Resource(id:key,name:name,row:row))}
   default:break
   }
  }
  current=running ?? wrapper ?? rows.first
  skills=skillRows.sorted{$0.skill?.requested==true && $1.skill?.requested != true}
  notice=showNotice ? Self.attention(rows,active:phase == .active,hasFailedCommand:failures.contains{$0.kind == .terminal}):nil
 }
 private static func attention(_ rows:[Entry],active:Bool,hasFailedCommand:Bool)->Notice? {
  if let row=rows.first(where:{$0.running && $0.risk != nil}) ?? rows.first,let risk=row.risk {return Notice(row:row,title:risk.summary)}
  if let call=rows.first(where:{$0.isModelCall && $0.cmd.hasPrefix("exec")}),call.status=="host_missing" {
   return Notice(row:call,title:tr("检查 Codex 后台服务，查看启动错误","Check the Codex service · View startup error"))
  }
  var unchanged:Notice?
  if let latest=rows.first,latest.kind == .mcp,!latest.running,latest.failed || active {
   var count=1
   var wrapper=latest.observedDuring
   for prior in rows.dropFirst() {
    // A separate exec wrapper may be recorded before each MCP result.
    if prior.isModelCall,prior.id==wrapper,prior.trace.step==latest.trace.step {
     wrapper=nil
     continue
    }
    if prior.kind == .tool && prior.cmd=="wait" && prior.trace.step==latest.trace.step {continue}
    guard !prior.running,prior.failed==latest.failed,ActivityBatch.sameQuery(latest,prior),
          latest.failed || (latest.resultKey != nil && prior.resultKey==latest.resultKey && prior.output==latest.output) else{break}
    wrapper=prior.observedDuring
    count+=1
   }
   if latest.failed && count>=2 {
    return Notice(row:latest,title:tr("同一 MCP 调用连续失败 \(count) 次","MCP call failed \(count) times in a row"),count:count)
   }
   let output=latest.output
   if !latest.failed,count>=5,!output.isEmpty,output != tr("未提供","Not provided"),
      output != "[redacted]",!output.contains("[binary omitted]"),!output.contains("…") {
    unchanged=Notice(row:latest,title:tr("MCP 连续 \(count) 次返回相同内容","Same MCP result \(count) times"),count:count,informational:true)
   }
  }
  guard hasFailedCommand else{return unchanged}
  var attempts=[String:[String:(id:String,count:Int)]]()
  var calls=[String:Entry]()
  for row in rows.reversed() {
   if row.isModelCall {calls[row.id]=row;continue}
   guard row.kind == .terminal,!row.running else{continue}
   guard Int(row.status) != nil,!row.cmd.isEmpty,!row.cmd.contains("[redacted]"),row.cmd.utf8.count<16000 else{continue}
   let count = !row.failed ? 0:(attempts[row.cwd]?[row.cmd]?.count ?? 0)+1
   attempts[row.cwd,default:[:]][row.cmd]=(row.id,count)
  }
  for row in rows where row.kind == .terminal {
   guard let a=attempts[row.cwd]?[row.cmd],a.id==row.id,a.count>0 else{continue}
   var missing=false
   if let id=row.observedDuring,let call=calls[id],
      call.status=="recorded",!call.shortened,call.omittedParts==0,
      let line=row.output.suffix(2048).split(separator:"\n").last(where:{$0.hasPrefix("error: ")}),
      !call.output.contains(line) {
    missing=true
   }
   if a.count>1 || missing {
    let title=a.count>1 ? tr("同一命令失败了 \(a.count) 次","Same command failed \(a.count) times"):row.actionTitle
    return Notice(row:row,title:title,count:a.count,missingLine:missing)
   }
  }
  return unchanged
 }
}
