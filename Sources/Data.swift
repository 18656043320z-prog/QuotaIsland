import AppKit
typealias Obj=[String:Any]
let fm=FileManager.default,home=FileManager.default.homeDirectoryForCurrentUser
struct Meter {let label:String;let used:Double;var reset:Date?=nil}
struct Snapshot {var time:Date?=nil;var rows:[Meter]=[];var shared=false}
func dateString(_ d:Date,_ format:String)->String{let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.dateFormat=format;return f.string(from:d)}
func claude()->Snapshot { QuotaFiles.shared.claude() }
func codex()->Snapshot { QuotaFiles.shared.codex() }

// Store only parsed quota values and metadata. Never retain lines or session contents.
private final class QuotaFiles:@unchecked Sendable {
 static let shared=QuotaFiles()
 private let lock=NSLock()
 private let iso=ISO8601DateFormatter()
 private let folder=DateFormatter()
 private struct Stamp:Equatable{
  let modified:Date
  let size:Int
  let created:Date?
  init?(_ file:URL){
   guard let data=try? file.resourceValues(forKeys:[.contentModificationDateKey,.creationDateKey,.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]),
         data.isRegularFile==true,data.isSymbolicLink != true,let date=data.contentModificationDate,let bytes=data.fileSize else{return nil}
   modified=date;size=bytes;created=data.creationDate
  }
 }
 private var local:(Stamp,Snapshot)?
 private var cache=[URL:(Stamp,Snapshot)]()
 init(){
  iso.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
  folder.locale=Locale(identifier:"en_US_POSIX");folder.dateFormat="yyyy/MM/dd"
 }
 func claude()->Snapshot{
  lock.lock();defer{lock.unlock()}
  let file=home.appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json")
  guard let stamp=Stamp(file) else{local=nil;return Snapshot()}
  if let saved=local,saved.0==stamp{return saved.1}
  let sample=autoreleasepool{readClaude(file)}
  if sample.time != nil{local=(stamp,sample)}
  return sample
 }
 private func readClaude(_ file:URL)->Snapshot{
 guard let data=try? Data(contentsOf:file),let o=(try? JSONSerialization.jsonObject(with:data)) as? Obj, o["version"] as? Int==2,let s=(o["samples"] as? [Obj])?.last,let t=s["t"] as? Double,let u=s["u"] as? Obj else {return Snapshot()}
 var a=Snapshot(time:Date(timeIntervalSince1970:t/1000))
 for (k,l) in [("fh","5 小时"),("sd","7 天")] {if let n=u[k] as? Double,n>=0,n<=100 {a.rows.append(Meter(label:l,used:n))}}
 return a
}
 func codex()->Snapshot{
  lock.lock();defer{lock.unlock()}
  let root=home.appendingPathComponent(".codex/sessions")
  folder.timeZone = .current
  let now=Date()
  var files=[(URL,Stamp)]()
  for i in 0...7 {
   let day=folder.string(from:now.addingTimeInterval(-86400*Double(i)))
   let directory=root.appendingPathComponent(day)
   let keys:[URLResourceKey]=[.contentModificationDateKey,.creationDateKey,.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]
   for url in (try? fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:keys)) ?? [] where url.pathExtension=="jsonl" {
    if let stamp=Stamp(url){files.append((url,stamp))}
   }
  }
  var next=[URL:(Stamp,Snapshot)](),best=Snapshot()
  for (url,stamp) in files.sorted(by:{$0.1.modified>$1.1.modified}).prefix(10){
   if let t=best.time,stamp.modified<t.addingTimeInterval(-60){continue}
   let current:Snapshot
   if let saved=cache[url],saved.0==stamp{current=saved.1}
   else if let sample=autoreleasepool(invoking:{readTail(url)}){current=sample}
   else{continue}
   next[url]=(stamp,current)
   if let t=current.time,t>(best.time ?? .distantPast){best=current}
  }
  cache=next
  return best
 }
 private func readTail(_ url:URL)->Snapshot?{
 let key=Data("\"type\":\"token_count\"".utf8)
 guard let h=try? FileHandle(forReadingFrom:url) else {return nil}
 defer{try? h.close()}
 guard let n=try? h.seekToEnd() else {return nil}
 // Walk the same final MiB from the end. Most polls stop in the first
 // block. Keep at most one incomplete line across block boundaries.
 let lower=n>1048576 ? n-1048576 : 0
 var end=n,tail=Data()
 while end>lower{
  let count=Int(min(end-lower,65536))
  end-=UInt64(count)
  guard (try? h.seek(toOffset:end)) != nil,var data=try? h.read(upToCount:count),data.count==count else{return nil}
  data.append(tail)
  let found:Snapshot?=autoreleasepool{
   var right=data.endIndex
   while right>0 {
    let split=data[..<right].lastIndex(of:10)
    let left=split.map{$0+1} ?? 0
    if split==nil && end>lower{
     tail=Data(data.prefix(min(right,65536)))
     break
    }
    let line=data[left..<right]
    right=split ?? 0
    if right==0{tail.removeAll(keepingCapacity:false)}
    guard line.count<65536,line.range(of:key) != nil else{continue}
    guard let obj=(try? JSONSerialization.jsonObject(with:line)) as? Obj,
          obj["type"] as? String=="event_msg",let ts=obj["timestamp"] as? String,
          let dt=iso.date(from:ts) ?? ISO8601DateFormatter().date(from:ts),
          let p=obj["payload"] as? Obj,p["type"] as? String=="token_count",
          let r=p["rate_limits"] as? Obj,r["limit_id"] as? String=="codex" else{continue}
    var a=Snapshot(time:dt)
    for key in ["primary","secondary"]{
     guard let x=r[key] as? Obj,let used=x["used_percent"] as? Double,used>=0,
           let min=x["window_minutes"] as? Int else{continue}
     let label=min%1440==0 ? "\(min/1440) 天" : min%60==0 ? "\(min/60) 小时" : "\(min) 分钟"
     a.rows.append(Meter(label:label,used:used,reset:(x["resets_at"] as? Double).map{Date(timeIntervalSince1970:$0)}))
    }
    if !a.rows.isEmpty{
     let plan=r["plan_type"] as? String ?? ""
     a.shared=["pro","prolite","promax"].contains(plan) && a.rows.count==1 && a.primary?.label=="7 天"
     return a
    }
   }
   return nil
  }
  if let sample=found{return sample}
 }
 return Snapshot()
 }
}
enum Product:String,CaseIterable {
 case claude="Claude", codex="Codex", gpt="ChatGPT", ag="Antigravity"
 static func displayOrder(merged:Bool)->[Product] {
  merged ? [.gpt,.claude,.ag] : [.gpt,.claude,.codex,.ag]
 }
 var manual:Bool { self == .gpt }
 var appName:String { self == .codex ? "ChatGPT" : rawValue }
 var key:String {"manual."+rawValue}
 func saved()->Snapshot{
  guard let values=UserDefaults.standard.dictionary(forKey:key),let pct=values["remaining"] as? Int,let t=values["time"] as? Date else{return Snapshot()}
  return Snapshot(time:t,rows:[Meter(label:"手动记录",used:Double(100-pct),reset:values["reset"] as? Date)])
 }
 func save(_ percent:Int, _ date:Date?){
  guard manual else{return}
  var v:[String:Any]=["remaining":percent,"time":Date()]
  if let date=date{v["reset"]=date}
  UserDefaults.standard.set(v,forKey:key)
 }
}
extension Snapshot{
 var primary:Meter? {rows.first{$0.label=="7 天"} ?? rows.first}
 var secondary:Meter? {rows.first{$0.label != primary?.label}}
 var stamp:String {
  guard let t=time else{return "暂无记录"}
  return dateString(t,Calendar.current.isDateInToday(t) ? "HH:mm":"M/d HH:mm")
 }
}
extension Meter{
 var expired:Bool {reset.map{$0<=Date()} ?? false}
 var left:Double {max(0,100-used)}
 var leftString:String {expired ? "待更新":formatPct(left)}
 var period:String {label=="7 天" ? "每周额度":label+"额度"}
}
func formatPct(_ n:Double)->String {
 String(format:n.rounded()==n ? "%.0f%%":"%.1f%%",n)
}
func countdown(_ date:Date)->String {
 let sec=Int(date.timeIntervalSinceNow)
 if sec<=0{return "已到重置时间"}
 let t=sec/60
 if t>=1440{return "\(t/1440) 天 \(t/60%24) 小时 \(t%60) 分后重置"}
 if t>=60{return "\(t/60) 小时 \(t%60) 分后重置"}
 return "\(t) 分 \(sec%60) 秒后重置"
}
func tokens(_ n:Double)->String {
 for (m,s) in [(1e9,"B"),(1e6,"M"),(1e3,"K")] where n>=m {
 return String(format:"%.1f",n/m).replacingOccurrences(of:".0",with:"")+s
 }
 return String(Int(n))
}

