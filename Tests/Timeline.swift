import Foundation

@main struct TimelineTests {
 static func main() throws {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer {try? FileManager.default.removeItem(at:url)}
  let log = Log()
  var data = Data()
  func event(_ turn:String,_ item:Obj, _ type:String="item_completed") throws {
   let payload:Obj=["type":type,"turn_id":turn,"item":item]
   data.append(try JSONSerialization.data(withJSONObject:["type":"event_msg","payload":payload]))
   data.append(10)
  }
  func command(_ id:String,_ code:Int)->Obj {
   ["type":"CommandExecution","id":id,"command":["sh","-c","swift test"],"exit_code":code,"stdout":code==0 ? "ok":"error"]
  }
  for i in 1...2 {
   let turn="t\(i)"
   try event(turn,[:],"task_started")
   try event(turn,["type":"UserMessage","content":[["text":"同名任务"]]])
   try event(turn,["type":"AgentMessage","phase":"commentary","id":"a","content":[["text":"检查构建"]]])
   try event(turn,command(turn+"-1",1))
   try event(turn,command(turn+"-2",0))
   try event(turn,["type":"AgentMessage","phase":"commentary","id":"b","content":[["text":"再次验证"]]])
   try event(turn,command(turn+"-3",0))
   try data.write(to:url);log.read(url)
  }
  try event("t1",command("t1-1",1))
  try data.write(to:url);log.read(url)
  precondition(log.entries.count==6)
  let groups=TraceTurn.make(Array(log.entries.reversed()),query:"")
  precondition(groups.map(\.id)==["t1","t2"] && groups[1].groups.map(\.label)==["检查构建","再次验证"])
  precondition(groups.count==2 && groups.allSatisfy{$0.groups.count==2})
  precondition(groups[0].groups[0].entries.count==2)
  precondition(TraceTurn.make(log.entries,query:"error").flatMap{$0.groups}.count==2)
  precondition(TraceTurn.make(log.entries,query:"t2-2").first?.groups.first?.entries.count==1)
  precondition(TraceTurn.make(log.entries,query:"再次验证").count==2)
  let points=[HistoryPoint(at:1,trace:Trace(turn:"first")),HistoryPoint(at:2,trace:Trace(turn:"next"))]
  precondition(points.context(at:1.7)?.turn=="first")
  precondition(points.context(at:2.7,turn:"first")?.turn=="first")
  precondition(points.context(at:0.5)==nil)
  var focus=CommandFocus()
  func row(_ id:String,_ status:String)->Entry {
   Entry(id:id,time:"",cmd:"swift test",output:"",cwd:"",status:status,elapsed:"")
  }
  let old=row("old","0"), live=row("a","LIVE"), latest=row("b","in_progress")
  precondition(focus.automatic && focus.current([])==nil)
  focus.pinned=old.id
  let mixed=[latest,live,old]
  focus.reconcile(mixed)
  precondition(!focus.automatic && focus.current(mixed)?.id==old.id)
  focus.resume()
  precondition(focus.automatic && focus.current(mixed)?.id==latest.id)
  precondition(focus.current([row("b","0"),live,old])?.id==live.id)
  precondition(focus.current([row("b","0"),live,old],preferRunning:false)?.id=="b")
  focus.pinned=old.id
  precondition(focus.current(mixed,preferRunning:false)?.id==old.id)
  focus.resume()
  precondition(focus.current([row("b","0"),old])?.id=="b")
  focus.pinned=old.id
  focus.reconcile([latest])
  precondition(focus.automatic && focus.current([latest])?.id=="b")
  let file=Log()
  data=Data(repeating:32,count:1048570)
  try event("a",command("long",0))
  let end=data.removeLast()
  try data.write(to:url);file.read(url)
  precondition(file.entries.isEmpty)
  data.append(end);try data.write(to:url);file.read(url)
  precondition(file.entries.map(\.id)==["long"])
  data=Data();try event("b",command("reset",0));try data.write(to:url);file.read(url)
  precondition(file.entries.map(\.id)==["reset"])
  print("Timeline and follow tests passed")
 }
}
