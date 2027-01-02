import AppKit
import ImageIO
import WebKit

extension ShelfEntry {
 var canSend:Bool{
  switch content {
  case .text(let value):return !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
  case .picture:return true
  case .file(let url):return url.isFileURL && !url.hasDirectoryPath
  case .pending:return false
  }
 }
 var sendLabel:String{
  switch content {
  case .text(let text):return TransferPayload.asDocument(text) ? "文本附件":"文字"
  case .picture:return "图片"
  case .file:return content.fileIsImage ? "图片":"文件"
  case .pending:return ""
  }
 }
}

// WebKit receives only the specific file selected by the click. Check it again after QR login.
struct TransferFile {
 let url:URL
 let size:Int64
 let device:dev_t
 let inode:ino_t
 let modified:timespec
 let video:Bool
 init(_ url:URL)throws{
  guard url.isFileURL,!url.hasDirectoryPath,!url.lastPathComponent.isEmpty,
        !url.lastPathComponent.contains("\\"),url.lastPathComponent.rangeOfCharacter(from:.controlCharacters)==nil else{throw TransferImage.Problem.missing}
  var info=stat()
  guard url.withUnsafeFileSystemRepresentation({p in p.map{lstat($0,&info)} ?? -1})==0,
        info.st_mode & S_IFMT == S_IFREG,FileManager.default.isReadableFile(atPath:url.path) else{throw TransferImage.Problem.missing}
  guard info.st_size>0 else{throw TransferImage.Problem.empty}
  guard info.st_size<=1000*1024*1024 else{throw TransferImage.Problem.tooLarge}
  video=["mp4","mov","m4v","avi","webm","mkv","3gp","flv","wmv"].contains(url.pathExtension.lowercased())
  if video && info.st_size>=TransferImage.cap{throw TransferImage.Problem.video}
  self.url=url;size=info.st_size;device=info.st_dev;inode=info.st_ino;modified=info.st_mtimespec
 }
 var unchanged:Bool{
  guard let now=try? TransferFile(url) else{return false}
  return now.device==device && now.inode==inode && now.size==size &&
   now.modified.tv_sec==modified.tv_sec && now.modified.tv_nsec==modified.tv_nsec
 }
}
enum TransferPayload {
 case image(TransferImage),file(TransferFile),text(String),document(String)
 static func asDocument(_ value:String)->Bool{
  value.utf16.count>2049 || value.hasSuffix("\n") || value.contains("\r") || value.contains("\0")
 }
 static func prepare(_ content:ShelfContent)throws -> TransferPayload{
  switch content{
  case .text(let text):
   guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{throw TransferImage.Problem.empty}
   return asDocument(text) ? .document(text):.text(text)
  case .picture:return .image(try TransferImage.prepare(content))
  case .file(let url):
   if content.fileIsImage {
    do{return .image(try TransferImage.prepare(content))}
    catch TransferImage.Problem.invalid {return .file(try TransferFile(url))}
   }
   return .file(try TransferFile(url))
  case .pending:throw TransferImage.Problem.missing
  }
 }
}

