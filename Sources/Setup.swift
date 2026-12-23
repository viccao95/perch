import AppKit
import SwiftUI

final class UpdateCenter:ObservableObject {
 static let enabled="perch.updates.daily"
 private let last="perch.updates.checked"
 let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.0.0"
 @Published var message=tr("尚未检查","Not checked yet")
 @Published var release:Release?
 private var cachedVersion:String?
 @Published var busy=false
 @Published var manual=false
 var title:String {
  if let v=release?.version ?? cachedVersion {return tr("发现新版本 ","Update available · ")+v}
  return tr("检查更新…","Check for updates…")
 }
 func schedule(){
  UserDefaults.standard.register(defaults:[Self.enabled:true])
  Timer.scheduledTimer(withTimeInterval:3600,repeats:true){[weak self] _ in self?.check()}
  if let date=UserDefaults.standard.object(forKey:last) as? Date {
   message=tr("上次检查尝试 · ","Last check attempt · ")+date.formatted()
  }
  if let v=UserDefaults.standard.string(forKey:"perch.updates.available"),
     Release(tag_name:"v"+v,draft:false,prerelease:false,assets:[]).newer(than:version) {
   cachedVersion=v
   message=tr("发现新版本，请重新检查 · ","Update available. Check again · ")+v
   manual=true
  }
  check()
 }
 func check(force:Bool=false){
  let defaults=UserDefaults.standard
  guard !busy,force || UpdatePolicy.due(last:defaults.object(forKey:last) as? Date,enabled:defaults.bool(forKey:Self.enabled)) else{return}
  defaults.set(Date(),forKey:last)
  release=nil;manual=false
  busy=true;message=tr("正在检查 GitHub 稳定版…","Checking GitHub for stable releases…")
  Task { @MainActor in
   defer{busy=false}
   do{
    let found=try await Release.fetch()
    release=found.flatMap{$0.newer(than:version) ? $0:nil}
    cachedVersion=nil
    defaults.set(release?.version,forKey:"perch.updates.available")
    if let release {
     manual=release.package==nil || Installer.signer(Bundle.main.bundleURL)==nil
     message=title+(manual ? tr(" · 需手动安装"," · Manual install"):"")
    }else{
     message=found==nil ? tr("尚无公开稳定版","No stable release published"):tr("未发现更新的稳定版","No newer stable release")
    }
   }catch{manual=true;message=tr("检查失败，请检查网络后重试","Check failed. Check your connection and retry.")}
  }
 }
 func install(_ model:Model){
  guard !busy else{return}
  if manual {NSWorkspace.shared.open(Release.page);return}
  guard let release,askLocal(title,tr("下载并验证安装包。验证通过后将保留旧版并重启 Perch。","Download and verify the disk image. Perch will keep a backup and restart after verification."),tr("更新并重启","Update and restart")) else{return}
  busy=true;message=tr("正在下载并验证…","Downloading and verifying…")
  Task { @MainActor in
   defer{busy=false}
   let current=Bundle.main.bundleURL
   do{
    let backup=try await release.prepare(current:current)
    guard !model.anyDirty,!model.dev.hasDrafts,!model.dev.saving,
          model.shells.tabs.allSatisfy({$0.status.hasPrefix(tr("已退出","Exited"))}) else{
     try? FileManager.default.removeItem(at:backup)
     message=tr("请先保存草稿并结束终端任务，再重试。","Save drafts and close terminal jobs before retrying.")
     return
    }
    try Installer.swap(current,backup)
    let relaunch=Process()
    relaunch.executableURL=URL(fileURLWithPath:"/bin/sh")
    let script=#"""
    while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
    /usr/bin/open "$2" && exit 0
    failed="${3%/*}/Failed.app"
    /bin/mv "$2" "$failed" || exit 1
    /bin/mv "$3" "$2" || /bin/mv "$failed" "$2"
    /usr/bin/open "$2"
    """#
    relaunch.arguments=["-c",script,"perch",String(getpid()),current.path,backup.path]
    do{try relaunch.run()}catch{try Installer.swap(current,backup);throw error}
    NSApp.terminate(nil)
   }catch{
    manual=true
    message=tr("未能安全安装。请在发布页检查签名和版本。","Could not install safely. Review the release and signing identity.")
   }
  }
 }
}

struct SetupView:View {
 @ObservedObject var updates:UpdateCenter
 let model:Model
 var sample=false
 @AppStorage(UpdateCenter.enabled) private var daily=true
 @State private var access=false
 @State private var waiting=false
 private func refresh(){access = !sample && AXIsProcessTrusted()}
 private func row(_ symbol:String,_ label:String,_ note:String,_ action:String,_ id:String,_ run:@escaping ()->Void)->some View {
  HStack(alignment:.top,spacing:12){
   Image(systemName:symbol).foregroundStyle(blue).font(.system(size:18)).frame(width:23)
   VStack(alignment:.leading,spacing:4){
    Text(label).font(.system(size:13,weight:.semibold))
    Text(note).font(.system(size:12)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
   }
   Spacer(minLength:2)
   Button(action,action:run).accessibilityIdentifier("perch.setup."+id)
  }
 }
 var body:some View {
  VStack(alignment:.leading,spacing:15){
   HStack(spacing:12){
    Image(nsImage:sample ? NSImage(contentsOfFile:"Assets/Perch.png") ?? NSImage():NSApp.applicationIconImage).resizable().frame(width:52,height:52)
    VStack(alignment:.leading,spacing:3){
     Text(tr("欢迎使用 Perch","Welcome to Perch")).font(.title2.bold())
     Text(tr("点击菜单栏的小鸟可重新打开设置。","Click the menu bar bird to return here.")).foregroundStyle(.secondary)
    }
    Spacer()
    Text(updates.version).font(.caption).foregroundStyle(.secondary)
   }
   Divider()
   row("folder",tr("打开本机项目","Open a local project"),tr("在 Codex 中打开对话，或手动选择项目目录。","Open a conversation in Codex or select a project folder manually."),tr("选取目录","Choose folder"),"folder"){model.add()}
   row(access ? "checkmark.circle.fill":"macwindow",access ? tr("已允许辅助功能","Accessibility enabled"):tr("跟随 Codex 窗口 · 可选","Follow Codex windows · Optional"),
    access ? tr("可以读取窗口信息以跟随位置和对话。","Perch can read window information to follow the window and chat."):tr("允许 Perch 读取窗口信息以跟随对话。请在“隐私与安全性 → 辅助功能”中开启 Perch，也可跳过。","Allow Perch to read window information for tracking. Enable Perch in Privacy & Security → Accessibility, or skip this step."),
    access ? tr("已开启","Enabled"):tr("打开设置","Open settings"),"access"){model.requestTracking()}.disabled(access)
   row("server.rack",tr("SSH 开发机 · 可选","SSH workspace · Optional"),tr("使用已有 SSH 别名。保存后重启，首次编辑前请核对项目路径。","Use an existing SSH alias. Restart after saving and verify the folder before editing."),tr("配置","Configure"),"ssh"){editWorkspace()}
   row("waveform.path.ecg",tr("查看工作流","Inspect Flow"),tr("默认读取已有记录。实时输出需要单独审核 Hook，可能改变命令审批。","History works by default. Live output requires a separately trusted hook that can affect approvals."),tr("打开","Open"),"flow"){
    model.openFlow()
    if model.panel.isVisible {model.guide?.close()}else{waiting=true}
   }
   if waiting {Text(tr("请先显示 Codex 窗口，再打开工作流。","Show a Codex window first, then open Flow.")).foregroundStyle(.secondary)}
   Divider()
   HStack{
    Toggle(tr("每天检查稳定版","Check daily for stable releases"),isOn:$daily).toggleStyle(.switch).controlSize(.small)
    Spacer()
    Button(tr("检查更新","Check now")){updates.check(force:true)}.disabled(updates.busy).accessibilityIdentifier("perch.setup.check")
   }
   Text(updates.message).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true).accessibilityIdentifier("perch.setup.status")
   HStack{
    if updates.manual || updates.release != nil {
     Button(updates.manual ? tr("查看发布页","View releases"):tr("更新并重启…","Update and restart…")){updates.install(model)}.disabled(updates.busy)
    }
    Spacer()
    Button(tr("完成","Done")){model.guide?.close()}.keyboardShortcut(.defaultAction).accessibilityIdentifier("perch.setup.done")
   }
  }.padding(23).frame(width:500).onAppear{refresh()}
   .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in refresh()}
 }
}

extension Model {
 func openFlow(){
  if hidden {hidden=false}
  if page==4 {dev.section=0;show(4)}else{show(3)}
 }
 func requestTracking(){
  let key=kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
  _=AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
  NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
 }
 func showSetup(){
  if guide==nil {
   let view=SetupView(updates:updates,model:self)
   let window=NSWindow(contentViewController:NSHostingController(rootView:view))
   window.styleMask=[.titled,.closable]
   window.title=tr("Perch · 使用引导与更新","Perch · Setup & Updates")
   window.isReleasedWhenClosed=false
   window.center();guide=window
  }
  NSApp.activate(ignoringOtherApps:true)
  guide?.makeKeyAndOrderFront(nil)
 }
 func startSetup(){
  let pref=UserDefaults.standard,key="perch.setup.seen"
  let first=UpdatePolicy.welcome(seen:pref.bool(forKey:key),configured:!roots.isEmpty || pref.data(forKey:Workspace.key) != nil)
  pref.set(true,forKey:key)
  updates.schedule()
  if first || CommandLine.arguments.contains("--show-setup") {showSetup()}
 }
}
