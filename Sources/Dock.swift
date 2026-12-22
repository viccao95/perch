import AppKit
import SwiftUI
import ServiceManagement
import Carbon.HIToolbox

enum BackgroundMode:Equatable {
 case track,hold,hide,wait
 static func resolve(front:Bool,pinned:Bool,visible:Bool,initial:Bool)->Self {
  if front {return .track}
  if !pinned {return .hide}
  if visible {return .hold}
  return initial ? .wait:.track
 }
}
struct Anchor {
 static func frame(_ target:CGRect,_ screen:CGRect,_ width:CGFloat,_ left:Bool)->CGRect {
  let w=min(width,screen.width),h=min(screen.height,target.height)
  let x=left ? target.minX-w-4 : target.maxX+4
  return CGRect(x:min(max(x,screen.minX),screen.maxX-w),y:min(max(target.minY,screen.minY),screen.maxY-h),width:w,height:h).integral
 }
 static func convert(_ r:CGRect,_ top:CGFloat)->CGRect {
  CGRect(x:r.minX,y:top-r.maxY,width:r.width,height:r.height)
 }
}
// Let AppKit track the pointer across displays without fighting the docking timer.
struct PanelGrip:NSViewRepresentable {
 final class Grip:NSView {
  override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
  override var mouseDownCanMoveWindow:Bool {false}
  override func resetCursorRects(){addCursorRect(bounds,cursor:.openHand)}
  override func mouseDown(with event:NSEvent){
   guard let p=window as? SidePanel,let m=NSApp.delegate as? Model else{return}
   let start=p.frame.origin
   p.trackingTitle=true
   defer {
    if p.frame.origin != start {m.free=true}
    p.trackingTitle=false
    m.position()
   }
   p.performDrag(with:event)
  }
 }
 func makeNSView(context:Context)->Grip {Grip()}
 func updateNSView(_ view:Grip,context:Context){}
}
class SidePanel:NSPanel {
 var trackingTitle=false
 override func performKeyEquivalent(with e:NSEvent)->Bool{
  if let m=NSApp.delegate as? Model {
   let mods=e.modifierFlags.intersection([.command,.option,.control,.shift])
   if mods == .command {
    switch e.charactersIgnoringModifiers {
    case "p":m.useTool(1);return true
    case "f":
     if let v=firstResponder as? NSTextView {v.usesFindBar=true;let i=NSMenuItem();i.tag=1;v.performFindPanelAction(i);return true}
    case "`":m.useTool(3);return true
    case "s":m.save();return true
    case "o":m.add();return true
    case "w":m.closeCurrent();return true
    default:break
    }
   }
   if mods == [.command,.shift],e.charactersIgnoringModifiers?.lowercased()=="f"{m.useTool(2);return true}
   if m.extra==0,m.page==4,m.dev.section==1,mods == .control,e.keyCode==48,let i=m.dev.visibleTabs.firstIndex(of:m.dev.file){
    m.dev.selectFile(m.dev.visibleTabs[(i+1)%m.dev.visibleTabs.count]);return true
   }
   if m.extra==0,m.page != 4,mods == .control,e.keyCode==48,let u=m.file,let idx=m.tabs.firstIndex(of:u){
    m.show(2);m.switchTab(m.tabs[(idx+1)%m.tabs.count]);return true
   }
  }
  return super.performKeyEquivalent(with:e)
 }
 override var canBecomeKey:Bool {true}
 override var canBecomeMain:Bool {false}
 override func cancelOperation(_ sender:Any?){if let m=NSApp.delegate as? Model {if m.extra != 0 {m.extra=0;m.position()}else{m.compact()}}}
}
private func notifyAX(_ observer:AXObserver,_ element:AXUIElement,_ name:CFString,_ ptr:UnsafeMutableRawPointer?){
 guard let ptr=ptr else{return}
 let m=Unmanaged<Model>.fromOpaque(ptr).takeUnretainedValue()
 m.position()
}
private func toggleHotkey(_ next:EventHandlerCallRef?,_ event:EventRef?,_ context:UnsafeMutableRawPointer?)->OSStatus {
 (NSApp.delegate as? Model)?.toggle()
 return noErr
}
private func perchMenuIcon() -> NSImage {
 let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
  NSColor.black.set()
  // Leave a transparent fold between the wing and breast at menu-bar size.
  func facet(_ points: [NSPoint]) {
   let path = NSBezierPath()
   path.move(to: points[0])
   for point in points.dropFirst() { path.line(to: point) }
   path.close()
   path.fill()
  }
  facet([.init(x:1,y:13), .init(x:11,y:1), .init(x:17,y:3),
         .init(x:13.8,y:4.5), .init(x:13.5,y:8)])
  facet([.init(x:5.5,y:12.4), .init(x:13,y:9.4), .init(x:10,y:15)])
  let frame = NSBezierPath()
  frame.move(to: .init(x:1.5,y:16.25))
  frame.line(to: .init(x:14.75,y:16.25))
  frame.line(to: .init(x:16.25,y:14.75))
  frame.line(to: .init(x:16.25,y:7.5))
  frame.lineWidth = 1.5
  frame.lineCapStyle = .round
  frame.lineJoinStyle = .round
  frame.stroke()
  return true
 }
 icon.isTemplate = true
 icon.accessibilityDescription = "Perch"
 return icon
}
extension Model:NSMenuDelegate {
 var width:CGFloat {rail ? 40 : extra==3 ? (wide ? 850:580) : extra != 0 ? 390 : (page==2 || (page==4 && dev.section==1 && !dev.file.isEmpty)) ? 620:max(300,CGFloat(sideWidth))}
 func boot(){
  let p=SidePanel(contentRect:CGRect(x:0,y:0,width:300,height:680),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
  panel=p;p.isReleasedWhenClosed=false;p.hidesOnDeactivate=false;p.level = .normal
  p.isMovable=true;p.isMovableByWindowBackground=false;p.isOpaque=false;p.backgroundColor = .clear;p.hasShadow=true
  p.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary,.ignoresCycle]
  let host=NSHostingView(rootView:Sidebar().environmentObject(self).environment(\.locale,InterfaceLanguage.locale))
  host.sizingOptions=[];p.contentView=host
  let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
  tray=item;item.button?.image=perchMenuIcon()
  quota.start(item)
  let menu=NSMenu();menu.delegate=self;item.menu=menu
  var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
  InstallEventHandler(GetApplicationEventTarget(),toggleHotkey,1,&type,nil,nil)
  let id=EventHotKeyID(signature:0x50524348,id:1)
  hotOK=RegisterEventHotKey(UInt32(kVK_ANSI_B),UInt32(cmdKey|optionKey),id,GetApplicationEventTarget(),0,&hot)==noErr
  appearance()
  let nc=NSWorkspace.shared.notificationCenter
  for n in [NSWorkspace.didActivateApplicationNotification,NSWorkspace.didHideApplicationNotification,NSWorkspace.didTerminateApplicationNotification,NSWorkspace.activeSpaceDidChangeNotification] {
   nc.addObserver(self,selector:#selector(position),name:n,object:nil)
  }
  NotificationCenter.default.addObserver(self,selector:#selector(position),name:NSApplication.didChangeScreenParametersNotification,object:nil)
  Timer.scheduledTimer(withTimeInterval:0.06,repeats:true){[weak self] _ in
   guard let self=self,!self.hidden else{return}
   if (self.panel.isVisible && (self.axObserver==nil || self.counter%8==0)) || self.counter%16==0 {self.position()}
   self.counter &+= 1
  }
  position()
  if !p.isVisible && NSRunningApplication.runningApplications(withBundleIdentifier:"com.openai.codex").isEmpty {status=tr("等待 Codex","Waiting for Codex")}
 }
 func appearance(){
  panel.appearance=theme==0 ? nil : NSAppearance(named:theme==1 ? .aqua:.darkAqua)
  UserDefaults.standard.set(theme,forKey:"theme")
 }
 func menuNeedsUpdate(_ menu:NSMenu){
  menu.removeAllItems()
  quota.append(to:menu)
  var destination=menu
  func submenu(_ title:String)->NSMenu {
   let child=NSMenu(title:title)
   menu.addItem(withTitle:title,action:nil,keyEquivalent:"").submenu=child
   return child
  }
  func add(_ label:String,_ tag:Int,_ checked:Bool=false){
   let i=NSMenuItem(title:label,action:#selector(option(_:)),keyEquivalent:"")
   i.target=self;i.tag=tag;i.state=checked ? .on:.off;destination.addItem(i)
  }
  menu.addItem(withTitle:"Perch · "+status,action:nil,keyEquivalent:"")
  add((hidden || !panel.isVisible ? tr("显示","Show"):tr("隐藏","Hide"))+(hotOK ? "     ⌥⌘B":""),1)
  add(tr("自动跟随 Codex 对话","Follow active Codex chat"),4,autoProject)
  add(tr("添加项目…","Add project…"),7)
  add(tr("SSH 开发机与 GitHub / GitLab…","SSH & GitHub / GitLab…"),9)
  menu.addItem(.separator())
  destination=submenu(tr("窗口与外观","Window & appearance"))
  add(tr("独立浮窗","Floating window"),2,free)
  add(tr("固定到左侧","Dock on left"),3,left)
  add(tr("切换应用时保留在后台","Keep visible in background"),13,keepVisible)
  destination.addItem(.separator())
  for (i,t) in [tr("跟随系统","System default"),tr("浅色","Light"),tr("深色","Dark")].enumerated(){add(t,10+i,theme==i)}
  destination.addItem(.separator())
  for w in [260,300,360,420]{add(tr("宽度  \(w) pt","Width  \(w) pt"),w,sideWidth==w)}
  destination=submenu(tr("设置","Settings"))
  quota.addSettings(to:destination)
  destination.addItem(.separator())
  add(tr("开发机设置…","Remote settings…"),14)
  add(tr("改善窗口跟随（可选辅助功能）…","Improve window tracking (Accessibility)…"),5)
  add(tr("登录时启动","Launch at login"),6,SMAppService.mainApp.status == .enabled)
  destination=submenu(tr("语言","Language"))
  let preferred=UserDefaults.standard.string(forKey:InterfaceLanguage.key) ?? "system"
  for (index,name) in [tr("跟随系统","System default"),tr("简体中文","Simplified Chinese"),tr("英文","English")].enumerated(){
   add(name,20+index,preferred==InterfaceLanguage.choices[index])
  }
  destination.addItem(.separator())
  destination.addItem(withTitle:tr("重启 Perch 后生效","Applies after restarting Perch"),action:nil,keyEquivalent:"")
  destination=menu
  menu.addItem(.separator())
  add(tr("退出 Perch","Quit Perch"),8)
 }
 @objc func option(_ i:NSMenuItem){
  let ud=UserDefaults.standard
  switch i.tag {
  case 20...22:
   ud.set(InterfaceLanguage.choices[i.tag-20],forKey:InterfaceLanguage.key)
   return
  case 1:toggle();return
  case 2:free.toggle();hidden=false;if free {panel.center()}
  case 3:left.toggle();ud.set(left,forKey:"dockOnLeft")
  case 4:setAutomatic(!autoProject)
  case 14:editWorkspace();return
  case 13:keepVisible.toggle();ud.set(!keepVisible,forKey:"hideWhenInactive")
  case 5:
   let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
   _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
   NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!);return
  case 6:
   do{
    let service=SMAppService.mainApp
    if service.status == .enabled {try service.unregister()}else{try service.register();if service.status == .requiresApproval {SMAppService.openSystemSettingsLoginItems()}}
   }catch{_=askLocal(tr("无法修改登录项","Could not change login item"),error.localizedDescription)}
  case 7:add()
  case 8:NSApp.terminate(nil)
  case 9:if !panel.isVisible {toggle()};manualHost(true)
  case 10...12:theme=i.tag-10;appearance()
  default:sideWidth=i.tag;ud.set(sideWidth,forKey:"sideWidth")
  }
  position()
 }
 @objc func toggle(){
  if panel.isVisible && !hidden {hidden=true;free=false;panel.orderOut(nil);return}
  hidden=false;position()
 }
 func compact(){rail=true;position()}
 func show(_ index:Int){
  extra=0;rail=false;page=index
  if index==0 || index==1 {files=index==0;refresh()}
  position()
 }
 func bindWindow(_ pid:pid_t)->CGRect?{
  if axPID != pid {
   if let o=axObserver {CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(o),.commonModes)}
   axPID=pid;axObserver=nil;axWindow=nil
   let app=AXUIElementCreateApplication(pid)
   AXUIElementSetMessagingTimeout(app,0.07);axApp=app
   if AXObserverCreate(pid,notifyAX,&axObserver) == .success,let o=axObserver {
    CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(o),.commonModes)
    AXObserverAddNotification(o,app,kAXFocusedWindowChangedNotification as CFString,Unmanaged.passUnretained(self).toOpaque())
   }
  }
  guard let app=axApp else{return nil}
  func attr(_ e:AXUIElement,_ k:String)->CFTypeRef?{
   var x:CFTypeRef?
   return AXUIElementCopyAttributeValue(e,k as CFString,&x) == .success ? x:nil
  }
  guard let win=attr(app,kAXFocusedWindowAttribute) ?? attr(app,kAXMainWindowAttribute),CFGetTypeID(win)==AXUIElementGetTypeID() else{return nil}
  let w=win as! AXUIElement
  if axWindow==nil || !CFEqual(axWindow!,w) {
   if let o=axObserver {
    for n in [kAXMovedNotification,kAXResizedNotification,kAXWindowMiniaturizedNotification,kAXWindowDeminiaturizedNotification] {
     if let old=axWindow {AXObserverRemoveNotification(o,old,n as CFString)}
     AXObserverAddNotification(o,w,n as CFString,Unmanaged.passUnretained(self).toOpaque())
    }
   }
   axWindow=w
  }
  guard (attr(w,kAXMinimizedAttribute) as? Bool) != true,let a=attr(w,kAXPositionAttribute),let b=attr(w,kAXSizeAttribute),CFGetTypeID(a)==AXValueGetTypeID(),CFGetTypeID(b)==AXValueGetTypeID() else{return nil}
  var point=CGPoint.zero,size=CGSize.zero
  guard AXValueGetValue(a as! AXValue,.cgPoint,&point),AXValueGetValue(b as! AXValue,.cgSize,&size) else{return nil}
  return CGRect(origin:point,size:size)
 }
 @objc func position(){
  guard let p=panel,!positioning,!p.trackingTitle else{return}
  positioning=true;defer{positioning=false}
  if hidden {lastFocused=false;p.orderOut(nil);return}
  let front=NSWorkspace.shared.frontmostApplication?.processIdentifier
  let codex=NSRunningApplication.runningApplications(withBundleIdentifier:"com.openai.codex").first(where:{!$0.isHidden})
  let focused=front != nil && (front==codex?.processIdentifier || front==getpid())
  let returning=focused && !lastFocused
  lastFocused=focused
  if free {
   status=tr("独立浮窗","Floating window")
   if p.frame.width != width {p.setFrame(CGRect(origin:p.frame.origin,size:CGSize(width:width,height:p.frame.height)),display:true)}
   if returning && NSApp.modalWindow==nil {p.orderFrontRegardless()}
   else if !p.isVisible {p.orderFront(nil)}
   return
  }
  guard let app=codex else{
   if p.isVisible {p.orderOut(nil)};status=tr("等待 Codex","Waiting for Codex");return
  }
  switch BackgroundMode.resolve(front:focused,pinned:keepVisible,visible:p.isVisible,initial:initialPlacement) {
  case .hide:if p.isVisible {p.orderOut(nil)};status=tr("等待 Codex","Waiting for Codex");return
  case .hold:status=tr("保持显示","Keep visible");return
  case .wait:return
  case .track:break
  }
  guard let top=NSScreen.screens.first?.frame.maxY else{return}
  let target=AXIsProcessTrusted() ? bindWindow(app.processIdentifier):nil
  var rect=target
  if rect==nil,let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [Obj] {
   for row in list where (row[kCGWindowOwnerPID as String] as? Int32)==app.processIdentifier && row[kCGWindowLayer as String] as? Int==0 {
    if let d=row[kCGWindowBounds as String] as? NSDictionary,let r=CGRect(dictionaryRepresentation:d),r.width>360,r.height>250 {rect=r;break}
   }
  }
  guard let r=rect,r.height>200,r.width>260 else{
   if missingSince==nil {missingSince=Date()}
   if let since=missingSince,Date().timeIntervalSince(since)>0.35 {p.orderOut(nil);status=tr("未找到主窗口","Main window not found")}
   return
  }
  missingSince=nil
  let t=Anchor.convert(r,top)
  func area(_ s:NSScreen)->CGFloat {let x=t.intersection(s.frame);return x.isNull ? 0:x.width*x.height}
  guard let screen=NSScreen.screens.max(by:{area($0)<area($1)}),area(screen)>0 else{p.orderOut(nil);return}
  status=target==nil ? tr("基础吸附","Basic docking"):tr("窗口跟随","Tracking window")
  let bounds=screen.visibleFrame
  let tight=(left ? t.minX-bounds.minX : bounds.maxX-t.maxX)<CGFloat(max(300,sideWidth)+4)
  if tight && initialPlacement && page != 2 && !p.isKeyWindow {rail=true}
  initialPlacement=false
  let frame=Anchor.frame(t,bounds,width,left)
  if p.frame != frame {p.setFrame(frame,display:true)}
  if !p.isVisible {
   if focused {p.orderFrontRegardless();refresh()}
  }else if returning && NSApp.modalWindow==nil {p.orderFrontRegardless()}
 }
}
