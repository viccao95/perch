import SwiftUI

struct ActivityFilter:View {
 @Binding var kind:ActivityKind?
 let rows:[Entry]
 var body:some View {
  let counts=Dictionary(grouping:rows,by: \.kind).mapValues(\.count)
  VStack(alignment:.leading,spacing:1){
   HStack(spacing:2){
    chip(nil,tr("全部","All"),rows.count)
    chip(.terminal,ActivityKind.terminal.label,counts[.terminal] ?? 0)
    chip(.mcp,"MCP",counts[.mcp] ?? 0)
    Spacer(minLength:0)
   }
   HStack(spacing:2){
    ForEach([ActivityKind.tool,.skill,.file,.agent],id:\.self){value in
     chip(value,value == .agent ? "Agent":value.label,counts[value] ?? 0)
    }
    Spacer(minLength:0)
   }
  }.padding(.horizontal,5).padding(.bottom,3)
 }
 private func chip(_ value:ActivityKind?,_ label:String,_ count:Int)->some View {
  Button{kind=value}label:{
   HStack(spacing:3){
    Text(label).fontWeight(kind==value ? .semibold:.regular)
    Text(String(count)).monospacedDigit().opacity(0.75)
   }.font(.system(size:11)).lineLimit(1).minimumScaleFactor(0.8)
    .foregroundStyle(kind==value ? blue:Color.secondary)
    .padding(.horizontal,4).frame(height:22)
    .background(kind==value ? blue.opacity(0.12):Color.clear,in:Capsule())
  }.buttonStyle(.plain)
 }
}

struct ActivityInspector:View {
 let entry:Entry
 let detail:ActivityDetail
 let following:Bool
 let reset:Int
 @State private var input=false
 var body:some View {
  VStack(alignment:.leading,spacing:6){
   HStack(spacing:5){
    Image(systemName:detail.kind.icon).foregroundStyle(blue)
    Text(verbatim:detail.name).font(.system(size:12,weight:.semibold)).lineLimit(2).textSelection(.enabled)
   }
   if !detail.source.isEmpty {
    Text(verbatim:detail.source).lineLimit(1).font(.caption).foregroundStyle(.secondary)
   }
   Picker("",selection:$input){
    Text(tr("输入","Input")).tag(true)
    Text(tr("输出","Output")).tag(false)
   }.labelsHidden().pickerStyle(.segmented).controlSize(.small)
   ScrollViewReader{proxy in
    ScrollView{
     VStack(spacing:0){
      Text(verbatim:input ? entry.input:entry.output).textSelection(.enabled)
       .frame(maxWidth:.infinity,alignment:.leading).padding(7)
      Color.clear.frame(height:1).id("resultEnd")
     }
    }.id(input)
     .onChange(of:reset,initial:true){_,_ in if following {input=false;proxy.scrollTo("resultEnd",anchor:.bottom)}}
     .onChange(of:entry.output){_,_ in if following && !input {proxy.scrollTo("resultEnd",anchor:.bottom)}}
   }.background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:5))
  }.padding(.horizontal,8).padding(.bottom,5)
 }
}

// The outer request and return share a call ID. Observations only share its time window.
struct WorkflowInspector:View {
 @EnvironmentObject private var model:Model
 // Startup verification only. Never persist commands, output, or call identifiers.
 private func verifyDisplay(_ call:Entry) {
  guard model.diagnostic,model.probes<450,model.panel?.isVisible==true else{return}
  let lines=selection.output.split(whereSeparator:{$0.isNewline})
  let first=lines.first.map{call.output.contains(String($0))} ?? false
  let last=lines.last.map{call.output.contains(String($0))} ?? false
  let state="pid=\(getpid()) remote=\(model.page==4) kind=\(selection.kind.rawValue) recorded=\(call.status=="recorded") lines=\(lines.count) returned=\(call.output.count) first=\(first) last=\(last)"
  try? Data(state.utf8).write(to:streamDir.appendingPathComponent("flow-check.txt"),options:.atomic)
 }
 let selection:Entry
 let records:[Entry]
 let following:Bool
 let reset:Int

