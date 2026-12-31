import SwiftUI
import AppKit
@main struct Render {
 @MainActor static func main() throws {
  let app=NSApplication.shared
  app.setActivationPolicy(.prohibited)
  for option in ["BatchMode=yes","StrictHostKeyChecking=yes","UpdateHostKeys=no","ForwardAgent=no","ForwardX11=no","ClearAllForwardings=yes","ControlPath=none"] {
   precondition(Workspace.sshOptions.contains(option))
  }
  let m=Model()
  let prefs=UserDefaults(suiteName:"app.perch.render.tests")!
  prefs.set(false,forKey:"perch.activity.developer")
  let log=Log()
  log.read(URL(fileURLWithPath:"build/local.fixture"))
  precondition(log.entries.count == 15)
  var progress=log.progress
  func timeline() -> some View {
   CommandTimeline(records:Array(log.entries.reversed()),local:true,empty:"",progress:progress,quietDelay:.seconds(1)).environmentObject(m).defaultAppStorage(prefs)
    .frame(width:250,height:680).background(Color(nsColor:.windowBackgroundColor))
  }
  let view=NSHostingView(rootView:timeline())
  let rect=NSRect(x:0,y:0,width:250,height:680)
  let win=NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
  let alternate=CommandLine.arguments.contains("--alternate")
  win.appearance=NSAppearance(named:InterfaceLanguage.english != alternate ? .darkAqua:.aqua)
  win.contentView=view
  win.alphaValue=0;win.ignoresMouseEvents=true;win.orderBack(nil);defer{win.orderOut(nil)}
  view.frame=rect
  RunLoop.main.run(until:Date().addingTimeInterval(0.2))
  view.layoutSubtreeIfNeeded()
  func tap(_ x:CGFloat,_ y:CGFloat){
   func event(_ type:NSEvent.EventType)->NSEvent{
    NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:680-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
   }
   // AppKit events stay in this test process. Never post system-wide events.
   let up=event(.leftMouseUp)
   app.postEvent(up,atStart:true)
   let down=event(.leftMouseDown)
   precondition(down.window===win && win.alphaValue==0 && win.ignoresMouseEvents)
   win.sendEvent(down)
   if let e=app.nextEvent(matching:.leftMouseUp,until:Date(),inMode:.default,dequeue:true) {win.sendEvent(e)}
   RunLoop.main.run(until:Date().addingTimeInterval(0.25))
   view.layoutSubtreeIfNeeded()
  }
  func snap(_ name:String) throws {
   let rep=view.bitmapImageRepForCachingDisplay(in:rect)!
   view.cacheDisplay(in:rect,to:rep)
   try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/acceptance/"+InterfaceLanguage.preference+(alternate ? "-alternate":"")+name+".png"))
  }
  let gitRows=NSHostingView(rootView:VStack(spacing:3){
   ForEach(["api-service","auth-service","notebook-service"],id:\.self){name in
    GitPanel(place:Place(remote:true,path:"/demo/"+name),site:nil,branch:"main",count:name=="api-service" ? 3:0,expanded:false)
    Divider()
   }
   Text(tr("3 个仓库","3 repos")).foregroundStyle(.secondary)
  }.padding(10).frame(width:250).environmentObject(m).background(Color(nsColor:.windowBackgroundColor)))
  gitRows.appearance=win.appearance
  gitRows.frame.size=gitRows.fittingSize
  gitRows.layoutSubtreeIfNeeded()
  let rowsImage=gitRows.bitmapImageRepForCachingDisplay(in:gitRows.bounds)!
  gitRows.cacheDisplay(in:gitRows.bounds,to:rowsImage)
  try rowsImage.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/acceptance/"+InterfaceLanguage.preference+(alternate ? "-alternate":"")+"-git.png"))
  let guide=NSHostingView(rootView:SetupView(updates:m.updates,model:m,sample:true).defaultAppStorage(prefs).background(Color(nsColor:.windowBackgroundColor)))
  guide.appearance=win.appearance
  guide.frame.size=guide.fittingSize
  guide.layoutSubtreeIfNeeded()
  let image=guide.bitmapImageRepForCachingDisplay(in:guide.bounds)!
  guide.cacheDisplay(in:guide.bounds,to:image)
  try image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/acceptance/"+InterfaceLanguage.preference+(alternate ? "-alternate":"")+"-setup.png"))
  try snap("-overview")
  tap(100,223)
  try snap("")
  tap(141,16);try snap("-collapsed")
  tap(141,16)
  tap(112,157)
  precondition(m.subtasks.children.contains("00000000-0000-0000-0000-000000000001"))
  tap(165,190)
  tap(98,405)
  precondition(m.subtasks.turn=="demo")
  m.subtasks.children.insert("fixture")
  view.rootView=timeline()
  RunLoop.main.run(until:Date().addingTimeInterval(0.2))
  precondition(m.subtasks.children.contains("fixture"))
  tap(165,190)
  precondition(m.subtasks.turn==nil && m.subtasks.children.isEmpty)
  progress.phase = .active
  var live=log.entries.last!
  live.id="live-demo";live.started=100;live.status="LIVE";live.elapsed="12s";live.output="Building Orbit…"
  log.entries.append(live);view.rootView=timeline()
  RunLoop.main.run(until:Date().addingTimeInterval(0.3));try snap("-live")
  tap(104,410)
  log.entries.removeLast()
  view.rootView=timeline()
  RunLoop.main.run(until:Date().addingTimeInterval(0.2))
  live.id="finished-demo";live.status="0";live.output="Pinned completion"
  log.entries.append(live)
  log.entries.append(Entry(id:"next-demo",time:"",cmd:"echo next",output:"next",cwd:"",status:"0",elapsed:"",trace:live.trace))
  view.rootView=timeline()
  RunLoop.main.run(until:Date().addingTimeInterval(0.3));try snap("-completion")
  tap(165,215)
  log.entries.removeLast(2);view.rootView=timeline()
  RunLoop.main.run(until:Date().addingTimeInterval(0.3))
  tap(200,16);try snap("-developer")
  let flowX:CGFloat=62
  tap(flowX,464);try snap("-flow");tap(flowX,290)
  tap(20,140);try snap("-tools")
  tap(31,537);try snap("-input")
  tap(121,118);tap(76,228);try snap("-mcp")
  tap(109,420)
  var newer=log.entries.first{$0.kind == .mcp}!;newer.id="job-7";log.entries.append(newer)
  log.entries.append(Entry(id:"new",time:"",cmd:"echo next",output:"next",cwd:"",status:"0",elapsed:"",trace:log.entries.last!.trace))
  view.rootView=timeline()
  RunLoop.main.run(until:Date().addingTimeInterval(0.25))
  try snap("-pinned")
  tap(165,88);try snap("-follow")
  tap(65,140);try snap("-skill");tap(165,88)
  func appendRows(_ numbers:ClosedRange<Int>) {
   for n in numbers {
    let output=(1...40).map{"row \(n) / \($0)"}.joined(separator:"\n")
    log.entries.append(Entry(id:"run-\(n)",time:"",cmd:"echo \(n)",output:output,cwd:"",status:"0",elapsed:"",trace:log.entries.last!.trace))
   }
   view.rootView=timeline()
   RunLoop.main.run(until:Date().addingTimeInterval(0.4))
  }
  appendRows(1...32);try snap("-long")
  tap(98,338);appendRows(33...40);try snap("-held")
  tap(165,88);try snap("-resumed")
  tap(200,16)
  progress=TurnProgress()
  func sample(_ id:String,_ code:String){
   let success=code=="0"
   let trace=Trace(turn:"retry",title:"Orbit · LoginTests")
   let cmd="swift test --filter LoginTests"
   let output=success ? "12 tests passed":"error: expected 401, got 200"
   let tool=ActivityDetail(kind:.tool,name:"exec · exec_command",input:cmd,output:success ? output:"11 passed · 1 failed",source:"Codex")
   log.entries.append(Entry(id:"tool/"+id,time:"",cmd:"",output:"",cwd:"",status:"recorded",elapsed:"2s",trace:trace,detail:tool))
   var shell=Entry(id:id,time:"",cmd:cmd,output:output,cwd:"/demo",status:code,elapsed:"2s",trace:trace)
   shell.observedDuring="tool/"+id
   log.entries.append(shell)
   view.rootView=timeline()
   RunLoop.main.run(until:Date().addingTimeInterval(0.35))
  }
  sample("attempt1","1");sample("attempt2","1")
  try snap("-notice")
  tap(86,105);try snap("-evidence")
  sample("attempt3","0");try snap("-fixed")
  tap(165,104);try snap("-recovered")
  progress=TurnProgress(trace:Trace(turn:"retry"),phase:.completed)
  appendRows(41...95)
  try snap("-summary")
  tap(80,39);try snap("-latest-failure")
  tap(157,134);try snap("-previous-failure")
  tap(215,134);try snap("-next-failure")
  tap(165,169);try snap("-after-failures")
  log.entries.removeAll()
  sample("red12","1")
  var patch=Entry(id:"edit12",time:"12:42",cmd:"",output:"",cwd:"",status:"completed",elapsed:"",trace:progress.trace,detail:ActivityDetail(kind:.file,name:"Login.swift",input:"{\"Login.swift\":\"update\"}",output:"",source:"Codex"))
  log.entries.append(patch)
  sample("green12","0")
  patch.id="again12";patch.time="12:44"
  log.entries.append(patch)
  view.rootView=timeline()
  RunLoop.main.run(until:Date().addingTimeInterval(0.4))
  try snap("-stale")
  tap(80,40);try snap("-checks")
  tap(70,150);try snap("-history")
  sample("final12","0");try snap("-retested")
  tap(200,16);try snap("-raw12");tap(200,16)
  progress=TurnProgress(trace:Trace(turn:"probe"),phase:.active)
  let query=ActivityDetail(kind:.mcp,name:"github.get_issue",input:"42",output:"open",source:"codex_apps")
  log.entries=(1...5).map{n in
   var e=Entry(id:"query-\(n)",time:"",cmd:"",output:"",cwd:"",status:"recorded",elapsed:"",trace:progress.trace,detail:query)
   e.batchKey=42;e.resultKey=1
   return e
  }
  func refresh(_ suffix:String,_ seconds:Double=0.35)throws{
   view.rootView=timeline()
   RunLoop.main.run(until:Date().addingTimeInterval(seconds))
   try snap(suffix)
  }
  try refresh("-repeat")
  let timeout=ActivityDetail(kind:.mcp,name:"github.get_issue",input:"42",output:"Request timed out",source:"codex_apps")
  for i in 3...4 {
   var failure=Entry(id:log.entries[i].id,time:"",cmd:"",output:"",cwd:"",status:"failed",elapsed:"",trace:progress.trace,detail:timeout)
   failure.batchKey=42
   log.entries[i]=failure
  }
  try refresh("-mcp-failed")
  tap(83,151);try snap("-mcp-evidence")
  tap(165,191)
  live.status="LIVE";live.elapsed="5m";live.trace=progress.trace;live.output="Building Orbit…"
  log.entries=[live]
  try refresh("-quiet",1.4)
  log.entries[0].output="Tests started"
  try refresh("-progress")
  progress=TurnProgress(trace:Trace(turn:"reading",title:"Orbit"),phase:.completed)
  func read(_ id:Int,_ command:String,_ status:String="0")->Entry {
   Entry(id:"item-\(id)",time:"12:30",cmd:command,output:status=="0" ? "Orbit \(id)":"No such file",cwd:"/demo",status:status,elapsed:"0.1s",trace:progress.trace)
  }
  log.entries=["Login","Session","Account","Profile"].enumerated().map{read($0.offset,"cat Sources/"+$0.element+".swift")}
  log.entries += (4...6).map{read($0,"git status -sb")}
  log.entries += [read(7,"cat unavailable.txt","1"),read(8,"pwd")]
  try refresh("-compact")
  tap(70,168);try snap("-expanded")
  tap(70,260);try snap("-read-pin")
  tap(165,104);try snap("-read-follow")
  log.entries=(0..<3200).map{read($0,"cat Sources/File\($0).swift")}
  try refresh("-window")
  tap(112,139);try snap("-earlier")
 }
}
