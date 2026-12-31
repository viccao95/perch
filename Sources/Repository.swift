import Foundation

enum RepositoryDiscovery {
 static func isRepo(_ url:URL)->Bool {
  let marker=url.appendingPathComponent(".git")
  guard let values=try? marker.resourceValues(forKeys:[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey]) else{return false}
  guard values.isSymbolicLink != true && (values.isDirectory==true || values.isRegularFile==true) else{return false}
  // An empty prefix identifies the worktree root even under macOS path aliases.
  let (ok,result)=git(url,["rev-parse","--is-inside-work-tree","--show-prefix"])
  return ok && result=="true\n\n"
 }

 // Prefer the containing repository. For a workspace, stop at the first repo on each path.
 static func roots(_ root:URL, includeParent:Bool=true)->[URL] {
  var candidate=root
  repeat {
   if isRepo(candidate) {return [candidate]}
   if !includeParent || candidate.path=="/" || fm.fileExists(atPath:candidate.appendingPathComponent(".git").path) {break}
   candidate=candidate.deletingLastPathComponent()
  } while !candidate.path.isEmpty
  guard root.path != "/",root.path != fm.homeDirectoryForCurrentUser.path else{return []}
  let excluded:Set<String>=["node_modules","vendor","target","DerivedData","build","dist","__pycache__","Pods"]
  let keys:Set<URLResourceKey>=[.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]
  func folders(_ dir:URL)->[URL] {
   let entries=(try? fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:Array(keys),options:.skipsHiddenFiles)) ?? []
   return entries.filter{
    guard !excluded.contains($0.lastPathComponent),let v=try? $0.resourceValues(forKeys:keys) else{return false}
    return v.isDirectory==true && v.isSymbolicLink==false && v.isPackage != true
   }.sorted{$0.path<$1.path}
  }
  var result=[URL](),parents=[URL]()
  for dir in folders(root) {
   if isRepo(dir) {result.append(dir)} else if parents.count<128 {parents.append(dir)}
   if result.count==40 {return result}
  }
  for parent in parents {
   for dir in folders(parent) where isRepo(dir) {
    result.append(dir)
    if result.count==40 {return result}
   }
  }
  return result
 }
}

struct RepositorySite:Equatable {
 let base:URL
 let github:Bool
 var gitlab:Bool {host=="gitlab.com" || host.hasPrefix("gitlab.") || host=="www.gitlab.com"}
 var host:String {base.host ?? ""}
 var reviews:URL {base.appendingPathComponent(github ? "pulls":"-/merge_requests")}
 var runs:URL {base.appendingPathComponent(github ? "actions":"-/pipelines")}
 var issues:URL {base.appendingPathComponent(github ? "issues":"-/issues")}
 func branch(_ name:String)->URL? {
  guard !name.isEmpty,!name.hasPrefix("HEAD"),!name.split(separator:"/").contains("..") else{return nil}
  return base.appendingPathComponent(github ? "tree":"-/tree").appendingPathComponent(name)
 }
 init?(_ origin:String){
  var text=origin.trimmingCharacters(in:.whitespacesAndNewlines)
  if !text.contains("://") {
   guard let split=text.firstIndex(of:":"),!text[..<split].contains("/") else{return nil}
   text="ssh://"+text[..<split]+"/"+text[text.index(after:split)...]
  }
  guard let parts=URLComponents(string:text),let scheme=parts.scheme?.lowercased(),
        ["https","http","ssh","git"].contains(scheme),var host=parts.host?.lowercased(),
        host.range(of:"^[a-z0-9][a-z0-9.-]*$",options:.regularExpression) != nil else{return nil}
  if host=="ssh.github.com" && scheme=="ssh" {host="github.com"}
  github=host=="github.com" || host=="www.github.com" || host.hasPrefix("github.")
  var path=parts.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
  if path.hasSuffix(".git"){path.removeLast(4)}
  let names=path.components(separatedBy:"/")
  guard names.count>=2,!names.contains(where:{$0.isEmpty || $0=="." || $0==".."}),!path.contains("\\"),
        path.rangeOfCharacter(from:.controlCharacters)==nil else{return nil}
  var clean=URLComponents()
  clean.scheme=scheme=="http" && host != "github.com" ? "http":"https"
  clean.host=host
  if scheme=="http" || scheme=="https" {clean.port=parts.port}
  clean.path="/"+path
  guard let url=clean.url else{return nil}
  base=url
 }
}
