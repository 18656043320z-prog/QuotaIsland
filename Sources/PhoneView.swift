import Cocoa

extension ShelfView {
 var codeBox:R{R(x:182,y:14,width:155,height:150)}
 var copyPhone:R{R(x:17,y:121,width:115,height:34)}
 var stopPhone:R{R(x:139,y:121,width:34,height:34)}
 func codeStyleMenu()->NSMenu{
  let menu=NSMenu(title:"取件码样式")
  for style in BadgeStyle.allCases{
   let row=menu.addItem(withTitle:style.rawValue,action:#selector(setCodeStyle(_:)),keyEquivalent:"")
   row.target=self;row.representedObject=style.rawValue
   row.state=style == .current ? .on:.off
  }
  return menu
 }
 @objc func setCodeStyle(_ sender:NSMenuItem){
  guard let value=sender.representedObject as? String,let style=BadgeStyle(rawValue:value),style != .current else{return}
  if let share=phone{
   guard let updated=PhoneBadge.make(share.page.link,scale:window?.backingScaleFactor ?? 2,style:style) else{return}
   phoneCode=updated;needsDisplay=true
  }
  UserDefaults.standard.set(value,forKey:"phoneBadgeStyle")
 }
 func phoneButton(_ i:Int)->R{R(x:235,y:itemRect(i).midY-15,width:30,height:30)}
 func phoneEntry(_ p:CGPoint)->ShelfEntry?{
  guard phone==nil,!accepting,!scanning,let item=entry(p),item.phoneOK,
        (0..<3).contains(where:{phoneButton($0).contains(p)}) else{return nil}
  return item
 }
 func endPhone(_ message:String=""){
  let old=phone;phone=nil;phoneCode=nil;pending=nil;old?.ended=nil;old?.stop()
  if !message.isEmpty{notify(message)}
  needsDisplay=true
 }
 @objc func phoneSleep(_ n:Notification){if phone != nil{endPhone("传输已结束")}}
 func watchPhone(){
  let c=NSWorkspace.shared.notificationCenter
  for name in [NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification,NSWorkspace.sessionDidResignActiveNotification]{
   c.addObserver(self,selector:#selector(phoneSleep(_:)),name:name,object:nil)
  }
  DistributedNotificationCenter.default().addObserver(self,selector:#selector(phoneSleep(_:)),name:.init("com.apple.screenIsLocked"),object:nil)
 }
 func shareFiles(_ urls:[URL]){
  guard phone==nil,!scanning,active || testing,!urls.isEmpty else{return}
  guard urls.count<=ShelfStore.limit else{notify("一次最多 12 项");return}
  let files=urls.compactMap(PhoneFile.init)
  guard files.count==urls.count else{notify("请选可读的非空文件");return}
  startPhone(files)
 }
 func openInbox(){
  guard phone==nil,!scanning,active || testing else{return}
  guard let downloads=FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first else{notify("找不到下载目录");return}
  let receiver=PhoneInbox(folder:downloads.appendingPathComponent("额度岛收件",isDirectory:true)){[weak self] item in
   guard let self=self else{return}
   let content:ShelfContent
   switch item{case .text(let text):content = .text(text);case .file(let url):content = .file(url)}
   if self.store.put(content),let entry=self.store.entries.first,!entry.detail.hasPrefix("手机 · "){
    entry.detail="手机 · "+entry.detail
   }
   self.received()
  }
  startPhone([],receiver:receiver)
 }
 func startPhone(_ files:[PhoneFile],receiver:PhoneInbox?=nil){
  guard let wifi=WiFiAddress.current() else{notify("请连接家庭 Wi-Fi");return}
  guard let session=PhoneShare(files:files,network:wifi,receiver:receiver) else{notify("无法使用 56885 端口");return}
  guard let image=PhoneBadge.make(session.page.link,scale:window?.backingScaleFactor ?? 2) else{session.stop();notify("无法生成二维码");return}
  pending=nil;phoneCode=image;phone=session
  session.changed={[weak self] in self?.needsDisplay=true}
  session.ended={[weak self] note in self?.endPhone(note)}
  needsDisplay=true
 }
 func phoneClick(_ p:CGPoint,_ event:NSEvent){
  guard let share=phone else{return}
  if stopPhone.contains(p){endPhone(share.page.receiver == nil ? "已停止取件":"已关闭传入")}
  else if copyPhone.contains(p){
   let pb=NSPasteboard.general
   pb.clearContents()
   let item=NSPasteboardItem()
   item.setString(share.page.link,forType:.string)
   item.setString("1",forType:.init("org.nspasteboard.TransientType"))
   if pb.writeObjects([item]){history.ignoreOwnCopy();notify("临时链接已复制")}
  }else if p.x<180{window?.performDrag(with:event)}
 }
 func drawPhone(_ share:PhoneShare){
  drawPhoneCard(share.page.files,share.completed.count,share.seconds,share.downloading.isEmpty,(share.page.receiver as? PhoneInbox)?.status)
 }
 func drawPhoneCard(_ files:[PhoneFile],_ done:Int,_ t:Int,_ idle:Bool,_ inbox:PhoneInbox.Status?=nil){
  let n=files.count
  box(bounds,23,NSColor(srgbRed:0.045,green:0.084,blue:0.12,alpha:0.50),0.14)
  let time=String(format:"%02d:%02d",t/60,t%60)
  if let inbox=inbox{
   sym("tray.and.arrow.down",27,26,15)
   text("手机传入",44,15,15,light,.semibold)
   text(inbox.count==0 ? "同一 Wi-Fi · 扫码发送":"已收到 \(inbox.count) 项 · × 返回",19,44,12.5,light,.medium)
   text(inbox.count==0 ? "文字、照片、视频和文件":"文件在「下载 / 额度岛收件」",19,65,11,quiet,.medium)
   let state=inbox.percent.map{"正在接收  \($0)%"} ?? (inbox.count==12 ? "已收满 · 请重新开码":"剩余  "+time)
   text(state,19,89,12,light,.medium,.left,mono:true)
  }else{
  sym("iphone.and.arrow.forward",27,26,15)
  text("手机取件",44,15,15,light,.semibold)
  compactTitle(n==1 ? files[0].name:"已选 \(n) 个文件",R(x:19,y:44,width:151,height:17),mid:true)
  let size=ByteCountFormatter.string(fromByteCount:files.reduce(Int64(0)){$0+$1.bytes},countStyle:.file)
  text(size+" · 同一 Wi-Fi",19,66,11,quiet,.medium)
  let remaining=time
  let state=idle ? (done==n ? "已发出":done>0 ? "已发 \(done)/\(n)":"扫码下载"):"传输中"
  text(state+(idle ? " · "+remaining:"…"),19,89,12,light,.medium,.left,mono:true)
  }
  box(copyPhone,15,white(copyPhone.contains(hover) ? 0.23:0.13),0.14)
  let copied=message=="临时链接已复制"
  sym(copied ? "checkmark":"link",39,138,12)
  text(copied ? "已复制":"复制链接",85,130,12,light,.medium,.center)
  sym("xmark.circle",stopPhone.midX,138,18,stopPhone.contains(hover) ? light:quiet)
  if let image=phoneCode{
   PhoneBadge.draw(image,in:codeBox,scale:window?.backingScaleFactor ?? 2)
  }
 }
 func drawDrop(){
  for mobile in [false,true]{
   let x:CGFloat=mobile ? 257:95
   let active=mobile==phoneTarget
   let rect=R(x:x-77,y:45,width:154,height:122)
   box(rect,16,white(active ? 0.20:0.045),active ? 0.55:0.14)
   sym(mobile ? "qrcode.viewfinder":"tray.and.arrow.down",x,78,21,active ? light:quiet)
   text(mobile ? "手机取件":"仅暂存",x,99,14,light,.semibold,.center)
   text(mobile ? "松开生成取件码":"不共享文件",x,124,11,quiet,.medium,.center)
  }
 }
}
extension ShelfEntry {
 var phoneOK:Bool{content.file.map{!$0.hasDirectoryPath} ?? false}
}
