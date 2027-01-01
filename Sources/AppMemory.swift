import AppKit
import Darwin

struct AppFootprint {
 let name:String
 let url:URL
 // Registered main processes come first. A helper-only snapshot can have no
 // registered main process, so revalidate the bundle URL before any action.
 let pids:[pid_t]
 let bytes:UInt64
 let bundleID:String?
}

private enum AppUsageSampler {
 // Explicitly restrict the process table to this user's processes.
 static func ids()->[pid_t] {
  let kind=UInt32(PROC_UID_ONLY), user=UInt32(getuid())
  let estimated=proc_listpids(kind,user,nil,0)
  guard estimated>0 else{return []}
  let stride=MemoryLayout<pid_t>.stride
  var ids=[pid_t](repeating:0,count:Int(estimated)/stride+128)
  let length=ids.withUnsafeMutableBytes { proc_listpids(kind,user,$0.baseAddress,Int32($0.count)) }
  guard length>0 else{return []}
  return ids.prefix(Int(length)/stride).filter{$0>0}
 }
 static func bytes(_ pid:pid_t)->UInt64? {
  var usage=rusage_info_v2()
  let result=withUnsafeMutablePointer(to:&usage){ p in
   p.withMemoryRebound(to:rusage_info_t?.self,capacity:1){proc_pid_rusage(pid,RUSAGE_INFO_V2,$0)}
  }
  return result==0 ? usage.ri_phys_footprint:nil
 }
 // Match the outer app, including nested Electron Helper.app, XPC and
 // renderer executables. Never group by short name or parent PID alone.
 static func outerApp(_ path:String)->String? {
  guard path.hasPrefix("/"),let range=path.range(of:".app/Contents/") else{return nil}
  return String(path[..<range.lowerBound])+".app"
 }
 struct Group {
  var pids=[pid_t]()
  var bytes:UInt64=0
 }
}

// One point-in-time sample. Excludes unreadable and non-bundle processes.
// Shared services outside an application's bundle cannot be assigned reliably.
func readAppFootprints()->[AppFootprint] {
 let running=NSWorkspace.shared.runningApplications
 var main=[pid_t:NSRunningApplication]()
 var aliases=[String:String]()
 for app in running where !app.isTerminated && app.processIdentifier>0 {
  guard let root=app.bundleURL?.path,root.hasSuffix(".app"),
        AppUsageSampler.outerApp(root)==nil else{continue}
  main[app.processIdentifier]=app
  if let exec=app.executableURL?.path,let raw=AppUsageSampler.outerApp(exec){aliases[raw]=root}
 }
 var groups=[String:AppUsageSampler.Group]()
 var buffer=[UInt8](repeating:0,count:4096)
 for pid in AppUsageSampler.ids(){
  let count=buffer.withUnsafeMutableBytes{proc_pidpath(pid,$0.baseAddress,UInt32($0.count))}
  var owner:String?
  if count>0 {
   let path=String(decoding:buffer.prefix(Int(count)).prefix(while:{$0 != 0}),as:UTF8.self)
   if let outer=AppUsageSampler.outerApp(path){owner=aliases[outer] ?? outer}
  }
  guard let path=main[pid]?.bundleURL?.path ?? owner,
        let bytes=AppUsageSampler.bytes(pid) else{continue}
  groups[path,default:.init()].pids.append(pid)
  groups[path,default:.init()].bytes+=bytes
 }
 return groups.compactMap { path,group -> AppFootprint? in
  guard group.bytes>0 else{return nil}
  let url=URL(fileURLWithPath:path,isDirectory:true)
  let pids=group.pids.sorted{ a,b in
   let left=main[a] != nil,right=main[b] != nil
   return left==right ? a<b : left
  }
  let app=pids.first.flatMap{main[$0]}
  let name=app?.localizedName ?? url.deletingPathExtension().lastPathComponent
  return AppFootprint(name:name,url:url,pids:pids,bytes:group.bytes,bundleID:app?.bundleIdentifier)
 }.sorted{ a,b in
  a.bytes != b.bytes ? a.bytes>b.bytes : a.url.path<b.url.path
 }
}