// Read the quota rows offered by Google's bundled CLI. No conversation or auth data is kept.
enum AGQuota {
 static let key="AGUsageRows3"
 static let prefs=UserDefaults(suiteName:"local.community.QuotaIsland") ?? .standard
 static func stored()->Snapshot{
  let d=prefs.dictionary(forKey:key)
  guard let t=d?["date"] as? Date,let rows=d?["rows"] as? [[String:Any]] else{return Snapshot()}
  return Snapshot(time:t,rows:rows.compactMap { row in
   guard let label=row["label"] as? String,let n=row["used"] as? Double else{return nil}
   return Meter(label:label,used:n,reset:row["reset"] as? Date)
  })
 }
 static func query()->Snapshot?{
  let proc=Process(),pipe=Pipe()
  proc.executableURL=URL(fileURLWithPath:"/Applications/Gemini.app/Contents/Helpers/agy")
  proc.arguments=["usage","--json"]
  proc.currentDirectoryURL=URL(fileURLWithPath:"/private/tmp")
  proc.standardOutput=pipe;proc.standardError=FileHandle.nullDevice;proc.standardInput=FileHandle.nullDevice
  do{try proc.run()}catch{return nil}
  DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+22){if proc.isRunning{proc.terminate()}}
  let data=pipe.fileHandleForReading.readDataToEndOfFile()
  proc.waitUntilExit()
  guard proc.terminationStatus==0,let obj=(try? JSONSerialization.jsonObject(with:data)) as? Obj,
   let cmd=obj["command"] as? Obj,cmd["name"] as? String=="usage",let payload=cmd["data"] as? Obj,
   let groups=payload["groups"] as? [Obj] else{return nil}
  let fmt=ISO8601DateFormatter()
  var rows=[[String:Any]]()
  for group in groups{
   guard let name=group["name"] as? String,let buckets=group["buckets"] as? [Obj] else{continue}
   let prefix=name=="Gemini Models" ? "Gemini" : name=="Claude and GPT models" ? "Claude / GPT":String(name.prefix(14))
   for b in buckets{
    guard let n=b["remaining_fraction"] as? Double,(0...1).contains(n),let k=b["name"] as? String else{continue}
    let w=k.lowercased().contains("week") ? "每周":k.lowercased().contains("five hour") ? "5 小时":String(k.prefix(7))
    var v:Obj=["label":prefix+" · "+w,"used":(1-n)*100]
    if let ts=b["reset_time"] as? String,let d=fmt.date(from:ts){v["reset"]=d}
    rows.append(v)
   }
  }
  guard !rows.isEmpty else{return nil}
  prefs.set(["date":Date(),"rows":rows],forKey:key);prefs.synchronize()
  return stored()
 }
}
