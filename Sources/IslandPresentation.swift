import AppKit
import QuartzCore

final class IslandContainer:NSView{
 override var isFlipped:Bool{true}
}

// The shoulder arcs, camera band and lower corners belong to one silhouette.
// The blur is underneath it, so the screen edge and camera stay true black.
final class NotchSurface:NSView {
 override var isFlipped:Bool{true}
 var band:CGFloat=32,shoulder:CGFloat=5,corner:CGFloat=14
 var density:CGFloat = 0.4
 var reduceTransparency:Bool{NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency}
 var blurStrength:CGFloat{reduceTransparency ? 1 : 0.72+0.28*density}
 var drawingSize:CGSize?
 func contour()->NSBezierPath{
  let bounds=R(origin:.zero,size:drawingSize ?? self.bounds.size)
  let w=bounds.width,h=bounds.height,s=shoulder,r=corner
  let path=NSBezierPath()
  path.move(to:.zero)
  path.line(to:NSPoint(x:w,y:0))
  path.curve(to:NSPoint(x:w-s,y:s),controlPoint1:NSPoint(x:w-0.67*s,y:0),controlPoint2:NSPoint(x:w-s,y:0.33*s))
  path.line(to:NSPoint(x:w-s,y:h-r))
  path.curve(to:NSPoint(x:w-s-r,y:h),controlPoint1:NSPoint(x:w-s,y:h-0.3*r),controlPoint2:NSPoint(x:w-s-0.3*r,y:h))
  path.line(to:NSPoint(x:s+r,y:h))
  path.curve(to:NSPoint(x:s,y:h-r),controlPoint1:NSPoint(x:s+0.3*r,y:h),controlPoint2:NSPoint(x:s,y:h-0.3*r))
  path.line(to:NSPoint(x:s,y:s))
  path.curve(to:.zero,controlPoint1:NSPoint(x:s,y:0.33*s),controlPoint2:NSPoint(x:0.67*s,y:0))
  path.close();return path
 }
 override func draw(_ dirty:R){
  let bounds=R(origin:.zero,size:drawingSize ?? self.bounds.size)
  NSGraphicsContext.saveGraphicsState()
  defer{NSGraphicsContext.restoreGraphicsState()}
  let shape=contour()
  shape.addClip()
  let end=max(1,bounds.height-band)
  if end<=1 {NSColor.black.setFill();shape.fill();return}
  let solid=reduceTransparency
  let colors=[NSColor.black,NSColor(white:0.018,alpha:solid ? 1:0.63+0.35*density),
              NSColor(white:0.065,alpha:solid ? 1:0.22+0.50*density),
              NSColor(white:0.098,alpha:solid ? 1:0.12+0.50*density),
              NSColor(white:0.145,alpha:solid ? 1:0.09+0.35*density)]
  let gradient=NSGradient(colors:colors,atLocations:[0,0.055,0.24,0.58,1],colorSpace:.deviceRGB)
  gradient?.draw(from:NSPoint(x:0,y:band),to:NSPoint(x:0,y:bounds.height),options:[.drawsBeforeStartingLocation,.drawsAfterEndingLocation])
  if !solid && end>5 {
   NSGraphicsContext.saveGraphicsState()
   NSBezierPath(rect:R(x:0,y:band,width:bounds.width,height:end)).addClip()
   NSColor(white:1,alpha:0.13*min(1,end/150)).setStroke()
   shape.lineWidth=1.1;shape.stroke()
   NSGraphicsContext.restoreGraphicsState()
  }
 }
}

