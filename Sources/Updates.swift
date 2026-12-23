import Foundation
import CryptoKit
import Security

struct Release:Decodable {
 static let page=URL(string:"https://github.com/viccao95/perch/releases")!
 static let latest=URL(string:"https://api.github.com/repos/viccao95/perch/releases/latest")!
 struct Asset:Decodable {
  let name:String,browser_download_url:String,digest:String?
 }
 let tag_name:String,draft:Bool,prerelease:Bool,assets:[Asset]
 var version:String {String(tag_name.dropFirst())}
 private static func numbers(_ text:String)->[Int]? {
  let parts=text.components(separatedBy:".").compactMap(Int.init)
  guard parts.count==3,parts.allSatisfy({$0>=0}),parts.map(String.init).joined(separator:".")==text else{return nil}
  return parts
 }
 func newer(than current:String)->Bool {
  guard !draft,!prerelease,tag_name.hasPrefix("v"),let a=Self.numbers(current),let b=Self.numbers(version) else{return false}
  return a.lexicographicallyPrecedes(b)
 }
 var package:Asset? {
  let file="Perch-"+version+"-arm64.dmg"
  return assets.first{
   $0.name==file && $0.browser_download_url==Self.page.absoluteString+"/download/"+tag_name+"/"+file &&
   $0.digest?.range(of:#"\Asha256:[a-f0-9]{64}\z"#,options:.regularExpression) != nil
  }
 }
}

extension Release {
 func matches(_ data:Data)->Bool {
  guard let digest=package?.digest else{return false}
  return digest=="sha256:"+SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
 }
}

enum UpdatePolicy {
 static func welcome(seen:Bool,configured:Bool)->Bool {!seen && !configured}
 static func due(last:Date?,enabled:Bool,now:Date=Date())->Bool {
  enabled && (last.map{now.timeIntervalSince($0)>=86400 || now<$0} ?? true)
 }
}

enum Installer {
 enum Failure:Error {case invalid}
 static func version(_ app:URL)->String? {
  guard let info=NSDictionary(contentsOf:app.appendingPathComponent("Contents/Info.plist")),
        info["CFBundleIdentifier"] as? String=="app.perch.desktop" else{return nil}
  return info["CFBundleShortVersionString"] as? String
 }
 static func signer(_ url:URL)->Data? {
  var code:SecStaticCode?,info:CFDictionary?
  guard SecStaticCodeCreateWithPath(url as CFURL,[],&code)==errSecSuccess,let code,
        SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&info)==errSecSuccess,
        let cert=(info as? [String:Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate],
        let leaf=cert.first else{return nil}
  return SecCertificateCopyData(leaf) as Data
 }
 private static func run(_ path:String,_ args:[String])throws {
  let p=Process()
  p.executableURL=URL(fileURLWithPath:path);p.arguments=args
  p.standardInput=FileHandle.nullDevice;p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
  try p.run();p.waitUntilExit()
  if p.terminationStatus != 0 {throw Failure.invalid}
 }
 static func accepts(_ candidate:URL,current:URL,version expected:String)->Bool {
  guard let identity=signer(current),version(candidate)==expected,
        candidate.resolvingSymlinksInPath().standardizedFileURL==candidate.standardizedFileURL,
        signer(candidate)==identity else{return false}
  do {
   for app in [current,candidate] {
    try run("/usr/bin/codesign",["--verify","--deep","--strict","-R=identifier \"app.perch.desktop\"",app.path])
   }
   return true
  }catch{return false}
 }
 static func stage(image:URL,current:URL,version:String,directory:URL)throws->URL {
  let fm=FileManager.default,mount=directory.appendingPathComponent("volume",isDirectory:true)
  try fm.createDirectory(at:mount,withIntermediateDirectories:false)
  try run("/usr/bin/hdiutil",["attach","-readonly","-nobrowse","-noautoopen","-mountpoint",mount.path,image.path])
  defer{try? run("/usr/bin/hdiutil",["detach",mount.path])}
  let source=mount.appendingPathComponent("Perch.app",isDirectory:true)
  let copy=directory.appendingPathComponent("Previous.app",isDirectory:true)
  guard accepts(source,current:current,version:version) else{throw Failure.invalid}
  try fm.copyItem(at:source,to:copy)
  guard accepts(copy,current:current,version:version) else{throw Failure.invalid}
  return copy
 }
 static func swap(_ current:URL,_ candidate:URL)throws {
  guard renamex_np(current.path,candidate.path,UInt32(RENAME_SWAP))==0 else{throw Failure.invalid}
 }
}

extension Release {
 static func fetch(configuration:URLSessionConfiguration = .ephemeral) async throws->Release? {
  let session=URLSession(configuration:configuration)
  defer{session.finishTasksAndInvalidate()}
  var request=URLRequest(url:latest,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:18)
  request.setValue("Perch-macOS",forHTTPHeaderField:"User-Agent")
  let (data,response)=try await session.data(for:request)
  guard let http=response as? HTTPURLResponse,http.url==latest else{throw Installer.Failure.invalid}
  if http.statusCode==404 {return nil}
  guard http.statusCode==200 else{throw URLError(.badServerResponse)}
  return try JSONDecoder().decode(Release.self,from:data)
 }
 func prepare(current:URL,configuration:URLSessionConfiguration = .ephemeral) async throws->URL {
  guard let installed=Installer.version(current),newer(than:installed),let asset=package,
        let url=URL(string:asset.browser_download_url),Installer.signer(current) != nil else{throw Installer.Failure.invalid}
  let session=URLSession(configuration:configuration)
  defer{session.finishTasksAndInvalidate()}
  let (file,response)=try await session.download(from:url)
  defer{try? FileManager.default.removeItem(at:file)}
  guard let http=response as? HTTPURLResponse,http.statusCode==200,http.url?.scheme=="https",
        ["github.com","release-assets.githubusercontent.com","objects.githubusercontent.com"].contains(http.url?.host ?? ""),
        matches(try Data(contentsOf:file,options:.mappedIfSafe)) else{throw Installer.Failure.invalid}
  let folder=current.deletingLastPathComponent().appendingPathComponent(".Perch-backup-"+UUID().uuidString,isDirectory:true)
  try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
  do{return try Installer.stage(image:file,current:current,version:version,directory:folder)}
  catch{
   // Never recursively delete a mount point, even if detaching failed.
   try? FileManager.default.removeItem(at:folder.appendingPathComponent("Previous.app"))
   rmdir(folder.appendingPathComponent("volume").path);rmdir(folder.path)
   throw error
  }
 }
}
