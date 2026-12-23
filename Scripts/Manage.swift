import AppKit

@main struct Manage {
 static func fail(_ reason:String)->Never {
  fputs(reason+"\n",stderr)
  exit(1)
 }
 static func running(_ app:URL)->NSRunningApplication? {
  NSRunningApplication.runningApplications(withBundleIdentifier:"app.perch.desktop")
   .first{$0.bundleURL?.resolvingSymlinksInPath().path==app.path && !$0.isTerminated}
 }
 static func quit(_ app:URL){
  guard let old=running(app) else{return}
  guard old.terminate() else{fail("Could not quit Perch. No changes made.")}
  for _ in 0..<150 {
   RunLoop.current.run(until:Date().addingTimeInterval(0.1))
   if old.isTerminated && running(app)==nil {return}
  }
  fail("Perch is still running. Save your work and retry.")
 }
 static func launch(_ app:URL)->Bool {
  let open=Process()
  open.executableURL=URL(fileURLWithPath:"/usr/bin/open")
  var arguments=["-g",app.path]
  if ProcessInfo.processInfo.environment["PERCH_CHECK_STARTUP"]=="1" {
   arguments += ["--args","--check-startup","--show-activity"]
  }
  open.arguments=arguments
  do {try open.run();open.waitUntilExit()}catch{return false}
  guard open.terminationStatus==0 else{return false}
  for _ in 0..<100 {
   RunLoop.current.run(until:Date().addingTimeInterval(0.1))
   if let process=running(app),process.isFinishedLaunching {
    RunLoop.current.run(until:Date().addingTimeInterval(2))
    return !process.isTerminated
   }
  }
  return false
 }
 static func main(){
  do {try manage()}catch{fail(error.localizedDescription)}
 }
 static func manage() throws {
  let args=CommandLine.arguments
  let app=URL(fileURLWithPath:args[2],isDirectory:true)
  let fm=FileManager.default
  let existing=args[3] != "absent"
  func verifyTarget() throws {
   if !existing {
    guard !fm.fileExists(atPath:app.path) else{fail("Destination changed. Retry.")}
    return
   }
   var info=stat()
   guard lstat(app.path,&info)==0, "\(info.st_dev):\(info.st_ino)"==args[3],
         app.resolvingSymlinksInPath().path==app.path else{fail("Destination changed. Retry.")}
   let check=Process()
   check.executableURL=URL(fileURLWithPath:"/usr/bin/codesign")
   check.arguments=["--verify","--strict","--deep","-R=identifier \"app.perch.desktop\" and certificate leaf = H\""+args[4]+"\"",app.path]
   try check.run();check.waitUntilExit()
   guard check.terminationStatus==0 else{fail("Signature changed. Retry.")}
  }
  try verifyTarget()
  if args[1]=="uninstall" {
   quit(app)
   try verifyTarget()
   try fm.trashItem(at:app,resultingItemURL:nil)
   print("Moved to Trash. Preferences and signing identity preserved.")
   return
  }
  let candidate=URL(fileURLWithPath:args[5],isDirectory:true)
  let start=args[6]=="yes"
  guard let version=Installer.version(candidate) else{fail("Invalid Perch build.")}
  if start && NSRunningApplication.runningApplications(withBundleIdentifier:"app.perch.desktop")
    .contains(where:{$0.bundleURL?.resolvingSymlinksInPath().path != app.path}) {
   fail("Another Perch path is running. Use --app with that path.")
  }
  if existing {
   guard Installer.accepts(candidate,current:app,version:version) else{fail("Signature mismatch.")}
   if !start && running(app) != nil {fail("Quit Perch before using --no-launch.")}
   quit(app)
   try verifyTarget()
   try Installer.swap(app,candidate)
   print("Backup: "+candidate.path)
  }else{
   try fm.moveItem(at:candidate,to:app)
  }
  if start && !launch(app) {
   guard running(app)==nil else{fail("Launch not confirmed. Check the running app before restoring.")}
   if existing {
    try Installer.swap(app,candidate)
    _=launch(app)
    fail("Launch failed. Previous app restored.")
   }
   try fm.moveItem(at:app,to:candidate)
   fail("Launch failed. Build retained in "+candidate.path)
  }
  if !existing {rmdir(candidate.deletingLastPathComponent().path)}
  print("Installed "+version+" at "+app.path)
 }
}
