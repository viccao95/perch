import Foundation

struct NetworkSnapshot {
 struct Node {
  let name:String
  let alive:Bool?
  let delay:Int?
  var checked:Int?
 }
 struct Connection {
  let id:String
  let service:String
  let bytes:Int64
 }
 var policies=[String]()
 var routes=[String:Int]()
 var selected:String?
 var nodes=[Node]()
 var proxied=[Connection]()
 var oldest:Date?

 init(connections:Data,proxies:Data?,preference:String="") throws {
  typealias Object=[String:Any]
  guard let root=try JSONSerialization.jsonObject(with:connections) as? Object,
        let rows=root["connections"] is NSNull ? [] : root["connections"] as? [Object] else {throw CocoaError(.fileReadCorruptFile)}
  let iso=ISO8601DateFormatter()
  let precise=ISO8601DateFormatter()
  precise.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
  var paths=Set<[String]>()
  for row in rows {
   guard let chain=row["chains"] as? [String],let route=chain.first,!route.isEmpty,!route.hasPrefix("REJECT") else{continue}
   let host=(row["metadata"] as? Object)?["host"] as? String ?? ""
   let service=Self.service(host.lowercased())
   if service=="OpenAI" {
    paths.insert(chain)
    routes[route,default:0]+=1
    if let start=row["start"] as? String,let time=precise.date(from:start) ?? iso.date(from:start) {
     oldest=min(oldest ?? time,time)
    }
   }
   if route != "DIRECT",let id=row["id"] as? String {
    let bytes=(row["upload"] as? Int64 ?? 0)+(row["download"] as? Int64 ?? 0)
    proxied.append(Connection(id:id,service:service,bytes:bytes))
   }
  }
  guard let proxies,let result=try? JSONSerialization.jsonObject(with:proxies) as? Object,
        let groups=result["proxies"] as? [String:Object] else{return}
  // The outermost selector owns the policy. Old connections may use an earlier choice.
  let roots=Set(paths.map{chain in chain.last{groups[$0]?["now"] is String}})
  policies=groups.keys.filter{groups[$0]?["now"] is String}.sorted()
  var policy=preference
  if preference.isEmpty {
   guard roots.count==1,let root=roots.first ?? nil else{return}
   policy=root
  }
  var visited=Set<String>()
  while let next=groups[policy]?["now"] as? String,groups[next]?["now"] is String {
   guard visited.insert(policy).inserted else{return}
   policy=next
  }
  guard let group=groups[policy],let current=group["now"] as? String else{return}
  selected=current
  let url=group["testUrl"] as? String
  guard current != "DIRECT",current != "REJECT",current != "PASS" else{return}
  let members=group["all"] as? [String] ?? [current]
  nodes=members.filter{groups[$0]?["now"]==nil && !["DIRECT","REJECT","PASS"].contains($0)}.map { name in
   let node=groups[name]
   let test=url.map { (node?["extra"] as? [String:Object])?[$0] } ?? node
   let last=(test?["history"] as? [Object])?.last
   let time=(last?["time"] as? String).flatMap{precise.date(from:$0) ?? iso.date(from:$0)}
   let delay=last?["delay"] as? Int
   return Node(name:name,alive:delay == nil ? nil:test?["alive"] as? Bool,delay:delay,checked:time.map{Int($0.timeIntervalSince1970)})
  }
 }

 private static func service(_ host:String)->String {
  for (name,domains) in [("OpenAI",["chatgpt.com","openai.com","oaistatic.com","oaiusercontent.com"]),
                         ("GitHub",["github.com","githubusercontent.com","githubassets.com"]),
                         ("Cursor",["cursor.sh","cursor.com"]),("Apple",["apple.com","icloud.com"]),
                         ("Warp",["warp.dev"])] {
   if domains.contains(where:{host==$0 || host.hasSuffix("."+$0)}) {return name}
  }
  return "Other"
 }
}

struct NetworkLedger {
 private var previous:[String:Int64]?
 private(set) var services=[String:Int64]()
 var total:Int64 {services.values.reduce(0,+)}
 mutating func add(_ snapshot:NetworkSnapshot) {
  var current=[String:Int64]()
  for row in snapshot.proxied {
   current[row.id]=row.bytes
   guard let previous else{continue}
   let delta=row.bytes-(previous[row.id] ?? 0)
   if delta>0 {services[row.service,default:0]+=delta}
  }
  previous=current
 }
}

