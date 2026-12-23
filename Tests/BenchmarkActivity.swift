import SwiftUI
import AppKit
@main struct Bench {
 @MainActor static func main() {
  let app=NSApplication.shared
  app.setActivationPolicy(.prohibited)
  let m=Model()
  let prefs=UserDefaults(suiteName:"app.perch.render.bench")!
  prefs.set(false,forKey:"perch.activity.developer")
  let single=CommandLine.arguments.contains("--single")
  var rows=(0..<3200).map { n -> Entry in
   let t=Trace(turn:single ? "demo":String(n/80),title:"Sample",step:String(n/16))
   let cmd=n%16<12 ? "cat Sources/File\(n).swift":"git status -sb"
   return Entry(id:String(n),time:"12:30",cmd:cmd,output:"sample",cwd:"/demo",status:"0",elapsed:"0.1s",trace:t)
  }.reversed().map{$0}
  func timeline()->some View {
   CommandTimeline(records:rows,local:true,empty:"").environmentObject(m).defaultAppStorage(prefs).frame(width:250,height:680)
  }
  let view=NSHostingView(rootView:timeline())
  let win=NSWindow(contentRect:NSRect(x:0,y:0,width:250,height:680),styleMask:.borderless,backing:.buffered,defer:false)
  win.contentView=view;win.alphaValue=0;win.ignoresMouseEvents=true;win.orderBack(nil)
  RunLoop.main.run(until:Date().addingTimeInterval(0.6))
  var samples=[Double]()
  for i in 0..<7 {
   rows[0].id="new-\(i)"
   let start=CFAbsoluteTimeGetCurrent()
   view.rootView=timeline()
   view.layoutSubtreeIfNeeded()
   win.displayIfNeeded()
   samples.append((CFAbsoluteTimeGetCurrent()-start)*1000)
   RunLoop.main.run(until:Date().addingTimeInterval(0.12))
  }
  print(single ? "single":"40 turns",samples.map{Int($0)}, "median ms",samples.sorted()[3])
 }
}
