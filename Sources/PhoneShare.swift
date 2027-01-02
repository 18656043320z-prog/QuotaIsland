import Foundation
import Darwin
import SystemConfiguration
import UniformTypeIdentifiers

// Upload and download sessions are mutually exclusive and use separate random routes.
protocol PhoneReceiving:AnyObject {
 var html:String {get}
 var nonce:String {get}
 func accept(_ fd:Int32,headers:[String:String],initial:Data,started:()->Void)->String
 func cancel()
}
struct WiFiAddress:Equatable {
 let ip:UInt32,mask:UInt32,index:UInt32
 var string:String{var raw=in_addr(s_addr:ip);var buf=[CChar](repeating:0,count:Int(INET_ADDRSTRLEN));inet_ntop(AF_INET,&raw,&buf,socklen_t(buf.count));return String(cString:buf)}
 static func current()->Self?{
  let wifis=(SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []).compactMap{iface -> String? in
   guard SCNetworkInterfaceGetInterfaceType(iface) as String? == kSCNetworkInterfaceTypeIEEE80211 as String else{return nil}
   return SCNetworkInterfaceGetBSDName(iface) as String?
  }
  var first:UnsafeMutablePointer<ifaddrs>?
  guard getifaddrs(&first)==0,let first=first else{return nil}
  defer{freeifaddrs(first)}
  var next:UnsafeMutablePointer<ifaddrs>?=first
  while let a=next?.pointee {
   next=a.ifa_next
   guard let raw=a.ifa_addr,raw.pointee.sa_family==AF_INET,a.ifa_flags&UInt32(IFF_UP) != 0,
         wifis.contains(String(cString:a.ifa_name)),let subnet=a.ifa_netmask else{continue}
   let ip=raw.withMemoryRebound(to:sockaddr_in.self,capacity:1){$0.pointee.sin_addr.s_addr}
   let mask=subnet.withMemoryRebound(to:sockaddr_in.self,capacity:1){$0.pointee.sin_addr.s_addr}
   let h=UInt32(bigEndian:ip)
   guard mask != 0, h>>24==10 || h>>20==0xac1 || h>>16==0xc0a8 else{continue}
   return Self(ip:ip,mask:mask,index:if_nametoindex(a.ifa_name))
  }
  return nil
 }
}
final class PhoneFile {
 let fd:Int32,name:String,bytes:Int64
 let stamp:timespec
 let url:URL
 init?(_ u:URL){
  guard u.isFileURL,!u.hasDirectoryPath,!u.lastPathComponent.isEmpty,
        !u.lastPathComponent.contains("\\"),u.lastPathComponent.rangeOfCharacter(from:.controlCharacters)==nil else{return nil}
  let d=u.withUnsafeFileSystemRepresentation{$0.map{Darwin.open($0,O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)} ?? -1}
  guard d>=0 else{return nil}
  var s=stat()
  guard fstat(d,&s)==0,s.st_mode&S_IFMT==S_IFREG,s.st_size>0 else{close(d);return nil}
  fd=d;name=u.lastPathComponent;bytes=s.st_size;stamp=s.st_mtimespec;url=u
 }
 deinit{close(fd)}
 var unchanged:Bool{
  var s=stat()
  return fstat(fd,&s)==0 && s.st_nlink>0 && s.st_size==bytes && s.st_mtimespec.tv_sec==stamp.tv_sec && s.st_mtimespec.tv_nsec==stamp.tv_nsec
 }
 var size:String{ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)}
 var escaped:String{name.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")}
 var encoded:String{name.addingPercentEncoding(withAllowedCharacters:CharacterSet(charactersIn:"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? "file"}
 var mime:String{let type=UTType(filenameExtension:url.pathExtension)?.preferredMIMEType ?? "";return type.hasPrefix("video/") || type.hasPrefix("audio/") || ["image/png","image/jpeg","image/gif","image/webp"].contains(type) ? type:"application/octet-stream"}
}

struct PhonePage {
 let files:[PhoneFile],host:String,route:String
 var receiver:PhoneReceiving?=nil
 var link:String{"http://"+host+route}
 func path(_ i:Int)->String{route+"/"+String(i)+"/"+files[i].encoded}
 var html:String{
  let buttons=files.enumerated().map{i,f in
   "<a download href=\"\(path(i))\"><div>\(f.escaped)<small>\(f.size)</small></div><b>下载 ↓</b></a>"
  }.joined()
  return """
  <!doctype html><html lang="zh-CN"><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>额度岛 · 手机取件</title>
  <style>*{box-sizing:border-box}body{color:#f6fbff;background:radial-gradient(ellipse at 86% 0,#254555,transparent 58%),#091622;min-height:100vh;font:16px/1.55 system-ui;margin:0}main{max-width:480px;margin:auto;padding:11vh 22px 40px}h1{font-size:30px;margin:8px 0 24px}small,p{display:block;color:#bcd4e5;font-size:14px}a{margin:12px 0;background:#e5f6ff;color:#0d293e;border-radius:20px;display:flex;justify-content:space-between;align-items:center;text-decoration:none;padding:18px;gap:16px}a div{overflow-wrap:anywhere;font-weight:600}a small{color:#446276;margin-top:5px;font-weight:400}b{white-space:nowrap;font-size:14px}p{margin-top:24px}</style>
  <main><small>额度岛　/　暂存站</small><h1>手机取件 · \(files.count) 项</h1>\(buttons)<p>请保持 Mac 唤醒和同一 Wi-Fi 连接。下载后在手机「文件管理」的「下载」里查看。<br><br>如果微信无法下载，请用系统浏览器打开。</p></main></html>
  """
 }
 static func span(_ range:String?,_ size:Int64)->(Int64,Int64)?{
  guard let range=range else{return (0,size-1)}
  guard range.hasPrefix("bytes=") else{return nil}
  let s=range.dropFirst(6).split(separator:"-",omittingEmptySubsequences:false)
  guard s.count==2 else{return nil}
  if s[0].isEmpty{guard let n=Int64(s[1]),n>0 else{return nil};return (max(0,size-n),size-1)}
  guard let a=Int64(s[0]),a>=0,a<size,let b=s[1].isEmpty ? size-1:Int64(s[1]),b>=a else{return nil}
  return (a,min(size-1,b))
 }
 func serve(_ client:Int32,started:@escaping ()->Void)->Int?{
  var yes:Int32=1,timeout=timeval(tv_sec:15,tv_usec:0)
  setsockopt(client,SOL_SOCKET,SO_NOSIGPIPE,&yes,4)
  setsockopt(client,SOL_SOCKET,SO_RCVTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size))
  setsockopt(client,SOL_SOCKET,SO_SNDTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size))
  func writeAll(_ data:UnsafeRawPointer,_ n:Int)->Bool{
   var off=0
   while off<n{
    let r=Darwin.send(client,data.advanced(by:off),n-off,0)
    if r<0 && errno==EINTR{continue}
    if r<=0{return false}
    off+=r
   }
   return true
  }
  @discardableResult func sendText(_ s:String)->Bool{
   let data=Array(s.utf8)
   return data.withUnsafeBytes{buf in buf.isEmpty || writeAll(buf.baseAddress!,buf.count)}
  }
  @discardableResult func reply(_ status:String,_ bytes:Int64=0,_ extra:String="")->Bool{
   let policy=receiver.map{"; script-src 'nonce-\($0.nonce)'; connect-src 'self'"} ?? ""
   return sendText("HTTP/1.1 \(status)\r\nConnection: close\r\nContent-Length: \(bytes)\r\nCache-Control: private, no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\nContent-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'\(policy)\r\n"+extra+"\r\n")
  }
  var request=Data(),chunk=[UInt8](repeating:0,count:2048)
  let boundary=Data([13,10,13,10]),deadline=ProcessInfo.processInfo.systemUptime+12
  while request.range(of:boundary)==nil{
   guard request.count<16384,ProcessInfo.processInfo.systemUptime<deadline else{return nil}
   let n=Darwin.recv(client,&chunk,chunk.count,0)
   if n<=0{return nil};request.append(contentsOf:chunk.prefix(n))
  }
  guard let split=request.range(of:boundary) else{return nil}
  let lines=String(decoding:request[..<split.lowerBound],as:UTF8.self).components(separatedBy:"\r\n")
  let req=lines[0].split(separator:" ")
  guard req.count==3,req[0]=="GET" || req[0]=="HEAD" || (receiver != nil && req[0]=="POST") else{reply("405 Method Not Allowed");return nil}
  var headers=[String:String]()
  for line in lines.dropFirst(){
   if line.isEmpty{break}
   let fields=line.split(separator:":",maxSplits:1)
   guard fields.count==2 else{reply("400 Bad Request");return nil}
   let key=fields[0].lowercased()
   if headers[key] != nil && (["host","origin","content-length","range"].contains(key) || key.hasPrefix("x-island-")){reply("400 Bad Request");return nil}
   headers[key]=fields[1].trimmingCharacters(in:.whitespaces)
  }
  guard headers["host"]==host else{reply("404 Not Found");return nil}
  if let inbox=receiver,req[0]=="POST" {
   guard req[1]==route+"/send",headers["origin"]=="http://"+host,headers["transfer-encoding"]==nil else{reply("403 Forbidden");return nil}
   let result=inbox.accept(client,headers:headers,initial:Data(request[split.upperBound...]),started:started)
   reply(result);return nil
  }
  let head=req[0]=="HEAD"
  if req[1]==route || req[1]==route+"/"{
   let body=receiver?.html ?? html
   if reply("200 OK",Int64(body.utf8.count),"Content-Type: text/html; charset=utf-8\r\n"), !head{sendText(body)}
   return nil
  }
  guard let idx=files.indices.first(where:{req[1]==path($0)}) else{reply("404 Not Found");return nil}
  let f=files[idx]
  guard f.unchanged else{reply("410 Gone");return nil}
  guard let (a,b)=Self.span(headers["range"],f.bytes) else{reply("416 Range Not Satisfiable",0,"Content-Range: bytes */\(f.bytes)\r\n");return nil}
  let partial=headers["range"] != nil
  let ext=f.url.pathExtension.filter{$0.isASCII && $0.isLetter || $0.isASCII && $0.isNumber}.prefix(14)
  let fallback="QuotaIsland-\(idx+1)"+(ext.isEmpty ? "":"."+ext)
  let meta="Content-Type: \(f.mime)\r\nAccept-Ranges: bytes\r\nContent-Disposition: attachment; filename=\"\(fallback)\"; filename*=UTF-8''\(f.encoded)\r\n"
  guard reply(partial ? "206 Partial Content":"200 OK",b-a+1,meta+(partial ? "Content-Range: bytes \(a)-\(b)/\(f.bytes)\r\n":"")),!head else{return nil}
  started()
  let capacity=256*1024,ptr=UnsafeMutableRawPointer.allocate(byteCount:256*1024,alignment:16)
  defer{ptr.deallocate()}
  var pos=a
  while pos<=b{
   guard f.unchanged else{return nil}
   let n=pread(f.fd,ptr,min(capacity,Int(b-pos+1)),pos)
   if n<0 && errno==EINTR{continue}
   guard n>0,writeAll(ptr,n) else{return nil}
   pos+=Int64(n)
  }
  return a==0 && pos==f.bytes ? idx:nil
 }
}

// State transitions and descriptor ownership are serialized on the main queue.
// Workers use a session snapshot and bounded buffers in either direction.
final class PhoneShare {
 // The local firewall permits only TCP replies on this source port.
 // Each share still has a new random UUID path and binds only to Wi-Fi.
 static let localPort:UInt16 = 56885
 let network:WiFiAddress,page:PhonePage
 private let listener:DispatchSourceRead
 private var clients=Set<Int32>(),timer:Timer?
 private(set) var downloading=Set<Int32>(),completed=Set<Int>()
 private(set) var stopped=false
 var changed:(()->Void)?,ended:((String)->Void)?
 var expires=Date().addingTimeInterval(900)
 var seconds:Int{max(0,Int(ceil(expires.timeIntervalSinceNow)))}
 init?(files:[PhoneFile],network:WiFiAddress,receiver:PhoneReceiving?=nil){
  guard files.isEmpty == (receiver != nil) else{return nil}
  self.network=network
  let fd=socket(AF_INET,SOCK_STREAM,0)
  guard fd>=0 else{return nil}
  var reuse:Int32=1
  guard setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&reuse,socklen_t(MemoryLayout<Int32>.size))==0 else{close(fd);return nil}
  var address=sockaddr_in()
  address.sin_port=Self.localPort.bigEndian
  address.sin_len=UInt8(MemoryLayout<sockaddr_in>.size)
  address.sin_family=sa_family_t(AF_INET);address.sin_addr.s_addr=network.ip
  var len=socklen_t(address.sin_len)
  let ok=withUnsafeMutablePointer(to:&address){p in p.withMemoryRebound(to:sockaddr.self,capacity:1){s in
   Darwin.bind(fd,s,len)==0 && getsockname(fd,s,&len)==0
  }}
  guard ok,fcntl(fd,F_SETFL,O_NONBLOCK)==0,listen(fd,6)==0 else{close(fd);return nil}
  _=fcntl(fd,F_SETFD,FD_CLOEXEC)
  let token=UUID().uuidString.replacingOccurrences(of:"-",with:"")
  page=PhonePage(files:files,host:network.string+":"+String(UInt16(bigEndian:address.sin_port)),route:"/"+token,receiver:receiver)
  listener=DispatchSource.makeReadSource(fileDescriptor:fd,queue:.main)
  listener.setCancelHandler{close(fd)}
  listener.setEventHandler{[weak self] in self?.acceptClient(fd)}
  listener.resume()
  let t=Timer(timeInterval:1,repeats:true){[weak self] _ in self?.tick()}
  t.tolerance=0.12;timer=t;RunLoop.main.add(t,forMode:.common)
 }
 private var lastCheck=Date()
 private func tick(){
  if Date().timeIntervalSince(lastCheck)>4{
   lastCheck=Date()
   if network != WiFiAddress.current(){stop("网络已变更");return}
  }
  if seconds==0 && downloading.isEmpty {stop(page.receiver == nil ? "取件已结束":"传入已结束");return}
  changed?()
 }
 private func acceptClient(_ fd:Int32){
  guard !stopped else{return}
  var remote=sockaddr_in(),len=socklen_t(MemoryLayout<sockaddr_in>.size)
  let c=withUnsafeMutablePointer(to:&remote){p in p.withMemoryRebound(to:sockaddr.self,capacity:1){Darwin.accept(fd,$0,&len)}}
  guard c>=0 else{return}
  guard seconds>0,clients.count<6,(remote.sin_addr.s_addr & network.mask)==(network.ip & network.mask),
        fcntl(c,F_SETFL,0)==0 else{close(c);return}
  _=fcntl(c,F_SETFD,FD_CLOEXEC)
  clients.insert(c)
  let snapshot=page
  DispatchQueue.global(qos:.userInitiated).async{[weak self] in
   let index=snapshot.serve(c){
    DispatchQueue.main.async{[weak self] in
     guard let self=self,!self.stopped else{return}
     self.downloading.insert(c);self.changed?()
    }
   }
   DispatchQueue.main.async{[weak self] in
    close(c)
    guard let self=self else{return}
    self.clients.remove(c);self.downloading.remove(c)
    guard !self.stopped else{return}
    if let i=index{
     self.completed.insert(i)
     if self.completed.count==snapshot.files.count{self.expires=min(self.expires,Date().addingTimeInterval(30))}
    }
    self.changed?()
   }
  }
 }
 func stop(_ message:String=""){
  guard !stopped else{return};stopped=true
  timer?.invalidate();timer=nil;listener.cancel()
  page.receiver?.cancel()
  for c in clients{shutdown(c,SHUT_RDWR)}
  let done=ended;ended=nil;changed=nil;done?(message)
 }
 deinit{ended=nil;stop()}
}
