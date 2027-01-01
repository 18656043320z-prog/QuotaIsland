import AppKit
import QuartzCore

// Each cycle covers every gesture once. Exclude recent gestures across reshuffles.
struct KittyDeck<Card:CaseIterable & Hashable> {
 private var deck=[Card](),recent=[Card]()
 mutating func draw()->Card{
  if deck.isEmpty{deck=Card.allCases.shuffled()}
  let k=deck.lastIndex(where:{!recent.contains($0)}) ?? deck.count-1
  let card=deck.remove(at:k)
  recent.append(card)
  if recent.count>min(4,Card.allCases.count/2){recent.removeFirst()}
  return card
 }
}
extension Peek {
 enum Reaction:CaseIterable{case twinkle,kiss,wink,pounce,drowsy,flutter,fishy,bubbles,sneeze,peek,question,surprise}
 func greet(_ reaction:Reaction,duration:Double=0.92,sample:Double?=nil){
  guard let children=layer?.sublayers else{return}
  typealias Frames=[(Double,Double)]
  func cue(_ l:CALayer,_ key:String,_ points:Frames){
   let a=CAKeyframeAnimation(keyPath:key)
   a.duration=duration;a.values=points.map{NSNumber(value:$0.1)}
   a.keyTimes=points.map{NSNumber(value:$0.0)}
   a.timingFunctions=Array(repeating:CAMediaTimingFunction(name:.easeInEaseOut),count:points.count-1)
   l.add(a,forKey:"greet."+key)
  }
  CATransaction.begin();CATransaction.setDisableActions(true)
  defer{CATransaction.commit()}
  let sparks=children.compactMap{$0 as? CAShapeLayer}.filter{$0.name=="spark"}
  for (i,ear) in children.filter({$0.name=="ear"}).enumerated(){
   let d:Double=i==0 ? 1:-1
   guard let head=ear.sublayers?.first(where:{$0.name=="cat"}),let spark=sparks.indices.contains(i) ? sparks[i]:nil else{continue}
   let cat=head.opacity>0.5
   var pitch:Frames=[(0,0),(0.11,1.1),(0.31,-2.4),(0.53,0.6),(0.74,-0.3),(1,0)]
   var turn:Frames=[(0,0),(0.26,-0.06),(0.48,0.17),(0.71,0.17),(1,0)]
   var glance:Frames=[(0,0),(0.32,1.4),(0.65,1.4),(1,0)]
   var blink:Frames=[(0,1),(0.29,1),(0.37,0.18),(0.45,0.18),(0.55,1),(1,1)]
   var token=Mood.wink,scale=1.0,shift=0.0,drift = -3.0
   var first=0.18,peak=0.40,second=0.6
   switch reaction{
   case .twinkle:break
   case .wink:
    turn=[(0,0),(0.17,0.05),(0.39,-0.23),(0.65,-0.23),(1,0)]
    blink=[(0,1),(0.24,1),(0.31,0.19),(0.62,0.19),(0.71,1),(1,1)]
    token = .love;scale=0.64;drift = -6
   case .kiss:
    turn=[(0,0),(0.24,-0.14),(0.47,0.12),(0.68,0.12),(1,0)]
    pitch=[(0,0),(0.23,2.4),(0.46,-1.3),(0.62,0),(1,0)]
    blink=[(0,1),(0.25,1),(0.34,0.21),(0.56,0.21),(0.69,1),(1,1)]
    token = .love;scale=0.82;shift=12;drift = -3
   case .pounce:
    pitch=[(0,0),(0.19,3.5),(0.35,-3.7),(0.52,1.8),(0.66,-1.7),(0.8,0.5),(1,0)]
    turn=[(0,0),(0.22,-0.1),(0.45,0.09),(0.7,-0.09),(1,0)]
    blink=[(0,1),(0.1,1),(0.19,0.25),(0.27,1),(0.8,1),(1,1)]
    token = .bubbles;scale=0.85;drift = -6
   case .drowsy:
    pitch=[(0,0),(0.4,2.9),(0.67,3.1),(0.82,-1),(1,0)]
    turn=[(0,0),(0.37,-0.29),(0.65,-0.29),(0.85,0.06),(1,0)]
    blink=[(0,1),(0.26,0.45),(0.37,0.18),(0.68,0.18),(0.82,1),(1,1)]
    token = .nap;scale=1.02;drift = -6
   case .flutter:
    turn=[(0,0),(0.28,-0.26),(0.48,0.14),(0.72,-0.12),(1,0)]
    pitch=[(0,0),(0.36,-1.8),(0.56,1.1),(0.75,-1.3),(1,0)]
    blink=[(0,1),(0.62,1),(0.7,0.18),(0.77,1),(1,1)]
    token = .butterfly;scale=0.71;shift=6
   case .fishy:
    glance=[(0,0),(0.13,-1.6),(0.31,2.0),(0.74,1.5),(1,0)]
    turn=[(0,0),(0.14,0.18),(0.38,-0.15),(0.72,0.14),(1,0)]
    blink=[(0,1),(0.12,0.25),(0.25,1.15),(0.6,1.12),(1,1)]
    token = .fish;scale=0.84;shift=11;drift=3
   case .bubbles:
    turn=[(0,0),(0.24,0.23),(0.54,-0.17),(0.75,-0.15),(1,0)]
    pitch=[(0,0),(0.26,2),(0.63,-2),(1,0)]
    blink=[(0,1),(0.27,1),(0.34,0.14),(0.42,1),(0.51,0.16),(0.60,1),(1,1)]
    token = .bubbles;scale=1;drift = -7
   case .sneeze:
    pitch=[(0,0),(0.21,-1.9),(0.32,-2.5),(0.44,3.1),(0.57,-0.9),(0.73,0.5),(1,0)]
    turn=[(0,0),(0.3,-0.13),(0.44,0.26),(0.72,0),(1,0)]
    blink=[(0,1),(0.24,0.75),(0.38,0.12),(0.54,0.12),(0.65,1),(1,1)]
    first=0.34;peak=0.48;second=0.57;scale=1.15;shift=15;drift=5
   case .peek:
    pitch=[(0,0),(0.23,6.2),(0.43,6.2),(0.63,-2.3),(0.86,0.4),(1,0)]
    turn=[(0,0),(0.29,0.04),(0.64,-0.23),(0.8,-0.23),(1,0)]
    blink=[(0,1),(0.19,0.18),(0.39,0.18),(0.49,1),(1,1)]
    first=0.46;peak=0.63;second=0.72;token = .moon;scale=0.69
   case .question:
    turn=[(0,0),(0.22,-0.14),(0.44,0.33),(0.77,0.33),(1,0)]
    pitch=[(0,0),(0.26,1.2),(0.56,-0.45),(1,0)]
    glance=[(0,0),(0.26,-1.4),(0.48,1.7),(0.8,1.7),(1,0)]
    blink=[(0,1),(0.16,1),(0.23,0.13),(0.33,1),(1,1)]
   case .surprise:
    turn=[(0,0),(0.18,-0.02),(0.36,0.045),(0.47,-0.045),(0.55,0.04),(1,0)]
    pitch=[(0,0),(0.19,1.2),(0.32,-3.2),(0.52,-1.6),(0.7,0.8),(1,0)]
    blink=[(0,1),(0.13,0.13),(0.3,1.27),(0.56,1.23),(0.76,1),(1,1)]
   }
   if cat {
    cue(ear,"transform.translation.y",pitch)
    cue(ear,"transform.rotation.z",turn.map{($0.0,$0.1*d)})
    if let face=head.sublayers?.first(where:{$0.name=="face"}){
     cue(face,"transform.translation.x",glance.map{($0.0,$0.1*d)})
     for eye in face.sublayers?.filter({$0.name=="eye"}) ?? []{
      if reaction == .wink && (eye.position.x>13)==(i==0){continue}
      cue(eye,"transform.scale.y",blink)
     }
    }
   }else{
    if reaction == .drowsy || reaction == .peek{
     cue(ear,"transform.rotation.z",[(0,0),(0.39,0.32*d),(0.7,0.32*d),(1,0)])
     cue(ear,"transform.translation.y",[(0,0),(0.41,3),(0.7,2),(1,0)])
    }else{
     cue(ear,"transform.rotation.z",[(0,0),(0.19,0),(0.33,0.31*d),(0.49,-0.25*d),(0.64,0.18*d),(0.82,0),(1,0)])
     cue(ear,"transform.translation.y",[(0,0),(0.15,0),(0.31,-2.3),(0.46,0),(0.60,-1.3),(0.8,0),(1,0)])
    }
   }
   let dot=spark.sublayers?.first
   dot?.isHidden=true
   if cat {
    spark.path=drawing(token).path
    if reaction == .question || reaction == .surprise {
     let mark=CGMutablePath()
     if reaction == .question{
      mark.move(to:CGPoint(x:-3.8,y:-2.7))
      mark.addCurve(to:CGPoint(x:2,y:0),control1:CGPoint(x:-3.4,y:-10),control2:CGPoint(x:8.3,y:-6))
      mark.addQuadCurve(to:CGPoint(x:0,y:2.4),control:CGPoint(x:0,y:0.8))
     }else{
      mark.move(to:CGPoint(x:0,y:-6));mark.addLine(to:CGPoint(x:0,y:1.5))
      mark.move(to:CGPoint(x:4,y:-1));mark.addLine(to:CGPoint(x:6,y:-5))
      mark.move(to:CGPoint(x:-4,y:-1));mark.addLine(to:CGPoint(x:-6,y:-5))
     }
     mark.move(to:CGPoint(x:0,y:5.9));mark.addLine(to:CGPoint(x:0,y:6))
     spark.path=mark;spark.strokeColor=NSColor.white.cgColor;spark.lineWidth=2.35;spark.lineCap = .round;spark.fillColor=nil
    }else if token == .wink || reaction == .bubbles || reaction == .kiss {
     (dot as? CAShapeLayer)?.path=spark.path;dot?.isHidden=false
     dot?.position=CGPoint(x:8.7*d,y:4)
    }
   }else{
    scale=0.78;drift = -3;shift=0
    dot?.isHidden=false
   }
   let glow:Double=cat ? 1:([.twinkle,.surprise,.pounce].contains(reaction) ? 0.62:0)
   cue(spark,"opacity",[(0,0),(first,0),(peak,glow),(second,glow*0.93),(0.94,0),(1,0)])
   cue(spark,"transform.scale",[(0,0.1),(first,0.1),(peak,scale),(second,0.9*scale),(0.78,0.96*scale),(1,0.1)])
   cue(spark,"transform.translation.y",[(0,3),(first,3),(peak,1.2),(0.86,drift),(1,drift)])
   cue(spark,"transform.translation.x",[(0,0),(first,0),(0.84,shift*d),(1,shift*d)])
   if reaction == .flutter && cat {
    cue(spark,"transform.rotation.z",[(0,0),(0.3,-0.35),(0.48,0.22),(0.67,-0.22),(0.84,0.26),(1,0)])
   }
  }
 }
}
