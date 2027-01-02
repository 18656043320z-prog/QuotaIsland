import AppKit

// Keep the NSRunningApplication itself through confirmation. Names and PIDs
// from a previous snapshot aren't sufficient to target a process safely.
struct AppExitTarget{
 let app:NSRunningApplication
 let path:String
 let id:String
 let started:Date?
 var valid:Bool {
  guard !app.isTerminated,app.processIdentifier>1,app.processIdentifier != getpid(),
        let live=NSRunningApplication(processIdentifier:app.processIdentifier),
        !live.isTerminated,live.isEqual(app),live.bundleIdentifier==id,live.launchDate==started,
        live.bundleURL?.standardizedFileURL.path==path else{return false}
  return true
 }
 init?(_ group:AppFootprint){
  guard let bundle=group.bundleID,!bundle.isEmpty,
        !["com.apple.finder","com.apple.dock","com.apple.systemuiserver","com.apple.controlcenter","com.apple.loginwindow","com.apple.WindowManager","local.community.QuotaIsland","local.community.ClashCat"].contains(bundle) else{return nil}
  let path=group.url.standardizedFileURL.path
  guard let pid=group.pids.first,let main=NSRunningApplication(processIdentifier:pid),
        pid != getpid(),pid>1, !main.isTerminated,main.bundleIdentifier==bundle,
        main.bundleURL?.standardizedFileURL.path==path,
        main.activationPolicy == .regular || (main.activationPolicy == .accessory && !path.hasPrefix("/System/")) else{return nil}
  self.app=main;self.path=path;id=bundle;started=main.launchDate
 }
 func request(force:Bool)->Bool {
  guard valid else{return false}
  return force ? app.forceTerminate():app.terminate()
 }
}

