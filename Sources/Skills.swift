import Foundation

struct SkillEvidence {
 let name:String
 var requested=false,delegated=false,injected=false
 var source="",instructions="",loadedAt="",readIDs=[String]()
 var returned=false
 var available=[String]()
 static func catalogNames(_ text:String)->[String] {
  text.split(separator:"\n").compactMap{line in
   guard line.hasPrefix("- "),let end=line.range(of:": (file:"),line.contains("SKILL.md") else{return nil}
   let name=String(line[..<end.lowerBound].dropFirst(2))
   return name.range(of:#"^[a-zA-Z0-9_:.\-]{1,80}$"#,options:.regularExpression) != nil ? name:nil
  }
 }
 var status:String {
  if injected {return tr("已注入","Injected")}
  if !readIDs.isEmpty {return tr("已读取","Read")}
  return tr("明确指定","Requested")
 }
 var origin:String {
  if source.contains("/plugins/") {return tr("插件","Plugin")}
  if source.contains("/skills/.system/") {return tr("系统","System")}
  if source.range(of:#"^(?:~|/Users/[^/]+|/home/[^/]+|/root)/\.(?:agents|codex)/skills/"#,options:.regularExpression) != nil {return tr("用户级","User")}
  if source.contains(".agents/skills/") || source.contains(".codex/skills/") {return tr("项目级","Project")}
  return tr("未知来源","Unknown source")
 }
 static func mentions(_ input:String,known:[String]=[],delegated:Bool=false)->[String] {
  let text=input.trimmingCharacters(in:.whitespacesAndNewlines)
  guard !text.hasPrefix("`"),text.range(of:#"^(?:echo|printf|export|env|cat|sh|bash|zsh|cd)\s"#,options:.regularExpression)==nil else{return []}
  let re=try! NSRegularExpression(pattern:#"(?:^|[\s(\[，。])\$([a-z][a-z0-9_-]*(?::[a-z][a-z0-9_-]*)?)(?![A-Za-z0-9_:/.-])"#)
  let matches=re.matches(in:text,range:NSRange(text.startIndex...,in:text)).prefix(20)
  let cue=text.range(of:#"(?i)^(?:(?:请)?(?:使用|用|调用)|(?:please\s+)?use)\s+"#,options:.regularExpression)
  let leading=text.hasPrefix("$") && (delegated || matches.count>1 || text.contains(where:{$0.isWhitespace}))
  return matches.compactMap{match in
   guard let r=Range(match.range(at:1),in:text),text[r].count<=80 else{return nil}
   let name=String(text[r])
   let prefix=text[(cue?.upperBound ?? text.startIndex)..<r.lowerBound].dropLast()
   guard known.contains(name) || ((cue != nil || leading) && prefix.split(whereSeparator:{$0.isWhitespace}).allSatisfy{$0.hasPrefix("$")}) else{return nil}
   return name
  }
 }
}

extension Log {
 func recordSkill(_ name:String,trace:Trace,time:String,started:Double?,update:(inout SkillEvidence)->Void) {
  guard !trace.turn.isEmpty,name.range(of:#"^[a-zA-Z0-9][a-zA-Z0-9_:.-]{0,79}$"#,options:.regularExpression) != nil else{return}
  let id="skill/"+trace.turn+"/"+name
  let index=entries.lastIndex{$0.id==id}
  let old=index.map{entries[$0]}
  var skill=old?.skill ?? SkillEvidence(name:name)
  skill.available=availableSkills
  update(&skill)
  let detail=ActivityDetail(kind:.skill,name:name,input:skill.requested ? "$"+name:name,output:skill.instructions,source:skill.origin)
  var row=Entry(id:id,time:old?.time ?? time,cmd:name,output:"",cwd:"",status:"recorded",elapsed:"",trace:old?.trace ?? trace,started:old?.started ?? started,detail:detail)
  row.skill=skill
  if let index {entries[index]=row}
  else {
   entries.append(row)
   if entries.count>capacity {entries.removeFirst(entries.count-capacity)}
  }
 }
 func skillRequest(_ text:String,delegated:Bool,trace:Trace,time:String,started:Double?) {
  guard text.contains("$") else{return}
  for name in SkillEvidence.mentions(text,known:availableSkills,delegated:delegated) {
   recordSkill(name,trace:trace,time:time,started:started){$0.requested=true;$0.delegated=delegated}
  }
 }
 func injectedSkill(_ name:String,path:String,body:String,time:String,started:Double?) {
  recordSkill(name,trace:current,time:time,started:started){
   $0.injected=true;$0.source=ActivityMask.text(String(path.prefix(512)))
   $0.instructions=ActivityMask.pretty(body);$0.loadedAt=time
  }
 }
 func skillMessage(_ b:Obj,date:Date?) {
  let time=date?.formatted(date:.omitted,time:.standard) ?? ""
  if b["type"] as? String=="message",let content=b["content"] as? [Obj] {
   for part in content {
    guard part["type"] as? String=="input_text",let text=part["text"] as? String else{continue}
    if b["role"] as? String=="developer",text.hasPrefix("<skills_instructions>") {
     let catalog=SkillEvidence.catalogNames(text)
     if text.contains("### Available skills"){availableSkills=[]}
     availableSkills=Array(Set(availableSkills+catalog)).sorted()
     continue
    }
    guard b["role"] as? String=="user",text.hasPrefix("<skill>") else{continue}
    let pattern=#"(?s)\A<skill>\s*<name>([\w.:-]+)</name>\s*<path>([^<>\n]+/SKILL\.md)</path>\s*(.*?)\s*</skill>\s*\z"#
    guard let m=try? NSRegularExpression(pattern:pattern).firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) else{continue}
    let ns=text as NSString
    injectedSkill(ns.substring(with:m.range(at:1)),path:ns.substring(with:m.range(at:2)),body:ns.substring(with:m.range(at:3)),time:time,started:date?.timeIntervalSince1970)
   }
  }
  if b["type"] as? String=="function_call_output",b["name"] as? String=="send_message_to_thread",
     let message=b["output"] as? String,message.hasPrefix("<codex_delegation>"),
     let start=message.range(of:"<input>"),let end=message.range(of:"</input>",options:.backwards),start.upperBound<=end.lowerBound {
   skillRequest(String(message[start.upperBound..<end.lowerBound]),delegated:true,trace:current,time:time,started:date?.timeIntervalSince1970)
  }
 }
}

extension Log {
 func skillRead(_ command:Entry) {
  guard ActivityDetail.skillRead(command.cmd),!command.output.isEmpty else{return}
  let pattern=#"(?:^|[\s"'])((?:[^\s"';|&]+/)?([\w.-]+)/SKILL\.md)(?=[\s"';|&]|$)"#
  let paths=try! NSRegularExpression(pattern:pattern)
  let matches=paths.matches(in:command.cmd,range:NSRange(location:0,length:(command.cmd as NSString).length))
  for match in matches {
   let path=(command.cmd as NSString).substring(with:match.range(at:1))
   let name=(command.cmd as NSString).substring(with:match.range(at:2))
   guard let header=SkillEvidence.header(name,in:command.output) else{continue}
   let text=command.output[header.lowerBound...]
   let end=text.range(of:#"(?m)^---\r?\nname:"# ,options:.regularExpression)?.lowerBound ?? text.endIndex
   recordSkill(name,trace:command.trace,time:command.time,started:command.started){
    if !$0.readIDs.contains(command.id){$0.readIDs.append(command.id)}
    if !$0.injected {
     $0.source=ActivityMask.text(String(path.prefix(512)))
     $0.instructions=ActivityMask.pretty(String(text[..<end]))
     $0.loadedAt=command.time
    }
   }
  }
 }
 func skillReturn(_ call:Entry,result:String) {
  guard result.contains("name:") else{return}
  let reads=Set(entries.lazy.filter{$0.observedDuring==call.id}.map(\.id))
  guard !reads.isEmpty else{return}
  for i in entries.indices {
   guard let skill=entries[i].skill,entries[i].trace.turn==call.trace.turn,
         !reads.isDisjoint(with:skill.readIDs),SkillEvidence.header(skill.name,in:result) != nil else{continue}
   entries[i].skill?.returned=true
  }
 }
}
extension SkillEvidence {
 static func header(_ name:String,in text:String)->Range<String.Index>? {
  let literal=NSRegularExpression.escapedPattern(for:name)
  return text.range(of:#"(?m)^name:[ \t]*["']?"#+literal+#"["']?[ \t]*\r?$"#,options:.regularExpression)
 }
}
