import SwiftUI
import AppKit
struct Buffer {
 let root:URL
 var text:String,base:String,patch:Bool
 var dirty:Bool { !text.utf8.elementsEqual(base.utf8) }
}
extension Model {
 func activate(_ u:URL,_ b:Buffer) {
  show(2);file=u;base=b.base;text=b.text;showDiff=b.patch;external=false;if !followingLocal || !(active.map{inside(u.path,$0.path) || inside($0.path,b.root.path)} ?? false) {select(b.root)}
 }
 func stash(){
  guard let u=file,let b=buffers[u] else{return}
  buffers[u]=Buffer(root:b.root,text:text,base:base,patch:showDiff)
 }
 func switchTab(_ u:URL){
  guard file != u, let b=buffers[u] else{return}
  stash();activate(u,b)
 }
 func close(_ u:URL) {
  stash()
  if buffers[u]?.dirty==true && !askLocal(tr("放弃未保存的修改？","Discard unsaved changes?"),u.path,tr("放弃修改","Discard changes")){return}
  let idx=tabs.firstIndex(of:u) ?? 0
  tabs.removeAll{$0==u};buffers[u]=nil;views[u]=nil
  if file==u {
   file=nil;text="";base="";external=false;showDiff=false
   if !tabs.isEmpty {switchTab(tabs[min(idx,tabs.count-1)])}
  }
 }
 func changed(_ u:URL)->Bool {u==file ? dirty:buffers[u]?.dirty==true}
 func setup(_ install:Bool){
  guard let r=active else{return}
  let explain=install ? tr("将修改项目的 .codex/hooks.json。审核信任后，非交互式命令会通过本机 Python 转发，转发时会返回 allow，可能跳过审批提示，并改变 Shell 环境和输出缓冲。命令与输出可能含敏感信息，运行期间暂存在用户私有临时目录。仅对可信项目启用。","This modifies the project’s .codex/hooks.json. Once trusted, the hook forwards noninteractive commands through local Python and returns allow. This may skip approval prompts and change the shell environment and output buffering. Commands and output may contain sensitive data and are temporarily stored in a private user directory. Only enable this for trusted projects."):tr("从项目配置移除此应用的转发 Hook，保留其他配置。","Remove Perch’s relay hook from this project and keep other settings.")
  guard askLocal(install ? tr("启用实时追踪？","Enable live tracking?"):tr("移除实时追踪？","Remove live tracking?"),r.path+"\n\n"+explain,install ? tr("写入项目配置","Update project settings"):tr("移除","Remove")) else{return}
  do {try configure(r,install);_=askLocal(tr("项目配置已更新","Project settings updated"),install ? tr("请在该项目的 Codex 中审核并信任此 Hook（CLI 可用 /hooks），重新打开会话。运行有持续输出的命令，出现 LIVE 即表示已连接。","Review and trust the hook in Codex for this project (use /hooks in the CLI), then reopen the session. Run a command with continuous output and look for LIVE."):tr("请重新打开项目会话。","Reopen the project session."))}
  catch {_=askLocal(tr("配置未完成","Setup incomplete"),error.localizedDescription)}
 }
}
struct Glyph:View {
 let url:URL
 var body:some View{
  let ext=url.pathExtension.lowercased()
  let style:[String:(String,Color)]=["swift":("S",.orange),"js":("JS",.yellow),"jsx":("JS",.cyan),"ts":("TS",.cyan),"tsx":("TS",.cyan),"py":("Py",.yellow),"json":("{}",.yellow),"css":("#",.purple),"html":("<>",.orange),"md":("M",.cyan),"sh":("$",.mint),"toml":("⚙",.gray),"go":("Go",.cyan),"rs":("R",.orange),"vue":("V",.mint)]
  let icon=style[ext] ?? (url.lastPathComponent.hasPrefix(".env") ? ("⚙",Color.yellow):("≡",Color.gray))
  Text(icon.0).font(.system(size:11,weight:.bold,design:.monospaced)).foregroundStyle(icon.1).frame(width:18)
 }
}
struct Tabs:View {
 @EnvironmentObject var m:Model
 var body:some View {
  ScrollViewReader{reader in
   ScrollView(.horizontal,showsIndicators:false){
    HStack(spacing:1){
     ForEach(m.tabs,id:\.self){u in
      HStack(spacing:6){
       Button{m.switchTab(u)}label:{HStack(spacing:5){Glyph(url:u);Text(u.lastPathComponent).lineLimit(1)}}
       Button{m.close(u)}label:{Image(systemName:m.changed(u) ? "circle.fill":"xmark").font(.system(size:9)).frame(width:16,height:20)}
      }.buttonStyle(.plain).padding(.horizontal,9).frame(height:35)
       .background(m.file==u ? Color(nsColor:.textBackgroundColor):Color.clear)
       .overlay(alignment:.top){if m.file==u {Rectangle().fill(Color.cyan).frame(height:2)}}.help(u.path).id(u)
     }
    }
   }.onChange(of:m.file){_,u in if let u=u {reader.scrollTo(u)}}
  }.frame(height:35).background(Color.primary.opacity(0.04))
 }
}
final class CodeText:NSTextView {
 override func draw(_ rect:NSRect){
  super.draw(rect)
  guard let lm=layoutManager,let tc=textContainer,let font=font else{return}
  let origin=textContainerOrigin
  let range=lm.glyphRange(forBoundingRect:visibleRect.offsetBy(dx:-origin.x,dy:-origin.y),in:tc)
  let source=string as NSString
  let start=lm.characterRange(forGlyphRange:range,actualGlyphRange:nil).location
  var line=source.substring(to:start).utf8.reduce(1){$1==10 ? $0+1:$0}
  let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:NSColor.secondaryLabelColor]
  lm.enumerateLineFragments(forGlyphRange:range){r,_,_,g,_ in
   let i=lm.characterIndexForGlyph(at:g.location)
   if i==0 || source.character(at:i-1)==10 {
    let n=String(line) as NSString
    n.draw(at:NSPoint(x:origin.x-9-n.size(withAttributes:attrs).width,y:origin.y+r.minY),withAttributes:attrs)
   }
   if NSMaxRange(g)>0 && source.character(at:lm.characterIndexForGlyph(at:NSMaxRange(g)-1))==10 {line+=1}
  }
 }
}
enum Syntax {
 static let colors:[NSColor]=[
  .init(srgbRed:0.42,green:0.65,blue:0.35,alpha:1),
  .init(srgbRed:0.85,green:0.59,blue:0.46,alpha:1),
  .init(srgbRed:0.77,green:0.53,blue:0.82,alpha:1),
  .init(srgbRed:0.36,green:0.68,blue:0.95,alpha:1),
  .init(srgbRed:0.71,green:0.84,blue:0.66,alpha:1),
  .init(srgbRed:0.90,green:0.87,blue:0.63,alpha:1),
  .init(srgbRed:0.32,green:0.81,blue:0.70,alpha:1)]
 static let adaptive:[NSColor]=colors.enumerated().map{ i,dark in
  let day:[Int]=[0x417938,0xa33b18,0x883099,0x1558ae,0x087543,0x81510c,0x06706b]
  let c=day[i]
  let light=NSColor(srgbRed:CGFloat(c>>16)/255,green:CGFloat((c>>8)&255)/255,blue:CGFloat(c&255)/255,alpha:1)
  return NSColor(name:nil){$0.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark:light}
 }
 static func pattern(_ u:URL)->NSRegularExpression?{
  let hash=["py","rb","sh","bash","zsh","yaml","yml","toml","ini","conf","env"].contains(u.pathExtension.lowercased()) || u.lastPathComponent.hasPrefix(".env")
  let comment=hash ? "#[^\\n]*" : #"/\*[\s\S]*?\*/|//[^\n]*|<!--[\s\S]*?-->"#
  let patterns=[comment,#""(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`[^`]*`"#,
  #"\b(?:import|from|export|default|return|if|else|elif|switch|case|guard|while|for|in|of|do|try|catch|except|finally|throw|raise|as|async|await|yield|break|continue|match|require|package|use|defer|where|with|then|fi|done)\b"#,
  #"\b(?:let|var|const|func|function|fn|class|struct|def|enum|type|interface|public|private|static|final|new|self|this|true|false|True|False|None|null|nil|void|int|string|bool|val|mut|pub|extends|override|protocol|extension)\b"#,
  #"\b(?:0x[0-9a-fA-F]+|[0-9]+(?:\.[0-9]+)?)\b"#,
  #"\b[A-Za-z_]\w*(?=\s*\()"#,
  #"\b(?:[A-Z]\w*|[\w.-]+(?=\s*[:=]))\b|</?[a-zA-Z][\w-]*"#]
  return try? NSRegularExpression(pattern:patterns.map{"("+$0+")"}.joined(separator:"|"))
 }
 static func paint(_ v:NSTextView,_ regex:NSRegularExpression?){
  guard let lm=v.layoutManager,!v.hasMarkedText() else{return}
  let s=v.string,r=NSRange(location:0,length:(s as NSString).length)
  lm.removeTemporaryAttribute(.foregroundColor,forCharacterRange:r)
  guard r.length<350000,let regex=regex else{return}
  regex.enumerateMatches(in:s,range:r){m,_,_ in
   guard let m=m else{return}
   for i in 1..<m.numberOfRanges where m.range(at:i).location != NSNotFound {
    lm.addTemporaryAttribute(.foregroundColor,value:adaptive[i-1],forCharacterRange:m.range);break
   }
  }
  v.needsDisplay=true
 }
}

struct EditorMode:View {
 @Binding var diff:Bool
 var body:some View{
  Picker("",selection:$diff){
   Text(tr("编辑","Edit")).tag(false)
   Text(tr("差异","Diff")).tag(true)
  }.labelsHidden().pickerStyle(.segmented).frame(width:115)
 }
}

struct SavedDiff:View {
 let place:Place,path:String,dirty:Bool
 @State private var bodyText=""
 @State private var loading=false
 @State private var truncated=false
 func refresh(){
  loading=true
  runAction(place,["op":"editorDiff","path":path]){result in
   loading=false
   switch result{
   case .success(let answer):
    truncated=answer.truncated==true
    bodyText=answer.message ?? ""
   case .failure(let error):bodyText=error.localizedDescription;truncated=false
   }
  }
 }
 var body:some View{
  VStack(alignment:.leading){
   HStack{
    Text(dirty ? tr("仅显示已保存的更改，草稿已保留","Saved changes only. Your draft is preserved."):tr("已保存的 Git 差异","Saved Git changes"))
    Spacer()
    Button{refresh()}label:{Image(systemName:"arrow.clockwise")}.disabled(loading).help(tr("刷新差异","Refresh diff"))
   }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,8)
   if truncated {Text(tr("仅展示前 350 KB","Showing first 350 KB")).foregroundStyle(.orange)}
   ScrollView(.vertical){
    LazyVStack(alignment:.leading,spacing:2){
     if loading {Text(tr("读取中…","Loading…"))}
     else if bodyText.isEmpty {Text(tr("没有已保存的差异","No saved changes"))}
     else{
      ForEach(Array(bodyText.components(separatedBy:"\n").enumerated()),id:\.offset){_,line in
       Text(verbatim:line).foregroundStyle(line.hasPrefix("+") ? Color.green:line.hasPrefix("-") ? Color.red:line.hasPrefix("@@") ? blue:Color.primary).textSelection(.enabled)
      }
     }
    }.frame(maxWidth:.infinity,alignment:.leading).font(.system(size:12,design:.monospaced)).padding(8)
   }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
  }.onAppear{refresh()}.onChange(of:dirty){_,value in if !value {refresh()}}
 }
}
