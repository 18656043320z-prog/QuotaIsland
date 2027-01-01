import AppKit
import QuartzCore

extension Peek {
 // The prop replaces the paw for a short beat. Its local +x points inward
 // on either wing, so flight paths and the cat's gaze mirror together.
 func idleProp(_ m:Mood,_ wrap:CALayer,_ paw:CALayer,_ x:CGFloat,_ y:CGFloat,_ d:CGFloat,_ shift:Double)->Bool {
  switch m {
  case .yarn,.plane,.sprout,.rain,.comet,.kite,.balloon,.pinwheel:break
  default:return false
  }
  func group(_ parent:CALayer,_ px:CGFloat=0,_ py:CGFloat=0)->CALayer {
   let l=CALayer();l.position=CGPoint(x:px,y:py)
   parent.addSublayer(l);return l
  }
  func p(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:x,y:y)}
  @discardableResult func ink(_ parent:CALayer,_ path:CGPath,_ line:CGFloat=0)->CAShapeLayer {
   let l=CAShapeLayer();l.path=path;l.contentsScale=2
   if line>0{
    l.fillColor=nil;l.lineWidth=line;l.lineCap = .round;l.lineJoin = .round
    l.strokeColor=NSColor.white.cgColor
   }else{l.fillColor=NSColor.white.cgColor}
   parent.addSublayer(l);return l
  }
  @discardableResult func poly(_ parent:CALayer,_ v:[CGPoint],_ line:CGFloat=0)->CAShapeLayer {
   let path=CGMutablePath();path.addLines(between:v)
   if line==0 {path.closeSubpath()}
   return ink(parent,path,line)
  }
  func oval(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat)->CGPath {
   CGPath(ellipseIn:CGRect(x:x,y:y,width:w,height:h),transform:nil)
  }
  func play(_ l:CALayer,_ key:String,_ points:[(Double,CGFloat)]) {
   track(l,key,points,shift)
  }
  let scene=group(wrap,x,y)
  scene.opacity=0
  scene.setAffineTransform(CGAffineTransform(scaleX:d,y:1))
  let prop=group(scene)
  play(paw,"opacity",[(0,0),(5.75,0),(6.08,1),(7.12,1),(7.49,0),(10.50,0),(10.69,1),(11.5,1),(11.78,0),(12,0)])
  play(scene,"opacity",[(0,0),(7.46,0),(7.79,1),(10.23,1),(10.59,0),(12,0)])
  switch m {
  case .yarn:
   let thread=CGMutablePath()
   thread.move(to:p(-12,6));thread.addCurve(to:p(5,5),control1:p(-8,1),control2:p(-8,10))
   ink(scene,thread,1.25)
   ink(prop,oval(-6.6,-6.6,13.2,13.2),1.55)
   let wind=CGMutablePath()
   wind.move(to:p(-6.1,1.4));wind.addQuadCurve(to:p(1.5,-6.1),control:p(-1,-0.8))
   wind.move(to:p(-4.7,4.5));wind.addQuadCurve(to:p(4.5,-4.7),control:p(1,1))
   wind.move(to:p(-3.4,-5.3));wind.addQuadCurve(to:p(5.4,3.4),control:p(4,-4))
   ink(prop,wind,1.2)
   play(prop,"position.x",[(0,-7),(7.48,-7),(8.74,5.9),(9.56,2),(10.6,7),(12,7)])
   play(prop,"position.y",[(0,-1),(8.85,-1),(9.19,-3.6),(9.54,-1),(12,-1)])
   play(prop,"transform.rotation.z",[(0,-1.1),(7.48,-1.1),(8.74,0.86),(9.56,0.25),(10.6,1),(12,1)])
  case .plane:
   poly(prop,[p(-9,-1.8),p(9,-6.7),p(-2.9,0.7)])
   poly(prop,[p(-1.9,1.8),p(9,-6.7),p(3.4,6.3)])
   poly(prop,[p(-2.9,2.5),p(-0.7,4.1),p(-3,5.7)])
   let trail=poly(prop,[p(-11,5),p(-6,2.5)],1.2)
   play(trail,"strokeEnd",[(0,0),(7.86,0),(8.35,1),(9.17,1),(9.88,0),(12,0)])
   play(prop,"position.x",[(0,-6),(7.47,-6),(8.75,-1),(9.48,1),(10.65,8),(12,8)])
   play(prop,"position.y",[(0,5),(7.53,5),(8.69,-1.8),(9.38,0.8),(10.65,-5),(12,-5)])
   play(prop,"transform.rotation.z",[(0,-0.2),(7.7,-0.2),(8.78,0.46),(9.9,-0.18),(12,-0.18)])
  case .sprout:
   poly(scene,[p(-5,8),p(5,8)],1.55)
   prop.position=p(0,8)
   poly(prop,[p(0,0),p(0,-10)],1.6)
   for side:CGFloat in [-1,1]{
    let leaf=group(prop,0,side<0 ? -6:-8)
    let outline=CGMutablePath()
    outline.move(to:.zero)
    outline.addQuadCurve(to:p(9*side,-8),control:p(0,-8.5))
    outline.addQuadCurve(to:.zero,control:p(9*side,0))
    ink(leaf,outline)
    let t:Double=side<0 ? 7.92:8.31
    play(leaf,"transform.scale",[(0,0.01),(t,0.01),(t+0.56,1.06),(t+0.88,1),(12,1)])
   }
   play(prop,"transform.scale",[(0,0.02),(7.55,0.02),(8.53,1),(10.12,1),(10.65,0.56),(12,0.56)])
   play(prop,"transform.rotation.z",[(0,0),(8.68,0),(9.25,-0.19),(9.82,0.14),(10.44,0),(12,0)])
  case .rain:
   let cloud=CGMutablePath()
   cloud.move(to:p(-6,0))
   cloud.addCurve(to:p(-4.4,-7.7),control1:p(-12,0),control2:p(-11,-8.4))
   cloud.addCurve(to:p(6,-6),control1:p(-2.8,-14),control2:p(5.9,-12.4))
   cloud.addCurve(to:p(6,0),control1:p(11,-6),control2:p(11,0))
   cloud.closeSubpath()
   ink(prop,cloud)
   play(prop,"position.x",[(0,-3),(7.45,-3),(9.51,2.1),(10.66,-1),(12,-1)])
   for i in 0..<3{
    let drop=poly(scene,[p(0,0),p(-1.6,3.2)],1.7)
    drop.position.x=CGFloat(i-1)*5.3
    let t=7.75+Double([0,2,1][i])*0.23
    play(drop,"position.y",[(0,1.8),(t,1.8),(t+0.73,8.7),(t+0.85,1.8),(t+1.62,8.7),(12,8.7)])
    play(drop,"opacity",[(0,0),(t,0),(t+0.16,1),(t+0.51,1),(t+0.73,0),(t+0.85,0),(t+1.04,1),(t+1.4,1),(t+1.62,0),(12,0)])
   }
  case .comet:
   let star=group(prop,3,0)
   let ray=CGMutablePath()
   ray.move(to:p(0,-7));ray.addQuadCurve(to:p(7,0),control:p(0,0))
   ray.addQuadCurve(to:p(0,7),control:p(0,0));ray.addQuadCurve(to:p(-7,0),control:p(0,0))
   ray.addQuadCurve(to:p(0,-7),control:p(0,0))
   ink(star,ray)
   for i in 0..<3{
    let line=poly(prop,[p(-10+CGFloat(i)*2.7,CGFloat(i)*2.8),p(-3+CGFloat(i)*2.7,-3.5+CGFloat(i)*2.8)],1.25)
    line.opacity=Float(0.92-Double(i)*0.16)
   }
   play(prop,"position.x",[(0,-6),(7.45,-6),(8.66,-1),(9.34,0),(10.7,7),(12,7)])
   play(prop,"position.y",[(0,5),(7.45,5),(8.66,0.7),(9.34,0),(10.7,-6.5),(12,-6.5)])
   play(star,"transform.scale",[(0,0.5),(7.68,0.5),(8.68,1.16),(9.21,0.8),(9.68,1.05),(10.64,0.48),(12,0.48)])
  case .kite:
   let tail=CGMutablePath()
   tail.move(to:p(0,3));tail.addCurve(to:p(-4,11),control1:p(-6,6),control2:p(3,9))
   ink(prop,tail,1.3)
   let diamond=[p(0,-10),p(6.7,-4.2),p(0,3.5),p(-6.7,-4.2),p(0,-10)]
   poly(prop,diamond,1.45)
   poly(prop,[diamond[0],diamond[1],p(0,-4.2)])
   poly(prop,[diamond[2],diamond[3],p(0,-4.2)])
   play(prop,"position.x",[(0,-3),(7.46,-3),(8.57,3),(9.51,-2),(10.65,3),(12,3)])
   play(prop,"position.y",[(0,1.5),(7.5,1.5),(8.64,-1.5),(9.66,1.5),(10.62,-1.5),(12,-1.5)])
   play(prop,"transform.rotation.z",[(0,0.18),(7.46,0.18),(8.65,0.46),(9.63,-0.39),(10.58,0.2),(12,0.2)])
  case .balloon:
   let string=CGMutablePath()
   string.move(to:p(0,5));string.addCurve(to:p(-2,11),control1:p(-4,7),control2:p(3,9))
   ink(prop,string,1.15)
   poly(prop,[p(-1.7,5.2),p(0,2.9),p(1.7,5.2)])
   let balloon=CGMutablePath()
   balloon.addEllipse(in:CGRect(x:-6.5,y:-10,width:13,height:14))
   balloon.addEllipse(in:CGRect(x:-4.3,y:-7.6,width:2.2,height:3.5))
   ink(prop,balloon).fillRule = .evenOdd
   play(prop,"position.y",[(0,4),(7.45,4),(8.72,-0.5),(9.31,0.4),(10.68,-5.2),(12,-5.2)])
   play(prop,"position.x",[(0,-2.4),(7.45,-2.4),(8.67,2.8),(9.77,-1.8),(10.7,1.2),(12,1.2)])
   play(prop,"transform.rotation.z",[(0,0.15),(8.43,0.15),(9.51,-0.16),(10.4,0.12),(12,0.12)])
  case .pinwheel:
   poly(scene,[p(0,4),p(0,10.8)],1.4)
   prop.position.y = -2
   ink(prop,oval(-1.6,-1.6,3.2,3.2))
   for i in 0..<4{
    let blade=poly(prop,[p(0,-1.1),p(-5.3,-7.5),p(2.4,-7.5),p(2.4,-4.2)])
    blade.setAffineTransform(CGAffineTransform(rotationAngle:CGFloat(i)*CGFloat.pi/2))
   }
   play(prop,"transform.rotation.z",[(0,0),(7.57,0),(9.21,5.08),(10.58,6.64),(12,6.64)])
   play(prop,"transform.scale",[(0,0.45),(7.46,0.45),(8.06,1),(10.19,1),(10.67,0.56),(12,0.56)])
  default:break
  }
  return true
 }
}
