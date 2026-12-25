import SwiftUI

struct TokenAmount:Decodable {
 let input:Int,output:Int
 var cached:Int? = nil
 var total:Int {input+output}
 var uncached:Int? {
  guard let cached,cached>=0,cached<=input else{return nil}
  return input-cached
 }
 var hitRate:Double? {
  guard input>0,let cached,uncached != nil else{return nil}
  return Double(cached)/Double(input)
 }
}
struct TokenPair:Decodable,Identifiable {
 let id:String
 let codex:TokenAmount?,perch:TokenAmount?
 var models:[String:Int]? = nil
 var encodings:[String]? = nil
 var fallback:Bool? = nil
 var perchModels:[String:Int]? = nil
 var cacheReason:String? = nil
 var gapSeconds:Int? = nil
 var cacheGap:Double? {
  guard let a=codex?.hitRate,let b=perch?.hitRate else{return nil}
  return (b-a)*100
 }
 var delta:String {
  guard let a=codex?.total,let b=perch?.total,a>0 else{return "—"}
  return String(format:"%+.1f%%",100*Double(b-a)/Double(a))
 }
}
struct TokenReport:Decodable {
 let turns:[TokenPair]
 let codex:TokenAmount?,perch:TokenAmount?
 let partial:Bool
 var valid:Bool {
  ([session]+turns).allSatisfy { pair in
   [pair.codex,pair.perch].compactMap{$0}.allSatisfy {
    (0...Int.max/4).contains($0.input) && (0...Int.max/4).contains($0.output)
   }
  }
 }
 var session:TokenPair {
  func totals(_ path:KeyPath<TokenPair,[String:Int]?>)->[String:Int] {
   var result=[String:Int]()
   for turn in turns {
    for (name,count) in turn[keyPath:path] ?? [:] where count>=0 && count<=Int.max-result[name,default:0] {
     result[name,default:0]+=count
    }
   }
   return result
  }
  return TokenPair(id:"",codex:codex,perch:perch,models:totals(\.models),
                   encodings:Set(turns.flatMap{$0.encodings ?? []}).sorted(),fallback:turns.contains{$0.fallback==true},perchModels:totals(\.perchModels))
 }
}
enum TokenSource:Equatable {
 case file(URL),ssh(String)
}

