import AppKit
import WebKit

final class WeChatLink:NSObject,WKScriptMessageHandler,WKNavigationDelegate,WKDownloadDelegate {
 weak var shelf:ShelfView?
 let world=WKContentWorld.world(name:"cn.island.transfers")
 let browser:WKWebView
 var outgoing:SendRequest?
 var ready=false
 var status="正在载入微信官方扫码页…"
 var download:WKDownload?,destination:URL?
 var pending:ShelfEntry?
 var changedAt=0
 var lastTicket=UUID()
 var timeOut:DispatchWorkItem?
 var active=true
 var isTest=false
 init(shelf:ShelfView){
  self.shelf=shelf
  let config=WKWebViewConfiguration()
  config.websiteDataStore = .nonPersistent()
  if #available(macOS 14.0,*){config.preferences.inactiveSchedulingPolicy = .none}
  let user=WKUserContentController()
  config.userContentController=user
  browser=WKWebView(frame:R(x:15,y:44,width:322,height:267),configuration:config)
  super.init()
  browser.underPageBackgroundColor = .clear
  browser.wantsLayer=true;browser.layer?.cornerRadius=13;browser.layer?.masksToBounds=true
  browser.uiDelegate=self;browser.navigationDelegate=self;browser.isHidden=true
  user.add(self,contentWorld:world,name:"islandTransfers")
  user.addUserScript(WKUserScript(source:transferPageScript,injectionTime:.atDocumentEnd,forMainFrameOnly:true,in:world))
  shelf.addSubview(browser)
 }
 func begin(){
  browser.load(URLRequest(url:ShelfView.helperURL,timeoutInterval:45))
  let work=DispatchWorkItem{[weak self] in
   guard let self=self,self.active,!self.ready,self.browser.isHidden else{return}
   self.error("加载超时，请点右上角重试")
  }
  timeOut=work;DispatchQueue.main.asyncAfter(deadline:.now()+50,execute:work)
 }
 func close(){
  guard active else{return};active=false;outgoing=nil
  timeOut?.cancel()
  download?.cancel{_ in};download=nil;pending=nil;destination=nil
  browser.uiDelegate=nil;browser.stopLoading();browser.navigationDelegate=nil
  browser.configuration.userContentController.removeScriptMessageHandler(forName:"islandTransfers",contentWorld:world)
  browser.removeFromSuperview()
  if let s=shelf {for e in s.store.entries where e.pendingKey != nil{s.store.erase(e)}}
 }
 func error(_ message:String){
  guard active else{return}
  if ready {shelf?.disconnect(message);return}
  status=message;browser.isHidden=true;shelf?.needsDisplay=true
 }
 func webViewWebContentProcessDidTerminate(_ webView:WKWebView){error("微信连接已断开")}
 func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
  if (error as NSError).code != NSURLErrorCancelled {self.error("连接失败，请点右上角重试")}
 }
 func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){
  if (error as NSError).code != NSURLErrorCancelled {self.error("页面未加载，请重试")}
 }
 func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage){
  guard active,message.frameInfo.isMainFrame,message.webView===browser,
   let data=message.body as? [String:Any],let kind=data["kind"] as? String,let s=shelf else{return}
  let origin=message.frameInfo.securityOrigin
  guard (origin.protocol=="https" && origin.host=="filehelper.weixin.qq.com") || isTest else{return}
  switch kind{
  case "login":
   if ready {s.disconnect("微信已退出");return}
   timeOut?.cancel();browser.isHidden=false;s.needsDisplay=true
  case "unavailable":error("微信当前不支持内嵌登录")
  case "ready":
   ready=true;timeOut?.cancel();browser.isHidden=true
   s.resized?();s.notify("微信已连接");submitItem()
  case "sendFailed":s.notify("微信发送失败")
  case "file","photo","text":
   guard ready,let key=data["key"] as? String,Int(key) != nil else{return}
   var content:ShelfContent
   if kind=="text"{
    guard let value=data["value"] as? String,!value.isEmpty else{return}
    content = .text(value)
   }else if kind=="photo",let base=data["png"] as? String,base.utf8.count<10000000,
           let binary=Data(base64Encoded:base),ShelfEntry.safeImage(binary) != nil{
    content = .picture(binary,.png)
   }else{
    guard let title=data["name"] as? String,!title.isEmpty else{return}
    content = .pending(key,String(title.prefix(256)),kind=="photo")
   }
   guard s.store.put(content),let entry=s.store.entries.first else{return}
   entry.fromPhone=true
   if kind=="photo",entry.pendingKey==nil{entry.detail="图片 · 微信显示尺寸"}
   s.received()
  default:break
  }
 }
 func fetch(_ item:ShelfEntry){
  guard let key=item.pendingKey,ready,active else{return}
  guard pending==nil else{shelf?.notify("正在接收文件");return}
  pending=item
  if !testing{changedAt=NSPasteboard.general.changeCount}
  lastTicket=UUID();let id=lastTicket
  shelf?.notify("正在下载…")
  browser.callAsyncJavaScript("return window.receiveIslandItem(key)",arguments:["key":key],in:nil,in:world){[weak self] result in
   guard let self=self,self.active,self.lastTicket==id else{return}
   if (try? result.get() as? Bool) != true {self.failed()}
  }
  DispatchQueue.main.asyncAfter(deadline:.now()+22){[weak self] in
   guard let self=self,self.active,self.lastTicket==id,self.pending != nil,self.download==nil else{return}
   self.failed()
  }
 }
 func failed(){
  lastTicket=UUID();pending=nil;destination=nil;download=nil
  if active{shelf?.notify("未获取文件，请重试")}
 }
 func allowed(_ url:URL?)->Bool{
  guard let url=url else{return false}
  if url.scheme=="blob"{return url.absoluteString.hasPrefix("blob:https://filehelper.weixin.qq.com/") || isTest}
  guard url.scheme=="https",let host=url.host?.lowercased() else{return false}
  return host.hasSuffix(".qq.com") || host.hasSuffix(".qq.com.cn") || host.hasSuffix(".weixin.com") || host.hasSuffix(".weixin.qq.com.cn")
 }
 func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
  let url=action.request.url
  if pending != nil,allowed(url),(action.shouldPerformDownload || action.targetFrame==nil || url?.scheme=="blob"){
   decisionHandler(.download);return
  }
  if action.shouldPerformDownload || action.targetFrame==nil {decisionHandler(.cancel);return}
  if url?.absoluteString=="about:blank" || url?.absoluteString=="about:srcdoc" || (url?.scheme=="https" && url?.host=="filehelper.weixin.qq.com"){decisionHandler(.allow);return}
  if pending != nil,allowed(url){decisionHandler(.download);return}
  decisionHandler(.cancel)
 }
 func webView(_ webView:WKWebView,decidePolicyFor response:WKNavigationResponse,decisionHandler:@escaping(WKNavigationResponsePolicy)->Void){
  let raw=response.response
  let isFile=(raw as? HTTPURLResponse)?.value(forHTTPHeaderField:"Content-Disposition")?.lowercased().contains("attachment")==true
  if pending != nil,allowed(raw.url),isFile || !response.canShowMIMEType || raw.url?.scheme=="blob" || raw.mimeType != "text/html" {decisionHandler(.download);return}
  decisionHandler(raw.url?.host=="filehelper.weixin.qq.com" || raw.url?.scheme=="about" || isTest ? .allow:.cancel)
 }
 func attach(_ d:WKDownload){
  guard active,pending != nil,download==nil else{d.cancel{_ in};return}
  download=d;d.delegate=self
 }
 func webView(_ webView:WKWebView,navigationAction:WKNavigationAction,didBecome download:WKDownload){attach(download)}
 func webView(_ webView:WKWebView,navigationResponse:WKNavigationResponse,didBecome download:WKDownload){attach(download)}
 func download(_ download:WKDownload,decideDestinationUsing response:URLResponse,suggestedFilename:String,completionHandler:@escaping(URL?)->Void){
  guard self.download===download,active,let item=pending,allowed(response.url) || response.url?.scheme=="blob",
    (response as? HTTPURLResponse).map({(200..<300).contains($0.statusCode)}) ?? true,
    response.mimeType != "text/html",
    let root=FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first else{completionHandler(nil);failed();return}
  let base=root.appendingPathComponent("额度岛收件",isDirectory:true)
  let folder=base.appendingPathComponent(UUID().uuidString,isDirectory:true)
  var name=(suggestedFilename as NSString).lastPathComponent
  if name=="Unknown" || name.isEmpty || name=="download" {name=(item.content.title as NSString).lastPathComponent}
  name=name.replacingOccurrences(of:":",with:"_").replacingOccurrences(of:"/",with:"_").trimmingCharacters(in:.whitespacesAndNewlines)
  if name.isEmpty || name.hasPrefix(".") || name.utf8.count>245 || name.rangeOfCharacter(from:.controlCharacters) != nil {name="微信文件"}
  do{
   try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
   let file=folder.appendingPathComponent(name,isDirectory:false);destination=file;completionHandler(file)
  }catch{completionHandler(nil);failed()}
 }
 func download(_ download:WKDownload,didFailWithError error:Error,resumeData:Data?){if self.download===download{failed()}}
 func downloadDidFinish(_ download:WKDownload){
  guard self.download===download,active,let url=destination,let item=pending,let s=shelf else{return}
  self.download=nil;pending=nil;destination=nil;lastTicket=UUID()
  guard s.store.entries.contains(where:{$0 === item}) else{return}
  s.store.erase(item)
  if s.store.put(.file(url)),let saved=s.store.entries.first{
   saved.fromPhone=true;s.received()
   if !testing{
    if NSPasteboard.general.changeCount==changedAt{
     if case .pending(_,_,true)=item.content,saved.content.fileIsImage{s.copy(saved,imageOnly:true)}
     else{s.copy(saved)}
    }else{s.notify("已收下，点按复制")}
   }
  }
 }
}