final class MemoryPage{
 let count=6
 var page=0
 var rows=[AppFootprint]()
 var host:MacMemory?
 var visible=false
 var busy=false
 var version=0
 var updated:Date?
 var selectedProduct:Product?
 var targets=[Int:AppExitTarget]()
 var pending:(index:Int,person:AppExitTarget,force:Bool)?
 var tried:[pid_t:(app:NSRunningApplication,at:Date)]=[:]
 var status=""
 var icons=[String:NSImage]()
 var redraw:()->Void
 var scroll:CGFloat=0
 var lastScroll=Date.distantPast
 var totalPages:Int{max(1,(rows.count+count-1)/count)}
 init(_ redraw:@escaping ()->Void){self.redraw=redraw}
 func sampleHost(){host=MacMemory.sample()}
 func stop(){
  guard visible else{return}
  version+=1;visible=false;pending=nil;busy=false;selectedProduct=nil
  icons.removeAll();rows.removeAll();targets.removeAll();updated=nil;status="";scroll=0
 }
 func start(_ product:Product?=nil){
  stop();visible=true;page=0;selectedProduct=product;reload()
 }
 func matches(_ item:AppFootprint,_ product:Product)->Bool{
  let s=item.url.deletingPathExtension().lastPathComponent.lowercased()
  return s==product.rawValue.lowercased() || (product == .gpt && s=="codex")
 }
 func reload(){
  guard visible,!busy,pending==nil else{return}
  busy=true
  let stamp=version
  redraw()
  DispatchQueue.global(qos:.utility).async{[weak self] in
   let reading=autoreleasepool{readAppFootprints()}
   DispatchQueue.main.async{
    guard let self=self,self.version==stamp,self.visible else{return}
    self.busy=false
    guard self.pending==nil else{return}
    self.sampleHost()
    self.rows=reading;self.targets.removeAll()
    self.tried=self.tried.filter{!$0.value.app.isTerminated && Date().timeIntervalSince($0.value.at)<120}
    for (i,r) in reading.enumerated(){if let t=AppExitTarget(r){self.targets[i]=t}}
    if self.updated==nil,let requested=self.selectedProduct {
     if let n=reading.firstIndex(where:{self.matches($0,requested)}) {self.page=n/self.count}
     else{self.status=requested.rawValue+" 当前未检测到，已显示全部"}
    }
    self.updated=Date();self.page=min(self.totalPages-1,self.page);self.redraw()
   }
  }
 }
 func flip(_ step:Int){
  guard pending==nil else{return}
  page=max(0,min(totalPages-1,page+step));status="";redraw()
 }
 func move(_ d:CGFloat){
  guard Date().timeIntervalSince(lastScroll)>0.30 else{return}
  scroll+=d
  if abs(scroll)>5{flip(scroll>0 ? -1:1);scroll=0;lastScroll=Date()}
 }
 func label(_ bytes:UInt64)->String{
  let m=Double(bytes)/1048576
  if m<1{return "<1 MB"}
  return m>=1024 ? String(format:"%.2f GB",m/1024):String(format:"%.0f MB",m)
 }
 func icon(_ item:AppFootprint)->NSImage{
  if let cached=icons[item.url.path]{return cached}
  let icon=NSWorkspace.shared.icon(forFile:item.url.path)
  if icons.count>=count*2 {icons.removeAll(keepingCapacity:true)}
  icons[item.url.path]=icon;return icon
 }
 func attempted(_ t:AppExitTarget)->Date? {
  guard let last=tried[t.app.processIdentifier],last.app.isEqual(t.app) else{return nil}
  return last.at
 }
 func handle(_ id:String){
  defer{redraw()}
  if id=="memPrev"{flip(-1);return}
  if id=="memNext"{flip(1);return}
  if id=="memReload"{status="";reload();return}
  if id=="memCancel"{pending=nil;status="";return}
  if id.hasPrefix("memAsk."),pending==nil,let index=Int(id.dropFirst(7)),
     rows.indices.contains(index),let target=targets[index],target.valid {
   if let last=attempted(target),Date().timeIntervalSince(last)<4{return}
   pending=(index,target,attempted(target) != nil);status="";return
  }
  guard id=="memConfirm",let ask=pending else{return}
  pending=nil
  guard rows.indices.contains(ask.index),ask.person.valid else{status="应用状态已改变，请刷新";reload();return}
  let app=ask.person.app
  let name=String(rows[ask.index].name.prefix(15))
  let ok=ask.person.request(force:ask.force)
  tried[app.processIdentifier]=(app,Date())
  status=ok ? "已请求退出 "+name:"未能退出 "+name
  let pass=version
  for d in [0.8,4.25]{
   DispatchQueue.main.asyncAfter(deadline:.now()+d){[weak self] in
    guard let self=self,self.visible,self.version==pass,self.pending==nil else{return}
    if app.isTerminated{self.status=name+" 已退出"}
    else if d>4{self.status="应用仍在运行，可按需强制退出"}
    self.reload()
   }
  }
 }
}