// Only the selected Flow owns a reader. Closing the pipe also ends the remote poll.
@MainActor final class TokenReader:ObservableObject {
 @Published var report:TokenReport?
 @Published var failure:String?
 private static let checkpoints:NSCache<NSData,NSData> = {
  let cache=NSCache<NSData,NSData>()
  cache.countLimit=6;cache.totalCostLimit=6*1024*1024
  return cache
 }()
 private var process:Process?
 private var input:FileHandle?
 func stop(){
  try? input?.close();input=nil
  if let process,process.isRunning {process.terminate()}
  process=nil;report=nil;failure=nil
 }
 func start(_ source:TokenSource?){
  stop()
  guard let source else{return}
  let setupFailure=tr("Token 初始化失败","Token setup failed")
  guard let script=Bundle.main.url(forResource:"tokens",withExtension:"py"),
        let vocab=Bundle.main.url(forResource:"o200k",withExtension:"gz"),
        let second=Bundle.main.url(forResource:"cl100k",withExtension:"gz"),
        let code=try? Data(contentsOf:script),var data=try? Data(contentsOf:vocab),
        let other=try? Data(contentsOf:second) else{failure=setupFailure;return}
  let p=Process()
  let args:[String]
  let remote:Bool
  switch source {
  case .file(let url):remote=false;args=[url.path,""]
  case .ssh(let id):
   guard UUID(uuidString:id) != nil,Workspace.current != nil else{failure=setupFailure;return}
   remote=true;args=[id,Workspace.path]
  }
  let mode=UserDefaults.standard.string(forKey:"perch.tokenizer") ?? "auto"
  guard let key=try? JSONEncoder().encode([remote ? Workspace.hostName:"",mode]+args) else{return}
  let saved=Self.checkpoints.object(forKey:key as NSData) as Data? ?? Data()
  let parameters:[Any]=[args[0],args[1],data.count,mode,saved.count]
  data.append(other)
  guard let payload=try? JSONSerialization.data(withJSONObject:parameters).base64EncodedString() else{failure=setupFailure;return}
  let run="import base64;exec(base64.b64decode(\""+code.base64EncodedString()+"\"))"
  switch source {
  case .file:
   TokenPython.configure(p,arguments:["-c",run,payload,String(data.count)])
  case .ssh:
   p.executableURL=URL(fileURLWithPath:"/usr/bin/ssh")
   let command="/usr/bin/python3 -I -B -c 'import sqlite3, gzip, json' </dev/null >/dev/null 2>&1 || exit 69; exec /usr/bin/python3 -I -B -c '"+run+"' "+payload+" "+String(data.count)
   p.arguments=["-T"]+Workspace.sshOptions+["-o","ConnectTimeout=7","-o","ServerAliveInterval=5","-o","ServerAliveCountMax=2",Workspace.hostName,command]
  }
  data.append(saved)
  let pipe=Pipe(),out=Pipe()
  p.standardInput=pipe;p.standardOutput=out;p.standardError=FileHandle.nullDevice
  let writer=pipe.fileHandleForWriting
  _=fcntl(writer.fileDescriptor,F_SETNOSIGPIPE,1)
  do {try p.run()}catch{failure=setupFailure;return}
  process=p;input=writer
  DispatchQueue.global(qos:.utility).async { [weak self] in
   do {try writer.write(contentsOf:data)} catch {try? writer.close()}
   var buffer=Data()
   while true {
    let chunk=out.fileHandleForReading.availableData
    if chunk.isEmpty {break}
    buffer.append(chunk)
    if buffer.count>16*1024*1024 {p.terminate();break}
    while let end=buffer.firstIndex(of:10) {
     if buffer.first==64 {
      let state=Data(buffer[..<end].dropFirst())
      DispatchQueue.main.async { [weak self] in
       if self?.process===p && state.count<=2*1024*1024 {
        Self.checkpoints.setObject(state as NSData,forKey:key as NSData,cost:state.count)
       }
      }
     }else if let value=try? JSONDecoder().decode(TokenReport.self,from:buffer[..<end]),value.valid {
      DispatchQueue.main.async { [weak self] in
       if self?.process===p {self?.report=value}
      }
     }
     buffer.removeSubrange(...end)
    }
   }
   p.waitUntilExit()
   DispatchQueue.main.async { [weak self] in
    if self?.process===p {
     self?.stop()
     self?.failure=TokenPython.issue(p.terminationStatus,remote:remote)
    }
   }
  }
 }
}

private func shortCount(_ n:Int?)->String {
 guard let n else{return "—"}
 for (unit,suffix) in [(1000000000,"B"),(1000000,"M"),(1000,"K")] where n>=unit {
  return String(format:"%.1f",Double(n)/Double(unit))+suffix
 }
 return String(n)
}

struct TokenLine:View {
 let pair:TokenPair
 let report:TokenReport
 @State private var open=false
 var body:some View {
  let session=pair.id.isEmpty
  Button{open.toggle()}label:{
   HStack(spacing:4){
    if session {
     Text((pair.codex.map{shortCount($0.total)} ?? pair.perch.map{"≈"+shortCount($0.total)} ?? "—")+" Token").lineLimit(1).fixedSize()
    } else {
     let estimate=pair.perch == nil ? "—":"≈"+shortCount(pair.perch?.total)
     Text("Codex \(shortCount(pair.codex?.total))   Perch \(estimate)")
      .fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.76)
     Spacer(minLength:0)
     ViewThatFits(in:.horizontal){
      Text(pair.delta).foregroundStyle(.secondary).fixedSize()
      EmptyView()
     }
    }
    Image(systemName:"chevron.right").font(.system(size:8))
   }.font(.system(size:10)).monospacedDigit()
    .padding(.leading,session ? 2:20).padding(.trailing,session ? 0:8).frame(height:session ? 25:19)
    .contentShape(Rectangle())
  }.buttonStyle(.plain)
   .accessibilityIdentifier(session ? "perch.tokens.session":"perch.tokens.turn")
   .help(session ? tr("会话 Token 用量与全部轮次","Session tokens and all turns"):tr("本轮 Token 用量","Turn tokens"))
   .popover(isPresented:$open){TokenDetail(report:report,initial:pair.id)}
 }
}

