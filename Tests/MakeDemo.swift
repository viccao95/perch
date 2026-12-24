// Run after bash Tests/render-activity.sh --tokens. All data comes from RenderTokens.swift.
import AppKit
import ImageIO

let frames = [
 ("search-results","Which ones failed?","Four commands returned nonzero codes. Two searches found nothing. Flow takes you straight to the invalid pattern and the failed command.","哪两条需要排查？","四条命令都返回了非零退出码。两条搜索只是没找到内容。点失败摘要，直接查看正则错误和另一条失败命令。"),
 ("fusion","Follow the retry","A test failed. Codex is trying again. See the current test number and open the earlier failure from Flow.","复测到哪一步了？","上次测试失败后，Codex 正在复测。顶部显示当前测试序号，点提示就能回看上次失败。"),
 ("tools-open","Tools on demand","Open the grid for files, Git, search, Docker and the terminal. Hide it to give the timeline more room.","工具随用随开","点开右上角的工具栏，查看文件、Git、搜索、Docker 和终端。收起后，把空间留给时间线。"),
 ("tokens","Trace the work","See the skill, seven GitHub calls and one subtask behind a passing test run. Open a group to inspect individual calls.","看懂执行过程","12 项测试已通过。沿时间线查看使用的技能、7 次 GitHub 调用和 1 个子任务，展开分组核对每次调用。"),
 ("cycle","Check your quota","Open the footer to see how much of the week remains. Review recorded usage on this Mac by model.","查看剩余额度","从底栏打开用量面板，看本周还剩多少额度，以及这台 Mac 上各模型的用量记录。"),
 ("token-detail","Compare a turn","Codex reports a 90% cache hit rate. Perch estimates 84% from the visible inputs. Open the gap for a breakdown.","对照两组数据","第 2 轮的缓存命中率，Codex 记录为 90%，Perch 按可见输入估算为 84%。点击差值查看分析。"),
 ("cache-gap","Find the gap","Turn 2 had the largest effect on the session estimate. Its first request came after a 16-hour gap. Select the row to inspect it.","找到偏差来源","第 2 轮对会话偏差的影响最大。这轮的首个请求与上次相隔超过 16 小时。点击该行查看详情。")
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
  label("Perch   /   1.2.1",439,17,.semibold,accent)
  label(zh ? f.3:f.1,371,32,.bold,ink)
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