// Only a specific click creates a request. Never read the general pasteboard for uploads.
struct TransferImage {
 let bytes:Data
 let mime:String
 static let cap=20*1024*1024
 enum Problem:String,Error {
  case missing="文件不可用",empty="内容为空",tooLarge="文件超过 1 GB",video="视频需小于 20 MB",size="图片需小于 20 MB",invalid="无法读取图片"
 }
 static func prepare(_ content:ShelfContent)throws -> TransferImage{
  let data:Data
  switch content{
  case .picture(let d,_):data=d
  case .file(let url):
   guard url.isFileURL,content.fileIsImage else{throw Problem.invalid}
   let fd=url.withUnsafeFileSystemRepresentation{path in
    path.map{Darwin.open($0,O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)} ?? -1
   }
   guard fd>=0 else{throw Problem.missing}
   let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
   defer{try? handle.close()}
   var statbuf=stat()
   guard fstat(fd,&statbuf)==0,statbuf.st_mode&S_IFMT==S_IFREG else{throw Problem.missing}
   guard statbuf.st_size<cap else{throw Problem.size}
   guard let d=try? handle.read(upToCount:cap),d.count==statbuf.st_size else{throw Problem.missing}
   data=d
  default:throw Problem.invalid
  }
  guard data.count<cap else{throw Problem.size}
  guard let src=ShelfEntry.safeImage(data),let kind=CGImageSourceGetType(src) as String?,
        CGImageSourceGetStatus(src) == .statusComplete else{throw Problem.invalid}
  if kind=="public.png" {return TransferImage(bytes:data,mime:"image/png")}
  if kind=="public.jpeg"{return TransferImage(bytes:data,mime:"image/jpeg")}
  if kind=="com.compuserve.gif"{return TransferImage(bytes:data,mime:"image/gif")}
  let out=NSMutableData()
  guard ["public.tiff","public.heic","public.heif","org.webmproject.webp"].contains(kind),
        CGImageSourceGetCount(src)==1,let size=ShelfEntry.dimensions(src),
        let image=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:max(size.0,size.1),kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary),
        let dest=CGImageDestinationCreateWithData(out,"public.png" as CFString,1,nil) else{throw Problem.invalid}
  CGImageDestinationAddImage(dest,image,nil)
  guard CGImageDestinationFinalize(dest) else{throw Problem.invalid}
  guard out.length<cap else{throw Problem.size}
  return TransferImage(bytes:out as Data,mime:"image/png")
 }
}

extension ShelfView {
 func sendRect(_ index:Int)->R {R(x:268,y:itemRect(index).midY-15,width:30,height:30)}
 func sendItem(_ p:CGPoint)->ShelfEntry?{
  guard !scanning,!accepting,let item=entry(p),item.canSend,
        (0..<3).contains(where:{sendRect($0).contains(p)}) else{return nil}
  return item
 }
 func releaseItem(_ item:ShelfEntry,at p:CGPoint){
  guard item === entry(p),!scanning,!accepting else{return}
  let down=sendItem(start),up=sendItem(p)
  if down === item && up === item{sendToWeChat(item)}
  else if down==nil && up==nil{copy(item)}
 }
 func sendToWeChat(_ item:ShelfEntry){
  guard item.canSend,store.entries.contains(where:{$0===item}),active || testing else{return}
  guard preparing==nil,wechat?.outgoing==nil else{notify("上一条处理中");return}
  guard lastSent != item.id || ProcessInfo.processInfo.systemUptime-lastSentAt>2 else{return}
  let token=UUID()
  preparing=token;preparingItem=item.id;notify("正在准备发送")
  let content=item.content,original=wechat
  DispatchQueue.global(qos:.userInitiated).async{[weak self,weak item,weak original] in
   let result=Result{try TransferPayload.prepare(content)}
   DispatchQueue.main.async{[weak self,weak item,weak original] in
    guard let self=self,self.preparing==token else{return}
    self.preparing=nil;self.preparingItem=nil;self.needsDisplay=true
    guard let item=item,self.store.entries.contains(where:{$0===item}),self.wechat===original,
          self.active || testing else{return}
    switch result{
    case .failure(let err):self.notify((err as? TransferImage.Problem)?.rawValue ?? "暂时无法发送")
    case .success(let payload):
     let job=SendRequest(item:item,payload:payload)
     if let link=self.wechat,link.ready{link.queue(job)}
     else if self.wechat==nil && !testing {self.openLink(job)}
    }
   }
  }
 }
}

