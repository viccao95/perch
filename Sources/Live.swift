import Foundation
let streamDir=URL(fileURLWithPath:"/private/tmp/perch-live-\(getuid())")
let flag=streamDir.appendingPathComponent("enabled")
// Hold the lease for the process lifetime. The sandbox can check this lock without signalling Perch.
private var lease:Int32 = -1
func prepareStream(){
 try? fm.createDirectory(at:streamDir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
 guard let info=try? fm.attributesOfItem(atPath:streamDir.path),info[.type] as? FileAttributeType == .typeDirectory,(info[.ownerAccountID] as? NSNumber)?.uint32Value==getuid(),(info[.posixPermissions] as? NSNumber)?.intValue==448 else{return}
 let fd=open(streamDir.appendingPathComponent("listener.lock").path,O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0o600)
 guard fd>=0 else{return}
 guard flock(fd,LOCK_EX|LOCK_NB)==0 else{close(fd);return}
 lease=fd
 try? Data(String(getpid()).utf8).write(to:flag,options:.atomic)
}
struct Snapshot:Codable {
 let pid:Int32,cmd:String,cwd:String,session:String,start:Double,output:String
}
func readLive(_ root:URL,_ filter:String?,exact:Bool=false)->[Entry]{
 let files=(try? fm.contentsOfDirectory(at:streamDir,includingPropertiesForKeys:nil)) ?? []
 var found=[Snapshot]()
 for u in files where u.pathExtension=="json" {
  guard let data=try? Data(contentsOf:u),let s=try? JSONDecoder().decode(Snapshot.self,from:data),s.pid>0 else{continue}
  if kill(s.pid,0) != 0 && errno==ESRCH {try? fm.removeItem(at:u);continue}
  guard inside(s.cwd,root.path) else{continue}
  if let filter {
   guard !s.session.isEmpty,exact ? filter.lowercased()==s.session.lowercased():filter.contains(s.session) else{continue}
  } else if s.session=="perch-test" {continue}
  found.append(s)
 }
 return found.sorted{$0.start>$1.start}.map{s in
  let date=Date(timeIntervalSince1970:s.start)
  return Entry(id:"live-\(s.pid)",time:date.formatted(date:.omitted,time:.standard),cmd:s.cmd,output:s.output,cwd:s.cwd,status:"LIVE",elapsed:String(format:"%.1fs",-date.timeIntervalSinceNow),started:s.start)
 }
}
func hookPath(_ root:URL)->URL {root.appendingPathComponent(".codex/hooks.json")}
func configure(_ root:URL,_ install:Bool)throws {
 let path=hookPath(root),dir=path.deletingLastPathComponent()
 guard dir.resolvingSymlinksInPath().path==dir.path,path.resolvingSymlinksInPath().path==path.path else{throw CocoaError(.fileWriteNoPermission)}
 let old=fm.fileExists(atPath:path.path) ? try loadFile(path):nil
 let config=try old.map{try JSONSerialization.jsonObject(with:Data($0.utf8)) as? Obj} ?? [:]
 guard var base=config,var hooks=(base["hooks"] ?? Obj()) as? Obj,var pre=(hooks["PreToolUse"] ?? [Obj]()) as? [Obj] else {throw CocoaError(.fileReadCorruptFile)}
 let helper=Bundle.main.url(forResource:"relay",withExtension:"py")!
 let python="/Library/Developer/CommandLineTools/usr/bin/python3"
 let arguments=" -I '"+helper.path.replacingOccurrences(of:"'",with:"'\\''")+"'"
 let command=(fm.isExecutableFile(atPath:python) ? python:"/usr/bin/python3")+arguments
 pre.removeAll{ row in
  guard let handlers=row["hooks"] as? [Obj],handlers.count==1 else{return false}
  return ["/usr/bin/python3"+arguments,python+arguments].contains(handlers[0]["command"] as? String ?? "")
 }
 if install && pre.contains(where:{ row in
  (row["hooks"] as? [Obj] ?? []).contains{($0["command"] as? String ?? "").contains(".app/Contents/Resources/relay.py")}
 }) {throw NSError(domain:"Perch",code:3,userInfo:[NSLocalizedDescriptionKey:tr("已检测到其他转发器，请勿重复安装。","Another relay is installed. Avoid installing a duplicate.")])}
 if install {pre.append(["matcher":"Bash","hooks":[["type":"command","command":command,"timeout":3]]])}
 hooks["PreToolUse"]=pre;base["hooks"]=hooks
 let data=try JSONSerialization.data(withJSONObject:base,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
 if let old=old {try saveFile(path,old,String(decoding:data,as:UTF8.self))}
 else if install {try fm.createDirectory(at:dir,withIntermediateDirectories:true);try data.write(to:path,options:.withoutOverwriting)}
}
