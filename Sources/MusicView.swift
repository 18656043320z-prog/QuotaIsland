import AppKit
import ApplicationServices
import QuartzCore
import ImageIO

final class MusicStrip:NSView {
 var command:((MusicAction)->Void)?
 var openPlayer:(()->Void)?
 var song:Song?{
  didSet{
   if oldValue?.artwork != song?.artwork{
    cover=nil
    if let bytes=song?.artwork,let source=CGImageSourceCreateWithData(bytes as CFData,nil),
       let bitmap=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:164,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) {
     cover=NSImage(cgImage:bitmap,size:NSSize(width:bitmap.width,height:bitmap.height))
    }
    if !isHiddenOrHasHiddenAncestor && window?.isVisible==true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
     let fade=CATransition();fade.type = .fade;fade.duration=0.22;layer?.add(fade,forKey:"song")
    }
   }
   if oldValue?.title != song?.title || oldValue?.source != song?.source || oldValue?.artist != song?.artist {dragTime=nil;pressed = -1}
   needsDisplay=true
  }
 }
 var hasTimeline:Bool {guard let s=song else{return false};return s.fraction != nil || ((s.duration ?? 0)>0 && s.elapsed != nil)}
 var hasLyric:Bool{!(song?.lyric?.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ?? true)}
 var wantedHeight:CGFloat{song==nil ? 0:56}
 var cover:NSImage?
 var hover = -1,pressed = -1
 var dragTime:Double?
 var hint:String?
 var hintToken=0
 var grant:Bool{!testing && song?.source=="汽水音乐" && song?.title.isEmpty==true && !AXIsProcessTrusted()}
 enum ProgressStyle:String,CaseIterable {case wave="声波",ticks="刻度",line="细线"}
 var style=ProgressStyle(rawValue:UserDefaults.standard.string(forKey:"progressStyle") ?? "") ?? .wave
 let art=R(x:20,y:7,width:42,height:42)
 let seekRect=R(x:72,y:36,width:185,height:18)
 var seekable:Bool{hasTimeline && song?.canSeek==true && (song?.duration ?? 0)>0}
 var keys:[R]{[R(x:267,y:9,width:36,height:38),R(x:305,y:8,width:42,height:40),R(x:349,y:9,width:38,height:38)]}
 override var isFlipped:Bool{true}
 override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
 func install(){
  wantsLayer=true
  addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseMoved,.mouseEnteredAndExited],owner:self,userInfo:nil))
  for r in keys+[R(x:16,y:4,width:249,height:48)]{addToolTip(r,owner:self,userData:nil)}
 }
 func hit(_ p:CGPoint)->Int{
  if let i=keys.firstIndex(where:{$0.contains(p)}){return i}
  if hasTimeline && seekRect.insetBy(dx:-3,dy:0).contains(p){return seekable ? 4:5}
  if R(x:14,y:3,width:249,height:50).contains(p){return 3}
  return -1
 }
 @objc func view(_ view:NSView,stringForToolTip tag:NSView.ToolTipTag,point p:NSPoint,userData:UnsafeMutableRawPointer?)->String{
  let n=hit(p)
  guard n>=0 else{return ""}
  if n>=3,let song=song,hasTimeline{
   let extra=n==4 ? "  ·  拖动调整进度":""
   return [song.title,song.artist,positionText(song)].filter{!$0.isEmpty}.joined(separator:"  ·  ")+extra
  }
  return ["上一首",song?.playing==true ? "暂停":"继续播放","下一首",grant ? "允许辅助功能以读取汽水播放栏":"打开播放器","拖动调整进度"][n]
 }
 override func mouseMoved(with e:NSEvent){let old=hover;hover=hit(convert(e.locationInWindow,from:nil));if hover==4{NSCursor.resizeLeftRight.set()}else if hover>=0 && hover != 5{NSCursor.pointingHand.set()}else{NSCursor.arrow.set()};if old != hover{needsDisplay=true}}
 override func mouseExited(with e:NSEvent){hover = -1;NSCursor.arrow.set();needsDisplay=true}
 func secondsAt(_ pt:CGPoint)->Double{
  let progress=max(0,min(1,(pt.x-seekRect.minX)/seekRect.width))
  return Double(progress)*(song?.duration ?? 0)
 }
 func fraction(_ song:Song)->Double{
  if let n=dragTime ?? song.position(at:Date()),let duration=song.duration,duration>0{return min(1,max(0,n/duration))}
  return min(1,max(0,song.fraction ?? 0))
 }
 func positionText(_ song:Song)->String{
  if let value=dragTime ?? song.position(at:Date()),let duration=song.duration,duration>0{
   return timestamp(value)+" / "+timestamp(duration)
  }
  return String(Int((fraction(song)*100).rounded()))+"%"
 }
 // A decorative envelope, not audio samples. Only the played width is data.
 static let wave:[CGFloat]=[3,4,6,4,8,10,6,4,3,6,9,11,7,5,6,4,3,5,3,4,8,10,7,9,6,4,3,5,4,7,10,8,6,9,11,7,4,3,4,5,3,5,7,10,6,8,5,4,3,5,3,2]
 func progress(_ song:Song){
  guard hasTimeline else{return}
  let pos=CGFloat(fraction(song)),x=seekRect.minX+pos*seekRect.width,cy=seekRect.midY
  let active=hover==4 || pressed==4
  let track=NSBezierPath()
  if style == .line{
   track.appendRoundedRect(R(x:seekRect.minX,y:cy-1.5,width:seekRect.width,height:3),xRadius:1.5,yRadius:1.5)
  }else{
   let n=style == .ticks ? 41:Self.wave.count
   let step=(seekRect.width-2)/CGFloat(n-1)
   for i in 0..<n{
    let h:CGFloat=style == .ticks ? (i%5==0 ? 9:4):Self.wave[i]
    let w:CGFloat=style == .ticks ? 1.65:2.25
    let l=seekRect.minX+round(CGFloat(i)*step*2)/2
    track.appendRoundedRect(R(x:l,y:cy-h/2,width:w,height:h),xRadius:w/2,yRadius:w/2)
   }
  }
  white(0.25).setFill();track.fill()
  if pos>0{
   NSGraphicsContext.saveGraphicsState()
   NSBezierPath(rect:R(x:seekRect.minX-1,y:seekRect.minY,width:x-seekRect.minX+1.5,height:seekRect.height)).addClip()
   light.setFill();track.fill()
   NSGraphicsContext.restoreGraphicsState()
  }
  if style == .line || active {
   let a:CGFloat=active ? 7:5
   box(R(x:x-a/2,y:cy-a/2,width:a,height:a),a/2,.white)
  }else if pos>0 && pos<1{
   box(R(x:x-1,y:cy-6,width:2,height:12),1,.white)
  }
 }
 override func mouseDown(with e:NSEvent){
  let p=convert(e.locationInWindow,from:nil);pressed=hit(p);if pressed==4{dragTime=secondsAt(p)};needsDisplay=true
 }
 override func mouseDragged(with e:NSEvent){if pressed==4{dragTime=secondsAt(convert(e.locationInWindow,from:nil));needsDisplay=true}}
 override func mouseUp(with e:NSEvent){
  let p=convert(e.locationInWindow,from:nil)
  let index=pressed;pressed = -1;dragTime=nil;needsDisplay=true
  if index==4 && seekable{command?(.seek(secondsAt(p)));return}
  guard index==hit(p) else{return}
  switch index{case 0:command?(.previous);case 1:command?(.toggle);case 2:command?(.next);case 3:openPlayer?();default:break}
 }
 func notice(_ s:String){
  hintToken+=1;let token=hintToken;hint=s;needsDisplay=true
  DispatchQueue.main.asyncAfter(deadline:.now()+2.7){[weak self] in if self?.hintToken==token{self?.hint=nil;self?.needsDisplay=true}}
 }
 func timestamp(_ seconds:Double)->String{
  let n=Int(min(359999,max(0,seconds)))
  return n>=3600 ? String(format:"%d:%02d:%02d",n/3600,n/60%60,n%60):String(format:"%d:%02d",n/60,n%60)
 }
 func label(_ s:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ pts:CGFloat,_ color:NSColor,_ weight:NSFont.Weight,_ alignment:NSTextAlignment = .left){
  let style=NSMutableParagraphStyle();style.lineBreakMode = .byTruncatingTail;style.alignment=alignment
  let attr=NSAttributedString(string:s,attributes:[.foregroundColor:color,.font:NSFont.systemFont(ofSize:pts,weight:weight),.paragraphStyle:style])
  attr.draw(with:R(x:x,y:y,width:w,height:pts+6),options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine])
 }
 override func draw(_ r:R){
  guard let s=song else{return}
  NSGraphicsContext.saveGraphicsState()
  defer{NSGraphicsContext.restoreGraphicsState()}
  progress(s)
  let clip=NSBezierPath(roundedRect:art,xRadius:10,yRadius:10)
  NSGraphicsContext.saveGraphicsState()
  clip.addClip()
  if let cover=cover{
   let scale=max(art.width/cover.size.width,art.height/cover.size.height),w=cover.size.width*scale,h=cover.size.height*scale
   cover.draw(in:R(x:art.midX-w/2,y:art.midY-h/2,width:w,height:h),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
  }else{
   box(art,10,white(0.115));sym("music.note",art.midX,art.midY,15)
  }
  NSGraphicsContext.restoreGraphicsState()
  white(0.16).setStroke();clip.lineWidth=0.7;clip.stroke()
  let title=s.title.isEmpty ? s.source:s.title
  let artist=s.artist.isEmpty ? (s.title.isEmpty ? (s.playing ? "正在播放":"已暂停"):s.source):s.artist
  label(title,72,hasTimeline ? 3:9,185,14,light,.semibold)
  let hovering=(hover==3 || hover==4 || hover==5 || pressed==4) && hasTimeline
  let second:String
  if let hint=hint {second=hint}
  else if grant {second="点击允许读取汽水播放栏"}
  else if hovering {second=positionText(s)+(s.artist.isEmpty ? "":"  ·  "+s.artist)}
  else if s.source=="汽水音乐" && s.title.isEmpty {second="点此打开汽水播放页"}
  else if hasLyric,let lyric=s.lyric {second=lyric}
  else {second=artist}
  label(second,72,hasTimeline ? 21:30,185,11.5,hasLyric || hovering ? white(0.85):quiet,.medium)
  for (i,k) in keys.enumerated(){
   let big=i==1
   let radius:CGFloat=big ? 16:14
   if i==hover || i==pressed || big {
    box(R(x:k.midX-radius,y:k.midY-radius,width:radius*2,height:radius*2),radius,white(pressed==i ? 0.28:hover==i ? 0.18:0.105))
   }
   let symbol=i==0 ? "backward.fill":i==2 ? "forward.fill":s.playing ? "pause.fill":"play.fill"
   sym(symbol,k.midX+(big && !s.playing ? 1:0),k.midY,(big ? 15:13.5)-(pressed==i ? 1.5:0),light)
  }
  line(bounds.height-0.7,20)
 }
}
