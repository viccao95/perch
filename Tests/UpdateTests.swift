import Foundation
@main struct UpdateTests {
 static func main() throws {
  let version="1.10.0"
  let name="Perch-1.10.0-arm64.dmg"
  let link="https://github.com/viccao95/perch/releases/download/v1.10.0/"+name
  let digest="sha256:"+String(repeating:"a",count:64)
  func release(_ url:String,_ preview:Bool=false,_ hash:String?=nil)throws->Release {
   let data=try JSONSerialization.data(withJSONObject:["tag_name":"v"+version,"draft":false,"prerelease":preview,"assets":[["name":name,"browser_download_url":url,"digest":hash ?? digest]]])
   return try JSONDecoder().decode(Release.self,from:data)
  }
  let good=try release(link),other=try release("https://example.org/"+name),preview=try release(link,true)
  precondition(good.newer(than:"1.9.9") && !good.newer(than:version) && !good.newer(than:"2.0.0"))
  precondition(!preview.newer(than:"1.0.0") && other.package==nil && good.package != nil)
  let malformed=try release(link,false,"sha256:abc")
  precondition(malformed.package==nil)
  let valid=try release(link,false,"sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
  precondition(valid.matches(Data()) && !valid.matches(Data([0])))
  precondition(!good.matches(Data("wrong".utf8)))
  let now=Date()
  precondition(UpdatePolicy.due(last:nil,enabled:true,now:now))
  precondition(!UpdatePolicy.due(last:nil,enabled:false,now:now))
  precondition(!UpdatePolicy.due(last:now,enabled:true,now:now))
  precondition(UpdatePolicy.due(last:now.addingTimeInterval(-86400),enabled:true,now:now))
  precondition(UpdatePolicy.welcome(seen:false,configured:false))
  precondition(!UpdatePolicy.welcome(seen:true,configured:false))
  precondition(!UpdatePolicy.welcome(seen:false,configured:true))
  if CommandLine.arguments.count==4 {
   let current=URL(fileURLWithPath:CommandLine.arguments[1]),image=URL(fileURLWithPath:CommandLine.arguments[2])
   let dir=current.deletingLastPathComponent()
   let candidate=try Installer.stage(image:image,current:current,version:"1.0.0",directory:dir)
   precondition(Installer.accepts(candidate,current:current,version:"1.0.0"))
   precondition(!Installer.accepts(candidate,current:current,version:"1.0.1"))
   precondition(!Installer.accepts(URL(fileURLWithPath:CommandLine.arguments[3]),current:current,version:"1.0.0"))
   try Installer.swap(current,candidate)
   precondition(Installer.version(current)=="1.0.0")
   try Installer.swap(current,candidate)
   precondition(Installer.version(current)=="0.13.0")
   print("Signed image, wrong signer, version mismatch, swap and rollback passed")
  }
  print("Release selection passed")
 }
}
