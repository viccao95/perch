import Foundation

@main struct NetworkTests {
 static func main() throws {
  if CommandLine.arguments.contains("--live") {
   let live=try NetworkSnapshot.read(socket:CommandLine.arguments.dropFirst(2).first ?? "")
   print("Active",live.routes.values.reduce(0,+),"nodes",live.nodes.count,"history",live.nodes.compactMap(\.delay).count,"actual includes selection",live.routes.keys.contains(live.selected ?? ""))
   return
  }
  for (locked,active,seconds) in [(false,true,5),(false,false,60),(true,true,10),(true,false,300)] {
   precondition(Sampling.interval(locked:locked,active:active)==seconds)
  }
  precondition(Sampling.interval(locked:true,active:true,background:false)==nil)
  precondition(Sampling.interval(locked:false,active:true,enabled:false)==nil)
  var history=HealthHistory()
  let issue=HealthMinute(minute:100,retry:6001,count:1)
  history.add([issue,issue],now:6002)
  precondition(history.incidents==1 && history.probeDue(now:6002))
  precondition(!history.probeDue(now:6002,last:6000,remote:false))
  precondition(history.probeDue(now:6015,last:6000,remote:false))
  precondition(!history.probeDue(now:6015,last:6000,remote:true))
  history.answered(at:6003)
  precondition(!history.probeDue(now:6004))
  history.add([HealthMinute(minute:100,reply:6005,retry:6004,count:2)],now:6006)
  precondition(history.incidents==2 && !history.probeDue(now:6006))
  history.add([HealthMinute(minute:101,failure:6061,count:1)],now:6362)
  precondition(!history.probeDue(now:6362))
  history.add([],now:6061+86400)
  precondition(history.incidents==0)
  let strikes=[100.0,108,115]
  func allowed(_ times:[Double],remote:Bool=false,online:Bool=true,last:Double=0)->Bool {
   RecoveryGate.ready(times,now:120,remote:remote,online:online,after:90,last:last)
  }
  precondition(allowed(strikes) && !allowed([100,102]) && !allowed([100,100,100]))
  precondition(!allowed(strikes,remote:true) && !allowed(strikes,online:false))
  precondition(!allowed(strikes,last:101) && !allowed([5,8,11]))
  let route: [String:Any] = ["type":"AND","proxy":"Perch Codex","payload":"((DomainSuffix,chatgpt.com) && (DstPort,443) && (Network,tcp) && (ProcessPath,/Applications/Codex.app/Contents/Resources/codex))"]
  let broad:[String:Any]=["type":"DomainSuffix","payload":"chatgpt.com","proxy":"Perch Codex"]
  let groups:[String:[String:Any]]=["Perch Codex":["type":"Selector","now":"Codex 路由","all":["Codex 路由","Perch JP 903","Perch US 902","Perch US 901"]],"Codex 路由":["now":"Codex 美国优先"],"Codex 美国优先":["now":"Codex · US 901"]]
  let plan=RecoveryRoute(groups:groups,rules:[route],conditions:["ProcessPath,/Applications/Codex.app/Contents/Resources/codex"])
  precondition(plan?.alternatives==["Perch US 902","Perch JP 903"])
  precondition(RecoveryRoute(groups:groups,rules:[route,broad],conditions:["ProcessPath,/Applications/Codex.app/Contents/Resources/codex"])==nil)
  precondition(RecoveryRoute(groups:groups,rules:[route],conditions:["ProcessPath,/usr/bin/ssh"])==nil)
  var nested=groups
  nested["Other"]=["all":["Perch Codex"]]
  precondition(RecoveryRoute(groups:nested,rules:[route],conditions:["ProcessPath,/Applications/Codex.app/Contents/Resources/codex"])==nil)
  var manualSelection=groups
  manualSelection["Perch Codex"]?["now"]="Perch JP 903"
  let userRoute=RecoveryRoute(groups:manualSelection,rules:[route],conditions:["ProcessPath,/Applications/Codex.app/Contents/Resources/codex"])
  precondition(userRoute != nil && userRoute?.replacement{_ in preconditionFailure("Do not test or replace a manual route")}==nil)
  var checks=[String]()
  let chosen=plan?.replacement{node in
   checks.append(node)
   return node=="Perch US 901" ? 0:340
  }
  precondition(chosen=="Perch US 902" && checks==["Perch US 901","Perch US 901","Perch US 902"])
  precondition(plan?.replacement{_ in 100}==nil)
  precondition(plan?.replacement{_ in 0}==nil)
  precondition(plan?.replacement{_ in nil}==nil)
  precondition(plan?.replacement{$0=="Perch US 901" ? 0:1288}=="Perch US 902")
  precondition(plan?.replacement{$0=="Perch US 901" ? 1900:1288}==nil)
  let lease=RecoveryLease(node:"Perch US 902",started:100)
  precondition(!lease.shouldReturn(now:150,enabled:true,reply:0))
  precondition(lease.shouldReturn(now:200,enabled:true,reply:0))
  precondition(!lease.shouldReturn(now:200,enabled:true,reply:180))
  precondition(lease.shouldReturn(now:401,enabled:true,reply:180))
  precondition(lease.shouldReturn(now:110,enabled:false,reply:0))
  var warm=[1363,1239]
  precondition(plan?.stable{_ in warm.removeFirst()}==true && warm.isEmpty)
  var flaky=[300,0]
  precondition(plan?.stable{_ in flaky.removeFirst()}==false)
  let nodes = Data("""
  {"proxies":{"Office":{"now":"Failover"},"Failover":{"now":"B","all":["A","B"],"testUrl":"test"},"A":{"extra":{"test":{"alive":false,"history":[{"delay":0}]}}},"B":{"extra":{"test":{"alive":true,"history":[{"delay":91}]}}}}}
  """.utf8)
  let first = Data("""
  {"connections":[
   {"id":"1","metadata":{"host":"chatgpt.com"},"chains":["A","Office"],"start":"2026-01-01T01:00:00Z","upload":100,"download":200},
   {"id":"2","metadata":{"host":"api.openai.com"},"chains":["B","Office"],"start":"2026-01-01T01:05:00Z","upload":50,"download":70},
   {"id":"3","metadata":{"host":"fakechatgpt.com"},"chains":["C"],"upload":20,"download":30}]}
  """.utf8)
  let snapshot = try NetworkSnapshot(connections:first,proxies:nodes)
  precondition(snapshot.routes == ["A":1,"B":1])
  guard snapshot.selected=="B" && snapshot.nodes.map(\.delay)==[0,91] else{print("Custom group missed");exit(1)}
  precondition(snapshot.nodes.map(\.alive) == [false,true])
  let replies=[HealthMinute(minute:100,reply:6010)]
  let healthy=CodexHealth(events:replies,remote:true,sample:snapshot,now:6020)
  precondition(healthy.score==100 && healthy.delay==nil && healthy.bars.count==30)
  precondition(CodexHealth(events:[],remote:false,sample:snapshot,now:6020).score==nil)
  let error=HealthMinute(minute:100,reply:6010,retry:6012,count:1)
  let broken=CodexHealth(events:[error],remote:true,sample:nil,now:6020)
  guard (broken.score ?? 100)<60 else{print("Stream interruption missed");exit(1)}
  let recovered=HealthMinute(minute:100,reply:6014,retry:6012,count:1)
  precondition(CodexHealth(events:[recovered],remote:true,sample:nil,now:6020).score==86)
  precondition(CodexHealth(events:replies,remote:false,sample:nil,now:6400).score==nil)
  let config=Data(#"{"proxies":{"Office":{"now":"G"},"G":{"now":"A","all":["A","B"]},"A":{"alive":false,"history":[{"time":"1970-01-01T01:40:00Z","delay":0}]},"B":{"alive":false,"history":[{"time":"1970-01-01T01:40:00Z","delay":0}]}}}"#.utf8)
  let fast=try NetworkSnapshot(connections:first,proxies:Data(String(decoding:config,as:UTF8.self).replacingOccurrences(of:"false",with:"true").replacingOccurrences(of:"delay\":0",with:"delay\":245").utf8))
  let waiting=CodexHealth(events:[],remote:false,sample:fast,now:6020)
  guard waiting.score==nil && waiting.delay==245 else{print("Missing route latency without recent session evidence");exit(1)}
  let failedRead=CodexHealth(events:replies,remote:false,sample:fast,now:6020,readFailed:true)
  precondition(failedRead.readFailed && failedRead.score==nil && failedRead.delay==245)
  let lost=try NetworkSnapshot(connections:first,proxies:config)
  guard CodexHealth(events:replies,remote:false,sample:lost,now:6020).score==70 else{print("Failed policy ignored");exit(1)}
  precondition(CodexHealth(events:replies,remote:true,sample:lost,now:6020).score==100)
  precondition(CodexHealth(events:replies,remote:false,sample:lost,now:6250).score==100)
  let plain=CodexHealth(events:replies,remote:false,sample:nil,now:6020)
  precondition(plain.score==100 && plain.coverage==70)
  precondition(healthy.coverage==70 && broken.coverage==70)
  precondition(CodexHealth(events:[],remote:false,sample:nil,now:6020).coverage==0)
  precondition(CodexHealth(events:replies,remote:false,sample:lost,now:6020).coverage==100)
  let mixed=Data(String(decoding:first,as:UTF8.self).replacingOccurrences(of:"\"B\",\"Office\"",with:"\"B\",\"Other\"").utf8)
  let options=Data(#"{"proxies":{"Office":{"now":"A","all":["A"]},"Other":{"now":"B","all":["B"]}}}"#.utf8)
  let auto=try NetworkSnapshot(connections:mixed,proxies:options)
  precondition(auto.selected==nil)
  let manual=try NetworkSnapshot(connections:mixed,proxies:options,preference:"Other")
  precondition(manual.selected=="B" && manual.policies==["Office","Other"])
  let missing=try NetworkSnapshot(connections:first,proxies:options,preference:"missing")
  precondition(missing.selected==nil)
  let loop=try NetworkSnapshot(connections:first,proxies:Data(#"{"proxies":{"Office":{"now":"Other"},"Other":{"now":"Office"}}}"#.utf8))
  precondition(loop.selected==nil)
  let offline=CodexHealth(events:replies,remote:false,sample:nil,now:6020,offline:true)
  precondition(offline.offline && offline.score==nil)
  precondition(!CodexHealth(events:replies,remote:true,sample:nil,now:6020,offline:true).offline)
  let socket=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sock")
  guard (try? NetworkSnapshot.read(socket:socket.path))==nil else{exit(1)}
  precondition(NetworkSnapshot.validSocketPath("https://example.org")==false)
  precondition(NetworkSnapshot.validSocketPath(socket.path))
  var ledger=NetworkLedger()
  ledger.add(snapshot)
  precondition(ledger.total==0)
  let changed=Data("""
  {"connections":[
   {"id":"1","metadata":{"host":"chatgpt.com"},"chains":["A"],"upload":110,"download":210},
   {"id":"4","metadata":{"host":"github.com"},"chains":["B"],"download":50},
   {"id":"5","metadata":{"host":"openai.com"},"chains":["DIRECT"],"download":900}]}
  """.utf8)
  let next=try NetworkSnapshot(connections:changed,proxies:nil)
  precondition(next.selected==nil && next.routes["DIRECT"]==1)
  ledger.add(next)
  ledger.add(next)
  precondition(ledger.total==70 && ledger.services["OpenAI"]==20)
  ledger.add(snapshot)
  precondition(ledger.total==240)
  let idle=try? NetworkSnapshot(connections:Data(#"{"connections":null}"#.utf8),proxies:nil)
  guard idle?.routes.isEmpty==true else {print("Empty connection list treated as controller failure");exit(1)}
  print("Network route checks passed")
 }
}
