// Run after Tests/render-activity.sh. Only the synthetic Orbit fixtures are used.
import AppKit
import ImageIO

let frames=[
 ("compact","One failure","The last command passed. The turn summary still points to a failed file read.","最后一步成功了","这一轮仍有一次失败。看顶部摘要，就能发现有个文件没读到。"),
 ("expanded","Four reads, one row","Expand the group to see which files Codex inspected, in order.","四次读取，合成一行","展开这组操作，按顺序查看 Codex 读过的文件。"),
 ("stale","A later edit","In the login tests, 12 checks passed before Codex edited Login.swift again.","通过后又改了代码","切到登录测试。上次通过了 12 项，但随后又修改了 Login.swift。"),
 ("history","Trace the retry","See when the test failed, what changed, and which run passed.","回看重试过程","按时间查看哪次测试失败、改了哪个文件，以及哪次重试通过。"),
 ("retested","12 tests passed","The new run follows the last edit. Compare the output with what the model received.","复测通过 12 项","这次测试在最后一次修改之后。对照命令输出和回传给模型的结果。")
]
for lang in ["en","zh-Hans"] {
 let zh=lang != "en"
 let url=URL(fileURLWithPath:"Assets/"+lang+"/demo.gif")
 let dest=CGImageDestinationCreateWithURL(url as CFURL,"com.compuserve.gif" as CFString,frames.count,nil)!
 CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
 for (i,f) in frames.enumerated() {
  let panel=NSImage(contentsOfFile:"build/acceptance/"+lang+"-"+f.0+".png")!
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
  label(zh ? "Perch   /   工作流    ·    RC 1":"Perch   /   Flow    ·    RC 1",350,18,.bold,accent)
  label("0"+String(i+1)+"    /    05",245,14,.semibold,accent)
  label(zh ? f.3:f.1,207,30,.bold,ink)
  label(zh ? f.4:f.2,147,18,.regular,ink)
  for n in frames.indices {
   (n<=i ? accent:ink.withAlphaComponent(0.15)).setFill()
   NSBezierPath(roundedRect:NSRect(x:38+n*60,y:54,width:52,height:5),xRadius:2.5,yRadius:2.5).fill()
  }
  let rect=NSRect(x:372,y:20,width:250,height:500)
  NSBezierPath(roundedRect:rect,xRadius:12,yRadius:12).addClip()
  panel.draw(in:rect,from:NSRect(x:0,y:180,width:250,height:500),operation:.copy,fraction:1)
  image.unlockFocus()
  CGImageDestinationAddImage(dest,image.cgImage(forProposedRect:nil,context:nil,hints:nil)!,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:3.0]] as CFDictionary)
 }
 precondition(CGImageDestinationFinalize(dest))
 let result=CGImageSourceCreateWithURL(url as CFURL,nil)!
 precondition(CGImageSourceGetCount(result)==frames.count)
}
