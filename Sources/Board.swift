import AppKit
let width:CGFloat=408,height:CGFloat=383
func rgb(_ c:Int)->NSColor {NSColor(srgbRed:CGFloat(c>>16)/255,green:CGFloat(c>>8&255)/255,blue:CGFloat(c&255)/255,alpha:1)}
func white(_ a:CGFloat)->NSColor {NSColor(white:1,alpha:a)}
let light=white(0.97),quiet=white(0.69),faint=white(0.56)
typealias R=NSRect
func box(_ r:R,_ radius:CGFloat,_ c:NSColor,_ border:CGFloat=0){
 let p=NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius)
 c.setFill();p.fill()
 if border>0{p.lineWidth=0.75;white(border).setStroke();p.stroke()}
}
func text(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ c:NSColor=light,_ weight:NSFont.Weight = .regular,_ align:NSTextAlignment = .left, mono:Bool=false){
 let f=mono ? NSFont.monospacedDigitSystemFont(ofSize:size,weight:weight):NSFont.systemFont(ofSize:size,weight:weight)
 let label=NSAttributedString(string:s,attributes:[.font:f,.foregroundColor:c])
 let dx=align == .center ? label.size().width/2 : align == .right ? label.size().width:0
 label.draw(at:CGPoint(x:round((x-dx)*2)/2,y:y))
}
func sym(_ name:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor=light){
 let config=NSImage.SymbolConfiguration(pointSize:size,weight:.medium).applying(.init(paletteColors:[color]))
 guard let image=NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(config) else{return}
 image.draw(in:R(x:x-image.size.width/2,y:y-image.size.height/2,width:image.size.width,height:image.size.height),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
}
// Small monochrome silhouettes, drawn at the point size of their container.
func logo(_ p:Product,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat) {
 guard let ctx=NSGraphicsContext.current?.cgContext else{return}
 ctx.saveGState()
 defer{ctx.restoreGState()}
 ctx.translateBy(x:x+size/2,y:y+size/2)
 ctx.scaleBy(x:size/24,y:size/24)
 ctx.setStrokeColor(NSColor.white.cgColor);ctx.setFillColor(NSColor.white.cgColor)
 ctx.setLineCap(.round);ctx.setLineJoin(.round)
 func path(_ pts:[CGPoint],_ thick:CGFloat) {
  ctx.setLineWidth(thick);ctx.addLines(between:pts);ctx.strokePath()
 }
 func pt(_ x:CGFloat,_ y:CGFloat)->CGPoint{CGPoint(x:x,y:y)}
 switch p{
 case .claude:
  for i in 0..<12 {
   let a=CGFloat(i)*CGFloat.pi/6-0.11
   let r:CGFloat=i%3==0 ? 10.3 : (i%3==1 ? 9.1 : 9.85)
   path([pt(2.1*cos(a),2.1*sin(a)),pt(r*cos(a),r*sin(a))],2.35)
  }
  ctx.fillEllipse(in:R(x:-2.45,y:-2.45,width:4.9,height:4.9))
 case .codex:
  ctx.setLineWidth(1.95)
  ctx.addPath(CGPath(roundedRect:R(x:-10.1,y:-8.55,width:20.2,height:17.1),cornerWidth:5.3,cornerHeight:5.3,transform:nil));ctx.strokePath()
  path([pt(-5.1,-3.25),pt(-1.6,0),pt(-5.1,3.25)],2)
  path([pt(1.2,3.15),pt(5.4,3.15)],2)
 case .gpt:
  for _ in 0..<6 {
   ctx.move(to:pt(-3.7,-2.1))
   ctx.addLine(to:pt(-3.7,-5.8))
   ctx.addCurve(to:pt(5.8,-5.2),control1:pt(-3.7,-11.95),control2:pt(5.8,-11.7))
   ctx.setLineWidth(1.95);ctx.strokePath()
   path([pt(-3.7,-2.1),pt(0,-4.25)],1.95)
   ctx.rotate(by:.pi/3)
  }
 case .ag:
  ctx.move(to:pt(-10,8.1))
  ctx.addCurve(to:pt(0,-8.6),control1:pt(-5.9,5.8),control2:pt(-4.25,-8.6))
  ctx.addCurve(to:pt(10,8.1),control1:pt(4.25,-8.6),control2:pt(5.9,5.8))
  ctx.setLineWidth(3.2);ctx.strokePath()
  ctx.fillEllipse(in:R(x:-2.1,y:2.2,width:4.2,height:4.2))
 }
}
func grid(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ m:Meter?,_ h:CGFloat=10){
 let gap:CGFloat=w<150 ? 1.5 : 2, cell=(w-19*gap)/20
 for i in 0..<20 {
  let frame=R(x:x+CGFloat(i)*(gap+cell),y:y,width:cell,height:h)
  let round=min(2,cell*0.24)
  guard let m=m,!m.expired else{box(frame,round,.clear,0.21);continue}
  box(frame,round,white(0.18))
  let amount=min(1,max(0,m.left*0.2-Double(i)))
  if amount>0{
   NSGraphicsContext.saveGraphicsState()
   NSBezierPath(roundedRect:frame,xRadius:round,yRadius:round).addClip()
   NSColor.white.setFill()
   NSBezierPath(rect:R(x:frame.minX,y:y,width:frame.width*amount,height:h)).fill()
   NSGraphicsContext.restoreGraphicsState()
  }
 }
}
func pct(_ m:Meter)->String {m.expired ? "待更新" : formatPct(m.left.rounded())}
func line(_ y:CGFloat,_ x:CGFloat=18) {box(R(x:x,y:y,width:width-18-x,height:0.5),0,white(0.14))}
final class Board:NSView {
 override var isFlipped:Bool {true}
 override var acceptsFirstResponder:Bool {true}
 override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
 var handler:((String)->Void)?
 var onUpdate:(()->Void)?
 lazy var memory=MemoryPage{[weak self] in self?.needsDisplay=true}
 var selected:Product?
 var pasteMessage=""
 var allowsImport=false
 var merged:Bool{samples[.gpt]?.shared==true}
 var pages:[Product]{Product.displayOrder(merged:merged)}
 func useShared(){
  if let c=samples[.codex],c.shared,Product.gpt.saved().primary==nil{
   samples[.gpt]=c
   if selected == .codex {select(.gpt)}
   if selected == .gpt && history[.codex]==nil {loadHistory(.codex)}
  }
  onUpdate?()
 }
 func importUsage(){
  guard let p=selected,p.manual else{return}
  pasteMessage="正在本机识别…";needsDisplay=true
  UsagePaste.read{[weak self] values in
   guard let self=self,self.allowsImport,self.selected==p,self.window?.isVisible==true else{return}
   self.pasteMessage=""
   guard !values.isEmpty else{self.pasteMessage="请复制包含百分比的用量文字或截图";self.needsDisplay=true;return}
   let menu=NSMenu()
   var offered=Set<Int>()
   for (v,used) in values{
    for isUsed in [used,!used] {
     let left=isUsed ? 100-v:v
     if !offered.insert(left).inserted{continue}
     let name=isUsed ? "已用 \(v)%   →   剩余 \(left)%":"剩余 \(left)%"
     let item=menu.addItem(withTitle:name,action:#selector(self.choosePercent(_:)),keyEquivalent:"")
     item.target=self;item.tag=left
    }
   }
   self.handler?("enterMenu")
   menu.popUp(positioning:nil,at:NSPoint(x:118,y:290),in:self)
   self.handler?("leaveMenu")
   self.needsDisplay=true
  }
 }
 @objc func choosePercent(_ sender:NSMenuItem){
  performAction("edit");manualLevel=sender.tag;slider.integerValue=manualLevel
  resetOn=false;picker.isHidden=true;needsDisplay=true
 }
 var samples=[Product:Snapshot](),history=[Product:Activity]()
 var date:Date?,loading=false,scanning=Set<Product>()
 var pinned=false,range=30,editing=false
 var hovered=NSPoint(x:-5,y:-5)
 var hits:[(R,String)]=[]
 var manualLevel=50,resetOn=false
 // Only a manual edit needs AppKit's date field and slider.
 private var controlsInstalled=false
 lazy var slider=NSSlider(value:50,minValue:0,maxValue:100,target:nil,action:nil)
 lazy var picker=NSDatePicker()
 private func installControls(){
  guard !controlsInstalled else{return}
  controlsInstalled=true
  slider.target=self;slider.action=#selector(changed);slider.isContinuous=true;slider.frame=R(x:58,y:178,width:292,height:25)
  picker.datePickerStyle = .textFieldAndStepper;picker.datePickerElements=[.yearMonthDay,.hourMinute]
  picker.frame=R(x:171,y:222,width:218,height:27)
  picker.locale=Locale(identifier:"zh_CN")
  for v in [slider,picker] {v.isHidden=true;addSubview(v)}
 }
 func setup(){
  addToolTip(R(x:19,y:10,width:301,height:31),owner:self,userData:nil)
  addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect],owner:self,userInfo:nil))
 }
 @objc func view(_ view:NSView,stringForToolTip tag:NSView.ToolTipTag,point:NSPoint,userData:UnsafeMutableRawPointer?)->String {
  if cleaningTab.contains(point){return "清洁键盘 · 连按三次空格解锁"}
  if memoryTab.contains(point){return "查看应用内存排行 · "+(memory.host?.summary ?? "内存占用")}
  let i=min(Product.allCases.count-1,max(0,Int((point.x-19)/tabStep)))
  return i<pages.count ? pages[i].rawValue:""
 }
 @objc func changed(){manualLevel=Int(slider.doubleValue.rounded());needsDisplay=true}
 func select(_ request:Product?){
  memory.stop()
  let page:Product?=merged && request == .codex ? .gpt:request
  if let page=page,!testing {UserDefaults.standard.set(page.rawValue,forKey:"lastPage")}
  pasteMessage="";selected=page;editing=false
  if controlsInstalled{slider.isHidden=true;picker.isHidden=true}
  if page != nil{window?.makeFirstResponder(self)}
  if page == .gpt && merged {loadHistory(.codex)}
  if let p=page,!p.manual,p != .ag {loadHistory(p)}
  if page == .ag && !testing && Date().timeIntervalSince(samples[.ag]?.time ?? .distantPast)>300 {google()}
  needsDisplay=true
 }
 func loadHistory(_ p:Product){
  guard !p.manual,p != .ag,!scanning.contains(p) else{return}
  scanning.insert(p)
  DispatchQueue.global(qos:.utility).async{
   let h=autoreleasepool{loadActivity(p.rawValue)}
   DispatchQueue.main.async{ self.history[p]=h;self.scanning.remove(p);self.needsDisplay=true }
  }
 }
 func refresh(){
  guard !loading else{return}
  loading=true; samples[.ag]=AGQuota.stored()
  if let p=selected{loadHistory(p == .gpt && merged ? .codex:p)}

  DispatchQueue.global(qos:.utility).async{
   let (a,b)=autoreleasepool{(claude(),codex())}
   DispatchQueue.main.async{
    for p in Product.allCases where p.manual{self.samples[p]=p.saved()};self.samples[.claude]=a;self.samples[.codex]=b;self.loading=false;self.date=Date();self.useShared();self.needsDisplay=true
   }
  }
 }
 func hit(_ r:R,_ id:String)->Bool {
  hits.append((r,id));return r.contains(hovered)
 }
 func button(_ s:String,_ x:CGFloat,_ y:CGFloat,_ id:String,active:Bool=false) {
  let over=hit(R(x:x-16,y:y-16,width:32,height:32),id)
  if active || over{box(R(x:x-14,y:y-14,width:28,height:28),14,white(active ? 0.88:0.14))}
  sym(s,x,y,13,active ? .black:light)
 }
 func pill(_ s:String,_ r:R,_ id:String,primary:Bool=false) {
  let over=hit(r,id)
  box(r,r.height/2,white(primary ? over ? 1:0.9:over ? 0.18:0.09),0.12)
  text(s,r.midX,r.midY-8.5,12.5,primary ? .black:light,.medium,.center)
 }
 var agLoading=false,agFailed=false
 func google(){
  guard !agLoading else{return}
  agLoading=true;agFailed=false
  DispatchQueue.global(qos:.utility).async{
   let result=AGQuota.query()
   DispatchQueue.main.async{
    self.agLoading=false;self.agFailed=result==nil
    if let result=result{self.samples[.ag]=result;self.onUpdate?()}
    self.needsDisplay=true
   }
  }
 }
 func chrome(){
  for (i,p) in pages.enumerated(){
   let x=19+CGFloat(i)*tabStep
   let r=R(x:x,y:10,width:37,height:31)
   let over=hit(r,p.rawValue)
   if selected==p || over {box(r,12,white(selected==p ? 0.21:0.11))}
   logo(p,x+8.5,15.5,20)
  }
  memoryTabDraw()
  button("keyboard",cleaningTab.midX,cleaningTab.midY,"cleanKeyboard")
  button(pinned ? "pin.fill":"pin",343,25,"pin",active:pinned)
  button("chevron.up",378,25,"close")
  line(51)
  line(343)
  if memory.visible{return}
  let ts=date.map{dateString($0,"HH:mm:ss")} ?? "—"
  let note=selected == .ag ? (agLoading ? "正在查询 Google…":agFailed ? "查询失败，保留上次结果":"反重力 · "+(samples[.ag]?.stamp ?? "—")+" 采样") : (loading ? "正在读取…":"本机记录  ·  "+ts+" 读取")
  text(pasteMessage.isEmpty ? note:pasteMessage,20,356,11.5,quiet,.medium)
  button("arrow.clockwise",343,363,"refresh")
  button("gearshape",378,363,"settings")
 }
 func detail(_ p:Product){
  let s=samples[p] ?? Snapshot()
  logo(p,20,67,22);text(p.rawValue,51,67,16,light,.semibold)
  if p == .gpt && s.shared && !editing,let m=s.primary{
   pill("记录",R(x:169,y:64,width:56,height:28),"edit")
   pill("粘贴",R(x:231,y:64,width:56,height:28),"paste")
   pill("打开应用 ↗",R(x:293,y:64,width:95,height:28),"open")
   text("同一 Pro 账户共享周额度",20,107,12.5,quiet,.medium)
   text(s.stamp+" 采样",388,107,12,quiet,.medium,.right)
   grid(20,133,292,m,13)
   text(m.leftString,388,125,22,light,.semibold,.right)
   text(m.reset.map(countdown) ?? "暂无重置时间",20,163,12,light,.medium)
   text("来自 Codex",388,163,12,quiet,.medium,.right)
   line(195);chart(.codex)
   return
  }
  if p.manual{manual(s);return}
  if p == .ag{
   pill(agLoading ? "查询中…":"从 Google 刷新",R(x:266,y:63,width:122,height:29),"google")
   if s.rows.isEmpty{text("点击刷新，查询反重力的模型组额度。",21,160,13,quiet)}
   for (i,m) in s.rows.prefix(4).enumerated(){
    let y=CGFloat(106+51*i)
    text(m.label,20,y,12.5,light,.medium)
    text(m.reset.map(countdown) ?? "未提供重置时间",388,y+1,11,quiet,.regular,.right)
    grid(20,y+23,308,m,12)
    text(pct(m),388,y+19,14,light,.semibold,.right,mono:true)
   }
   text("仅代表反重力内的模型组，不含独立应用订阅。",20,317,11,quiet)
   return
  }
  text(s.stamp+" 采样",388,71,11.5,quiet,.medium,.right)
  if let m=s.primary{
   text(m.period+"剩余",20,107,12.5,quiet,.medium)
   text("已用 "+formatPct(m.used),388,107,12,quiet,.medium,.right)
   grid(20,133,292,m,13)
   text(m.leftString,388,125,22,light,.semibold,.right)
   if let n=s.secondary{
    text(n.label+"剩余",20,162,12,quiet,.medium)
    grid(103,166,209,n,9)
    text(n.leftString,388,159,15,light,.semibold,.right)
   }else{
    text(m.reset.map(countdown) ?? "暂无重置时间",20,163,12,light,.medium)
    if let t=m.reset{text(dateString(t,"M/d HH:mm"),388,163,12,quiet,.medium,.right)}
   }
  }else{text("暂无本地采样",20,129,13,quiet)}
  line(195);chart(p)
 }
 func manual(_ s:Snapshot){
  let info="在 ChatGPT 的「设置 → 用量」查看账户限额。"
  if editing{
   text("剩余比例",20,115,13,quiet,.medium)
   text("\(manualLevel)%",388,106,22,.white,.semibold,.right)
   grid(20,144,368,Meter(label:"",used:Double(100-manualLevel)),14)
   pill("−",R(x:18,y:176,width:30,height:28),"minus");pill("+",R(x:360,y:176,width:30,height:28),"plus")
   _=hit(R(x:16,y:214,width:151,height:41),"resetDate")
   sym(resetOn ? "checkmark.square.fill":"square",29,236,15);text("添加重置时间",45,227,12.5,light,.medium)
   let invalid=resetOn && picker.dateValue<=Date()
   text(invalid ? "请选择未来的时间":"仅保存在本机",20,265,11.5,invalid ? .white:quiet)
   if s.primary != nil && !s.shared{pill("清除记录",R(x:18,y:295,width:85,height:30),"delete")}
   pill("取消",R(x:225,y:295,width:74,height:30),"cancel")
   pill("保存",R(x:311,y:295,width:77,height:30),"save",primary:true)
  }else{
   pill("打开应用 ↗",R(x:293,y:63,width:95,height:29),"open")
   text("剩余额度",20,120,13,quiet,.medium)
   text(s.primary?.leftString ?? "未记录",388,114,19,light,.semibold,.right)
   grid(20,151,368,s.primary,14)
   if let m=s.primary{
    text(m.reset.map(countdown) ?? "未设置重置时间",20,181,12,quiet)
    text("手动 · "+s.stamp,388,181,11.5,quiet,.medium,.right)
   }else{text("本机没有可直接读取的额度快照。",20,181,12,quiet)}
   line(221)
   text(info,20,244,12.5,quiet)
   pill("粘贴用量",R(x:18,y:289,width:100,height:32),"paste",primary:true)
   pill(s.primary==nil ? "手动记录":"修改记录",R(x:128,y:289,width:100,height:32),"edit")
   text("支持文字或截图",385,297,11,quiet,.regular,.right)
  }
 }
 override func draw(_ dirtyRect:NSRect){
  showingChart=false;hits.removeAll(keepingCapacity:true)
  NSGraphicsContext.saveGraphicsState()
  chrome()
  if memory.visible{memoryView()}else if let p=selected{detail(p)}
  NSGraphicsContext.restoreGraphicsState()
 }
 private var showingChart=false
 private var chartKeys=[(Date,String)]()
 private var chartCalendar:Calendar?
 private func chartFocus(_ point:CGPoint)->Int{
  guard showingChart,R(x:20,y:233,width:368,height:64).contains(point) else{return -1}
  return min(range-1,Int((point.x-20)/(368/CGFloat(range))))
 }
 func chart(_ p:Product){
  showingChart=true
  let hist=history[p] ?? Activity()
  let isClaude=p == .claude
  text(isClaude ? "周额度已用比例":"Codex Token 用量",20,207,13,light,.semibold)
  let periods=[7,30,90]
  for (i,n) in periods.enumerated(){
   let x=CGFloat(251+i*47),r=R(x:x,y:203,width:44,height:25)
   let over=hit(r,"range"+String(n))
   if range==n || over{box(r,13,white(range==n ? 0.17:0.08))}
   text("\(n) 天",x+22,208,11,range==n ? light:quiet,.medium,.center)
  }
  // Keep a single axis. Values still come from the latest activity snapshot.
  let cal=Calendar.current,day=cal.startOfDay(for:Date())
  if chartKeys.count != range || chartKeys.last?.0 != day || cal != chartCalendar{
   chartCalendar=cal
   let fmt=DateFormatter();fmt.locale=Locale(identifier:"en_US_POSIX");fmt.dateFormat="yyyy-MM-dd"
   chartKeys=(0..<range).map{ i in
    let d=cal.date(byAdding:.day,value:i-range+1,to:day)!
    return (d,fmt.string(from:d))
   }
  }
  let values=chartKeys.map{($0.0,hist.days[$0.1])}
  let vals=values.compactMap{$0.1}
  let peak=isClaude ? 100:max(1,vals.max() ?? 1)
  let dx=CGFloat(368)/CGFloat(range)
  let focus=chartFocus(hovered)
  // Keep one day per column. Each stack has five levels; brightness preserves fractions.
  for (i,entry) in values.enumerated(){
   let x=20+CGFloat(i)*dx
   let w=min(10.4,dx-(range==90 ? 1:2))
   let count=range==7 ? 4:1
   let group=w*CGFloat(count)+CGFloat(count-1)*2
   if i==focus {box(R(x:x,y:231,width:dx,height:60),min(4,dx/3),white(0.13))}
   for row in 0..<5{
    let amount=max(0,min(1,5*(entry.1 ?? 0)/peak-Double(row)))
    let intensity:CGFloat=entry.1==nil ? 0.05 : (amount>0 ? 0.38+CGFloat(amount)*0.62 : 0.105)
    for col in 0..<count{
     let frame=R(x:x+(dx-group)/2+CGFloat(col)*(w+2),y:278-CGFloat(row)*11,width:w,height:9)
     box(frame,min(w*0.24,1.75),white(intensity))
    }
   }
   if entry.1 != nil && entry.1==0 {box(R(x:x+dx/2-1,y:282,width:2,height:2),1,white(0.62))}
  }
  for i in [0,(range-1)/3,(range-1)*2/3,range-1]{
   let x=i==0 ? 20:i==range-1 ? 388:20+dx*(CGFloat(i)+0.5)
   text(i==range-1 ? "今天":dateString(values[i].0,"M/d"),x,293,10,faint,.medium,i==0 ? .left:i==range-1 ? .right:.center)
  }
  var note=isClaude ? "每日末次采样 · 越亮用量越高":"本机统计 · 含缓存用量"
  if focus>=0{
   let v=values[focus]
   note=dateString(v.0,"M 月 d 日")+"   ·   "+(v.1.map{isClaude ? "已用 "+formatPct($0):tokens($0)+" Tokens"} ?? "无记录")
  }else if history[p]==nil {note="正在读取历史…"}
  else if hist.partial {note="仅含可读取的记录"}
  text(note,20,316,11,quiet)
  let summary=isClaude ? "\(vals.count) 天有记录":vals.isEmpty ? "暂无数据":tokens(vals.reduce(0,+))+" Tokens"
  text(summary,388,315,12,light,.semibold,.right)
 }
 override func scrollWheel(with event:NSEvent){
  if memory.visible{
   if event.momentumPhase.isEmpty{memory.move(event.scrollingDeltaY*(event.hasPreciseScrollingDeltas ? 1:8))}
  }else{super.scrollWheel(with:event)}
 }
 override func mouseMoved(with event:NSEvent){
  let old=hovered
  hovered=convert(event.locationInWindow,from:nil)
  if hits.contains(where:{$0.0.contains(hovered)}){NSCursor.pointingHand.set()}else{NSCursor.arrow.set()}
  if chartFocus(old) != chartFocus(hovered) || hits.contains(where:{$0.0.contains(old) != $0.0.contains(hovered)}){needsDisplay=true}
 }
 override func mouseExited(with event:NSEvent){hovered=NSPoint(x:-5,y:-5);needsDisplay=true;NSCursor.arrow.set()}
 override func mouseDown(with e:NSEvent){
  let pt=convert(e.locationInWindow,from:nil)
  if let cmd=hits.last(where:{$0.0.contains(pt)})?.1{performAction(cmd)}
 }
 func performAction(_ id:String){
  defer{needsDisplay=true}
  if let p=Product(rawValue:id){select(p);return}
  if id=="memory"{if memory.visible{memory.handle("memReload")}else{openMemory()};return}
  if id.hasPrefix("mem"){if memory.visible{memory.handle(id)};return}
  if id.hasPrefix("range"),let n=Int(id.dropFirst(5)),[7,30,90].contains(n){range=n;return}
  switch id{
  case "paste":importUsage()
  case "refresh":if selected == .ag{google()}else{refresh()}
  case "google":google()
  case "pin":pinned.toggle();if !pinned{handler?("unpin")}
  case "edit":
   guard let p=selected,p.manual else{return}
   let m=samples[p]?.primary
   installControls()
   manualLevel=Int(m?.left ?? 50);slider.integerValue=manualLevel;slider.trackFillColor = .white
   resetOn=m?.reset != nil && m?.expired==false
   picker.dateValue=resetOn ? m!.reset! : Date().addingTimeInterval(86400)
   editing=true;slider.isHidden=false;picker.isHidden = !resetOn
  case "minus","plus":manualLevel=max(0,min(100,manualLevel+(id=="plus" ? 1:-1)));slider.integerValue=manualLevel
  case "resetDate":resetOn.toggle();picker.isHidden = !resetOn
  case "delete":
   if let p=selected,p.manual{UserDefaults.standard.removeObject(forKey:p.key);samples[p]=Snapshot();useShared();select(p)}
  case "save":
   if let p=selected,p.manual,!resetOn || picker.dateValue>Date(){p.save(manualLevel,resetOn ? picker.dateValue:nil);samples[p]=p.saved();onUpdate?();select(p)}
  case "cancel":select(selected)
  default:handler?(id)
  }
 }
 override func cancelOperation(_ sender:Any?){if memory.pending != nil{memory.handle("memCancel")}else if editing{select(selected)}else{handler?("close")}}
 override func keyDown(with event:NSEvent){
  if event.keyCode==53{cancelOperation(nil);return}
  if !editing,[123,124].contains(event.keyCode){
   let list:[Product?]=pages.map{Optional($0)}+[nil]
   let i=list.firstIndex(of:selected) ?? 0
   if let page=list[(i+(event.keyCode==123 ? list.count-1:1))%list.count]{select(page)}else{openMemory()};return
  }
  super.keyDown(with:event)
 }
}