final class SendRequest {
 let id=UUID()
 let itemID:UUID
 let thumbnail:NSImage?
 let label:String
 var payload:TransferPayload?
 var picker:TransferFile?
 var pickerDeadline:TimeInterval=0
 let expiry=Date().addingTimeInterval(120)
 var started=false
 init(item:ShelfEntry,payload:TransferPayload){
  itemID=item.id;thumbnail=item.thumb;label=item.sendLabel;self.payload=payload
 }
}
extension WeChatLink {
 func queue(_ request:SendRequest){
  guard active,outgoing==nil,shelf?.wechat===self else{return}
  outgoing=request;shelf?.needsDisplay=true
  if ready{submitItem();return}
  let id=request.id
  DispatchQueue.main.asyncAfter(deadline:.now()+120){[weak self] in
   guard let self=self,self.outgoing?.id==id,!self.ready else{return}
   self.shelf?.disconnect("已取消发送")
  }
 }
 func submitItem(){
  guard let job=outgoing,active,ready,!job.started,let s=shelf,s.wechat===self else{return}
  guard job.expiry>Date(),let payload=job.payload,s.active || testing,
        (isTest && testing) || (browser.url?.scheme=="https" && browser.url?.host=="filehelper.weixin.qq.com" && (browser.url?.port ?? 443)==443) else{
   outgoing=nil;s.notify("发送已取消");return
  }
  job.started=true;job.payload=nil
  let id=job.id
  s.notify("正在提交微信")
  switch payload{
  case .file(let file):
   guard file.unchanged else{finishItem("changed");return}
   job.picker=file
   job.pickerDeadline=ProcessInfo.processInfo.systemUptime+5
   dispatchItem(id,["kind":"file","name":file.url.lastPathComponent,"video":file.video])
  case .text(let text):dispatchItem(id,["kind":"text","value":text])
  case .document(let text):dispatchItem(id,["kind":"document","value":text,"name":"文字-"+String(id.uuidString.prefix(8))+".txt"])
  case .image(let image):
   DispatchQueue.global(qos:.userInitiated).async{[weak self] in
    let encoded=image.bytes.base64EncodedString()
    DispatchQueue.main.async{[weak self] in
     self?.dispatchItem(id,["kind":"image","value":encoded,"mime":image.mime])
    }
   }
  }
  DispatchQueue.main.asyncAfter(deadline:.now()+20){[weak self] in
   guard let self=self,self.outgoing?.id==id else{return}
   self.finishItem("unknown")
  }
 }
 private func dispatchItem(_ id:UUID,_ item:[String:Any]){
  guard active,ready,outgoing?.id==id,shelf?.wechat===self else{return}
  browser.callAsyncJavaScript("return await window.sendIslandItem(item,ticket,localTest)",
    arguments:["item":item,"ticket":id.uuidString,"localTest":isTest && testing],
    in:nil,in:world){[weak self] result in
     guard let self=self,self.outgoing?.id==id else{return}
     self.finishItem((try? result.get() as? String) ?? "unknown")
    }
 }
 func finishItem(_ status:String){
  guard active,let job=outgoing,let s=shelf,s.wechat===self else{return}
  outgoing=nil;s.lastSent=job.itemID;s.lastSentAt=ProcessInfo.processInfo.systemUptime
  switch status{
  case "submitted":s.notify("已交给微信")
  case "changed":s.notify("文件已变更，未发")
  case "draft":s.notify("微信有未发草稿")
  case "failed":s.notify("微信发送失败")
  case "unsupported":s.notify("微信暂不可发送")
  default:s.notify("请在微信核对")
  }
 }
}

extension WeChatLink:WKUIDelegate {
 func webView(_ webView:WKWebView,runOpenPanelWith parameters:WKOpenPanelParameters,
              initiatedByFrame frame:WKFrameInfo,completionHandler:@escaping ([URL]?)->Void){
  let origin=frame.securityOrigin
  let official=origin.protocol=="https" && origin.host=="filehelper.weixin.qq.com" && [0,443].contains(origin.port)
  guard active,ready,shelf?.wechat===self,webView===browser,frame.isMainFrame,
        !parameters.allowsDirectories,official || (testing && isTest && webView.url?.absoluteString=="about:blank"),
        let job=outgoing,job.started,let file=job.picker,ProcessInfo.processInfo.systemUptime<job.pickerDeadline else{
   completionHandler(nil);return
  }
  job.picker=nil
  guard file.unchanged else{completionHandler(nil);finishItem("changed");return}
  completionHandler([file.url])
 }
}
