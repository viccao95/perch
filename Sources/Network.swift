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
  let socket=path.isEmpty ? "/var/run/clash-verge-service/users/\(getuid())/verge-mihomo.sock" : path
  guard validSocketPath(socket) else{throw CocoaError(.fileReadInvalidFileName)}
  let attributes=try FileManager.default.attributesOfItem(atPath:socket)
  guard attributes[.type] as? FileAttributeType == .typeSocket,
        (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else{throw CocoaError(.fileReadNoPermission)}
  func get(_ path:String)throws->Data {
   let process=Process(),pipe=Pipe()
   process.executableURL=URL(fileURLWithPath:"/usr/bin/curl")
   process.arguments=["-q","--noproxy","*","--unix-socket",socket,"--max-time","3","--max-filesize","8388608","-fs","http://localhost/"+path]
   process.standardOutput=pipe
   process.standardError=FileHandle.nullDevice
   try process.run()
   let data=pipe.fileHandleForReading.readDataToEndOfFile()
   process.waitUntilExit()
   guard process.terminationStatus==0 else{throw CocoaError(.fileReadUnknown)}
   return data
  }
  return try NetworkSnapshot(connections:get("connections"),proxies:try? get("proxies"),preference:preference)
 }
}

struct HealthMinute:Decodable {
 let minute:Int
 var reply=0.0,retry=0.0,failure=0.0,count=0
}

struct CodexHealth {
 let offline:Bool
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
 init(events:[HealthMinute],remote:Bool,sample:NetworkSnapshot?,now:Int,offline:Bool=false) {
  self.offline=offline && !remote
  bars=(now/60-29...now/60).map { t in events.first{$0.minute==t} ?? HealthMinute(minute:t) }
  let reply=bars.map(\.reply).max() ?? 0
  let issue=bars.map{max($0.retry,$0.failure)}.max() ?? 0
  let latest=max(reply,issue)
  guard !self.offline,latest>0,latest<=Double(now)+5,Double(now)-latest<=300 else{return}
  interrupted=issue>reply
  incidents=bars.reduce(0){$0+$1.count}
  stability=max(0,30-min(3,incidents)*10)
  if !remote,let sample {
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
  let points=(interrupted ? 0:40)+stability+(latency ?? 0)+(backup ?? 0)
  coverage=70+(latency==nil ? 0:20)+(backup==nil ? 0:10)
  score=Int((100*Double(points)/Double(coverage)).rounded())
 }
}