private struct TokenComparison:View {
 let analyze:()->Void
 let pair:TokenPair
 private let recorded=Color.teal
 private let estimated=Color.indigo

 private func difference(_ gap:Double)->String {
  if abs(gap)<0.005 {return tr("约相同","About equal")}
  let format = gap>0 ? tr("高 %.2f 个百分点","%.2f pp higher"):tr("低 %.2f 个百分点","%.2f pp lower")
  return String(format:format,abs(gap))
 }
 private func misses(_ gap:Int)->String {
  let n=abs(gap).formatted()
  if gap==0 {return tr("未命中输入相同","Equal uncached input")}
  return gap>0 ? tr("未命中输入多估 \(n) 个 Token","Uncached input overestimated by \(n) tokens")
               : tr("未命中输入少估 \(n) 个 Token","Uncached input underestimated by \(n) tokens")
 }
 private func bar(_ name:String,_ value:Double?,_ tint:Color)->some View {
  HStack(spacing:8){
   Text(name).frame(width:82,alignment:.leading)
   GeometryReader { proxy in
    Capsule().fill(Color.secondary.opacity(0.16)).overlay(alignment:.leading) {
     Capsule().fill(tint).frame(width:proxy.size.width*CGFloat(value ?? 0))
    }
   }.frame(height:7)
   Text(value.map{String(format:"%.2f%%",$0*100)} ?? "—")
    .fontWeight(.semibold).frame(width:64,alignment:.trailing)
  }.font(.system(size:12))
 }
 private func header(_ name:String,_ color:Color)->some View {
  HStack(spacing:4){
   Circle().fill(color).frame(width:7,height:7)
   Text(name)
  }.frame(width:104,alignment:.trailing)
 }
 private func row(_ title:String,_ a:Int?,_ b:Int?)->some View {
  HStack {
   Text(title)
   Spacer(minLength:0)
   Text(a?.formatted() ?? "—").frame(width:104,alignment:.trailing)
   Text(b?.formatted() ?? "—").frame(width:104,alignment:.trailing)
  }.lineLimit(1).minimumScaleFactor(0.72)
 }
 var body:some View {
  let a=pair.codex,b=pair.perch
  VStack(alignment:.leading,spacing:8){
   VStack(alignment:.leading,spacing:8) {
    HStack {
     Text(tr("输入缓存命中率","Input cache hit rate")).fontWeight(.semibold)
     Spacer()
     if let gap=pair.cacheGap {
      Button(action:analyze){
       HStack(spacing:3){
        Text("Perch "+difference(gap))
        Image(systemName:"chevron.right")
       }.font(.system(size:11,weight:.medium)).lineLimit(1).minimumScaleFactor(0.75)
      }.buttonStyle(.borderless).accessibilityIdentifier("perch.cache.analysis").help(tr("分析会话缓存偏差","Analyze session cache gap"))
     }
    }
    bar(tr("Codex 记录","Codex"),a?.hitRate,recorded)
    bar(tr("Perch 估算","Perch est."),b?.hitRate,estimated)
    if let x=a?.uncached,let y=b?.uncached {
     Text(misses(y-x)).font(.system(size:11,weight:.medium)).foregroundStyle(.primary.opacity(0.82))
      .fixedSize(horizontal:false,vertical:true)
    }
   }.padding(10).background(Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:9))
   HStack {
    Text("Tokens")
    Spacer()
    header("Codex",recorded)
    header(tr("Perch 估算","Perch est."),estimated)
   }.font(.caption).foregroundStyle(.secondary)
   row(tr("输入","Input"),a?.input,b?.input).fontWeight(.medium)
   row(tr("   命中","   Cached"),a?.cached,b?.cached).foregroundStyle(.primary.opacity(0.78))
   row(tr("   未命中","   Uncached"),a?.uncached,b?.uncached).foregroundStyle(.primary.opacity(0.78))
   row(tr("输出","Output"),a?.output,b?.output)
   Divider()
   row(tr("合计","Total"),a?.total,b?.total).fontWeight(.semibold)
   if let a,let b {
    HStack {
     Text(tr("总量差异","Total gap"))
     Spacer()
     Text((b.total-a.total).formatted(.number.sign(strategy:.always())))
     Text(pair.delta).fontWeight(.medium)
    }.font(.caption).foregroundStyle(.secondary)
   }
  }.monospacedDigit()
 }
}

