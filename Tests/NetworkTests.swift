import Foundation

@main struct NetworkTests {
 static func main() throws {
  if CommandLine.arguments.contains("--live") {
   let live=try NetworkSnapshot.read(socket:CommandLine.arguments.dropFirst(2).first ?? "")
   print("Active",live.routes.values.reduce(0,+),"nodes",live.nodes.count,"history",live.nodes.compactMap(\.delay).count,"actual includes selection",live.routes.keys.contains(live.selected ?? ""))
   return
  }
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
