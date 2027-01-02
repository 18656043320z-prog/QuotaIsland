import AppKit
import QuartzCore

// The notch really covers the middle; the cat ducks behind it to switch sides.
final class Peek:NSView {
 var action:(()->Void)?
 var context:((NSEvent)->Void)?
 override func rightMouseDown(with event:NSEvent){context?(event)}
 let wing:CGFloat=40
 var wingMargin:CGFloat=0
 var quiet=false
 override func acceptsFirstMouse(for e:NSEvent?)->Bool{true}
 override func resetCursorRects(){addCursorRect(bounds,cursor:.pointingHand)}
 override func mouseDown(with e:NSEvent){action?()}
 override var isFlipped:Bool{true}
 func spread(_ margin:CGFloat) {
  wingMargin=margin
  CATransaction.begin();CATransaction.setDisableActions(true)
  let wings=layer?.sublayers?.filter{$0.name=="ear"} ?? []
  for (i,wingLayer) in wings.enumerated(){
   // Move the artwork as a fixed-size group, independently from the notch.
   wingLayer.bounds=CGRect(x:0,y:0,width:wing,height:bounds.height)
   wingLayer.position=CGPoint(x:i==0 ? margin+wing/2:bounds.width-margin-wing/2,y:bounds.midY)
  }
  for (i,star) in (layer?.sublayers?.filter{$0.name=="spark"} ?? []).enumerated(){
   star.position=CGPoint(x:i==0 ? margin+wing+6:bounds.width-margin-wing-6,y:bounds.midY-3)
  }
  CATransaction.commit()
 }
 enum Mood:CaseIterable { case wave,nap,fish,love,wink,curious,butterfly,moon,bubbles,yarn,plane,sprout,rain,comet,kite,balloon,pinwheel }
 private var idleDeck=KittyDeck<Mood>()
 private var clickDeck=KittyDeck<Reaction>()
 private var musicDeck=KittyDeck<MusicMove>()
 private var musicalStyle=MusicMove.sway
 private var nextRound:Timer?
 private var lingered=false
 deinit{nextRound?.invalidate()}
 func respond(){
  guard !quiet,enabled,!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else{return}
  // Preserve the visible side, retire any old layers, and postpone the next idle action.
  install(enabled)
  greet(clickDeck.draw(),duration:Double.random(in:0.84...1.13))
 }
 func drawing(_ shape:Mood)->CAShapeLayer{
  let path=CGMutablePath()
  func move(_ x:CGFloat,_ y:CGFloat){path.move(to:CGPoint(x:x,y:y))}
  func line(_ x:CGFloat,_ y:CGFloat){path.addLine(to:CGPoint(x:x,y:y))}
  func quad(_ x:CGFloat,_ y:CGFloat,_ u:CGFloat,_ v:CGFloat){path.addQuadCurve(to:CGPoint(x:x,y:y),control:CGPoint(x:u,y:v))}
  switch shape{
  case .butterfly:
   move(0,-1)
   path.addCurve(to:CGPoint(x:-6,y:1),control1:CGPoint(x:-11,y:-15),control2:CGPoint(x:-12,y:0))
   path.addCurve(to:CGPoint(x:0,y:1),control1:CGPoint(x:-11,y:8),control2:CGPoint(x:-3,y:9))
   path.addCurve(to:CGPoint(x:6,y:1),control1:CGPoint(x:3,y:9),control2:CGPoint(x:11,y:8))
   path.addCurve(to:CGPoint(x:0,y:-1),control1:CGPoint(x:12,y:0),control2:CGPoint(x:11,y:-15))
   path.closeSubpath()
  case .moon:
   move(1,-8)
   path.addCurve(to:CGPoint(x:8,y:3.2),control1:CGPoint(x:-3,y:-1),control2:CGPoint(x:3,y:4.8))
   path.addCurve(to:CGPoint(x:1,y:-8),control1:CGPoint(x:0,y:17),control2:CGPoint(x:-17,y:-4))
   path.closeSubpath()
  case .bubbles:
   path.addEllipse(in:CGRect(x:-6,y:-6,width:12,height:12))
   path.addEllipse(in:CGRect(x:-4.5,y:-4.5,width:9,height:9))
   path.addEllipse(in:CGRect(x:-2.9,y:-3.1,width:2,height:2))
  case .fish:
   move(-5,0);line(-10,-4);line(-10,4);line(-5,1)
   quad(10,0,2,10);quad(-5,0,2,-9);path.closeSubpath()
   path.addEllipse(in:CGRect(x:3.1,y:-1.6,width:2.1,height:2.1))
  case .nap:
   move(-4,-4.5);line(4,-4.5);line(4,-2.7);line(-1.4,2.5);line(4,2.5)
   line(4,4.5);line(-4,4.5);line(-4,2.7);line(1.3,-2.5);line(-4,-2.5);path.closeSubpath()
  case .love:
   move(0,7)
   path.addCurve(to:CGPoint(x:0,y:-4),control1:CGPoint(x:-17,y:-4),control2:CGPoint(x:-4,y:-11))
   path.addCurve(to:CGPoint(x:0,y:7),control1:CGPoint(x:4,y:-11),control2:CGPoint(x:17,y:-4))
  default:
   move(0,-5);quad(4.6,0,0,-0.4);quad(0,5,0,0.4);quad(-4.6,0,0,0.4);quad(0,-5,0,-0.4)
  }
  let layer=CAShapeLayer();layer.path=path;layer.fillRule = .evenOdd
  layer.fillColor=NSColor.white.cgColor;layer.contentsScale=2
  layer.opacity=0;return layer
 }
 private func opposite(_ m:Mood,_ wrap:CALayer,_ paw:CALayer,_ x:CGFloat,_ y:CGFloat,_ d:CGFloat,_ shift:Double){
  if idleProp(m,wrap,paw,x,y,d,shift){return}
  if [.nap,.fish,.love,.butterfly,.moon,.bubbles].contains(m){
   track(paw,"opacity",[(0,0),(5.75,0),(6.08,1),(7.34,1),(7.66,0),(10.2,0),(10.52,1),(11.5,1),(11.78,0),(12,0)],shift)
   let prop=drawing(m);wrap.addSublayer(prop);prop.position=CGPoint(x:x,y:y)
   track(prop,"opacity",[(0,0),(7.65,0),(7.9,1),(10.0,1),(10.25,0),(12,0)],shift)
   if m == .butterfly{
    track(prop,"transform.scale.x",[(0,1),(7.66,1),(8,0.29),(8.31,1),(8.56,0.36),(8.92,1),(9.31,0.33),(9.69,1),(10,0.55),(12,1)],shift)
    track(prop,"position.y",[(0,y+5),(7.65,y+5),(8.24,y-3),(8.92,y+1),(9.68,y-4),(10.26,y-6),(12,y+5)],shift)
    track(prop,"position.x",[(0,x),(7.65,x-4*d),(8.92,x+4*d),(10.26,x-3*d),(12,x)],shift)
   }else if m == .moon{
    track(prop,"position.y",[(0,y+5),(7.62,y+5),(8.56,y),(9.9,y-1),(10.35,y-3),(12,y+5)],shift)
    track(prop,"transform.rotation.z",[(0,0),(7.62,0.34),(8.95,-0.13),(10.35,0.13),(12,0)],shift)
    let star=drawing(.wink);star.position=CGPoint(x:x+6,y:y-5);wrap.addSublayer(star)
    track(star,"opacity",[(0,0),(8.1,0),(8.5,1),(9.61,1),(10.02,0),(12,0)],shift)
    track(star,"transform.scale",[(0,0.1),(8.1,0.1),(8.7,0.7),(9.18,0.35),(9.5,0.61),(10.1,0.2),(12,0.1)],shift)
   }else if m == .bubbles{
    track(prop,"position.y",[(0,y+7),(7.66,y+7),(9.85,y-6),(10.2,y-6),(12,y+7)],shift)
    track(prop,"position.x",[(0,x),(7.66,x+5*d),(8.88,x-4*d),(10.2,x-2*d),(12,x)],shift)
    track(prop,"transform.scale",[(0,0.3),(7.66,0.3),(9.54,1.09),(9.97,1.05),(10.21,1.4),(12,0.3)],shift)
    let bubble=drawing(m);bubble.position=CGPoint(x:x+d*7,y:y+5);wrap.addSublayer(bubble)
    track(bubble,"opacity",[(0,0),(8.66,0),(9.06,1),(9.86,1),(10.31,0),(12,0)],shift)
    track(bubble,"position.y",[(0,y+8),(8.66,y+8),(10.3,y-1),(12,y+8)],shift)
    track(bubble,"transform.scale",[(0,0.4),(8.66,0.4),(9.84,0.64),(12,0.4)],shift)
   }else if m == .love{

    track(prop,"transform.scale",[(0,0.4),(7.62,0.4),(7.99,1.12),(8.22,0.88),(8.59,1.18),(8.95,0.93),(9.29,1.09),(9.56,0.97),(10.29,0.61),(12,0.4)],shift)
    track(prop,"position.y",[(0,y+5),(7.6,y+5),(8.2,y),(9.6,y),(10.3,y-5),(12,y+5)],shift)
   }else if m == .fish{
    track(prop,"position.x",[(0,x),(7.63,x+d*8),(8.4,x-d*4),(9.1,x),(9.56,x-d*3),(10.25,x+d*10),(12,x)],shift)
    track(prop,"transform.scale.x",[(0,-d),(8.7,-d),(8.96,d),(12,d)],shift)
    track(prop,"position.y",[(0,y),(7.66,y+2),(8.1,y-3),(8.6,y+2),(9.1,y-2),(9.6,y+2),(10.23,y-2),(12,y)],shift)
   }else{
    track(prop,"position.y",[(0,y+5),(7.63,y+5),(10.28,y-7),(12,y+5)],shift)
    track(prop,"position.x",[(0,x),(7.63,x-4*d),(8.72,x+3*d),(10.24,x-3*d),(12,x)],shift)
    track(prop,"transform.scale",[(0,0.62),(7.7,0.62),(10,1.13),(12,0.62)],shift)
   }
  }else{
   track(paw,"opacity",[(0,0),(5.75,0),(6.08,1),(11.5,1),(11.78,0),(12,0)],shift)
   if m == .wave || m == .wink{
    track(paw,"transform.rotation.z",[(0,0),(7.25,0),(7.59,-0.49*d),(7.94,0.48*d),(8.29,-0.45*d),(8.66,0.44*d),(9,0),(12,0)],shift)
    track(paw,"position.y",[(0,y),(7.21,y),(7.59,y-3),(8.06,y-1),(8.66,y-3),(9.08,y),(12,y)],shift)
    if m == .wink{
     let star=drawing(m);star.position=CGPoint(x:x+10*d,y:y-7);wrap.addSublayer(star)
     track(star,"opacity",[(0,0),(8.89,0),(9.12,1),(9.62,1),(9.93,0),(12,0)],shift)
     track(star,"transform.scale",[(0,0.3),(8.89,0.3),(9.21,1),(9.83,0.5),(12,0.3)],shift)
    }
   }else{
    track(paw,"position.x",[(0,x),(7.47,x),(7.8,x+4*d),(8.93,x+4*d),(9.34,x-3*d),(10.13,x),(12,x)],shift)
   }
  }
 }
 // Stop at the matching centred pose if this scene will stay on the same side.
 private var phraseBeats:Double=6
 private var phraseLength:TimeInterval=7.6
 private var playing=false
 private var enabled=true
 private var restingLeft=true
 private var acting=false
 private var music=false
 private var album:NSImage?
 private func albumLayer(_ note:CALayer){
  note.sublayers?.filter{$0.name=="album"}.forEach{$0.removeFromSuperlayer()}
  note.sublayers?.forEach{$0.isHidden=album != nil}
  guard let image=album?.cgImage(forProposedRect:nil,context:nil,hints:nil) else{return}
  let tile=CALayer();tile.name="album";tile.contents=image;tile.contentsScale=2
  let side=min(20,max(14,bounds.height-10))
  tile.frame=CGRect(x:-side/2,y:-side/2,width:side,height:side)
  tile.contentsGravity = .resizeAspectFill;tile.masksToBounds=true
  tile.cornerRadius=5;tile.cornerCurve = .continuous
  tile.borderColor=NSColor.white.withAlphaComponent(0.22).cgColor;tile.borderWidth=0.5
  note.addSublayer(tile)
 }
 func setMusic(_ value:Bool,cover:NSImage?=nil){
  guard music != value || album !== cover else{return}
  music=value;album=value ? cover:nil
  CATransaction.begin();CATransaction.setDisableActions(true)
  for wing in layer?.sublayers ?? [] where wing.name=="ear"{
   for child in wing.sublayers ?? []{
    if child.name=="companion" {child.isHidden=value}
    if child.name=="music" {child.isHidden = !value;albumLayer(child)}
   }
  }
  CATransaction.commit()
 }
 private func schedule(_ seconds:Double,_ body:@escaping (Peek)->Void){
  nextRound?.invalidate()
  let timer=Timer(timeInterval:seconds,repeats:false){[weak self] _ in
   guard let self=self else{return}
   self.nextRound=nil; body(self)
  }
  timer.tolerance=seconds>10 ? 0.4:0.04
  RunLoop.main.add(timer,forMode:.common);nextRound=timer
 }
 private func rest(){
  playing=false;acting=false
  quiet = !enabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  build(.curious)
  if !quiet { schedule(Double.random(in:20...39)){$0.play()} }
 }
 private func play(){
  if !enabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion{ rest();return }
  playing=true;acting=true
  let stay = !lingered && Double.random(in:0..<1)<0.43
  lingered=stay
  phraseBeats=stay ? 4.15:6
  phraseLength=phraseBeats*Double.random(in:1.05...1.36)
  musicalStyle=musicDeck.draw()
  build(idleDeck.draw())
  schedule(phraseLength){view in
   if !stay{view.restingLeft.toggle()}
   view.rest()
  }
 }
 func track(_ l:CALayer,_ prop:String,_ points:[(Double,CGFloat)],_ delay:Double=0){
  guard acting else{return}
  // At beat 0.55 the face is centered, and the second wing is at rest.
  let start=0.55+delay
  func value(_ raw:Double)->CGFloat{
   let sec=raw.truncatingRemainder(dividingBy:12)
   guard let i=points.indices.dropFirst().first(where:{points[$0].0>=sec}) else{return points.last!.1}
   let a=points[i-1],b=points[i]
   let t=(sec-a.0)/(b.0-a.0)
   return a.1+(b.1-a.1)*CGFloat(t*t*(3-2*t))
  }
  var times:[Double]=[start]
  for offset in [0.0,12.0]{
   for point in points.dropFirst(){
    let time=point.0+offset
    if time>start && time<start+phraseBeats {times.append(time)}
   }
  }
  times.append(start+phraseBeats)
  let values=times.map{value($0)}
  if values.dropFirst().allSatisfy({$0==values[0]}) {
   l.setValue(NSNumber(value:Double(values[0])),forKeyPath:prop)
   return
  }
  let anim=CAKeyframeAnimation(keyPath:prop)
  anim.values=values.map{NSNumber(value:Double($0))}
  anim.keyTimes=times.map{NSNumber(value:($0-start)/phraseBeats)}
  anim.duration=phraseLength;anim.fillMode = .forwards;anim.isRemovedOnCompletion=false
  anim.timingFunctions=Array(repeating:CAMediaTimingFunction(name:.easeInEaseOut),count:times.count-1)
  l.add(anim,forKey:prop)
 }
 func install(_ animate:Bool,preview:Bool=false){
  nextRound?.invalidate();nextRound=nil
  enabled=animate;wantsLayer=true
  if playing,let wings=layer?.sublayers?.filter({$0.name=="ear"}),wings.count==2{
   let a=wings[0].sublayers?.first(where:{$0.name=="cat"})?.presentation()?.opacity ?? 0
   let b=wings[1].sublayers?.first(where:{$0.name=="cat"})?.presentation()?.opacity ?? 0
   if a != b{restingLeft=a>b}
  }
  if preview{playing=false;acting=false;build(.curious,preview:true);return}
  rest()
 }
 private func build(_ mood:Mood,preview:Bool=false){
  guard let root=layer else{return}
  CATransaction.begin();CATransaction.setDisableActions(true)
  root.sublayers?.filter{$0.name=="ear" || $0.name=="spark"}.forEach{$0.removeFromSuperlayer()}
  let scale=min(1,bounds.height/30)
  for side in 0...1{
   let left=side==0,d:CGFloat=left ? 1 : -1
   let leads=left==restingLeft,shift=leads ? 0.0:6.0
   let wrap=CALayer();wrap.name="ear";wrap.masksToBounds=true
   wrap.autoresizingMask=[]
   wrap.frame=CGRect(x:left ? wingMargin:bounds.width-wing-wingMargin,y:0,width:wing,height:bounds.height)
   root.addSublayer(wrap)
   let spark=drawing(.wink);spark.name="spark"
   let tiny=drawing(.wink);tiny.opacity=0.7;tiny.position=CGPoint(x:6*d,y:4.8)
   tiny.setAffineTransform(CGAffineTransform(scaleX:0.46,y:0.46))
   spark.addSublayer(tiny);root.addSublayer(spark)
   let base=wing/2 + d*2, mid=bounds.height/2
   func oval(_ parent:CALayer,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:NSColor)->CALayer{
    let l=CALayer();l.frame=CGRect(x:x-w/2,y:y-h/2,width:w,height:h)
    l.backgroundColor=color.cgColor;l.cornerRadius=min(w,h)*0.49;l.contentsScale=2
    parent.addSublayer(l);return l
   }
   // The little paw rests on the opposite edge.
   let companion=CALayer();companion.name="companion";companion.isHidden=music
   companion.frame=wrap.bounds;wrap.addSublayer(companion)
   let note=CALayer();note.name="music";note.isHidden = !music
   note.position=CGPoint(x:base,y:mid);note.opacity=leads ? 0:1
   let staff=CGMutablePath()
   staff.move(to:CGPoint(x:-3.7,y:5))
   for (x,y) in [(-3.7,-5.0),(6.8,-7.4),(6.8,3.8),(5.1,3.8),(5.1,-3.5),(-2.0,-1.9),(-2.0,5.0)]{
    staff.addLine(to:CGPoint(x:x,y:y))
   }
   staff.closeSubpath()
   staff.addEllipse(in:CGRect(x:-8.3,y:2.8,width:6.3,height:5))
   staff.addEllipse(in:CGRect(x:0.6,y:0.9,width:6.2,height:5))
   let glyph=CAShapeLayer();glyph.path=staff;glyph.fillColor=NSColor.white.cgColor
   glyph.contentsScale=2;note.addSublayer(glyph);wrap.addSublayer(note)
   track(note,"opacity",[(0,0),(5.75,0),(6.08,1),(11.5,1),(11.78,0),(12,0)],shift)
   musicMotion(musicalStyle,note,mid,d,shift)
   albumLayer(note)
   let paw=CALayer();paw.position=CGPoint(x:base,y:mid);paw.opacity=leads ? 0:1;companion.addSublayer(paw)
   for (i,x) in [-6.0,0.0,6.0].enumerated(){
    let toe=oval(paw,x, i==1 ? -4 : -2,3.7,4.5,.white);toe.setAffineTransform(CGAffineTransform(rotationAngle:x/16))
   }
   _=oval(paw,0,3.6,10,6.6,.white)
   opposite(mood,companion,paw,base,mid,d,shift)
   track(paw,"transform.translation.y",[(0,4),(5.8,4),(6.22,0),(11.4,0),(11.9,4),(12,4)],shift)
   let head=CALayer();head.bounds=CGRect(x:0,y:0,width:26,height:24)
   head.name="cat"
   head.position=CGPoint(x:base,y:mid);head.opacity=leads ? 1:0
   head.setAffineTransform(CGAffineTransform(scaleX:scale,y:scale))
   wrap.addSublayer(head)
   let path=CGMutablePath()
   path.move(to:CGPoint(x:2.5,y:10))
   path.addCurve(to:CGPoint(x:3,y:2.5),control1:CGPoint(x:2,y:7),control2:CGPoint(x:2,y:3))
   path.addQuadCurve(to:CGPoint(x:9.5,y:5.7),control:CGPoint(x:4,y:1.8))
   path.addQuadCurve(to:CGPoint(x:16.5,y:5.7),control:CGPoint(x:13,y:4.9))
   path.addQuadCurve(to:CGPoint(x:23,y:2.5),control:CGPoint(x:22,y:1.8))
   path.addCurve(to:CGPoint(x:23.5,y:10),control1:CGPoint(x:24,y:3),control2:CGPoint(x:24,y:7))
   path.addCurve(to:CGPoint(x:13,y:21.6),control1:CGPoint(x:28,y:18),control2:CGPoint(x:21,y:21.6))
   path.addCurve(to:CGPoint(x:2.5,y:10),control1:CGPoint(x:5,y:21.6),control2:CGPoint(x:-2,y:18))
   path.closeSubpath()
   let fur=CAShapeLayer();fur.path=path;fur.fillColor=NSColor.white.cgColor;fur.contentsScale=2;head.addSublayer(fur)
   let face=CALayer();face.name="face";face.position=CGPoint(x:0,y:0);head.addSublayer(face)
   for x:CGFloat in [8.8,17.2]{
    let eye=oval(face,x,12.6,3.35,5.25,.black)
    eye.name="eye"
    if [.wave,.love,.bubbles,.sprout,.balloon,.pinwheel].contains(mood) || (mood == .wink && x>13){
     let arc=CAShapeLayer(),p=CGMutablePath()
     p.move(to:CGPoint(x:x-1.87,y:13.4))
     p.addQuadCurve(to:CGPoint(x:x+1.87,y:13.4),control:CGPoint(x:x,y:9.5))
     arc.path=p;arc.lineCap = .round;arc.lineWidth=1.68;arc.strokeColor=NSColor.black.cgColor
     arc.fillColor=nil;arc.contentsScale=2;arc.opacity=0;face.addSublayer(arc)
     let a:Double=mood == .wink ? 2.6:1.84
     let b:Double=mood == .wink ? 3.18:3.54
     track(eye,"opacity",[(0,1),(a-0.1,1),(a,0),(b,0),(b+0.1,1),(12,1)],shift)
     track(arc,"opacity",[(0,0),(a-0.1,0),(a,1),(b,1),(b+0.1,0),(12,0)],shift)
    }
    if [.nap,.moon,.rain].contains(mood) {
     track(eye,"transform.scale.y",[(0,1),(0.72,1),(1.15,0.43),(1.39,0.86),(1.86,0.24),(4.08,0.24),(4.23,1),(4.42,0.2),(4.55,1),(12,1)],shift)
     track(eye,"transform.scale.x",[(0,1),(1.39,1),(1.86,1.45),(4.08,1.45),(4.23,1),(12,1)],shift)
    }else{
     track(eye,"transform.scale.y",[(0,1),(1.16,1),(1.23,0.17),(1.33,1),(3.88,1),(3.95,0.17),(4.05,1),(4.15,0.17),(4.25,1),(12,1)],shift)
    }
   }
   _=oval(face,13,15.25,2.4,1.6,.black)
   if newHeadMotion(mood,head,face,mid,d,shift){
    // The new scenes use their own eye line and head motion.
   }else if mood == .nap || mood == .moon{
    track(head,"position.y",[(0,mid),(1.36,mid),(2,mid+2),(2.74,mid+0.7),(3.52,mid+2.5),(4,mid+2.5),(4.28,mid-1.6),(4.58,mid),(12,mid)],shift)
    track(head,"transform.rotation.z",[(0,d*0.12),(0.55,0),(1.32,0),(2.4,-0.22*d),(4.05,-0.22*d),(4.36,0),(5,0),(5.65,-d*0.24),(11.45,-d*0.24),(12,d*0.12)],shift)
   }else if mood == .fish || mood == .butterfly || mood == .curious {
    track(head,"position.y",[(0,mid),(1.36,mid),(1.84,mid+1.6),(2.1,mid-2),(2.5,mid),(2.72,mid+1),(3.14,mid-1.5),(3.66,mid),(12,mid)],shift)
    track(head,"transform.rotation.z",[(0,d*0.12),(0.55,0),(1.6,-0.29*d),(2.35,0.26*d),(3.24,0.26*d),(3.65,0),(5,0),(5.65,-d*0.24),(11.45,-d*0.24),(12,d*0.12)],shift)
   }else{
    track(head,"transform.rotation.z",[(0,d*0.12),(0.55,0),(1.7,0),(2.1,d*0.17),(3.32,d*0.17),(3.65,0),(5,0),(5.65,-d*0.24),(11.45,-d*0.24),(12,d*0.12)],shift)
   }
   if ![.yarn,.plane,.sprout,.rain,.comet,.kite,.balloon,.pinwheel].contains(mood){track(face,"transform.translation.x",[(0,0),(0.55,0),(1.12,-d*1.6),(1.65,-d*1.6),(1.87,d*1.6),(3.3,d*1.6),(3.58,0),(4.7,0),(5.05,d*2),(6,d*2),(10,d*2),(12,0)],shift)}
   track(head,"opacity",[(0,1),(5.54,1),(5.87,0),(11.74,0),(12,1)],shift)
   track(head,"position.x",[(0,base+5*d),(0.42,base),(5.35,base),(5.94,base+34*d),(11.72,base+34*d),(12,base+5*d)],shift)
  }
  spread(wingMargin)
  CATransaction.commit()
  needsDisplay=true
 }
}