struct CacheImpact:Identifiable {
 let index:Int
 let turn:TokenPair
 let points:Double
 var id:String {turn.id}
 var evidence:String {
  let reason:String
  switch turn.cacheReason {
  case "first": reason=tr("未找到之前的输入","No previous input")
  case "compact": reason=tr("上下文已压缩","Context compacted")
  case "model": reason=tr("模型或词表变化","Model or tokenizer changed")
  case "expired": reason=tr("超过估算窗口","Outside reuse window")
  case "short": reason=tr("可复用前缀较短","Short prefix")
  case "reuse": reason=tr("按可见前缀估算复用","Visible prefix reused in estimate")
  default: reason=tr("缺少请求信息","Request details unavailable")
  }
  guard let s=turn.gapSeconds,s>=0 else{return reason}
  let time=s>=3600 ? String(format:"%dh %02dm",s/3600,s%3600/60) : s>=60 ? "\(s/60)m \(s%60)s":"\(s)s"
  return time+" · "+reason
 }
}
extension TokenReport {
 var impacts:[CacheImpact] {
  guard let a=codex?.input,let b=perch?.input,a>0,b>0 else{return []}
  return turns.enumerated().compactMap { i,t -> CacheImpact? in
   guard t.cacheGap != nil,let x=t.codex?.uncached,let y=t.perch?.uncached else{return nil}
   return CacheImpact(index:i,turn:t,points:100*(Double(x)/Double(a)-Double(y)/Double(b)))
  }.sorted { abs($0.points)==abs($1.points) ? $0.index<$1.index : abs($0.points)>abs($1.points) }
 }
}
struct CacheAnalysis:View {
 let report:TokenReport
 let choose:(String?)->Void
 private func rate(_ value:Double?)->String {
  value.map{String(format:"%.2f%%",$0*100)} ?? "—"
 }
 var body:some View {
  let rows=report.impacts
  VStack(alignment:.leading,spacing:10){
   HStack {
    Button{choose(nil)}label:{Label(tr("返回","Back"),systemImage:"chevron.left")}.buttonStyle(.borderless)
    Spacer()
    Text(tr("缓存偏差分析","Cache gap analysis")).font(.headline)
    Spacer()
    Text("\(rows.count)/\(report.turns.count)").foregroundStyle(.secondary)
   }
   VStack(alignment:.leading,spacing:5){
    Text(tr("会话命中率","Session hit rate")).font(.caption).foregroundStyle(.secondary)
    HStack {
     Text("Codex "+rate(report.codex?.hitRate))
     Spacer()
     Text("Perch "+rate(report.perch?.hitRate))
    }.fontWeight(.semibold)
    if let gap=report.session.cacheGap {
     Text(String(format:tr("估算偏差 %+.3f 个百分点","Estimate gap %+.3f pp"),gap)).foregroundStyle(Color.accentColor)
    }
   }.padding(10).background(Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:9))
   Text(tr("按影响大小排序。用本轮未命中量除以各自会话总输入，取 Codex 减 Perch。负值拉低估算。下方为首个请求的间隔与估算依据。","Ranked by impact. Each turn’s misses are divided by each side’s session input, then subtracted (Codex − Perch). Notes describe the opening request and its interval."))
    .fixedSize(horizontal:false,vertical:true).foregroundStyle(.secondary).font(.caption)
   if report.partial || rows.count<report.turns.count || abs(rows.reduce(0){$0+$1.points} - (report.session.cacheGap ?? 0))>0.0001 {
    Text(tr("数据不完整，仅列出可比较的轮次。","Partial data. Only comparable turns are shown.")).font(.caption).foregroundStyle(.orange)
   }
   HStack {
    Text(tr("轮次","Turn")).frame(width:40,alignment:.leading)
    Text("Codex").frame(width:68)
    Text("Perch").frame(width:68)
    Spacer()
    Text(tr("影响（百分点）","Impact (pp)"))
   }.font(.caption).foregroundStyle(.secondary)
   ScrollView {
    LazyVStack(alignment:.leading,spacing:6){
     ForEach(rows){row in
      Button{choose(row.id)}label:{
       VStack(alignment:.leading,spacing:4){
        HStack {
         Text("#\(row.index+1)").frame(width:40,alignment:.leading)
         Text(rate(row.turn.codex?.hitRate)).frame(width:68)
         Text(rate(row.turn.perch?.hitRate)).frame(width:68)
         Spacer()
         Text(abs(row.points)<0.0005 ? "≈0":String(format:"%+.3f",row.points)).fontWeight(.semibold)
          .foregroundStyle(abs(row.points)<0.0005 ? Color.secondary : row.points<0 ? .orange:.indigo)
         Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.secondary)
        }
        Text(row.evidence).font(.caption).foregroundStyle(.secondary)
       }.padding(.vertical,4).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier("perch.cache.turn.\(row.index+1)")
      Divider()
     }
    }
   }.frame(height:300)
  }.font(.system(size:12)).monospacedDigit().frame(width:326).padding(14)
 }
}