extension Board{
 var tabStep:CGFloat{pages.count>3 ? 43:53}
 var cleaningTab:R{R(x:memoryTab.maxX+8,y:9,width:32,height:32)}
 var memoryTab:R{R(x:19+CGFloat(pages.count)*tabStep,y:10,width:89,height:31)}
 func memoryTabDraw(){
  let r=memoryTab
  let over=hit(r,"memory")
  box(r,12,white(memory.visible ? 0.22:over ? 0.14:0.07),0.07)
  ramGlyph(r.minX+18,r.midY,17,light)
  text(memory.host?.percent ?? "内存",r.minX+57,r.midY-7.5,12,light,.semibold,.center,mono:true)
 }
 func openMemory(_ focus:Product?=nil){
  select(nil);memory.start(focus);window?.makeFirstResponder(self);needsDisplay=true
 }
 func compactText(_ value:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ size:CGFloat,_ color:NSColor,_ weight:NSFont.Weight){
  let p=NSMutableParagraphStyle();p.lineBreakMode = .byTruncatingTail
  let name=NSAttributedString(string:value,attributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color,.paragraphStyle:p])
  name.draw(with:R(x:x,y:y,width:w,height:size+5),options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine])
 }
 func memoryView(){
  let m=memory
  text("应用内存",20,63,15.5,light,.semibold)
  if let host=m.host{
   text("全机 "+host.percent+"  ·  "+host.gigabytes+" / "+String(host.total>>30)+" GB",392,65,12,quiet,.medium,.right,mono:true)
   let ratio=CGFloat(host.used)/CGFloat(host.total)
   box(R(x:20,y:89,width:368,height:4),2,white(0.14))
   box(R(x:20,y:89,width:368*ratio,height:4),2,white(0.86))
  }
  if m.rows.isEmpty{text(m.busy ? "正在统计…":"暂时没有可读取的应用",204,181,13,quiet,.medium,.center)}
  let start=m.page*m.count
  for i in start..<min(start+m.count,m.rows.count){
   let r=m.rows[i],cy=CGFloat(116+(i-start)*33)
   let highlight=m.selectedProduct.map{m.matches(r,$0)} ?? false
   if highlight || m.pending?.index==i{box(R(x:13,y:cy-15.5,width:382,height:31),9,white(0.105))}
   text(String(i+1),30,cy-6.5,10,quiet,.medium,.right,mono:true)
   m.icon(r).draw(in:R(x:39,y:cy-11,width:22,height:22),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
   compactText(r.name,69,cy-8.5,146,12.5,light,.medium)
   if r.pids.count>1{text("×"+String(r.pids.count),242,cy-7,10,quiet,.medium,.right,mono:true)}
   text(m.label(r.bytes),327,cy-8,12,light,.medium,.right,mono:true)
   if let t=m.targets[i],!t.app.isTerminated{
    let time=m.attempted(t)
    let wait=time.map{Date().timeIntervalSince($0)<4} ?? false
    let rect=R(x:339,y:cy-11.5,width:49,height:23)
    let over=m.pending==nil && !wait && hit(rect,"memAsk."+String(i))
    box(rect,9,white(over ? 0.21:0.09))
    text(wait ? "稍候":time==nil ? "退出":"强退",rect.midX,cy-7,11.5,over ? light:quiet,.medium,.center)
   }else{
    sym("minus",363,cy,10,faint)
   }
  }
  if let ask=m.pending,m.rows.indices.contains(ask.index){
   let name=m.rows[ask.index].name
   compactText((ask.force ? "强制退出 ":"退出 ")+name+"？",20,301,216,12.5,light,.semibold)
   text(ask.force ? "未保存的内容将丢失":"请先保存正在编辑的内容",20,318,11,quiet,.medium)
   pill("取消",R(x:240,y:303,width:54,height:29),"memCancel")
   pill(ask.force ? "强制退出":"确认退出",R(x:300,y:303,width:88,height:29),"memConfirm",primary:true)
  }else{
   compactText(m.status.isEmpty ? "按应用合并 · × 数字为进程数":m.status,20,309,235,11.5,quiet,.medium)
   if m.page>0{button("chevron.left",280,317,"memPrev")}else{sym("chevron.left",280,317,12,white(0.2))}
   text(String(m.page+1)+" / "+String(m.totalPages),329,309.5,11.5,quiet,.medium,.center,mono:true)
   if m.page+1<m.totalPages{button("chevron.right",378,317,"memNext")}else{sym("chevron.right",378,317,12,white(0.2))}
  }
  text(m.busy ? "正在更新…":"本机可读取的应用  ·  "+(m.updated.map{dateString($0,"HH:mm:ss")} ?? "—"),20,356,11.5,quiet,.medium)
  if m.pending==nil{button("arrow.clockwise",343,363,"memReload");button("gearshape",378,363,"settings")}
 }

}

func ramGlyph(_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor){
 let g=NSGraphicsContext.current!.cgContext
 g.saveGState();defer{g.restoreGState()}
 g.translateBy(x:x,y:y);g.scaleBy(x:size/20,y:size/20)
 g.setStrokeColor(color.cgColor);g.setFillColor(color.cgColor)
 g.setLineWidth(1.6);g.setLineCap(.round)
 g.addPath(CGPath(roundedRect:R(x:-10,y:-6.5,width:20,height:11.5),cornerWidth:2.5,cornerHeight:2.5,transform:nil))
 g.strokePath()
 for i:CGFloat in [-6,-2,2,6]{
  g.fill(R(x:CGFloat(i)-1.2,y:-3.3,width:2.4,height:5.2))
  g.move(to:CGPoint(x:i,y:5));g.addLine(to:CGPoint(x:i,y:7.4))
 }
 g.strokePath()
}
