import Foundation
import CryptoKit

// Replace only the GitHub transport. Keep the release parser, digest, mount,
// code-signature checks, on-disk swap and executable real.
final class Fixture: URLProtocol {
 static var image=Data()
 static var metadata=Data()
 static var downloads=0
 override class func canInit(with request:URLRequest)->Bool {true}
 override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
 override func startLoading(){
  let url=request.url!
  let isMetadata=url==Release.latest
  precondition(isMetadata || url.absoluteString=="https://github.com/viccao95/perch/releases/download/v1.0.0/Perch-1.0.0-arm64.dmg")
  if !isMetadata {Self.downloads+=1}
  let data=isMetadata ? Self.metadata:Self.image
  let response=HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:["Content-Length":String(data.count)])!
  client!.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
  client!.urlProtocol(self,didLoad:data)
  client!.urlProtocolDidFinishLoading(self)
 }
 override func stopLoading(){}
}
@main struct UpdateIntegration {
 static func main() async throws {
  let fm=FileManager.default
  let dir=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString,isDirectory:true)
  try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
  let app=dir.appendingPathComponent("Perch.app",isDirectory:true)
  try fm.copyItem(at:URL(fileURLWithPath:CommandLine.arguments[1]),to:app)
  precondition(Installer.version(app)=="0.13.0")
  let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))
  let hash=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
  let name="Perch-1.0.0-arm64.dmg"
  Fixture.metadata=try JSONSerialization.data(withJSONObject:["tag_name":"v1.0.0","draft":false,"prerelease":false,"assets":[["name":name,"browser_download_url":Release.page.absoluteString+"/download/v1.0.0/"+name,"digest":"sha256:"+hash]]])
  let config=URLSessionConfiguration.ephemeral
  config.protocolClasses=[Fixture.self]
  let release=try await Release.fetch(configuration:config)!
  precondition(release.newer(than:"0.13.0") && Fixture.downloads==0)
  Fixture.image=data+Data([0])
  do{_=try await release.prepare(current:app,configuration:config);fatalError("Bad digest accepted")}
  catch Installer.Failure.invalid {}
  precondition(Installer.version(app)=="0.13.0" && Fixture.downloads==1)
  Fixture.image=data
  let backup=try await release.prepare(current:app,configuration:config)
  precondition(Fixture.downloads==2)
  try Installer.swap(app,backup)
  precondition(Installer.version(app)=="1.0.0" && Installer.version(backup)=="0.13.0")
  let process=Process(),pipe=Pipe()
  process.executableURL=app.appendingPathComponent("Contents/MacOS/Perch")
  process.arguments=["--version"];process.standardOutput=pipe
  try process.run();process.waitUntilExit()
  precondition(process.terminationStatus==0 && pipe.fileHandleForReading.readDataToEndOfFile()==Data("1.0.0\n".utf8))
  try Installer.swap(app,backup)
  precondition(Installer.version(app)=="0.13.0")
  try fm.removeItem(at:app)
  try fm.removeItem(at:backup)
  rmdir(backup.deletingLastPathComponent().appendingPathComponent("volume").path)
  rmdir(backup.deletingLastPathComponent().path);rmdir(dir.path)
  print("Fixture discovery, no eager download, tamper rejection, signed swap, binary launch and rollback passed")
 }
}
