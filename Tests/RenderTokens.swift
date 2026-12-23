import SwiftUI

@main struct RenderTokens {
 @MainActor static func main() throws {
  NSApplication.shared.setActivationPolicy(.prohibited)
  let en=InterfaceLanguage.english
  func render<V:View>(_ view:V,_ suffix:String)throws{
   let host=NSHostingView(rootView:view.background(Color(nsColor:.windowBackgroundColor)))
   host.appearance=NSAppearance(named:en ? .darkAqua:.aqua)
   host.frame.size=host.fittingSize
   host.layoutSubtreeIfNeeded()
   let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
   host.cacheDisplay(in:host.bounds,to:rep)
   let path="build/acceptance/"+InterfaceLanguage.preference+"-"+suffix+".png"
   try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path))
  }
  let current=TokenPair(id:"demo",codex:TokenAmount(input:120000,output:8420,cached:108000),perch:TokenAmount(input:117500,output:8100,cached:98700),models:["model-A":119420,"model-B":9000],encodings:["o200k"],fallback:true,perchModels:["model-A":116500,"model-B":9100],cacheReason:"expired",gapSeconds:60031)
  let previous=TokenPair(id:"chat",codex:TokenAmount(input:23510,output:401,cached:0),perch:TokenAmount(input:23009,output:300,cached:0),cacheReason:"first")
  let fixture=TokenReport(turns:[previous,current],codex:TokenAmount(input:143510,output:8821,cached:108000),perch:TokenAmount(input:140509,output:8400,cached:98700),partial:true)
  let weekly=QuotaWindow(usedPercent:26,windowDurationMins:10080,resetsAt:1800000000)
  let cycle=CycleUsage(cached:384500000,input:421820300,output:808200,models:["model-A":411500000,"model-B":11128500],partial:false)
  try render(QuotaCard(rows:[weekly],last:Date(timeIntervalSince1970:1799540000),error:nil,busy:false,plan:"plus",cycle:cycle),"cycle")
  precondition(current.delta=="-2.2%")
  precondition(abs(current.cacheGap! + 6)<0.0001 && current.perch?.uncached==18800)
  precondition(previous.cacheGap==0)
  precondition(TokenAmount(input:0,output:1,cached:0).hitRate==nil)
  precondition(TokenAmount(input:3,output:1).uncached==nil)
  precondition(fixture.impacts.first?.id=="demo")
  precondition(abs(fixture.impacts.reduce(0){$0+$1.points}-fixture.session.cacheGap!)<0.000001)
  let missing=TokenPair(id:"empty",codex:nil,perch:nil)
  let partial=TokenReport(turns:[missing,current],codex:current.codex,perch:current.perch,partial:true)
  precondition(partial.impacts.count==1 && partial.impacts.first?.index==1)
  try render(CacheAnalysis(report:fixture){_ in},"cache-gap")
  let log=Log()
  log.read(URL(fileURLWithPath:"build/local.fixture"))
  let records=Array(log.entries.reversed())
  try render(CommandTimeline(records:records,local:true,empty:"",progress:log.progress,sampleTokens:fixture)
   .environmentObject(Model()).frame(width:250,height:680),"tokens")
  try render(TokenDetail(report:fixture,initial:"demo"),"token-detail")
  let searches=[("grep needle /dev/null","1"),("grep '[' /dev/null","2"),("false","1"),("rg needle /dev/null","1")]
  let demo=searches.enumerated().map{ i,pair in
   Entry(id:"search-\(i)",time:"",cmd:pair.0,output:"",cwd:"/demo",status:pair.1,elapsed:"0.1s",trace:Trace(turn:"search",title:"Orbit"))
  }
  let end=TurnProgress(trace:Trace(turn:"search"),phase:.completed)
  try render(CommandTimeline(records:Array(demo.reversed()),local:true,empty:"",progress:end)
   .environmentObject(Model()).frame(width:250,height:530),"search-results")
  let sample=Model()
  sample.autoProject=false
  sample.active=URL(fileURLWithPath:"/demo/Orbit")
  sample.page=3
  sample.quota.rows=[weekly]
  let trace=Trace(turn:"demo",title:"Orbit")
  let failed=Entry(id:"original",time:"",cmd:"swift test",output:"expected 2048, got 0",cwd:"/demo",status:"1",elapsed:"2s",trace:trace)
  var live=failed
  live.id="retry";live.status="LIVE";live.output="[8/12] Testing Orbit.CacheTests/testWindow"
  sample.live=[live,failed]
  for tools in [false,true] {
   sample.toolsVisible=tools
   try render(Sidebar().environmentObject(sample).frame(width:tools ? 300:250,height:680),tools ? "tools-open":"fusion")
  }
 }
}
