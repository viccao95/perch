// Run after Tests/render-activity.sh. Only the synthetic Orbit fixtures are used.
import AppKit
import ImageIO

let frames=[
 ("install","Start with a click","Unzip the source and open Install.command. Approve the local signing identity on first use.","双击开始安装","解压源码，双击 Install.command。首次安装时，确认创建本机签名身份。"),
 ("upgrade","Upgrade in place","Save your work. Run the new installer at the same path. Perch checks the signer and keeps a backup.","原地升级","保存工作，用新版安装脚本更新原路径的应用。签名核对通过后，旧版会保留为备份。"),
 ("compact","One failure","The last command passed. The turn summary still points to a failed file read.","最后一步成功了","这一轮仍有一次失败。看顶部摘要，就能发现有个文件没读到。"),
 ("expanded","Four reads, one row","Expand the group to see which files Codex inspected, in order.","四次读取，合成一行","展开这组操作，按顺序查看 Codex 读过的文件。"),
 ("stale","A later edit","In the login tests, 12 checks passed before Codex edited Login.swift again.","通过后又改了代码","切到登录测试。上次通过了 12 项，但随后又修改了 Login.swift。"),
 ("retested","12 tests passed","The new run follows the last edit. Compare the output with what the model received.","复测通过 12 项","这次测试在最后一次修改之后。对照命令输出和回传给模型的结果。")
]
for lang in ["en","zh-Hans"] {
 let zh=lang != "en"
 let url=URL(fileURLWithPath:"Assets/"+lang+"/demo.gif")
 let dest=CGImageDestinationCreateWithURL(url as CFURL,"com.compuserve.gif" as CFString,frames.count,nil)!
 CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
 for (i,f) in frames.enumerated() {

  let image=NSImage(size:NSSize(width:680,height:540))
  image.lockFocus()
  NSColor(srgbRed:0.93,green:0.94,blue:0.97,alpha:1).setFill()
  NSRect(x:0,y:0,width:680,height:540).fill()
  let ink=NSColor(srgbRed:0.09,green:0.14,blue:0.24,alpha:1)
  let accent=NSColor(srgbRed:0.16,green:0.33,blue:0.76,alpha:1)
  func label(_ s:String,_ y:Int,_ size:CGFloat,_ weight:NSFont.Weight,_ color:NSColor){
   let style=NSMutableParagraphStyle()
   style.lineSpacing=5
   (s as NSString).draw(with:NSRect(x:38,y:y,width:302,height:140),options:.usesLineFragmentOrigin,attributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color,.paragraphStyle:style])
  }
  label(zh ? "Perch   /   模拟演示    ·    RC 2":"Perch   /   Demo    ·    RC 2",350,18,.bold,accent)
  label("0"+String(i+1)+"    /    0"+String(frames.count),245,14,.semibold,accent)
  label(zh ? f.3:f.1,207,30,.bold,ink)
  label(zh ? f.4:f.2,147,18,.regular,ink)
  for n in frames.indices {
   (n<=i ? accent:ink.withAlphaComponent(0.15)).setFill()
   NSBezierPath(roundedRect:NSRect(x:38+n*49,y:54,width:41,height:5),xRadius:2.5,yRadius:2.5).fill()
  }
  if f.0=="install" || f.0=="upgrade" {
   let fresh=f.0=="install"
   NSColor.white.setFill()
   NSBezierPath(roundedRect:NSRect(x:350,y:60,width:302,height:420),xRadius:20,yRadius:20).fill()
   NSImage(contentsOfFile:"Assets/Perch.png")!.draw(in:NSRect(x:460,y:363,width:82,height:82))
   func center(_ text:String,_ y:Int,_ font:NSFont,_ color:NSColor){
    let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:color]
    let str=text as NSString
    let w=str.size(withAttributes:attrs).width
    precondition(w<296)
    str.draw(at:NSPoint(x:501-w/2,y:CGFloat(y)),withAttributes:attrs)
   }
   center(fresh ? "Install.command":"bash install.sh",322,.monospacedSystemFont(ofSize:20,weight:.semibold),accent)
   let rows=fresh
    ? (zh ? ["确认本机签名","从源码构建","打开 Perch"]:["Confirm local signing","Build from source","Open Perch"])
    : (zh ? ["核对签名","保留旧版备份","在原路径重新启动"]:["Verify the signer","Keep a backup","Restart at the same path"])
   for (j,row) in rows.enumerated(){
    center(row,247-j*53,.systemFont(ofSize:17,weight:.medium),ink)
    if j<2 { center("↓",219-j*53,.systemFont(ofSize:16,weight:.medium),accent) }
   }
   center("~/Applications/Perch.app",85,.monospacedSystemFont(ofSize:14,weight:.regular),accent)
  }else{
   let panel=NSImage(contentsOfFile:"build/acceptance/"+lang+"-"+f.0+".png")!
   let rect=NSRect(x:372,y:20,width:250,height:500)
   NSBezierPath(roundedRect:rect,xRadius:12,yRadius:12).addClip()
   panel.draw(in:rect,from:NSRect(x:0,y:f.0=="retested" ? 0 : 180,width:250,height:500),operation:.copy,fraction:1)
  }
  image.unlockFocus()
  let frame=image.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  CGImageDestinationAddImage(dest,frame,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:3.0]] as CFDictionary)
 }
 precondition(CGImageDestinationFinalize(dest))
 let result=CGImageSourceCreateWithURL(url as CFURL,nil)!
 precondition(CGImageSourceGetCount(result)==frames.count)
}
