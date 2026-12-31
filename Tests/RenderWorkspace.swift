import SwiftUI

// Render detached views with a fictional workspace. No app delegate or SSH client.
@main struct RenderWorkspace {
 @MainActor static func main() throws {
  NSApplication.shared.setActivationPolicy(.prohibited)
  let workspace=Workspace(host:"orbit-dev",root:"/srv/orbit")
  precondition(Workspace.current==workspace)
  let model=Model()
  func snap<V:View>(_ name:String,@ViewBuilder content:()->V)throws {
   let view=NSHostingView(rootView:VStack(alignment:.leading,spacing:12){
    HStack{Image(systemName:"server.rack");Text("orbit-dev").bold();Text("SSH").foregroundStyle(.secondary);Spacer();Text("Orbit")}
    Divider()
    content()
   }.font(.system(size:14)).buttonStyle(.plain).controlSize(.small).padding(16)
    .frame(width:322,alignment:.leading).environmentObject(model).background(Color(nsColor:.windowBackgroundColor)))
   view.appearance=NSAppearance(named:.aqua)
   view.frame.size=view.fittingSize
   view.layoutSubtreeIfNeeded()
   let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
   view.cacheDisplay(in:view.bounds,to:rep)
   let path="build/acceptance/"+InterfaceLanguage.preference+"-"+name+".png"
   try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path))
  }
  let api=Place(remote:true,path:"/srv/orbit/orbit-api")
  func repos()->some View {
   VStack(spacing:5){
    GitPanel(place:api,site:nil,branch:"fix/timeout",count:1,expanded:false)
    Divider()
    GitPanel(place:Place(remote:true,path:"/srv/orbit/orbit-web"),site:nil,branch:"main",count:2,expanded:false)
    Divider()
    GitPanel(place:Place(remote:true,path:"/srv/orbit/orbit-docs"),site:nil,branch:"main",count:0,expanded:false)
   }
  }
  try snap("repos"){repos()}
  let patch="--- a/config.yml\n+++ b/config.yml\n@@ -1,3 +1,3 @@\n api:\n-  timeout: 5\n+  timeout: 15\n   retries: 2"
  try snap("patch"){
   GitPanel(place:api,site:nil,branch:"fix/timeout",count:1,info:Answer(revision:"demo"),selected:Change(code:" M",path:"config.yml"),patch:Answer(message:patch,hunks:1),expanded:true)
  }
  try snap("edit"){
   Text("config.yml").bold()
   HStack{EditorMode(diff:.constant(false));Spacer();Button(tr("保存到开发机","Save to remote")){}.buttonStyle(.borderedProminent)}
   RemoteEditor(text:.constant("api:\n  timeout: 15\n  retries: 3"),path:"config.yml",model:model).frame(height:114)
  }
  model.upload.target="/srv/orbit/inbox"
  for done in [false,true]{
   if done {
    model.upload.paths=["retry.json","fixtures"].map{model.upload.target+"/"+$0}
    model.upload.message=tr("已上传 2 项","Uploaded 2 items")
   }
   try snap(done ? "copied":"drop"){
    UploadBar(upload:model.upload)
    repos()
   }
  }
 }
}
