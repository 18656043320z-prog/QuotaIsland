import AppKit

let shelfHeight:CGFloat=178
final class ShelfView:NSView,NSDraggingSource {
 static let helperURL=URL(string:"https://filehelper.weixin.qq.com/")!
 let store=ShelfStore()
 var shade=0,customGlass:Double?
 var page=0
 var pageCount:Int{max(1,(store.entries.count+2)/3)}
 var message="",hover=CGPoint(x:-10,y:-10),accepting=false
 var pending:ShelfEntry?,start=NSPoint.zero
 var messageID=0
 var hide:(()->Void)?,resized:(()->Void)?
 lazy var history=ClipboardHistory(store:store)
 lazy var shots=ScreenshotHistory(store:store)
 var phone:PhoneShare?,phoneCode:NSImage?
 var phoneTarget=false,dragFiles=false
 var wechat:WeChatLink?
 var preparing:UUID?,preparingItem:UUID?,lastSent:UUID?
 var lastSentAt:TimeInterval=0
 var scanning:Bool{wechat != nil && wechat?.ready != true}
 var cardHeight:CGFloat{scanning ? 325:shelfHeight}
 var active=false
 var captureShots:Bool{!UserDefaults.standard.bool(forKey:"pauseShots")}
 func received(){page=0;needsDisplay=true}
 func live(_ showing:Bool){
  active=showing
  if active && !testing{
   history.start()
   if captureShots{shots.start()}else{shots.stop()}
  }else{
   endPhone();preparing=nil;preparingItem=nil;history.stop();shots.stop()
   if wechat != nil{disconnect("")}
  }
 }
 func openLink(_ request:SendRequest?=nil){
  if wechat != nil {disconnect("")}
  let link=WeChatLink(shelf:self);wechat=link;if let job=request{link.queue(job)};resized?();link.begin();needsDisplay=true
 }
 func disconnect(_ message:String){
  preparing=nil;preparingItem=nil
  let link=wechat;wechat=nil;link?.close()
  resized?();notify(message)
 }
 func importShots(){
  shots.importRecent{[weak self] count in
   self?.received();self?.notify(count>0 ? "已导入 \(count) 张":"未发现最近截图")
  }
 }
 let incomingButton=R(x:134,y:7,width:56,height:30),chat=R(x:190,y:7,width:60,height:30),pasteButton=R(x:250,y:7,width:58,height:30),settings=R(x:308,y:5,width:37,height:34)
 let previous=R(x:82,y:6,width:26,height:31),next=R(x:108,y:6,width:26,height:31)
 let dropZone=R(x:14,y:46,width:324,height:117)
 let receiveQueue:OperationQueue={
  let q=OperationQueue();q.maxConcurrentOperationCount=1;q.qualityOfService = .utility;return q
 }()
 override var isFlipped:Bool{true}
 override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
 func install(){
  watchPhone()
  history.received={[weak self] in self?.received()};shots.received={[weak self] in self?.received()}
  registerForDraggedTypes(ShelfStore.readTypes+NSFilePromiseReceiver.readableDraggedTypes.map{NSPasteboard.PasteboardType($0)})
  addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.mouseEnteredAndExited,.mouseMoved,.inVisibleRect],owner:self,userInfo:nil))
  store.changed={[weak self] in
   guard let self=self else{return}
   self.page=min(self.page,self.pageCount-1);self.needsDisplay=true
  }
  addToolTip(bounds,owner:self,userData:nil)
 }
 @objc func view(_ view:NSView,stringForToolTip tag:NSView.ToolTipTag,point p:NSPoint,userData:UnsafeMutableRawPointer?)->String {
  if phone?.page.receiver != nil{return stopPhone.contains(p) ? "关闭传入并使二维码失效，未完成的传输将取消":copyPhone.contains(p) ? "复制临时链接":"同一 Wi-Fi 下扫码发送 · 文件存到下载/额度岛收件 · 只在可信网络使用"}
  if phone != nil{return stopPhone.contains(p) ? "停止传输并使取件码失效":copyPhone.contains(p) ? "复制临时链接":"同一 Wi-Fi 下扫码下载 · 右键可切换样式 · 仅在可信网络使用，持链接者可下载"}
  if phoneEntry(p) != nil{return "生成手机取件码 · 仅共享此文件 · 15 分钟有效"}
  if scanning{return settings.contains(p) ? "关闭并取消发送":"微信文件传输助手"}
  if sendItem(p) != nil{return wechat?.ready==true ? "发送此项到微信文件传输助手":"扫码登录后发送此项到文件传输助手"}
  if incomingButton.contains(p) && message.isEmpty{return "手机传入 · 扫码发送文字、照片、视频和文件 · 15 分钟有效"}
  if chat.contains(p){return wechat == nil ? "在暂存站扫码连接微信文件传输助手":"微信连接设置"}
  if pasteButton.contains(p){return "从剪贴板收下文字、图片或文件"}
  if settings.contains(p){return "添加文件、清空或隐藏暂存站"}
  if [previous,next].contains(where:{$0.contains(p)}){return pageCount>1 ? "第 \(page+1) / \(pageCount) 页":"本次运行临时保留，最多 12 项"}
  if let i=entry(p){return i.content.fileIsImage ? "点按复制文件 · 右键可复制图片内容":"点按复制 · 拖出使用 · 右键移除"}
  return "拖入或点按添加文件 · 最多 12 项，退出后清空，原文件保留"
 }
 func notify(_ value:String){
  messageID+=1;let id=messageID
  message=value;needsDisplay=true
  DispatchQueue.main.asyncAfter(deadline:.now()+1.65){[weak self] in
   if self?.messageID==id{self?.message="";self?.needsDisplay=true}
  }
 }
 func itemRect(_ n:Int)->R{R(x:10,y:43+CGFloat(n)*42,width:332,height:42)}
 func entry(_ p:CGPoint)->ShelfEntry?{
  for i in 0..<3 where itemRect(i).contains(p){
   let n=page*3+i
   if store.entries.indices.contains(n){return store.entries[n]}
  }
  return nil
 }
 func pageBy(_ delta:Int){page=min(max(0,page+delta),pageCount-1);message="";needsDisplay=true}
 func take(_ pb:NSPasteboard)->Bool{
  let (n,feedback)=store.receive(pb)
  if n>0{page=0}
  notify(feedback);return n>0
 }
 func copy(_ item:ShelfEntry,imageOnly:Bool=false){
  if item.pendingKey != nil{wechat?.fetch(item);return}
  let wantsImage=imageOnly || item.detail.hasPrefix("截图")
  let ok=store.copy(item,to:.general,imageOnly:wantsImage)
  if ok{history.ignoreOwnCopy()}
  notify(ok ? "已复制":imageOnly ? "无法读取图片":"无法复制，请重试")
 }
 override func mouseMoved(with event:NSEvent){
  let old=hover
  hover=convert(event.locationInWindow,from:nil)
  func crossed(_ r:R)->Bool{r.contains(old) != r.contains(hover)}
  if phone != nil{if copyPhone.contains(hover) || stopPhone.contains(hover){NSCursor.pointingHand.set()}else{NSCursor.arrow.set()};if crossed(copyPhone) || crossed(stopPhone){needsDisplay=true};return}
  if entry(hover) != nil || (store.entries.isEmpty && dropZone.contains(hover)) || [pasteButton,chat,settings,incomingButton].contains(where:{$0.contains(hover)}) || (pageCount>1 && (previous.contains(hover)||next.contains(hover))){NSCursor.pointingHand.set()}else{NSCursor.openHand.set()}
  if crossed(pasteButton) || crossed(chat) || crossed(settings) || crossed(incomingButton) || crossed(dropZone)
    || (0..<3).contains(where:{crossed(itemRect($0)) || crossed(phoneButton($0)) || crossed(sendRect($0))}){needsDisplay=true}
 }
 override func mouseExited(with event:NSEvent){hover=CGPoint(x:-10,y:-10);NSCursor.arrow.set();needsDisplay=true}
 override func mouseDown(with event:NSEvent){
  let pt=convert(event.locationInWindow,from:nil)
  pending=nil
  if phone != nil{phoneClick(pt,event);return}
  if scanning {
   if settings.contains(pt){disconnect("")}
   else if pasteButton.contains(pt){openLink(wechat?.outgoing)}
   else if pt.y<43{window?.performDrag(with:event)}
   return
  }
  if incomingButton.contains(pt) && message.isEmpty{openInbox();return}
  if chat.contains(pt){
   if wechat != nil {menuFor(nil,event)}else{openLink()}
  }else if pasteButton.contains(pt){_=take(.general)}
  else if settings.contains(pt){menuFor(nil,event)}
  else if pageCount>1 && previous.contains(pt){pageBy(-1)}
  else if pageCount>1 && next.contains(pt){pageBy(1)}
  else if let item=entry(pt){pending=item;start=pt}
  else if store.entries.isEmpty && dropZone.contains(pt){pick()}
  else{window?.performDrag(with:event)}
 }
 override func mouseUp(with event:NSEvent){
  defer{pending=nil}
  guard let item=pending,phone==nil else{return}
  let pt=convert(event.locationInWindow,from:nil)
  if phoneEntry(start) != nil || phoneEntry(pt) != nil{
   if phoneEntry(start)===item,phoneEntry(pt)===item,let url=item.content.file{shareFiles([url])}
   return
  }
  releaseItem(item,at:pt)
 }
 override func mouseDragged(with event:NSEvent){
  let pt=convert(event.locationInWindow,from:nil)
  guard let item=pending,hypot(start.x-pt.x,start.y-pt.y)>5 else{return}
  pending=nil
  if sendItem(start) != nil || phoneEntry(start) != nil{return}
  guard let writer=item.content.writer() else{notify("原文件已移动");return}
  let outer=NSDraggingItem(pasteboardWriter:writer)
  let badge=item.thumb ?? NSImage(systemSymbolName:item.content.symbol,accessibilityDescription:nil) ?? NSImage(size:NSSize(width:26,height:26))
  outer.setDraggingFrame(R(x:pt.x-15,y:pt.y-15,width:30,height:30),contents:badge)
  beginDraggingSession(with:[outer],event:event,source:self)
 }
 func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext)->NSDragOperation{.copy}
 override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation{
  guard phone==nil,!scanning,(sender.draggingSource as? ShelfView) !== self else{return []}
  dragFiles=sender.draggingPasteboard.availableType(from:[.fileURL]) != nil
  accepting=true;needsDisplay=true
  return draggingUpdated(sender)
 }
 override func draggingUpdated(_ sender:NSDraggingInfo)->NSDragOperation{
  guard accepting else{return []}
  let target=dragFiles && convert(sender.draggingLocation,from:nil).x>=bounds.midX
  if target != phoneTarget{phoneTarget=target;needsDisplay=true}
  return .copy
 }
 override func draggingExited(_ sender:NSDraggingInfo?){accepting=false;needsDisplay=true}
 override func draggingEnded(_ sender:NSDraggingInfo){accepting=false;needsDisplay=true}
 override func performDragOperation(_ sender:NSDraggingInfo)->Bool{
  accepting=false;needsDisplay=true
  guard phone==nil,!scanning else{return false}
  let pb=sender.draggingPasteboard
  guard !store.containsPrivateData(pb) else{notify("已跳过隐私内容");return false}
  if dragFiles && convert(sender.draggingLocation,from:nil).x>=bounds.midX{
   let urls=store.files(pb)
   guard !urls.isEmpty else{notify("请从访达拖入文件");return false}
   guard urls.count<=ShelfStore.limit else{notify("一次最多 12 项");return false}
   guard take(pb) else{return false}
   shareFiles(urls);return true
  }
  if pb.availableType(from:ShelfStore.readTypes) != nil {
   if pb.availableType(from:[.fileURL]+ShelfStore.imageTypes) != nil || !pb.canReadObject(forClasses:[NSFilePromiseReceiver.self],options:nil){return take(pb)}
  }
  guard let promised=pb.readObjects(forClasses:[NSFilePromiseReceiver.self],options:nil) as? [NSFilePromiseReceiver],!promised.isEmpty else{return take(pb)}
  guard let root=FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first else{return false}
  let folder=root.appendingPathComponent("额度岛收件",isDirectory:true).appendingPathComponent(UUID().uuidString,isDirectory:true)
  do{try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}catch{notify("无法写入下载目录");return false}
  notify("正在接收文件…")
  for receiver in promised.prefix(ShelfStore.limit){
   receiver.receivePromisedFiles(atDestination:folder,options:[:],operationQueue:receiveQueue){[weak self] url,error in
    DispatchQueue.main.async{
     guard let self=self else{return}
     guard error==nil,url.isFileURL,url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path+"/") else{self.notify("文件接收失败");return}
     self.page=0;_=self.store.put(.file(url));self.notify("已存入下载目录")
    }
   }
  }
  return true
 }
 @objc func pick(){
  let dialog=NSOpenPanel()
  dialog.title="添加到暂存站";dialog.prompt="暂存";dialog.allowsMultipleSelection=true
  dialog.canChooseDirectories=true;dialog.canChooseFiles=true;dialog.level = .floating
  NSApp.activate(ignoringOtherApps:true)
  dialog.begin{[weak self] result in
   guard result == .OK,let self=self else{return}
   for url in dialog.urls.prefix(ShelfStore.limit).reversed(){_=self.store.put(.file(url))}
   self.page=0;self.notify(dialog.urls.count>ShelfStore.limit ? "已收前 12 项":"已暂存")
  }
 }
 override func rightMouseDown(with event:NSEvent){
  if phone != nil{NSMenu.popUpContextMenu(codeStyleMenu(),with:event,for:self);return}
  menuFor(entry(convert(event.locationInWindow,from:nil)),event)
 }
 func menuFor(_ item:ShelfEntry?,_ event:NSEvent){
  let menu=NSMenu()
  func add(_ caption:String,_ tag:Int){
   let row=menu.addItem(withTitle:caption,action:#selector(action(_:)),keyEquivalent:"");row.tag=tag;row.target=self;row.representedObject=item
  }
  if let i=item{
   add("复制",1)
   if i.phoneOK{add("手机取件 · 生成二维码",13)}
   if i.canSend{add("发送到微信文件传输助手",12)}
   if i.content.fileIsImage{add("复制图片内容",2)}
   if i.content.file != nil{add("在访达中显示",3)}
   menu.addItem(.separator());add("移出暂存站",4)
  }else{
   if wechat != nil {add("断开微信连接",8);menu.addItem(.separator())}
   add(history.enabled ? "暂停记录剪贴板":"开启剪贴板记录",9)
   add(captureShots ? "暂停记录新截图":"开启新截图记录",10)
   add("导入最近 3 张截图",11)
   menu.addItem(.separator())
   if !scanning{add("手机传入 · 生成二维码",14)}
   let styleChoice=menu.addItem(withTitle:"取件码样式",action:nil,keyEquivalent:"")
   styleChoice.submenu=codeStyleMenu()
   add("添加文件…",5)
   if !store.entries.isEmpty{
    let sub=NSMenu()
    let clear=sub.addItem(withTitle:"确认清空，保留原文件",action:#selector(action(_:)),keyEquivalent:"");clear.target=self;clear.tag=6
    let row=menu.addItem(withTitle:"清空暂存站",action:nil,keyEquivalent:"");row.submenu=sub
   }
   add("隐藏暂存站",7)
   menu.addItem(.separator())
   menu.addItem(withTitle:"临时保留最多 12 项，退出后清空",action:nil,keyEquivalent:"")
  }
  NSMenu.popUpContextMenu(menu,with:event,for:self)
 }
 @objc func action(_ sender:NSMenuItem){
  let item=sender.representedObject as? ShelfEntry
  switch sender.tag{
  case 1,2:if let item=item{copy(item,imageOnly:sender.tag==2)}
  case 3:if let url=item?.content.file{NSWorkspace.shared.activateFileViewerSelecting([url])}
  case 4:if let item=item{store.erase(item);notify("已移出")}
  case 5:pick()
  case 6:store.clear();notify("已清空")
  case 7:hide?()
  case 8:disconnect("微信已断开")
  case 9:history.enabled.toggle();needsDisplay=true
  case 10:UserDefaults.standard.set(captureShots,forKey:"pauseShots");live(active);needsDisplay=true
  case 11:importShots()
  case 14:openInbox()
  case 13:if let url=item?.content.file{shareFiles([url])}
  case 12:if let item=item{sendToWeChat(item)}
  default:break
  }
 }
}
extension ShelfView {
 func compactTitle(_ input:String,_ box:R,mid:Bool){
  let style=NSMutableParagraphStyle();style.lineBreakMode=mid ? .byTruncatingMiddle:.byTruncatingTail
  let label=NSAttributedString(string:input,attributes:[.foregroundColor:light,.font:NSFont.systemFont(ofSize:12.5,weight:.medium),.paragraphStyle:style])
  label.draw(with:box,options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine])
 }
 override func draw(_ dirtyRect:NSRect){
  NSGraphicsContext.saveGraphicsState()
  defer{NSGraphicsContext.restoreGraphicsState()}
  desktopGlass(bounds,shade,customGlass)
  if let session=phone{drawPhone(session);return}
  if scanning,let link=wechat{
   if let job=link.outgoing{
    if let thumb=job.thumbnail{
     NSGraphicsContext.saveGraphicsState()
     let rect=R(x:15,y:9,width:26,height:26)
     NSBezierPath(roundedRect:rect,xRadius:6,yRadius:6).addClip()
     thumb.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
     NSGraphicsContext.restoreGraphicsState()
    }else{sym("paperplane.fill",28,22,14)}
    text("扫码后发送"+job.label+"到文件传输助手",47,14,11,light,.semibold)
   }else{sym("qrcode.viewfinder",25,22,15);text("微信文件传输助手",42,13,13,light,.semibold)}
   text("重新加载",pasteButton.midX,14,11.5,quiet,.medium,.center);sym("xmark.circle",324,22,15,light)
   if link.browser.isHidden{
    sym("qrcode",176,147,36,quiet)
    text(link.status,176,185,12,light,.medium,.center)
    text("filehelper.weixin.qq.com",176,209,10.5,quiet,.medium,.center)
   }
   return
  }
  if message.isEmpty {
   text("暂存站",15,12,14,light,.semibold)
   if !store.entries.isEmpty{text("\(store.entries.count)",63,14,12,quiet,.medium,mono:true)}
   if pageCount>1 {
    sym("chevron.left",previous.midX,22,10,page>0 ? light:white(0.32))
    sym("chevron.right",next.midX,22,10,page<pageCount-1 ? light:white(0.32))
   }
  }else{
   sym(message.contains("已") && !message.contains("跳过") ? "checkmark.circle.fill":"info.circle",24,22,12,light)
   let size=min(11.5,CGFloat(134)/CGFloat(max(1,message.count)))
   text(message,36,14,size,light,.medium)
  }
  if message.isEmpty{
   if incomingButton.contains(hover){box(incomingButton.insetBy(dx:1,dy:2),12,white(0.1))}
   sym("tray.and.arrow.down",incomingButton.midX-15,22,12,light)
   text("传入",incomingButton.midX+8,14,12,light,.medium,.center)
  }
  if chat.contains(hover){box(chat.insetBy(dx:1,dy:2),12,white(0.1))}
  if wechat?.ready==true{
   sym("dot.radiowaves.left.and.right",chat.midX-22,22,10,light)
   text("已连接",chat.midX+7,14.5,11.5,light,.medium,.center)
  }else{
   text("微信",chat.midX-8,14.5,12,light,.medium,.center)
   sym("qrcode",chat.midX+14,22,11,quiet)
  }
  box(pasteButton.insetBy(dx:1,dy:2.5),12.5,white(pasteButton.contains(hover) ? 0.21:0.105),0.11)
  sym("doc.on.clipboard",pasteButton.midX-16,22,11,light)
  text("粘贴",pasteButton.midX+8,14,12,light,.medium,.center)
  sym("ellipsis.circle",324,22,14,settings.contains(hover) ? light:quiet)
  if accepting && dragFiles{drawDrop();return}
  if accepting || store.entries.isEmpty {
   let shape=NSBezierPath(roundedRect:dropZone,xRadius:14,yRadius:14)
   white(accepting ? 0.17:dropZone.contains(hover) ? 0.08:0.035).setFill();shape.fill()
   shape.setLineDash([4,4],count:2,phase:0);white(accepting ? 0.79:0.24).setStroke();shape.lineWidth=0.85;shape.stroke()
   sym(accepting ? "tray.and.arrow.down.fill":"tray.and.arrow.down",176,80,21,light)
   text(accepting ? "松开放入暂存站":"拖入文字、图片或文件",176,100,13,light,.medium,.center)
   let hint=[history.enabled ? "复制记录":"",captureShots ? "新截图":"",wechat?.ready==true ? "微信消息":""].filter{!$0.isEmpty}.joined(separator:"、")
   text(accepting ? "不移动原文件":hint.isEmpty ? "点此选文件，或复制后点「粘贴」":hint+"会出现在这里",176,123,11,quiet,.regular,.center)
   return
  }
  for i in 0..<3{
   let n=page*3+i
   guard n<store.entries.count else{break}
   let item=store.entries[n],r=itemRect(i),highlight=r.contains(hover)
   if highlight{box(r,12,white(0.092))}
   if i>0{box(R(x:54,y:r.minY,width:279,height:0.5),0,white(0.115))}
   let thumb=R(x:18,y:r.midY-14,width:28,height:28)
   box(thumb,7.5,white(0.086),0.065)
   if let image=item.thumb{
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect:thumb,xRadius:7.5,yRadius:7.5).addClip()
    let m=max(28/image.size.width,28/image.size.height),w=image.size.width*m,h=image.size.height*m
    image.draw(in:R(x:thumb.midX-w/2,y:thumb.midY-h/2,width:w,height:h),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    NSGraphicsContext.restoreGraphicsState()
   }else{sym(item.content.symbol,32,r.midY,13)}
   compactTitle(item.content.title,R(x:56,y:r.minY+4.5,width:item.phoneOK ? 174:item.canSend ? 204:244,height:17),mid:item.content.file != nil)
   let detail=(item.fromPhone ? "微信 · ":"")+item.detail
   let para=NSMutableParagraphStyle();para.lineBreakMode = .byTruncatingTail
   (detail as NSString).draw(in:R(x:56,y:r.minY+22,width:item.phoneOK ? 174:item.canSend ? 204:244,height:16),withAttributes:[.font:NSFont.systemFont(ofSize:10.5,weight:.medium),.foregroundColor:quiet,.paragraphStyle:para])
   if item.phoneOK{
    let qr=phoneButton(i),over=qr.contains(hover)
    if over{box(qr,10,white(0.15))}
    sym("qrcode",qr.midX,r.midY,14,over ? light:quiet)
   }
   if item.canSend{
    let button=sendRect(i),hot=button.contains(hover)
    let busy=preparingItem==item.id || wechat?.outgoing?.itemID==item.id
    if hot{box(button,10,white(0.15))}
    sym(busy ? "hourglass":hot ? "paperplane.fill":"paperplane",button.midX,r.midY,13,hot || busy ? light:quiet)
   }
   sym(item.pendingKey != nil ? "arrow.down.circle":"doc.on.doc",321,r.midY,12,highlight ? light:quiet)
  }
 }
}
