import Foundation
@main struct ActivityTests {
 static func main() throws {
  func attempt(_ id:String,_ status:String,_ turn:String="latest",_ cmd:String="swift test")->Entry {
   Entry(id:id,time:"",cmd:cmd,output:"",cwd:"/demo",status:status,elapsed:"",trace:Trace(turn:turn))
  }
  let absent=attempt("none","1","latest","grep -n 'old' README.md")
  let error=attempt("invalid","2","latest","grep '[' README.md")
  precondition(!absent.failed && absent.status=="1" && absent.resultLabel.contains("exit 1"))
  let searches=FlowSummary([absent,error,attempt("again","1","latest",absent.cmd)])
  precondition(searches.failures.map(\.id)==["invalid"] && searches.notice==nil)
  let script="""
  cat >guide <<'DOC'
  echo x && exit 1
  DOC
  head guide; git diff --stat; grep -n 'old|v1' README*
  """
  for cmd in [script,"/usr/bin/grep -Eq 'a|b' file","git grep pattern","rg -n old","printf 'ok' | grep nope","grep 'x; echo y' file"] {
   let row=attempt("search","1","latest",cmd)
   precondition(row.noMatch && !row.failed && row.resultLabel==tr("exit 1 · 未匹配","exit 1 · No match"))
   precondition(!attempt("ok","0","latest",cmd).noMatch)
   precondition(attempt("bad","2","latest",cmd).failed)
  }
  for cmd in ["false","grep a | false","false && grep x file","false || grep x file","echo 'grep x'","! grep x file","grep a <missing","grep a >out","exit 1; grep a","set -e; false; grep x","cat <<EOF\ngrep x\nEOF","./grep x","grep x; false","rg --help && false","grep a && grep b","/bin/other/grep x","grep x # ignored\nfalse"] {
   precondition(attempt("bad","1","latest",cmd).failed,cmd)
  }
  let reset=FlowSummary([attempt("third","2","latest",absent.cmd),absent,attempt("first","2","latest",absent.cmd)])
  precondition(reset.failed==2 && reset.notice==nil)
  var retest=attempt("retest","LIVE")
  retest.output="[8/12] Testing Orbit.CacheTests/testWindow"
  let running=TurnVerification([retest,attempt("first","1")])
  precondition(running.retryFailure?.id=="first" && running.testProgress?.step==8 && running.testProgress?.total==12)
  precondition(TurnVerification([retest,attempt("other","1","latest","npm test")]).retryFailure==nil)
  for output in ["[8/12] Compiling Swift","[20/12] Testing Case","[0/0] Testing Case","Tests are running"] {
   retest.output=output
   precondition(TurnVerification([retest]).testProgress==nil)
  }
  retest.status="0";retest.output="12 tests passed"
  let passed=TurnVerification([retest,attempt("first","1")])
  precondition(passed.testProgress==nil && passed.retryFailure==nil && passed.recovered)
  let reads=(1...4).map{attempt("read\($0)","0","latest","cat Sources/File\($0).swift")}
  let readBatch=ActivityBatch.make(reads,compact:true)
  precondition(readBatch.count==1 && readBatch[0].children.map(\.id)==reads.map(\.id))
  precondition(ActivityBatch.make(reads).count==4)
  let status=(0..<3).map{attempt("status\($0)","0","latest","git status -sb")}
  var split=reads[0];split.trace.step="next"
  var moved=reads[1];moved.cwd="/other"
  for gap in [split,moved,attempt("bad","1","latest","cat failed"),attempt("live","LIVE","latest","cat live"),attempt("compound","0","latest","cat x; echo y"),attempt("skill","0","latest","cat docs/SKILL.md"),attempt("other","0","another","cat x")] {
   let parts=ActivityBatch.make(reads+[gap]+reads,compact:true)
   precondition(parts.map{$0.rows.count}==[4,1,4])
  }
  precondition(ActivityBatch.make(status+reads,compact:true).map{$0.rows.count}==[3,4])
  precondition(ActivityBatch.make([status[0],attempt("v","0","latest","git status --short")],compact:true).count==2)
  let long=(0..<3200).map{attempt("r\($0)","0","latest","cat file\($0)")}
  precondition(ActivityPresentation.recent(long,limit:240,pinned:nil).count==240)
  precondition(ActivityPresentation.recent(long,limit:240,pinned:"r3100").last?.id=="r3100")
  precondition(TraceTurn.make(long,query:"file3199").first?.groups.first?.entries.first?.id=="r3199")
  var exceptions=long
  exceptions[300].status="LIVE";exceptions[301].status="1";exceptions[302].childID="worker"
  precondition(ActivityPresentation.recent(exceptions,limit:240,pinned:nil).count==303)
  precondition(ActivityPresentation.recent(long,limit:480,pinned:nil).count==480)
  let failedTwice=[attempt("b","1"),attempt("a","1")]
  let ended=TurnProgress(trace:Trace(turn:"latest"),phase:.completed)
  let edit=Entry(id:"edit",time:"",cmd:"",output:"",cwd:"",status:"completed",elapsed:"",trace:ended.trace,detail:ActivityDetail(kind:.file,name:"patch",input:"{}",output:"",source:"Codex"))
  let pass=attempt("pass","0")
  let stale=FlowSummary([edit,pass]+failedTwice,progress:ended)
  precondition(stale.verification.stale && stale.verification.test?.id=="pass")
  let unit="python3 -B -m unittest discover -s demo"
  let retry=attempt("retry","0","latest",unit)
  let failure=attempt("failure","1","latest",unit)
  let built=attempt("build","0","latest","swift build")
  let commit=attempt("commit","0","latest","git commit -m update")
  let verified=FlowSummary([commit,built,retry,edit,failure],progress:ended).verification
  precondition(!verified.stale && verified.recovered && verified.test?.id=="retry")
  precondition(verified.build?.id=="build" && verified.commit?.id=="commit")
  precondition(verified.history.map(\.id)==["failure","edit","retry","build","commit"])
  precondition(!FlowSummary([retry,edit,failedTwice[0]]).verification.recovered)
  var elsewhere=failure;elsewhere.cwd="/elsewhere"
  precondition(!FlowSummary([retry,elsewhere]).verification.recovered)
  for cmd in ["swift test --help","swift test; true","swift test --list-tests","git commit --dry-run","echo swift test","pytest --collect-only"] {
   precondition(FlowSummary([attempt("ignore","0","latest",cmd)]).verification.history.isEmpty)
  }
  precondition(stale.verification.title==tr("最新改动待复测","Latest edit needs a retest"))
  precondition(verified.title==tr("测试重试通过","Test retry passed"))
  precondition(FlowSummary([edit]).verification.title==tr("最新改动未见测试","No test observed after edit"))
  precondition(FlowSummary([attempt("other","0","latest","git status")]).verification.title==nil)
  var zero=pass;zero.output="Ran 0 tests in 0.000s\nOK"
  precondition(FlowSummary([zero]).verification.title==tr("未运行测试用例","No tests ran"))
  var earlyCheck=pass;earlyCheck.started=10
  var saved=edit;saved.finishedAt=11
  precondition(FlowSummary([earlyCheck,saved]).verification.stale,"A running test predates the edit")
  var counted=pass;counted.output="Ran 24 tests in 0.01s\n\nOK"
  precondition(TurnVerification.count(counted)==24 && TurnVerification.count(zero)==0)
  let result=FlowSummary([attempt("last","0","latest","echo 0.9.0")]+failedTwice,progress:ended)
  precondition(result.failed==2 && result.target?.id=="b","Summary opened "+(result.target?.id ?? "none"))
  precondition(result.failures.map{$0.id}==["b","a"])
  precondition(FlowSummary([attempt("ok","0"),attempt("other","1","other")],progress:ended).target?.id=="ok")
  var child=attempt("child","recorded");child.childID="test";child.childEvent="failed"
  precondition(FlowSummary([child],progress:ended).target?.id=="child")
  let checking=FlowSummary([attempt("inspect","LIVE","latest","cat Tests.swift")]+failedTwice)
  precondition(checking.current?.id=="inspect" && checking.notice?.row.id=="b" && checking.notice?.count==2)
  precondition(FlowSummary([attempt("c","0")]+failedTwice).notice==nil)
  precondition(FlowSummary([attempt("c","0","next")]+failedTwice).notice==nil)
  let risky=attempt("risk","LIVE","latest","git push --force")
  precondition(FlowSummary([attempt("later","0"),risky]).notice?.row.id=="risk")
  var otherDirectory=failedTwice[0]
  otherDirectory.cwd="/other"
  precondition(FlowSummary([otherDirectory,failedTwice[1]]).notice==nil)
  let teamLog=Log()
  let a="00000000-0000-0000-0000-000000000001", b="00000000-0000-0000-0000-000000000002"
  for (index,pair) in [(a,"started"),(b,"started"),(a,"completed"),(b,"interacted")].enumerated() {
   let event:Obj=["type":"SubAgentActivity","kind":pair.1,"agent_thread_id":pair.0,"id":"agent-\(index)"]
   teamLog.ingest(try JSONSerialization.data(withJSONObject:["type":"event_msg","payload":["type":"item_completed","turn_id":"one","item":event]]))
  }
  let team=AgentGroup(teamLog.entries)
  precondition(team.ids==[a,b] && team.finished==1 && teamLog.entries.count==4)
  let skills=Log()
  func ingest(_ payload:Obj,_ type:String="response_item") throws {
   skills.ingest(try JSONSerialization.data(withJSONObject:["type":type,"payload":payload]))
  }
  try ingest(["type":"task_started","turn_id":"one"],"event_msg")
  try ingest(["type":"function_call_output","name":"send_message_to_thread","output":"<codex_delegation>\n<input>$tdd 请说明第一步 PRIVATE_FIXTURE</input>\n</codex_delegation>"])
  guard skills.entries.count==1, skills.entries.first?.kind == .skill,skills.entries.first?.cmd=="tdd" else {
   throw NSError(domain:"A delegated skill request must be visible before any command runs",code:1)
  }
  let block="<skill>\n<name>tdd</name>\n<path>/home/demo/.agents/skills/tdd/SKILL.md</path>\nFirst step. token=PRIVATE_FIXTURE\n</skill>"
  try ingest(["type":"message","role":"assistant","content":[["type":"output_text","text":block]]])
  precondition(skills.entries.first?.skill?.injected==false)
  try ingest(["type":"message","role":"user","content":[["type":"input_text","text":block]]])
  guard skills.entries.count==1,let skill=skills.entries.first?.skill,skill.injected,skill.requested,
        skill.origin==tr("用户级","User"),skill.instructions.contains("First step"),!skill.instructions.contains("_FIXTURE") else {
   throw NSError(domain:"Missing injection or duplicate evidence",code:2)
  }
  try ingest(["type":"task_started","turn_id":"next"],"event_msg")
  try ingest(["type":"message","role":"developer","content":[["type":"input_text","text":"<skills_instructions>\n### Available skills\n- tdd: (file: demo/SKILL.md)\n- other: (file: other/SKILL.md)"]]])
  precondition(skills.entries.count==1)
  try ingest(["type":"item_completed","turn_id":"next","item":["type":"UserMessage","message":"$tdd $tdd $HOME"]],"event_msg")
  precondition(skills.entries.count==2 && skills.entries.last?.skill?.available==["other","tdd"])
  precondition(skills.entries.last?.skill?.injected==false && skills.entries.last?.skill?.returned==false)
  try ingest(["type":"item_completed","turn_id":"next","item":["type":"UserMessage","message":"echo $path $file $tdd"]],"event_msg")
  precondition(skills.entries.count==2,"Shell variables are not skills")
  precondition(SkillEvidence.mentions("echo $path $file").isEmpty)
  precondition(SkillEvidence.mentions("$tdd 请运行测试")==["tdd"])
  precondition(SkillEvidence.mentions("$tdd $review")==["tdd","review"])
  precondition(SkillEvidence.mentions("请用 $tdd")==["tdd"])
  precondition(SkillEvidence.mentions("$path").isEmpty)
  precondition(SkillEvidence.mentions("请用 $tdd 查看变量 $file")==["tdd"])
  var baseline=[String]()
  for path in ["build/local.fixture","build/ssh.fixture"] {
   let replay=Log()
   replay.read(URL(fileURLWithPath:path))
   let rows=Array(replay.entries.reversed())
   let end=FlowSummary(rows,progress:replay.progress)
   var unassigned=risky;unassigned.trace=Trace()
   let standalone=FlowSummary([unassigned]+rows,progress:replay.progress)
   precondition(!standalone.ended && standalone.skills.isEmpty && standalone.notice?.row.id=="risk")
   precondition(end.phase == .completed && end.commands==2 && end.failed==0)
   precondition(end.testResult==tr("12 项测试通过","12 tests passed"))
   precondition(end.skills.map{$0.cmd}==["test"] && end.servers.first?.name=="GitHub" && end.servers.first?.count==7)
   precondition(end.agents.first?.name=="Atlas" && end.agents.count==1)
   try replay.ingest(JSONSerialization.data(withJSONObject:["type":"event_msg","payload":["type":"task_started","turn_id":"fresh"]]))
   let fresh=FlowSummary(rows,progress:replay.progress)
   precondition(fresh.phase == .active && fresh.total==0 && fresh.skills.isEmpty)
   for (event,phase) in [("turn_aborted",TurnProgress.Phase.aborted),("turn_failed",.failed)] {
    try replay.ingest(JSONSerialization.data(withJSONObject:["type":"event_msg","payload":["type":event,"turn_id":"fresh"]]))
    precondition(replay.progress.phase==phase)
   }
   let jobs=rows.filter{$0.kind == .mcp}
   var second=jobs[0],first=jobs[1]
   first.status="failed";second.status="failed"
   let repeated=FlowSummary([second,first])
   precondition(repeated.notice?.row.id==second.id && repeated.notice?.count==2,"Missing repeated MCP failure")
   precondition(FlowSummary([jobs[2],second,first]).notice==nil)
   first.batchKey=nil
   precondition(FlowSummary([second,first]).notice==nil)
   let linear=ActivityPresentation.linear(rows,pinned:nil)
   precondition(linear.first?.actionTitle==tr("运行 Swift 测试","Run Swift tests"))
   precondition(!linear.contains{$0.id=="tool/outer"} && linear.contains{$0.id=="shell"})
   precondition(ActivityPresentation.linear(rows,pinned:"tool/outer").contains{$0.id=="tool/outer"})
   var shell=rows[0]
   shell.status="LIVE";shell.elapsed="2s"
   let live=[shell]+Array(rows.dropFirst())
   precondition(ActivityPresentation.linear(live,pinned:nil).first?.running==true)
   let running=FlowSummary(live)
   guard let watch=running.watch else {preconditionFailure("Live terminal not observed")}
   shell.elapsed="5m"
   precondition(FlowSummary([shell]).watch==watch)
   shell.output+="new output"
   precondition(FlowSummary([shell]).watch != watch)
   precondition(FlowSummary(rows).watch==nil && FlowSummary(live,progress:TurnProgress(trace:shell.trace,phase:.completed)).watch==nil)
   shell=live[0]
   var focus=CommandFocus()
   focus.pinned="docs"
   precondition(focus.current(live)?.id=="docs")
   precondition(focus.current(ActivityPresentation.linear(live,pinned:focus.pinned))?.id=="docs")
   focus.resume()
   precondition(focus.current(live)?.id=="shell")
   var outer=rows[1]
   var error=rows[0]
   outer.omittedParts=0
   error.status="1";error.output="error: demo check failed"
   precondition(FlowSummary([error,outer]).notice?.row.id==error.id)
   var earlier=error
   earlier.id="prior";earlier.observedDuring=nil
   let combined=FlowSummary([error,outer,earlier]).notice
   precondition(combined?.count==2 && combined?.missingLine==true && combined?.row.id==error.id)
   outer.shortened=true
   precondition(FlowSummary([error,outer]).notice==nil)
   outer.shortened=false
   outer.status="interrupted"
   precondition(ActivityPresentation.linear([shell,outer],pinned:nil).count==2)
   let compound=Entry(id:"example",time:"",cmd:"git status && echo next",output:"",cwd:"",status:"0",elapsed:"")
   precondition(compound.actionTitle==compound.cmd)
   var middle=rows[1]
   middle.trace.step="alternate"
   let interleaved=[rows[0],middle,rows[2]]
   let chronological=TraceTurn.make(interleaved,query:"",groupSteps:false)
   precondition(chronological.first?.groups.first?.entries.map(\.id)==interleaved.reversed().map(\.id))
   precondition(shell.actionSource.contains("12 tests passed"))
   let help=Entry(id:"help",time:"",cmd:"swift test --help",output:"",cwd:"",status:"0",elapsed:"")
   precondition(help.actionTitle==help.cmd)
   precondition(TraceTurn.make(rows,query:shell.actionTitle).count==1)
   let filtered=ActivityPresentation.ofKind(.mcp,in:rows)
   let separated=[filtered[0],shell,filtered[1]]
   precondition(ActivityBatch.make(Array(ActivityPresentation.ofKind(.mcp,in:separated).reversed())).count==2)
   precondition(filtered.count==8 && filtered.contains{$0.cmd=="wait"})
   precondition(ActivityBatch.make(Array(filtered.reversed())).first?.rows.count==7)
   let turns=TraceTurn.make(rows,query:"")
   precondition(turns.count==1 && turns[0].groups.count==1 && turns[0].groups[0].label=="CI")
   let batches=ActivityBatch.make(turns[0].groups[0].entries)
   let visible=turns.flatMap{$0.groups}.flatMap{$0.entries}
   guard let evidence=visible.first?.skill,evidence.requested,evidence.delegated,evidence.injected,evidence.readIDs==["docs"],evidence.returned,visible.last?.id=="shell",
         let repeated=batches.first(where:{$0.rows.count==7}),
         repeated.children.first?.id=="job-0",repeated.children.last?.id=="job-6",
         repeated.id==ActivityBatch.make(Array(repeated.rows.dropLast())).first?.id else {
    throw NSError(domain:"Timeline must read oldest to newest and keep the batch open on append",code:1)
   }
   precondition(batches.contains{$0.rows.count==7 && $0.children.count==8})
   precondition(rows.prefix(2).map(\.kind)==[.terminal,.tool] && rows[1].output=="12 tests passed")
   guard rows[0].output.contains("Compiling"),!rows[1].output.contains("Compiling"),rows[0].observedDuring==rows[1].id,
         rows[1].omittedParts==1 else {throw NSError(domain:"Missing execution / model return distinction",code:3)}
   precondition(Set(rows.map(\.kind))==Set(ActivityKind.allCases))
   let rendered=rows.map{[$0.id,$0.kind.rawValue,$0.cmd,$0.input,$0.output].joined(separator:"|")}
   precondition(!rendered.joined().contains("_FIXTURE"))
   if baseline.isEmpty {baseline=rendered} else {precondition(baseline==rendered)}
  }
  let log=Log()
  func add(_ type:String,_ id:String,_ fields:Obj,_ turn:String="t") throws {
   var item=fields;item["id"]=id;item["type"]=type
   let msg:Obj=["type":"event_msg","timestamp":"2026-06-01T08:15:00.000Z","payload":["type":"item_completed","item":item,"turn_id":turn]]
   log.ingest(try JSONSerialization.data(withJSONObject:msg))
  }
  try add("UserMessage","u",["message":"Test workflow"])
  try add("AgentMessage","a",["phase":"commentary","message":"Check results"])
  let args:Obj=["run_id":3,"auth":["access_token":"HIDDEN"],"headers":["X":"HIDDEN"]]
  for n in 1...7 {
   try add("McpToolCall","job\(n)",["tool":"github.fetch_workflow_run_jobs","server":"GitHub","arguments":args,"duration":["secs":1],"result":["isError":false,"structuredContent":["status":n==7 ? "completed":"queued","password":"HIDDEN"]]])
  }
  let jobs=log.entries
  precondition(jobs.count==7 && Set(jobs.map(\.id)).count==7)
  precondition(jobs.allSatisfy{$0.trace.step=="a" && $0.trace.turn=="t" && !$0.failed && !$0.input.contains("HIDDEN") && !$0.output.contains("HIDDEN")})
  precondition(TraceTurn.make(jobs,query:"run_id").count==1)
  precondition(TraceTurn.make(jobs,query:"HIDDEN").isEmpty)
  precondition(ActivityBatch.make(jobs).map{$0.rows.count}==[7])
  func response(_ payload:Obj) throws {
   log.ingest(try JSONSerialization.data(withJSONObject:["type":"response_item","payload":payload]))
  }
  try response(["type":"custom_tool_call","name":"exec","call_id":"A","input":"tools.exec_command({token:'HIDDEN'})"])
  try response(["type":"function_call","name":"wait","call_id":"B","arguments":"{}"])
  try add("CommandExecution","concurrent",["command":["echo","test"],"exit_code":0])
  precondition(log.entries.last!.observedDuring==nil)
  log.entries.removeLast()
  try response(["type":"custom_tool_call_output","call_id":"A","output":"done"])
  try response(["type":"function_call_output","call_id":"B","output":"ok"])
  let calls=Array(log.entries.suffix(2))
  precondition(calls.map(\.output)==["done","ok"] && !calls[0].input.contains("HIDDEN"))
  precondition(calls[0].cmd=="exec · exec_command" && calls[1].cmd=="wait")
  var waiting=calls[1];waiting.status="interrupted"
  precondition(ActivityBatch.make([jobs[0],waiting,jobs[1]],compact:true).count==3)
  let mixed=ActivityBatch.make(Array(jobs.prefix(3))+[calls[1]]+Array(jobs.dropFirst(3)))
  precondition(mixed.count==1 && mixed[0].rows.count==7 && mixed[0].children[3].cmd=="wait")
  try response(["type":"function_call_output","call_id":"unknown","output":"HIDDEN"])
  precondition(log.entries.count==9)
  log.entries=jobs
  try add("McpToolCall","job8",["tool":"github.fetch_workflow_run_jobs","server":"GitHub","arguments":["run_id":42],"result":["isError":true,"content":"failed"]])
  precondition(log.entries.last!.failed)
  precondition(ActivityBatch.make(log.entries).count==2)
  let polling=TurnProgress(trace:log.current,phase:.active)
  let priorJobs=log.entries
  for n in 1...5 {
   try response(["type":"custom_tool_call","name":"exec","call_id":"poll-wrapper-\(n)","input":"tools.mcp__github__get_issue({number:42})"])
   try add("McpToolCall","poll-\(n)",["tool":"github.get_issue","server":"GitHub","arguments":["number":42],"result":["structuredContent":["state":"open","token":"HIDDEN"]]])
   try response(["type":"custom_tool_call_output","call_id":"poll-wrapper-\(n)","output":"ok"])
   let notice=FlowSummary(Array(log.entries.reversed()),progress:polling).notice
   if n<5 {precondition(notice==nil)}
   else {precondition(notice?.count==5 && notice?.row.id=="poll-5","Missing unchanged MCP results")}
  }
  var wrapped=Array(log.entries.reversed())
  precondition(!wrapped[0].output.contains("HIDDEN"))
  try add("McpToolCall","masked-change",["tool":"github.get_issue","server":"GitHub","arguments":["number":42],"result":["structuredContent":["state":"open","token":"DIFFERENT"]]])
  precondition(FlowSummary(Array(log.entries.reversed()),progress:polling).notice==nil)
  let projected=ActivityPresentation.linear(Array(wrapped.prefix(10)),pinned:nil)
  precondition(ActivityBatch.make(Array(projected.reversed()),compact:true).first?.rows.count==5,"Wrapped MCP calls should fold in Timeline")
  precondition(ActivityPresentation.linear(wrapped,pinned:wrapped[1].id).contains{$0.id==wrapped[1].id})
  wrapped[0].status="failed";wrapped[2].status="failed"
  precondition(FlowSummary(wrapped,progress:polling).notice?.count==2)
  wrapped[0].observedDuring=nil
  precondition(FlowSummary(wrapped,progress:polling).notice==nil)
  try add("McpToolCall","changed",["tool":"github.get_issue","server":"GitHub","arguments":["number":42],"result":["structuredContent":["state":"closed"]]])
  precondition(FlowSummary(Array(log.entries.reversed()),progress:polling).notice==nil)
  for n in 1...5 {
   try add("McpToolCall","progress-\(n)",["tool":"demo.check","server":"demo","arguments":["item":1],"result":["structuredContent":["phase":"running"],"content":"step \(n)"]])
  }
  precondition(FlowSummary(Array(log.entries.reversed()),progress:polling).notice==nil,"Changing text hidden by stable structured content")
  log.entries=priorJobs
  try add("McpToolCall","write",["tool":"github.update_ref","arguments":["force":true]])
  precondition(log.entries.last?.risk?.level == .high)
  try add("CommandExecution","bad",["command":["cat","skills/test/SKILL.md"],"exit_code":1])
  precondition(log.entries.last?.kind == .terminal)
  try add("CommandExecution","read",["command":["cat","skills/test/SKILL.md"],"exit_code":0,"aggregated_output":"---\nname: test\n---\nExample"])
  precondition(log.entries.last?.kind == .skill)
  try add("CommandExecution","echo",["command":["echo","SKILL.md"],"exit_code":0])
  precondition(log.entries.last?.kind == .terminal)
  let n=log.entries.count
  try add("Reasoning","private",["text":"HIDDEN"])
  try add("AgentMessage","private2",["phase":"final_answer","message":"HIDDEN"])
  precondition(log.entries.count==n)
  try add("Extension","web",["kind":"web.search","query":"example","results":["url":"https://example.org/path?key=HIDDEN"]])
  precondition(log.entries.last?.kind == .tool && !log.entries.last!.output.contains("HIDDEN"))
  try add("SubAgentActivity","child",["kind":"started","agent_thread_id":"demo"])
  try add("FileChange","patch",["changes":["test":"one"]])
  precondition(log.entries.suffix(2).map(\.kind)==[.agent,.file])
  for sample in ["TOKEN=HIDDEN","Authorization: Bearer HIDDEN","password='HIDDEN'","https://user:HIDDEN@example.org","git push https://HIDDEN@example.org/","ghp_HIDDEN1234567","cookie: HIDDEN"] {
   precondition(!ActivityMask.text(sample).contains("HIDDEN"),"mask check failed")
  }
  let entry=Entry(id:"event",time:"",cmd:"test",output:"",cwd:"",status:"0",elapsed:"",started:12)
  var packet=entry;packet.id="pipe";packet.output="ok"
  let rows=Entry.mergeRelay([packet],history:[entry])
  precondition(rows.count==1 && rows[0].id=="event" && rows[0].relayID=="pipe" && rows[0].output=="ok")
  var second=packet
  second.id="second";second.started=13;second.status="LIVE";second.output="partial"
  precondition(Entry.mergeRelay([second],history:[entry]).count==2,"Keep later repeated command")
  var later=second;later.started=12.2
  precondition(Entry.mergeRelay([later],history:[entry]).count==2)
  var pin=CommandFocus()
  pin.pin(second)
  pin.reconcile([])
  precondition(!pin.automatic && pin.current([])?.output=="partial")
  var finished=entry;finished.started=13;finished.output="complete"
  pin.reconcile([finished])
  precondition(pin.pinned==finished.id && pin.current([second,finished])?.output=="complete")
  pin.resume()
  precondition(pin.current([second,finished])?.id==second.id)
  var complete=entry
  complete.started=12.8
  let overlapping=Entry.mergeRelay([second,packet],history:[complete])
  guard overlapping.contains(where:{$0.id=="second" && $0.running}) else {
   throw NSError(domain:"New live command swallowed by earlier completion",code:2)
  }
  let session="00000000-0000-0000-0000-000000000001"
  let raw="printf 'first'; sleep 4; printf 'last'"
  let quoted="'"+raw.replacingOccurrences(of:"'",with:"'\"'\"'")+"'"
  for prefix in ["/usr/bin/python3 -I '/Users/Example User/Perch.app/Contents/Resources/relay.py' run-hook /bin/zsh ",
                 "/usr/bin/python3 -I -B /home/demo/.local/share/perch/bridge.py L2RlbW8= relay-hook ",
                 "/usr/bin/python3 -I -B /home/demo/.local/share/codex-companion/bridge.py relay-hook "] {
   let wrapped=prefix+session+" "+quoted
   try add("CommandExecution","shell",["command":["/bin/bash","-lc",wrapped],"exit_code":0])
   guard log.entries.last!.cmd==raw else {throw NSError(domain:"Relay wrapper obscured original command",code:1)}
   var history=log.entries.last!
   history.started=42
   let live=Entry(id:"relay",time:"",cmd:raw,output:"first",cwd:"",status:"0",elapsed:"",trace:history.trace,started:42.05)
   let joined=Entry.mergeRelay([live],history:[history])
   precondition(joined.count==1 && joined[0].id==history.id && joined[0].relayID=="relay" && joined[0].output=="first")
   var unrelated=live
   unrelated.trace.turn="other"
   precondition(Entry.mergeRelay([unrelated],history:[history]).count==2)
   try add("CommandExecution","other",["command":["/bin/bash","-lc",wrapped+" && date"],"exit_code":0])
   precondition(log.entries.last!.cmd==wrapped+" && date")
  }
  print("Activity, masking, grouping and relay checks passed")
 }
}