extension NetworkSnapshot {
 static func validSocketPath(_ value:String)->Bool {
  value.hasPrefix("/") && value.rangeOfCharacter(from:.controlCharacters)==nil
 }
 static func read(preference:String="",socket path:String="") throws -> NetworkSnapshot {
  let api=try Mihomo(path)
  return try NetworkSnapshot(connections:api.get("connections"),proxies:try? api.get("proxies"),preference:preference)
 }
}

struct Mihomo {
 let socket:String
 init(_ path:String)throws {
  socket=path.isEmpty ? "/var/run/clash-verge-service/users/\(getuid())/verge-mihomo.sock" : path
  guard NetworkSnapshot.validSocketPath(socket) else{throw CocoaError(.fileReadInvalidFileName)}
  let attributes=try FileManager.default.attributesOfItem(atPath:socket)
  guard attributes[.type] as? FileAttributeType == .typeSocket,
        (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else{throw CocoaError(.fileReadNoPermission)}
 }
 func get(_ path:String)throws->Data {
  let (code,data)=try request(path)
  guard code==200 else{throw CocoaError(.fileReadUnknown)}
  return data
 }
 private func request(_ path:String,selection:String?=nil)throws->(Int,Data) {
  let process=Process(),pipe=Pipe()
  process.executableURL=URL(fileURLWithPath:"/usr/bin/curl")
  var args=["-q","--noproxy","*","--unix-socket",socket,"--max-time",path.contains("/delay?") ? "6":"3","--max-filesize","8388608","-s","-w","%{http_code}"]
  if let selection {
   let body=try JSONEncoder().encode(["name":selection])
   args+=["-X","PUT","-H","Content-Type: application/json","--data-binary",String(decoding:body,as:UTF8.self)]
  }
  process.arguments=args+["http://localhost/"+path]
  process.standardOutput=pipe;process.standardError=FileHandle.nullDevice
  try process.run()
  let data=pipe.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  guard process.terminationStatus==0,let code=Int(String(decoding:data.suffix(3),as:UTF8.self)) else{throw CocoaError(.fileReadUnknown)}
  return (code,data.dropLast(3))
 }
}

struct HealthMinute:Decodable {
 let minute:Int
 var reply=0.0,retry=0.0,failure=0.0,count=0
}

struct SessionSignals:Decodable {
 var transport:[Double]?
 var minutes:[HealthMinute]=[]
 var active:Bool?
 var diagnostics=false
 var failed:Bool?
 var closed:Double?
 var opened:Double?
}

struct CodexHealth {
 let offline:Bool
 let readFailed:Bool
 let bars:[HealthMinute]
 var delay:Int?
 var score:Int?
 var coverage=0
 var interrupted=false
 var incidents=0
 var stability=0
 var latency:Int?
 var backup:Int?
 var selected:String?
 init(events:[HealthMinute],remote:Bool,sample:NetworkSnapshot?,now:Int,offline:Bool=false,readFailed:Bool=false) {
  self.readFailed=readFailed
  self.offline=offline && !remote
  bars=(now/60-29...now/60).map { t in events.first{$0.minute==t} ?? HealthMinute(minute:t) }
  let reply=bars.map(\.reply).max() ?? 0
  let issue=bars.map{max($0.retry,$0.failure)}.max() ?? 0
  let latest=max(reply,issue)
  if !self.offline,!remote,let sample {
   selected=sample.selected
   let fresh=sample.nodes.filter{node in
    guard let checked=node.checked else{return false}
    return (-5...180).contains(now-checked) && node.alive != nil
   }
   if let node=fresh.first(where:{$0.name==selected}),let ms=node.delay {
    if node.alive==false {latency=0}
    else if ms>0 {delay=ms;latency=ms<=300 ? 20:ms<=700 ? 15:ms<=1200 ? 10:5}
   }
   let others=fresh.filter{$0.name != selected}
   if others.contains(where:{$0.alive==true}) {backup=10}
   else if !others.isEmpty && others.count==sample.nodes.count-1 {backup=0}
  }
  guard !self.offline,!readFailed,latest>0,latest<=Double(now)+5,Double(now)-latest<=300 else{return}
  interrupted=issue>reply
  incidents=bars.reduce(0){$0+$1.count}
  stability=max(0,30-min(3,incidents)*10)
  let points=(interrupted ? 0:40)+stability+(latency ?? 0)+(backup ?? 0)
  coverage=70+(latency==nil ? 0:20)+(backup==nil ? 0:10)
  score=Int((100*Double(points)/Double(coverage)).rounded())
 }
}

enum Sampling {
 static func interval(locked:Bool,active:Bool,enabled:Bool=true,background:Bool=true)->Int? {
  guard enabled,!locked || background else{return nil}
  return active ? (locked ? 10:5):(locked ? 300:60)
 }
}

struct HealthHistory {
 private var minutes=[Int:HealthMinute]()
 private(set) var updated=0
 private var reachable=0.0
 var incidents:Int {minutes.values.reduce(0){$0+$1.count}}
 mutating func add(_ events:[HealthMinute],now:Int) {
  updated=now
  let window=(now/60-1439)...(now/60)
  minutes=minutes.filter{window.contains($0.key)}
  for event in events where window.contains(event.minute) {
   var row=minutes[event.minute] ?? event
   row.reply=max(row.reply,event.reply)
   row.retry=max(row.retry,event.retry)
   row.failure=max(row.failure,event.failure)
   row.count=max(row.count,event.count)
   minutes[row.minute]=row
  }
 }
 mutating func answered(at:Double){reachable=at}
 func probeDue(now:Int,last:Int=0,remote:Bool=false)->Bool {
  guard !remote,now-last>=15 else{return false}
  let issue=minutes.values.reduce(0.0){max($0,$1.retry,$1.failure)}
  return issue>reachable && (0...300).contains(Double(now)-issue) &&
   !minutes.values.contains{$0.reply>=issue}
 }
}

enum RecoveryGate {
 static func ready(_ strikes:[Double],now:Double,remote:Bool,online:Bool,after:Double,last:Double)->Bool {
  guard online,!remote,last==0 || now-last>=300 else{return false}
  let recent=Set(strikes.filter{$0>max(after,last) && (0...90).contains(now-$0)})
  return recent.count>=3 && (recent.max() ?? 0)-(recent.min() ?? 0)>=2
 }
}

struct RecoveryRoute:Equatable {
 static let group="Perch Codex",base="Codex 路由"
 static var paths:[String] {
  var paths=["/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex","/Applications/Codex.app/Contents/Resources/codex"]
  let releases=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/packages/app-server-daemon/releases")
  for folder in (try? FileManager.default.contentsOfDirectory(at:releases,includingPropertiesForKeys:nil)) ?? [] {
   paths.append(folder.appendingPathComponent("CodexCLI.app/Contents/MacOS/codex").path)
  }
  return paths.filter{FileManager.default.isExecutableFile(atPath:$0)}
 }
 let selection:String,primary:String,alternatives:[String]
 init?(groups:[String:[String:Any]],rules:[[String:Any]],conditions:[String]){
  guard groups["GLOBAL"]?["now"] as? String != Self.group else{return nil}
  let dedicated=rules.filter{$0["proxy"] as? String==Self.group}
  let permitted=Set(conditions.flatMap{condition in ["openai.com","chatgpt.com"].map{domain in
   "((DomainSuffix,\(domain)) && (DstPort,443) && (Network,tcp) && (\(condition)))"
  }})
  guard !dedicated.isEmpty,dedicated.allSatisfy({$0["type"] as? String=="AND" && permitted.contains($0["payload"] as? String ?? "") && ($0["extra"] as? [String:Any])?["disabled"] as? Bool != true}),
   !groups.contains(where:{$0.key != "GLOBAL" && ($0.value["all"] as? [String])?.contains(Self.group)==true}),
   let group=groups[Self.group],group["type"] as? String=="Selector",
   let pick=group["now"] as? String,let members=group["all"] as? [String],members.first==Self.base,
   groups[Self.base]?["now"] as? String=="Codex 美国优先",
   let current=groups["Codex 美国优先"]?["now"] as? String,current.hasPrefix("Codex · ") else{return nil}
  let name="Perch "+current.dropFirst("Codex · ".count)
  guard (2...16).contains(members.count),Set(members).count==members.count,members.contains(name),members.contains(pick),members.dropFirst().allSatisfy({$0.wholeMatch(of:#/Perch [A-Z]{2} [0-9]{3}/#) != nil}) else{return nil}
  selection=pick;primary=name
  let available=members.dropFirst().filter{$0 != name}
  alternatives=available.filter{$0.hasPrefix("Perch US ")}+available.filter{!$0.hasPrefix("Perch US ")}
 }

 func stable(_ delay:(String)->Int?)->Bool {
  (0..<2).allSatisfy{_ in (1..<1800).contains(delay(primary) ?? 0)}
 }
 // nil means controller uncertainty. Zero is a reported probe failure.
 func replacement(_ delay:(String)->Int?)->String? {
  guard selection==Self.base else{return nil}
  var limit=3000
  for _ in 0..<2 {
   guard let ms=delay(primary),ms==0 || ms>=1800 else{return nil}
   if ms>0 {limit=1200}
  }
  return alternatives.first{node in
   guard let ms=delay(node) else{return false}
   return (1...limit).contains(ms)
  }
 }
}

extension Mihomo {
 private func object(_ path:String)throws->[String:Any] {
  guard let value=try JSONSerialization.jsonObject(with:get(path)) as? [String:Any] else{throw CocoaError(.fileReadCorruptFile)}
  return value
 }
 func route(conditions:[String])throws->RecoveryRoute {
  guard try object("configs")["mode"] as? String=="rule",
        let rules=try object("rules")["rules"] as? [[String:Any]],
        let groups=try object("proxies")["proxies"] as? [String:[String:Any]],
        let plan=RecoveryRoute(groups:groups,rules:rules,conditions:conditions),
        rules.contains(where:{$0["proxy"] as? String==RecoveryRoute.group && (($0["extra"] as? [String:Any])?["hitCount"] as? Int ?? 0)>0}),
        ([plan.primary]+plan.alternatives).allSatisfy({groups[$0] != nil && groups[$0]?["all"]==nil}) else{throw CocoaError(.fileReadNoPermission)}
  return plan
 }
 func delay(_ node:String)->Int? {
  guard !Task.isCancelled,let name=node.addingPercentEncoding(withAllowedCharacters:.alphanumerics),
        let (status,data)=try? request("proxies/"+name+"/delay?timeout=4000&url=https%3A%2F%2Fchatgpt.com%2Frobots.txt&expected=200") else{return nil}
  if status==503 || status==504 {return 0}
  guard status==200,let reply=try? JSONSerialization.jsonObject(with:data) as? [String:Any] else{return nil}
  return reply["delay"] as? Int
 }
 private func select(_ node:String,from plan:RecoveryRoute,conditions:[String],permit:()->Bool)throws {
  guard node==RecoveryRoute.base || plan.alternatives.contains(node),
        try route(conditions:conditions)==plan,!Task.isCancelled,permit() else{throw CocoaError(.userCancelled)}
  let path="proxies/Perch%20Codex"
  let (status,_)=try request(path,selection:node)
  guard (200...204).contains(status),try object(path)["now"] as? String==node else{throw CocoaError(.fileWriteUnknown)}
 }
}

struct RecoveryLease:Codable,Equatable {
 let node:String,started:Double
 func shouldReturn(now:Double,enabled:Bool,reply:Double)->Bool {
  !enabled || now-started >= (reply>started ? 300:90)
 }
}

enum RecoveryOutcome:Equatable {
 case switched(String),restored,manual,unchanged,waiting,unavailable
}

extension Mihomo {
 // Called on a utility queue. Check the live rules and selection again just before a write.
 func recover(lease:RecoveryLease?,forceReturn:Bool,conditions:[String],permit:()->Bool)->RecoveryOutcome {
  do {
   let plan=try route(conditions:conditions)
   guard plan.selection==(lease?.node ?? RecoveryRoute.base) else{return .manual}
   if lease != nil {
    if !forceReturn {
     guard plan.stable(delay) else{return .waiting}
    }
    try select(RecoveryRoute.base,from:plan,conditions:conditions,permit:permit)
    return .restored
   }
   guard let node=plan.replacement({permit() ? delay($0):nil}) else{return .unchanged}
   try select(node,from:plan,conditions:conditions,permit:permit)
   return .switched(node)
  }catch{return .unavailable}
 }
}