 private func copyButton(_ text:String)->some View {
  Button{copyText(text)}label:{Image(systemName:"doc.on.doc").foregroundStyle(.secondary)}
   .buttonStyle(.plain).help(tr("复制脱敏内容","Copy masked text"))
 }
 private func snippet(_ value:String,_ tint:Color)->some View {
  Text(verbatim:value).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
   .frame(maxWidth:.infinity,alignment:.leading).padding(7)
   .background(tint.opacity(0.075),in:RoundedRectangle(cornerRadius:6))
 }
 private func stage<Body:View>(_ n:Int,_ title:String,_ tint:Color,time:String="",copy:String?=nil,
                               @ViewBuilder body:()->Body)->some View {
  VStack(alignment:.leading,spacing:5){
   HStack(spacing:4){
    Image(systemName:"\(n).circle").font(.system(size:17,weight:.medium))
     .foregroundStyle(tint).frame(width:20,height:20)
    Text(title).font(.system(size:12,weight:.semibold)).fixedSize()
    Spacer(minLength:0)
    if !time.isEmpty {Text(time).monospacedDigit().lineLimit(1).foregroundStyle(.secondary).font(.system(size:10))}
    if let copy {copyButton(copy)}
   }
   body().padding(.leading,24)
  }.padding(.bottom,n==(selection.skill == nil ? 3:4) ? 4:10)
   .background(alignment:.leading){
    if n<(selection.skill == nil ? 3:4) {
     Rectangle().fill(tint.opacity(0.35)).frame(width:1.5).padding(.leading,9).padding(.top,20)
    }
   }
 }
 private func observation(_ row:Entry)->some View {
  VStack(alignment:.leading,spacing:4){
   if row.cmd.count>15 {Text(verbatim:row.cmd).textSelection(.enabled)}
   if row.detail != nil {
    HStack {Text(tr("参数","Arguments"));Spacer();copyButton(row.input)}
    snippet(row.input,.secondary)
   }
   HStack {
    Text(row.detail == nil ? tr("终端输出","Shell Output"):tr("工具结果","Tool Result"))
    Spacer()
    if !row.output.isEmpty {copyButton(row.output)}
   }
   snippet(row.output.isEmpty ? tr("暂无输出","No output"):row.output,.secondary)
  }.font(.system(size:11,design:.monospaced))
 }
 @ViewBuilder private func skillFlow(_ skill:SkillEvidence)->some View {
  let later=records.prefix(while:{$0.id != selection.id}).reversed().filter{
   $0.trace.turn==selection.trace.turn && $0.skill==nil && !skill.readIDs.contains($0.id)
  }
  let probe="pid=\(getpid()) remote=\(model.page==4) turn=\(selection.trace.turn.suffix(6)) requested=\(skill.requested) injected=\(skill.injected) reads=\(skill.readIDs.count) returned=\(skill.returned)"
  stage(1,tr("触发方式","Trigger"),blue,time:selection.time){
   VStack(alignment:.leading,spacing:4){
    if skill.requested {
     Text((skill.delegated ? tr("转发请求","Delegated request"):tr("用户指定","User request"))+" · $"+skill.name)
    } else {Text(tr("未见明确点名","No explicit request seen"))}
    if !skill.available.isEmpty {
     DisclosureGroup(tr("可用技能","Available skills")+" · "+String(skill.available.count)){
      Text(verbatim:skill.available.joined(separator:" · ")).foregroundStyle(.secondary)
     }
    }
   }
  }.onChange(of:probe,initial:true){_,value in
   if model.diagnostic,model.probes<1200,model.panel?.isVisible==true {
    try? Data(value.utf8).write(to:streamDir.appendingPathComponent("skill-check.txt"),options:.atomic)
   }
  }
  stage(2,tr("加载来源","Loading"),.purple,time:skill.loadedAt){
   VStack(alignment:.leading,spacing:4){
    if skill.injected {Text(tr("对话已注入指令","Instructions in context"))}
    if !skill.readIDs.isEmpty {
     Text(tr("读取文件","File reads")+" × "+String(skill.readIDs.count))
     Text(skill.returned ? tr("工具回传含技能标头","Skill header in tool return"):tr("尚未确认回传标头","Return header unconfirmed")).foregroundStyle(.secondary)
    }
    if skill.source.isEmpty {Text(tr("等待加载证据","Awaiting evidence"))}
    else {Text(skill.origin);snippet(skill.source,.purple)}
   }
  }
  stage(3,tr("技能指令","Instructions"),.teal){
   if skill.instructions.isEmpty {Text(tr("暂无指令记录","No instructions recorded"))}
   else {
    DisclosureGroup(tr("查看脱敏文本","Show masked text")){
     snippet(skill.instructions,.teal)
    }
   }
  }
  stage(4,tr("后续活动","Later activity"),.secondary){
   VStack(alignment:.leading,spacing:5){
    Text(tr("同轮按时间推测，无法确认由技能触发。","Same turn, linked by time only.")).foregroundStyle(.secondary)
    DisclosureGroup(tr("查看活动","Show events")+" · "+String(later.count)){
     ForEach(Array(later.prefix(10))){row in
     DisclosureGroup {observation(row)} label:{Text(verbatim:row.cmd).lineLimit(1)}
    }
     if later.count>10 {Text(tr("仅展示前 10 项","Showing first 10"))}
    }
   }
  }
 }
 var body:some View {
  let call=selection.isModelCall ? selection:selection.observedDuring.flatMap{id in records.first{$0.isModelCall && $0.id==id}}
  let events=call.map{outer in records.reversed().filter{$0.observedDuring==outer.id}} ?? [selection]
  let returned=call?.status=="recorded"
  ScrollViewReader{proxy in
   ScrollView{
    VStack(alignment:.leading,spacing:0){
     if let skill=selection.skill {skillFlow(skill)} else {
     stage(1,tr("模型请求","Model Request"),blue,time:call?.time ?? "",copy:call?.input){
      if let call {
       VStack(alignment:.leading,spacing:4){
        Text(verbatim:call.cmd+"  #"+call.shortID).foregroundStyle(.secondary).help(call.id).textSelection(.enabled)
        snippet(call.input,blue)
       }
      }else{Text(tr("未关联到模型请求","No matching model request")).foregroundStyle(.secondary)}
     }
     stage(2,tr("执行步骤","Execution Steps"),.purple){
      VStack(alignment:.leading,spacing:5){
       if events.isEmpty {
        Text(tr("暂无独立执行记录","No separate execution recorded")).foregroundStyle(.secondary)
       }else{
        ForEach(events){row in
         WorkflowEvent(row:row,selected:row.id==selection.id){observation(row)}
        }
       }
      }
     }
     stage(3,tr("回传模型","Returned to Model"),returned ? .green:.secondary,
           time:call?.returnTime ?? "",copy:returned ? call?.output:nil){
      VStack(alignment:.leading,spacing:4){
       if let call,returned {
        snippet(call.output,.green)
        if call.omittedParts>0 {Text(tr("已省略非文本片段","Non-text parts omitted")+" · "+String(call.omittedParts))}
        if call.shortened {Text(tr("长内容已截断","Long content truncated"))}
       }else{
        Text(call?.running==true ? tr("等待返回…","Waiting for return…"):tr("无可核对的回传记录","No matching return recorded"))
         .foregroundStyle(.secondary)
       }
       if call != nil {
        Text(tr("请求与回传按 ID 配对，步骤按时间关联。","Returns match by call ID. Steps are linked by time."))
         .font(.system(size:10)).foregroundStyle(.secondary)
       }
      }
     }
     .onChange(of:call?.status,initial:true){_,_ in if let call {verifyDisplay(call)}}
     }
     Color.clear.frame(height:1).id("flowEnd")
    }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,8).padding(.bottom,5)
   }
   .onChange(of:reset,initial:true){_,_ in if following {proxy.scrollTo("flowEnd",anchor:.bottom)}}
   .onChange(of:call?.output){_,_ in if following {proxy.scrollTo("flowEnd",anchor:.bottom)}}
   .onChange(of:selection.output){_,_ in if following {proxy.scrollTo("flowEnd",anchor:.bottom)}}
  }
 }
}

