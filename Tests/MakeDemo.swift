// Run after bash Tests/render-activity.sh --tokens. Also run the standard render-activity suite. Both use synthetic data.
import AppKit
import ImageIO

let frames = [
 ("multi-flow","Watch the retry","Test 8 of 12 is running. The timeout case passed on retry. See which skills Codex read, which GitHub checks it ran and what the agent finished.","复测到哪一步了？","12 项测试跑到第 8 项，超时用例复测通过。同一屏看清 Codex 读了哪些技能、查了几次 GitHub，以及子任务是否完成。"),
 ("tools-open","Open the toolbox","Check the diff, open a terminal or inspect a container. Fold the tools away to keep the test output in view.","就在侧栏里改","展开工具栏，查看 Git 差异、打开终端或检查容器。收起工具栏，继续看测试输出。"),
 ("developer","Trace a command","Switch to Developer mode. Expand a tool call to inspect its inputs, the shell command and the recorded result.","展开一次调用","切到开发者模式，沿着工具调用找到实际执行的命令，查看输入和记录下来的结果。"),
 ("tokens","Review the turn","All 12 tests passed. Compare the recorded token count with the local estimate before opening individual steps.","看这一轮的结果","12 项测试全部通过。先对照这一轮的官方 Token 记录和本地估算，再展开具体步骤。"),
 ("cache-gap","Find the gap","Turn 2 explains most of the difference. Select it to compare the recorded cache hit rate with the estimate from visible context.","找到偏差来源","第 2 轮对会话偏差的影响最大。选中这一轮，对照记录中的缓存命中率和基于可见上下文的估算。")
]
for lang in ["en","zh-Hans"] {
 let zh = lang != "en"
 let url = URL(fileURLWithPath:"Assets/"+lang+"/demo.gif")
 let dest = CGImageDestinationCreateWithURL(url as CFURL,"com.compuserve.gif" as CFString,frames.count,nil)!
 CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
 for (i,f) in frames.enumerated() {
  let image=NSImage(size:NSSize(width:800,height:584))
  image.lockFocus()
  NSGradient(starting:NSColor(srgbRed:0.95,green:0.96,blue:1,alpha:1),ending:NSColor(srgbRed:0.85,green:0.9,blue:0.97,alpha:1))!.draw(in:NSRect(origin:.zero,size:image.size),angle:315)
  let ink=NSColor(srgbRed:0.09,green:0.14,blue:0.24,alpha:1)
  let accent=NSColor(srgbRed:0.13,green:0.31,blue:0.74,alpha:1)
  func label(_ s:String,_ top:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight,_ color:NSColor){
   let style=NSMutableParagraphStyle()
   style.lineSpacing=5
   let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color,.paragraphStyle:style]
   let bounds=(s as NSString).boundingRect(with:NSSize(width:345,height:500),options:.usesLineFragmentOrigin,attributes:attrs)
   precondition(bounds.height < (size>26 ? 52:170),s)
   (s as NSString).draw(with:NSRect(x:38,y:top-174,width:345,height:174),options:.usesLineFragmentOrigin,attributes:attrs)
  }
  NSImage(contentsOfFile:"Assets/Perch.png")!.draw(in:NSRect(x:32,y:455,width:72,height:72))
  label("Perch   /   1.8.1-rc.1",439,17,.semibold,accent)
  label(zh ? f.3:f.1,371,30,.bold,ink)
  label(zh ? f.4:f.2,310,18,.regular,ink)
  label((zh ? "模拟演示":"Simulated demo")+"     ·     0"+String(i+1)+" / 0"+String(frames.count),102,14,.medium,accent)
  for n in frames.indices {
   (n<=i ? accent:ink.withAlphaComponent(0.14)).setFill()
   NSBezierPath(roundedRect:NSRect(x:38+n*50,y:59,width:42,height:4),xRadius:2,yRadius:2).fill()
  }
  let panel=NSImage(contentsOfFile:"build/acceptance/"+lang+"-"+f.0+".png")!
  let h=min(panel.size.height,520)
  let rect=NSRect(x:590-panel.size.width/2,y:292-h/2,width:panel.size.width,height:h)
  let mask=NSBezierPath(roundedRect:rect,xRadius:12,yRadius:12)
  NSGraphicsContext.saveGraphicsState()
  let shadow=NSShadow()
  shadow.shadowColor=ink.withAlphaComponent(0.18)
  shadow.shadowOffset=NSSize(width:0,height:-5)
  shadow.shadowBlurRadius=16
  shadow.set()
  NSColor.white.setFill()
  mask.fill()
  NSGraphicsContext.restoreGraphicsState()
  mask.addClip()
  panel.draw(in:rect,from:NSRect(x:0,y:panel.size.height-h,width:panel.size.width,height:h),operation:.sourceOver,fraction:1)
  image.unlockFocus()
  let frame=image.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  CGImageDestinationAddImage(dest,frame,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:4.0]] as CFDictionary)
 }
 precondition(CGImageDestinationFinalize(dest))
 let result=CGImageSourceCreateWithURL(url as CFURL,nil)!
 precondition(CGImageSourceGetCount(result)==frames.count)
}