// Keep the top centre tied to the physical notch. Never scale the text itself.
final class IslandMotion {
 var timer:Timer?
 var displayed:CGFloat=0
 var target:CGFloat=0
 var open:Bool{target==1}
 private(set) var generation=0
 static func curve(_ t:CGFloat,_ opening:Bool)->CGFloat{
  let u=max(0,min(1,t))
  if u>=1{return 1}
  if !opening{return u*u*(3-2*u)}
  // A damped response with less than 1% overshoot.
  let v=1-exp(-8*u)*(cos(5*u)+1.6*sin(5*u))
  return v
 }
 func run(_ show:Bool,animate:Bool,update:@escaping(CGFloat)->Void,complete:@escaping()->Void){
  timer?.invalidate();timer=nil;generation+=1
  let id=generation
  let a=displayed,b:CGFloat=show ? 1:0
  target=b
  guard animate,abs(a-b)>0.001 else{displayed=b;update(b);complete();return}
  let start=CACurrentMediaTime(),duration:Double=(show ? 0.46:0.28)*max(0.58,Double(abs(a-b)))
  let pulse=Timer(timeInterval:1/90,repeats:true){[weak self] t in
   guard let self=self,self.generation==id else{t.invalidate();return}
   let p=min(1,(CACurrentMediaTime()-start)/duration)
   self.displayed=a+(b-a)*Self.curve(p,show)
   if p>=1{self.displayed=b;t.invalidate();self.timer=nil}
   update(self.displayed)
   if p>=1{complete()}
  }
  timer=pulse;RunLoop.main.add(pulse,forMode:.common);pulse.fire()
 }
}
extension Island {
 func updatePlayerSize(){
  let from=playerHeight,to=strip.wantedHeight
  reflow?.invalidate();reflow=nil
  if testing || !motion.open || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
   playerHeight=to;arrangeBody(motion.displayed);return
  }
  let start=CACurrentMediaTime()
  let t=Timer(timeInterval:1/60,repeats:true){[weak self] t in
   guard let self=self else{t.invalidate();return}
   let u=min(1,(CACurrentMediaTime()-start)/0.24)
   self.playerHeight=round(from+(to-from)*u*u*(3-2*u))
   if u==1{self.reflow=nil;t.invalidate()}
   self.arrangeBody(self.motion.displayed)
  }
  reflow=t;RunLoop.main.add(t,forMode:.common)
 }
 func arrangeBody(_ p:CGFloat){
  let q=max(0,min(1,p)),band=anchor.height
  // Open the shoulders slightly ahead of the main reveal and close together.
  let spread=1-pow(1-q,3.5)
  let base=anchor.width-10
  let inset=round(5+7*spread)
  let core=round(base+(fullWidth-base)*spread)
  let widthNow=core+inset*2
  let reveal=round(coreHeight*max(0,p))
  let heightNow=band+reveal
  let radius=min(heightNow-inset,round(min(14,band*0.49)+21*spread))
  let frame=R(x:round(anchor.midX-widthNow/2),y:anchor.maxY-heightNow,width:widthNow,height:heightNow)
  let progress=max(0,min(1,(q-0.30)/0.57)),opacity=progress*progress*(3-2*progress)
  CATransaction.begin();CATransaction.setDisableActions(true)
  defer{CATransaction.commit()}
  if body.frame != frame{body.setFrame(frame,display:false)}
  let full=R(origin:.zero,size:frame.size)
  // Keep a single backing size while the contour and hit window follow the spring.
  let canvas=R(x:0,y:0,width:fullWidth+24,height:band+height+56+8)
  let backing=(p>0 && (motion.timer != nil || reflow != nil)) ? canvas:full
  if surface.frame != backing || surface.drawingSize != full.size || surface.band != band ||
     surface.corner != radius || surface.shoulder != inset {
   surface.frame=backing;surface.drawingSize=full.size
   surface.band=band;surface.corner=radius;surface.shoulder=inset;surface.needsDisplay=true
  }
  // Use a separate opaque layer over the first row. The WindowServer can
  // exclude that row when it belongs only to the antialiased shoulder path.
  topEdge.frame=R(x:2,y:0,width:widthNow-4,height:1)
  tab.frame=R(x:0,y:0,width:widthNow,height:band)
  let slack=(widthNow-anchor.width)/2
  let reach=max(0,(fullWidth+24-anchor.width)/2-31)
  tab.spread(max(0,round((slack-reach*q)*2)/2))
  viewport.isHidden=reveal<1
  glass.isHidden=reveal<1
  revealFade=min(44,reveal,max(0,coreHeight-reveal)*1.6)
  if revealFade<1 {viewport.layer?.mask=nil}
  if reveal>0{
   let radiusForLayer=round(radius*0.84)
   glass.frame=R(x:inset,y:band-6,width:core,height:reveal+6)
   glass.layer?.cornerRadius=radiusForLayer
   glass.alphaValue=min(1,reveal/55)*surface.blurStrength
   viewport.frame=R(x:inset,y:band,width:core,height:reveal)
   viewport.layer?.cornerRadius=min(radiusForLayer,reveal/2)
   if revealFade>=1{
    revealMask.frame=viewport.bounds
    revealMask.startPoint=CGPoint(x:0.5,y:1-revealFade/reveal)
    if viewport.layer?.mask !== revealMask{viewport.layer?.mask=revealMask}
   }
   let dx=round((core-width)/2),offset=round(-14*pow(1-q,2))
   board.frame=R(x:dx,y:playerHeight+offset,width:width,height:height)
   strip.frame=R(x:dx,y:offset,width:width,height:playerHeight)
   viewport.alphaValue=opacity
  }
  if p==0{viewport.alphaValue=0}
  // The shell has no content of its own. AppKit invalidates each changed child.
 }
 func transition(_ open:Bool){
  let animated = !testing && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  if open {
   body.takesFocus=true
   if !body.isVisible{body.orderFrontRegardless()}
   body.makeKeyAndOrderFront(nil);body.makeFirstResponder(board)
  }
  motion.run(open,animate:animated,update:{[weak self] value in
   self?.arrangeBody(value)
  },complete:{[weak self] in
   guard let self=self else{return}
   if !open {
    self.body.makeFirstResponder(nil)
    self.board.select(nil)
    if self.body.isKeyWindow{self.body.resignKey()}
    self.body.takesFocus=false
    // Return unused allocator pages after a burst of interaction, never mid-animation.
    let generation=self.motion.generation
    DispatchQueue.main.asyncAfter(deadline:.now()+0.9){[weak self] in
     guard let self=self,!self.motion.open,self.motion.generation==generation else{return}
     DispatchQueue.global(qos:.background).async{_ = malloc_zone_pressure_relief(nil,0)}
    }
   }
   self.body.invalidateShadow()
  })
 }
}