private struct WorkflowEvent<Content:View>:View {
 let row:Entry
 let content:Content
 @State private var expanded:Bool
 init(row:Entry,selected:Bool,@ViewBuilder content:()->Content){
  self.row=row;self.content=content();_expanded=State(initialValue:selected)
 }
 var body:some View {
  DisclosureGroup(isExpanded:$expanded){
   content.padding(.vertical,4)
  }label:{
   HStack(spacing:3){
    Image(systemName:row.kind.icon)
    Text(verbatim:row.cmd).lineLimit(1)
    Spacer(minLength:0)
    Text(row.resultLabel).lineLimit(1).foregroundStyle(row.failed ? .red:Color.secondary)
   }.font(.system(size:11))
  }
 }
}

struct ActivityOverview:View {
 let inspect:(Entry)->Void
 let summary:FlowSummary
 @Binding var developer:Bool
 let pinned:String?
 let glance:Bool
 @State private var panel=0
 @State private var collapsed=false
 private var checks:TurnVerification {summary.verification}
 private var hasChecks:Bool {!checks.history.isEmpty}
 private var showOutcome:Bool {
  if summary.phase == .active {return checks.stale && row?.running != true}
  return summary.phase == .completed && checks.title != nil && (summary.testResult != nil || checks.edit != nil || summary.failed==0 || checks.history.last?.id==summary.lastShell?.id)
 }
 private var row:Entry? {summary.current}
 private var tint:Color {
  if showOutcome && (checks.stale || checks.noTests || checks.edit != nil && checks.test==nil) {return .orange}
  if summary.testResult != nil {return .green}
  if summary.phase == .failed || summary.phase == .aborted || (summary.ended && summary.failed>0) {return .orange}
  return summary.ended ? (summary.testResult != nil ? .green:.secondary):blue
 }
 private var status:String {
  switch summary.phase {
  case .completed:return tr("本轮结果","Turn summary")
  case .aborted:return tr("本轮已中断","Interrupted")
  case .failed:return tr("本轮失败","Turn failed")
  case .active:return tr("正在进行","In progress")
  case .unknown:return row?.running==true ? tr("正在执行","Running"):tr("最近活动","Latest")
  }
 }
 private var heading:String {
  if !summary.ended,let test=checks.test,test.running,row?.id==test.id {
   return checks.retryFailure != nil ? tr("正在复测","Rerunning tests"):tr("正在运行测试","Running tests")
  }
  if showOutcome,let title=checks.title {
   if let result=summary.testResult {
    return result+(checks.recovered ? tr(" · 已恢复"," · Recovered"):"")
   }
   return title
  }
  if summary.ended {
   if summary.failed>0 {return tr("有 \(summary.failed) 条失败记录",summary.failed==1 ? "1 failed event":"\(summary.failed) failed events")}
   if summary.phase != .completed {return tr("执行未完成","Work interrupted")}
   if summary.total==0 {return tr("未记录工具活动","No activity recorded")}
   if summary.completed>0 {return tr("已完成 \(summary.completed)/\(summary.agents.count) 个子任务","\(summary.completed)/\(summary.agents.count) subtasks done")}
   if summary.lastShell?.noMatch==true {return tr("最后一次搜索未匹配","Last search had no matches")}
   if summary.lastShell?.status=="0" {return tr("最后一条命令成功","Last command succeeded")}
   return tr("本轮已结束","Turn ended")
  }
  guard let row else{return tr("等待活动记录…","Waiting for activity…")}
  if row.noMatch {return tr("搜索未匹配","No matches found")}
  if row.kind == .terminal && row.actionTitle==row.cmd {
   return row.running ? tr("正在执行命令","Running a command"):tr("最近的命令","Latest command")
  }
  if row.cmd=="wait_agent" {return tr("等待子任务返回","Waiting for subtasks")}
  return row.actionTitle
 }
 private var subtitle:String {
  if showOutcome {
   if checks.stale {return tr("上次测试后又修改了文件","Files changed after the last test")}
   if checks.build?.failed==true {return checks.build?.cmd ?? ""}
   if checks.commit?.failed==true {return checks.commit?.cmd ?? ""}
   if let test=checks.test {return test.cmd}
  }
  if summary.ended {
   if summary.failed>0 && summary.testResult != nil {
    return tr("此前有 \(summary.failed) 条失败记录","Earlier failed events · \(summary.failed)")
   }
   let commands=summary.commands==1 ? "1 command":"\(summary.commands) commands"
   let changes=summary.changes==1 ? "1 file event":"\(summary.changes) file events"
   return tr("\(summary.commands) 条命令 · \(summary.changes) 次文件变更",commands+" · "+changes)
  }
  guard let row else{return summary.context}
  if row.kind == .terminal {return row.cmd}
  return row.actionSource
 }
 private var progressLabel:String {
  guard glance,!summary.ended,checks.test?.id==row?.id,let p=checks.testProgress else{return ""}
  return " · \(p.step) / \(p.total)"
 }
 private var card:some View {
  Button{
   if showOutcome {panel=panel==0 ? 1:0}
   else if let target=summary.target {inspect(target)}
  }label:{
   VStack(alignment:.leading,spacing:4){
    HStack(spacing:4){
     Text(verbatim:heading+progressLabel).foregroundStyle(showOutcome && (checks.stale || checks.noTests) ? Color.orange:Color.primary).font(.system(size:glance ? 19:17,weight:.semibold)).lineLimit(2)
     Spacer(minLength:0)
     if row != nil {Image(systemName:showOutcome && panel != 0 ? "chevron.down":"chevron.right").font(.caption2).foregroundStyle(.secondary)}
    }
    Label(subtitle,systemImage:summary.ended ? "list.bullet.rectangle":row?.kind.icon ?? "clock")
     .font(.system(size:11.5)).foregroundStyle(.secondary)
    if showOutcome {
     Text(tr("验证清单","Checklist")+" · "+(checks.stale ? tr("上次测试 ","Prior test "):"")+(checks.test.map(testValue) ?? tr("未见测试","No test recorded")))
      .font(.system(size:11)).foregroundStyle(blue)
    }else if let row {
     let preview=summary.ended ? summary.lastResult:(summary.context.isEmpty || row.kind == .terminal ? row.glance:summary.context)
     if !preview.isEmpty && preview != subtitle && !(row.running && checks.testProgress != nil) {
      Text(verbatim:preview).font(.system(size:11)).foregroundStyle(row.failed ? Color.red:Color.secondary).lineLimit(2)
     }
    }
   }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
  }.buttonStyle(.plain).disabled(row==nil).accessibilityIdentifier(summary.ended ? "perch.result":"perch.now")
 }
 private func testValue(_ entry:Entry)->String {
  if entry.running {return tr("进行中","Running")}
  if entry.failed {return tr("失败","Failed")}
  if let n=TurnVerification.count(entry) {
   return n==0 ? tr("无用例","No tests"):tr("\(n) 项通过","\(n) passed")
  }
  return tr("命令成功","Exit 0")
 }
 private func checkRow(_ type:TurnVerification.Check,_ entry:Entry?,history:Bool=false)->some View {
  let prior = !history && checks.isPrior(type)
  let empty = type == .test && entry.flatMap(TurnVerification.count)==0
  let label=type == .test && entry?.id==checks.test?.id && checks.recovered && !empty ? tr("测试重试","Test retry"):type.label
  return Button{
   guard let entry else{return}
   panel=history ? 0:2
   inspect(entry)
  }label:{
   HStack(spacing:6){
    if history {Text(entry?.time ?? "").monospacedDigit().foregroundStyle(.secondary)}
    Image(systemName:entry==nil ? "circle":entry?.running==true ? "clock":entry?.failed==true ? "xmark.circle":empty ? "minus.circle":type == .edit ? "pencil":"checkmark.circle")
     .foregroundStyle(entry==nil ? Color.secondary:entry?.failed==true ? .red:empty || prior ? .orange:type == .edit || entry?.running==true ? blue:.green)
    Text(label).layoutPriority(1)
    Spacer(minLength:0)
    if let e=entry {
     let value=type == .edit ? e.actionSource:type == .test ? testValue(e):e.running ? tr("进行中","Running"):e.failed ? tr("失败","Failed"):tr("成功","Passed")
     Text((prior ? tr("上次 · ","Prior · "):"")+value).foregroundStyle(.secondary).truncationMode(.middle)
     Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.secondary)
    }else{Text(tr("未见记录","No record")).foregroundStyle(.secondary)}
   }.frame(height:23).background(history && entry?.id==pinned ? blue.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:5)).contentShape(Rectangle())
  }.buttonStyle(.plain).disabled(entry==nil).accessibilityIdentifier(history ? "perch.step."+(entry?.shortID ?? ""):"perch.check."+type.rawValue)
 }
 private var verification:some View {
  VStack(spacing:1){
   Button{panel=panel==0 ? 1:panel-1}label:{
    HStack{
     Label(panel==2 ? tr("变化时间线","Check history"):tr("验证清单","Checklist"),systemImage:panel==2 ? "chevron.left":"checklist")
     Spacer()
     if panel==0,let title=checks.title {Text(title).foregroundStyle(.secondary)}
     if panel != 2 {Image(systemName:panel==0 ? "chevron.right":"chevron.down")}
    }.frame(height:21).contentShape(Rectangle())
   }.buttonStyle(.plain).foregroundStyle(blue).accessibilityIdentifier("perch.checks")
   if panel==1 {
    ForEach(TurnVerification.Check.allCases,id:\.self){type in checkRow(type,checks[type])}
   }else if panel==2 {
    ScrollViewReader{proxy in
     ScrollView{
      LazyVStack(spacing:0){
       ForEach(checks.history){e in
        if let type=TurnVerification.classify(e) {checkRow(type,e,history:true).id(e.id)}
       }
      }
     }.frame(height:CGFloat(min(5,checks.history.count))*23)
      .onAppear{if let id=pinned ?? checks.history.last?.id {proxy.scrollTo(id,anchor:.center)}}
    }
   }
  }.font(.system(size:11.5))
 }
 @ViewBuilder private func resource(_ kind:ActivityKind,_ title:String,_ items:[(String,String,Entry)])->some View {
  if glance,kind != .agent,items.count>1 {
   resourceLine(kind,title,[items[0]])
   resourceLine(kind,title,Array(items.dropFirst()))
  }else{resourceLine(kind,title,items)}
 }
 private func resourceLine(_ kind:ActivityKind,_ title:String,_ items:[(String,String,Entry)])->some View {
  Group {
   if let first=items.first {
    let label=HStack(spacing:4){
     if !glance {Image(systemName:kind.icon).frame(width:14).foregroundStyle(.secondary)}
     Text(verbatim:title+" · "+first.0).truncationMode(.middle)
     if items.count>1 {Text("+\(items.count-1)").foregroundStyle(.secondary).fixedSize()}
     Spacer(minLength:2)
     Text(verbatim:(first.2.childEvent=="completed" ? "✓ ":"")+first.1).foregroundStyle(first.2.failed ? Color.red:first.2.childEvent=="completed" ? .green:.secondary)
      .minimumScaleFactor(0.85)
    }.font(.system(size:glance ? 13:11.5)).frame(maxWidth:.infinity,minHeight:glance ? 29:21).contentShape(Rectangle())
    Group {
     if items.count>1 {
      Menu {
       ForEach(items.indices,id:\.self){i in
        Button(items[i].0+" · "+items[i].1){inspect(items[i].2)}
       }
      }label:{label}.menuStyle(.borderlessButton).menuIndicator(.hidden)
     }else{
      Button{inspect(first.2)}label:{label}.buttonStyle(.plain)
     }
    }.help(items.map{$0.0+" · "+$0.1}.joined(separator:"\n"))
     .accessibilityIdentifier("perch.resource."+kind.rawValue)
   }
  }
 }
 @ViewBuilder private var caseRows:some View {
  let cases=checks.cases
  if !cases.isEmpty,let test=checks.test {
   Divider().padding(.vertical,2)
   ForEach(cases,id:\.id){item in
    let style:(String,String,Color)=switch item.state {
     case .passed:(tr("通过","Passed"),"checkmark.circle",.green)
     case .recovered:(tr("复测通过","Retry passed"),"checkmark.circle",.green)
     case .failed:(tr("失败","Failed"),"xmark.circle",.red)
     case .running:(tr("正在运行","Running"),"clock",blue)
    }
    Button{inspect(test)}label:{
     HStack{
      Text(verbatim:item.name).truncationMode(.middle)
      Spacer(minLength:2)
      Label(style.0,systemImage:style.1).foregroundStyle(style.2).fixedSize()
     }.font(.system(size:glance ? 13:11.5)).frame(height:glance ? 28:20).contentShape(Rectangle())
    }.buttonStyle(.plain).help(item.id).accessibilityIdentifier("perch.test.case")
   }
  }
 }
 var body:some View {
  VStack(alignment:.leading,spacing:3){
   HStack(spacing:5){
    Image(systemName:summary.ended ? "flag":row?.running==true ? "waveform":"clock")
    Text(status).fixedSize()
    if let row,!summary.ended,!row.elapsed.isEmpty {Text(row.elapsed).monospacedDigit().lineLimit(1)}
    Spacer(minLength:0)
    if !developer && !glance && (!summary.skills.isEmpty || !summary.servers.isEmpty || !summary.agents.isEmpty || checks.test != nil) {
     Button{collapsed.toggle()}label:{
      Image(systemName:collapsed ? "chevron.down":"chevron.up").frame(width:20,height:20)
     }.buttonStyle(.plain).accessibilityLabel(collapsed ? tr("展开摘要","Expand summary"):tr("收起摘要","Collapse summary"))
      .accessibilityIdentifier("perch.summary.toggle")
    }
    Button{developer.toggle()}label:{
     Label(developer ? tr("开发者","Developer"):tr("时间线","Timeline"),systemImage:developer ? "chevron.left.forwardslash.chevron.right":"list.bullet")
      .padding(.horizontal,7).padding(.vertical,3).background(Color.secondary.opacity(0.11),in:Capsule())
    }.buttonStyle(.plain).foregroundStyle(.secondary).fixedSize().accessibilityIdentifier("perch.mode").help(developer ? tr("切换到时间线","Switch to timeline"):tr("切换到开发者模式","Switch to developer mode"))
   }.font(.system(size:11,weight:.medium)).foregroundStyle(tint)
   if developer {
    if let row {
     Text(verbatim:row.cmd).font(.system(size:14,weight:.semibold)).foregroundStyle(row.risk?.tint ?? Color.primary)
     Label(row.actionSource,systemImage:row.kind.icon).font(.system(size:11)).foregroundStyle(.secondary)
    }
   } else {
    card
    if !summary.ended,let test=checks.test,test.id==row?.id,test.running {
     if !glance,let progress=checks.testProgress {
      HStack {
       ProgressView(value:Double(progress.step),total:Double(progress.total)).progressViewStyle(.linear)
       Text("\(progress.step) / \(progress.total)").monospacedDigit().font(.caption)
      }.accessibilityIdentifier("perch.test.progress")
     }
     if let failed=checks.retryFailure {
      Button{inspect(failed)}label:{
       Label(tr("上次测试失败，查看记录","Previous test failed · Inspect"),systemImage:"exclamationmark.triangle")
      }.buttonStyle(.plain).foregroundStyle(.orange).accessibilityIdentifier("perch.test.retry")
     }
    }
    if hasChecks && (panel != 0 || !showOutcome && (checks.edit != nil || summary.ended)) {verification}
    if showOutcome && summary.failed>0,let failed=summary.failures.first {
     Button{panel=0;inspect(failed)}label:{
      Label(tr("查看失败记录 · \(summary.failed)","Failed events · \(summary.failed)"),systemImage:"exclamationmark.circle").font(.system(size:11.5))
     }.buttonStyle(.plain).foregroundStyle(.orange).accessibilityIdentifier("perch.check.failures")
    }
    if (glance || !collapsed) && (!summary.skills.isEmpty || !summary.agents.isEmpty || !summary.servers.isEmpty) {
     Divider().padding(.vertical,3)
     resource(.skill,tr("技能","Skill"),summary.skills.map{($0.cmd,$0.skill?.status ?? "",$0)})
     resource(.mcp,"MCP",summary.servers.map{($0.name,$0.operation,$0.row)})
     resource(.agent,tr("子任务","Agent"),summary.agents.map{agent in
      let state=["started":tr("已启动","Started"),"completed":tr("已完成","Completed"),"interacted":tr("已更新","Updated"),"failed":tr("失败","Failed"),"aborted":tr("已中断","Interrupted"),"stopped":tr("已停止","Stopped")][agent.row.childEvent ?? ""] ?? agent.row.actionTitle
      return (agent.name,state,agent.row)
     })
    }
    if glance || !collapsed {caseRows}
   }
  }.onChange(of:row?.trace.turn){_,_ in panel=0;collapsed=false}
   .onChange(of:developer){_,_ in panel=0}
   .lineLimit(1).padding(.horizontal,glance ? 14:11).padding(.vertical,glance ? 12:6)
   .overlay(alignment:.bottom){Divider()}
 }
}

