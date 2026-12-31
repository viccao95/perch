import Foundation

@main struct RepositoryTests {
 static func main() throws {
  for origin in ["https://github.com/example/demo.git","git@github.com:example/demo.git","ssh://git@ssh.github.com:443/example/demo.git","https://user:secret@github.com/example/demo.git?token=ignore#ref"] {
   let site=RepositorySite(origin)!
   precondition(site.github && site.base.absoluteString=="https://github.com/example/demo")
   precondition(site.runs.path=="/example/demo/actions" && site.reviews.path=="/example/demo/pulls")
   precondition(site.branch("fix/typo")?.path=="/example/demo/tree/fix/typo")
  }
  let generic=RepositorySite("ssh://git@forge.example.org/a/b.git")!
  precondition(!generic.github && !generic.gitlab && generic.base.absoluteString=="https://forge.example.org/a/b")
  precondition(RepositorySite("https://gitlab.com/a/b.git")?.gitlab==true)
  let gitlab=RepositorySite("git@gitlab.example.org:team/backend/api.git")!
  precondition(!gitlab.github && gitlab.reviews.path=="/team/backend/api/-/merge_requests")
  precondition(gitlab.runs.path=="/team/backend/api/-/pipelines")
  precondition(RepositorySite("file:///tmp/local.git")==nil)
  precondition(RepositorySite("https://github.com/a/%2e%2e/b")==nil)
  let temp=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
  defer{try? fm.removeItem(at:temp)}
  for path in ["projects/a/.git","b/.git","b/sub/.git","node_modules/b/.git","folder/sub/deep/.git"] {
   try fm.createDirectory(at:temp.appendingPathComponent(path),withIntermediateDirectories:true)
  }
  for path in ["b","b/sub","projects/a"] {
   precondition(git(temp,["init","-q",path]).0)
  }
  try fm.createDirectory(at:temp.appendingPathComponent(".git"),withIntermediateDirectories:true)
  try fm.createSymbolicLink(at:temp.appendingPathComponent("alias"),withDestinationURL:temp.appendingPathComponent("b"))
  precondition(RepositoryDiscovery.roots(temp).map{$0.lastPathComponent}==["b","a"])
  precondition(RepositoryDiscovery.roots(temp.appendingPathComponent("b/sub/.git")).first?.lastPathComponent=="sub")
  precondition(git(temp,["init","-q"]).0)
  let group=temp.appendingPathComponent("projects")
  try fm.createDirectory(at:group.appendingPathComponent(".git"),withIntermediateDirectories:true)
  precondition(RepositoryDiscovery.roots(group).map{$0.lastPathComponent}==["a"])
  if let path=CommandLine.arguments.dropFirst().first {
   let roots=RepositoryDiscovery.roots(URL(fileURLWithPath:path))
   for r in roots.map(Repo.init(validated:)) {print(r.name,r.branch,r.changes.count,r.site?.base.absoluteString ?? "local")}
  }
  print("Repository discovery and links passed")
 }
}
