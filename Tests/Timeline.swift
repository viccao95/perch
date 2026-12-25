import Foundation

@main struct TimelineTests {
 static func main() throws {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer {try? FileManager.default.removeItem(at:url)}
  let dir=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(UUID().uuidString,isDirectory:true)
  try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
  defer{try? FileManager.default.removeItem(at:dir)}
  let long=dir.appendingPathComponent("a.jsonl"),short=dir.appendingPathComponent("b.jsonl")
  let header=try JSONSerialization.data(withJSONObject:["type":"session_meta","payload":["cwd":dir.path]])+Data([10])
  func message(_ title:String)throws->Data {
   try JSONSerialization.data(withJSONObject:["type":"event_msg","payload":["type":"user_message","message":title]])+Data([10])
  }
  let initial=try header+message("original")
  try initial.write(to:long);try header.write(to:short)
  precondition(!SidebarCadence.canRefresh(waitingForRoute:true,remote:false))
  precondition(SidebarCadence.canRefresh(waitingForRoute:false,remote:false))
  precondition(!SidebarCadence.canRefresh(waitingForRoute:false,remote:true))
  precondition(!SidebarCadence.needsScan(flow:true,age:2,offset:9,size:9))
  precondition(SidebarCadence.needsScan(flow:true,age:2,offset:9,size:10))
  precondition(SidebarCadence.needsScan(flow:true,age:2,offset:9,size:4))
  precondition(SidebarCadence.needsScan(flow:true,age:2,offset:nil,size:nil))
  precondition(SidebarCadence.needsScan(flow:true,age:10,offset:9,size:9))
  precondition(SidebarCadence.needsScan(flow:false,age:2,offset:9,size:9))
  let monitor=Monitor()
  _=monitor.scan(dir,long,directory:dir)
  let original=monitor.logs.first{ $0.key.lastPathComponent=="a.jsonl" }!.value
  precondition(original.capacity==3200 && original.offset>0)
  _=monitor.scan(dir,short,directory:dir)
  let updated=try initial+message("changed")
  try updated.write(to:long)
  let next=try header+message("new")
  try next.write(to:short)
  let active=monitor.scan(dir,short,directory:dir)
  precondition(active.first?.task=="new")
  precondition(original.offset==initial.count,"A different active chat must not replay background output")
  let resumed=monitor.scan(dir,long,directory:dir)
  precondition(resumed.first?.task=="changed" && original.offset==updated.count)
  let latestData=try updated+message("manual")
  try latestData.write(to:long)
  let all=monitor.scan(dir,directory:dir)
  precondition(all.contains{$0.task=="manual"})
  precondition(monitor.logs.values.contains{ $0 === original },"An immediately revisited chat must not replay the transcript")
  precondition(SidebarCadence.interval(visible:false,focused:true,active:true,hasObserver:true)>=2)
  precondition(SidebarCadence.interval(visible:true,focused:false,active:false,hasObserver:true)>=1)
  precondition(SidebarCadence.interval(visible:true,focused:true,active:true,hasObserver:true)<=0.2)
  precondition(SidebarCadence.interval(visible:true,focused:true,active:false,hasObserver:false)<=0.06)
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
  let large=Log()
  data=Data()
  try event("c",command("first",0))
  data.append(Data(repeating:32,count:3*1024*1024))
  try event("c",command("spanning",0))
  try event("c",command("last",0))
  try data.dropLast().write(to:url);large.read(url)
  precondition(large.entries.map(\.id)==["first","spanning"])
  try data.write(to:url);large.read(url)
  precondition(large.entries.map(\.id)==["first","spanning","last"] && large.offset==data.count)
  print("Timeline and follow tests passed")
 }
}