struct ActivityLine:View {
 let row:Entry
 let developer:Bool,selected:Bool,pinned:Bool
 var repeated=false,count=1,open=false,anyFailed=false
 var last:Entry?
 private var read:String? {ActivityBatch.readPath(row)}
 private var title:String {
  if developer {return row.cmd}
  if let read {
   if count>1 {return tr("连续读取文件","Read files")}
   return tr("读取 ","Read ")+(read as NSString).lastPathComponent
  }
  if row.cmd=="git rev-parse HEAD" {return tr("查看当前提交","Check current commit")}
  return row.actionTitle
 }
 private var source:String {
  if count>1,let read,let last,let path=ActivityBatch.readPath(last) {
   return read==path ? read:(read as NSString).lastPathComponent+" → "+(path as NSString).lastPathComponent
  }
  return row.actionSource
 }
 private var failed:Bool {row.failed || anyFailed}
 private var icon:String {
  if failed {return "exclamationmark.circle.fill"}
  if row.noMatch {return "magnifyingglass"}
  return row.kind.icon
 }
 var body:some View {
  HStack(spacing:7){
   if developer {
    Image(systemName:failed ? "exclamationmark.triangle.fill":row.kind.icon).foregroundStyle(failed ? Color.red:blue)
   }else{
    VStack(spacing:2){
     Rectangle().fill(Color.secondary.opacity(0.25)).frame(width:1,height:5)
     Image(systemName:icon).font(.system(size:14))
      .foregroundStyle(failed ? Color.red:row.running ? blue:Color.secondary)
     Rectangle().fill(Color.secondary.opacity(0.25)).frame(width:1)
    }.frame(width:16)
   }
   VStack(alignment:.leading,spacing:3){
    HStack(spacing:4){
     if pinned {Image(systemName:"pin.fill").foregroundStyle(blue)}
     if let risk=row.risk {Image(systemName:risk.symbol).foregroundStyle(risk.tint).help(risk.summary)}
     Text(verbatim:title)
      .font(.system(size:developer ? 11.5:12.5,weight:.medium,design:developer ? .monospaced:.default))
      .foregroundStyle(row.risk?.tint ?? (selected ? blue:Color.primary))
     Spacer(minLength:0)
     if count>1 {
      Text("×\(count)").foregroundStyle(blue)
      Image(systemName:open ? "chevron.down":"chevron.right")
     }else {
      if row.noMatch {
       Text(tr("未匹配","No match")).foregroundStyle(.secondary).fixedSize().help(row.resultLabel)
      } else if developer || row.running || failed {
       Text(row.running ? "LIVE":failed ? row.resultLabel:row.elapsed).foregroundStyle(failed ? Color.red:row.running ? blue:Color.secondary)
      } else {
       Image(systemName:pinned ? "chevron.down":"chevron.right").foregroundStyle(.secondary).help(row.elapsed)
      }
     }
    }.font(.system(size:10)).monospacedDigit()
    HStack(spacing:4){
     if developer || repeated {
      Text(verbatim:[row.time,row.kind.label,"#"+row.shortID].filter{!$0.isEmpty}.joined(separator:" · ")).monospacedDigit()
     } else {
      Text(verbatim:source).truncationMode(.middle)
     }
    }.font(.system(size:11)).foregroundStyle(.secondary)
   }
  }.lineLimit(1).padding(.horizontal,6).frame(height:developer ? 39:46)
   .background(selected ? blue.opacity(0.11):Color.clear,in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
 }
}
