// Run after bash Tests/render-activity.sh --workspace.
import AppKit
import ImageIO

let frames = [
 ("repos","Find the right repo","Orbit has three repositories. Open orbit-api on fix/timeout to review its one changed file.","先找对仓库","Orbit 下有三个仓库。展开 orbit-api，查看 fix/timeout 分支上唯一改动的文件。"),
 ("patch","Review the diff","Codex raised the timeout from 5 to 15 seconds. Choose Edit file to adjust the retry count too.","从差异打开文件","Codex 把超时时间从 5 秒改为 15 秒。点击「编辑文件」，顺手调整重试次数。"),
 ("edit","Keep your draft","Change retries to 3. Switch to Diff to check the saved changes, then return to Edit with your draft intact.","对照差异，保留草稿","把重试次数改为 3。切到「差异」查看已保存的改动，回到「编辑」时草稿还在。"),
 ("drop","Drop from Finder","Drag retry.json and the fixtures folder onto the sidebar header. Check the destination before confirming.","从 Finder 拖入","把 retry.json 和 fixtures 文件夹拖到侧栏顶部。确认主机和目标目录后再上传。"),
 ("copied","Share the path","Both items are on orbit-dev. Choose Copy path and paste the remote paths into your Codex chat.","复制开发机路径","两项都已上传至 orbit-dev。点击「复制路径」，粘贴到 Codex 对话，告诉它用哪些文件测试。")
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
  label("Perch   /   1.8.3",439,17,.semibold,accent)
  label(zh ? f.3:f.1,371,30,.bold,ink)
  label(zh ? f.4:f.2,310,18,.regular,ink)
  label((zh ? "模拟演示":"Simulated demo")+"     ·     0"+String(i+1)+" / 0"+String(frames.count),102,14,.medium,accent)
  for n in frames.indices {
   (n<=i ? accent:ink.withAlphaComponent(0.14)).setFill()
   NSBezierPath(roundedRect:NSRect(x:38+n*50,y:59,width:42,height:4),xRadius:2,yRadius:2).fill()
  }
  let panel=NSImage(contentsOfFile:"build/acceptance/"+lang+"-"+f.0+".png")!
  precondition(panel.size.height<=520 && panel.size.width<=340)
  let h=panel.size.height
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