struct TokenDetail:View {
 @State private var analyzing=false
 let report:TokenReport
 let initial:String
 @State private var selected:String?
 @State private var explain=false
 private func modelLine(_ name:String,_ actual:Int,_ estimate:Int?)->some View {
  let gap = estimate.flatMap { n in actual>0 ? String(format:"%+.1f%%",100*(Double(n)/Double(actual)-1)):nil }
  return HStack {
   Text(name).truncationMode(.middle).help(name)
   Spacer(minLength:0)
   Text(shortCount(actual)).frame(width:64,alignment:.trailing)
   Text(shortCount(estimate)).frame(width:64,alignment:.trailing)
   Text(gap ?? "—").frame(width:53,alignment:.trailing)
  }.lineLimit(1).font(.system(size:11)).monospacedDigit().minimumScaleFactor(0.75)
 }
 private func line(_ title:String,_ a:Int?,_ b:Int?)->some View {
  HStack {
   Text(title)
   Spacer()
   Text(a?.formatted() ?? "—").frame(width:101,alignment:.trailing)
   Text(b?.formatted() ?? "—").frame(width:101,alignment:.trailing)
  }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
 }
 var body:some View {
  if analyzing {
   CacheAnalysis(report:report){id in
    if let id {selected=id}
    analyzing=false
   }
  } else {
   details
  }
 }
 private var details:some View {
  let key=selected ?? initial
  let index=report.turns.firstIndex{$0.id==key}
  let pair=index.map{report.turns[$0]} ?? report.session
  return VStack(alignment:.leading,spacing:9){
   HStack {
    Text(index.map{tr("第 \($0+1) 轮","Turn \($0+1)")} ?? tr("整个会话","Session")).font(.headline)
    Spacer()
    Button{explain.toggle()}label:{Image(systemName:"info.circle")}
     .buttonStyle(.plain).help(tr("如何估算缓存？","How is cache reuse estimated?"))
    if index != nil {Button(tr("会话合计","Session total")){selected=""}.controlSize(.small)}
   }
   if explain {
    Text(tr("Perch 比较相邻请求，估算同一模型可复用的可见输入前缀。GPT-5.6 及以上按 12 小时乐观估算，其他模型按 5 或 30 分钟估算。间隔较长时可能高估。切换模型或压缩上下文后重新计算。命中已计入输入。— 表示无数据。","Perch estimates the visible input prefix shared by consecutive requests to one model. It assumes up to 12 hours for GPT-5.6 and later, or 5 or 30 minutes for older models. Long gaps may overstate hits. Compaction or model changes reset the estimate. Cached tokens are included in input. — means unavailable."))
     .font(.caption).fixedSize(horizontal:false,vertical:true).foregroundStyle(.secondary)
   }
   TokenComparison(analyze:{analyzing=true},pair:pair)
   if let models=pair.models,!models.isEmpty {
    Divider()
    HStack {
     Text(tr("模型","Model"))
     Spacer()
     Text("Codex").frame(width:64,alignment:.trailing)
     Text("Perch").frame(width:64,alignment:.trailing)
     Text(tr("差异","Gap")).frame(width:53,alignment:.trailing)
    }.font(.caption).foregroundStyle(.secondary)
    ScrollView {
     VStack(spacing:3) {
      ForEach(models.keys.sorted(),id:\.self){name in
       modelLine(name,models[name,default:0],pair.perchModels?[name])
      }
     }
    }.frame(height:min(78,CGFloat(models.count)*20))
   }
   if let names=pair.encodings,!names.isEmpty {
    let note=pair.fallback==true ? tr(" · 含回退"," · fallback"):""
    HStack {
     Text(tr("估算词表","Tokenizer"))
     Spacer()
     Text(names.joined(separator:" + ")+note)
    }.font(.caption)
   }
   Text(tr("Perch 按重复输入前缀估算，实际命中以 Codex 为准。差异为估算减记录。","Perch estimates repeated prefixes. Codex reports actual hits. Gaps show estimate minus recorded usage."))
    .fixedSize(horizontal:false,vertical:true).font(.caption).foregroundStyle(.secondary)
   let covered=report.turns.filter{$0.codex != nil && $0.perch != nil}.count
   if report.partial {Text(tr("部分内容未计入估算","Some content was omitted")).font(.caption).foregroundStyle(.orange)}
   Divider()
   HStack {
    Text(tr("轮次","Turns")+" · \(covered)/\(report.turns.count)").help(tr("有两组用量的轮次，最新在前","Turns with both totals, newest first"))
    Spacer()
    Text("Codex").frame(width:101,alignment:.trailing)
    Text(tr("Perch 估算","Perch est.")).frame(width:101,alignment:.trailing)
   }.font(.caption).foregroundStyle(.secondary)
   ScrollView{
    LazyVStack(spacing:2){
     ForEach(report.turns.indices.reversed(),id:\.self){i in
      let row=report.turns[i]
      Button{selected=row.id}label:{
       line("#"+String(i+1),row.codex?.total,row.perch?.total)
        .padding(.vertical,4).background(row.id==key ? Color.accentColor.opacity(0.13):Color.clear,in:RoundedRectangle(cornerRadius:4)).contentShape(Rectangle())
      }.buttonStyle(.plain)
     }
    }
   }.frame(height:min(explain ? 52:104,CGFloat(report.turns.count)*26))
  }.font(.system(size:12)).frame(width:326).padding(14)
 }
}
