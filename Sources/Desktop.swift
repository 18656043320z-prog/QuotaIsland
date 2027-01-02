import AppKit
let deskSize=NSSize(width:352,height:235)

final class DeskPanel:NSPanel{
 override var canBecomeKey:Bool{false}
 override var canBecomeMain:Bool{false}
 init(){
  super.init(contentRect:NSRect(origin:.zero,size:deskSize),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
  level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))+1)
  collectionBehavior=[.canJoinAllSpaces,.stationary,.ignoresCycle,.fullScreenNone]
  isReleasedWhenClosed=false;hidesOnDeactivate=false;hasShadow=true
  isOpaque=false;backgroundColor = .clear;isMovable=true;acceptsMouseMovedEvents=true;animationBehavior = .none
  appearance=NSAppearance(named:.darkAqua)
 }
 func place(reset:Bool=false){
  guard let screen=NSScreen.screens.first(where:{$0.safeAreaInsets.top>0}) ?? NSScreen.main else{return}
  let visible=screen.visibleFrame
  var origin=CGPoint(x:visible.minX+22,y:visible.maxY-frame.height-20)
  if !reset,let stored=UserDefaults.standard.string(forKey:"widgetPosition"){
   let p=NSPointFromString(stored)
   let top=UserDefaults.standard.object(forKey:"widgetTop") as? Double ?? (p.y+235)
   let anchored=CGPoint(x:p.x,y:top-frame.height)
   if NSScreen.screens.contains(where:{$0.visibleFrame.contains(R(origin:anchored,size:frame.size))}){origin=anchored}
   else if let old=NSScreen.screens.first(where:{$0.visibleFrame.contains(p)}){
    let b=old.visibleFrame
    origin=CGPoint(x:min(p.x,b.maxX-frame.width),y:min(max(anchored.y,b.minY),b.maxY-frame.height))
   }
  }
  setFrameOrigin(origin)
 }
}
func desktopGlass(_ bounds:R,_ shade:Int,_ customGlass:Double?){
  let shape=NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:23,yRadius:23)
  shape.addClip()
  let a:CGFloat=customGlass.map{0.63*$0} ?? [0.21,0.095,0.53][shade]
  NSGradient(starting:NSColor(white:0.06,alpha:a),ending:NSColor(white:0.035,alpha:a+min(0.07,a)))?.draw(in:bounds,angle:90)
  white(min(0.2,a*2.1)).setStroke();shape.lineWidth=1;shape.stroke()
  let shadow=NSShadow();shadow.shadowColor=NSColor.black.withAlphaComponent(0.52);shadow.shadowOffset=NSSize(width:0,height:-0.5);shadow.shadowBlurRadius=2;shadow.set()
}
final class Overview:NSView{
 override var isFlipped:Bool{true}
 override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
 var shade=0
 var customGlass:Double?
 var open:((Product)->Void)?
 var onRefresh:(()->Void)?
 var memoryAction:((Product)->Void)?
 weak var board:Board?
 var hover=CGPoint(x:-10,y:-10)
 var order:[Product]{board?.pages ?? Product.displayOrder(merged:false)}
 var rows:[CGFloat]{order.reduce([40]) { edges,p in edges + [(edges.last ?? 40)+([Product.claude,.ag].contains(p) ? 53:p == .gpt ? 36:43)] }}
 var contentHeight:CGFloat{(rows.last ?? 40)+10}
 override func updateTrackingAreas(){
  super.updateTrackingAreas()
  if trackingAreas.isEmpty{addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseMoved,.mouseEnteredAndExited],owner:self,userInfo:nil))}
 }
 func product(_ p:NSPoint)->Product? {
  for i in order.indices where p.y>=rows[i] && p.y<rows[i+1]{return order[i]}
  return nil
 }
 override func mouseDown(with e:NSEvent){
  let q=convert(e.locationInWindow,from:nil)
  if let p=product(q){if q.x>=310{memoryAction?(p)}else{open?(p)}}
  else if q.y<40 && q.x>310{onRefresh?()}
  else {window?.performDrag(with:e);savePosition()}
 }
 func savePosition(){
  if let w=window,!testing{UserDefaults.standard.set(NSStringFromPoint(w.frame.origin),forKey:"widgetPosition");UserDefaults.standard.set(w.frame.maxY,forKey:"widgetTop")}
 }
 override func mouseMoved(with e:NSEvent){
  let old=hover;hover=convert(e.locationInWindow,from:nil)
  if product(hover) != nil || hover.x>310{NSCursor.pointingHand.set()}else{NSCursor.openHand.set()}
  if product(old) != product(hover) || (old.x>=310) != (hover.x>=310){needsDisplay=true}
 }
 override func mouseExited(with e:NSEvent){hover=CGPoint(x:-10,y:-10);NSCursor.arrow.set();needsDisplay=true}
 override func draw(_ rect:R){
  NSGraphicsContext.saveGraphicsState()
  desktopGlass(bounds,shade,customGlass)
  text("剩余额度",18,12,14,light,.semibold)
  let time=board?.date.map{dateString($0,"HH:mm")} ?? "—"
  text(board?.loading==true ? "读取中…":"每格 5%  ·  "+time,302,15,11,quiet,.medium,.right)
  sym("arrow.clockwise",324,22,12,quiet)
  for (i,p) in order.enumerated(){
   let y=rows[i],b=rows[i+1],mid=(y+b)/2
   let s=board?.samples[p] ?? Snapshot()
   if product(hover)==p {box(R(x:8,y:y+1,width:336,height:b-y-2),11,white(0.095))}
   if i>0{box(R(x:46,y:y,width:288,height:0.5),0,white(0.115))}
   if hover.x>=310 && product(hover)==p{box(R(x:310,y:mid-12,width:28,height:24),8,white(0.14))}
   ramGlyph(324,mid,15,hover.x>=310 && product(hover)==p ? light:quiet)
   logo(p,17,mid-9.5,19)
   let dual=(p == .ag || p == .claude)
   text(p.rawValue,45,mid-(dual ? 16:8),12.5,light,.medium)
   if dual {text((p == .ag ? "周 · ":"")+s.stamp,45,mid+2,10,quiet)}
   func meter(_ label:String,_ value:Meter?,_ cy:CGFloat){
    text(label,125,cy-6.5,10,quiet,.medium)
    grid(186,cy-3.5,80,value,7)
    text(value.map(pct) ?? "—",305,cy-7.5,11.5,light,.semibold,.right,mono:true)
   }
   if p == .claude{
    meter("5 小时",s.rows.first{$0.label=="5 小时"},mid-10.5)
    meter("每周",s.rows.first{$0.label=="7 天"},mid+10.5)
   }else if p == .ag{
    for (j,key) in ["Gemini","Claude / GPT"].enumerated(){
     let m=s.rows.first{$0.label.hasPrefix(key) && $0.label.contains("每周")}
     meter(j==0 ? "Gemini":"Claude/GPT",m,mid+CGFloat(j*21)-10.5)
    }
   }else if let m=s.primary {
    meter(m.label=="7 天" ? "每周":m.label=="手动记录" ? "手动":m.label,m,mid)
   }else{
    text("暂无记录",125,mid-7,11.5,quiet)
    text("查看",283,mid-7,11.5,light,.medium,.right);sym("chevron.right",297,mid,9,quiet)
   }
  }
  NSGraphicsContext.restoreGraphicsState()
 }
}
