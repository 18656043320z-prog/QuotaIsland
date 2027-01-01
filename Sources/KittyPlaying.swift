import AppKit
import QuartzCore

extension Peek {
 enum MusicMove:CaseIterable {case sway,skip,echo,twinkle,orbit}

 // Small silent choreography for the existing music glyph. There is no
 // extra audio input or playback polling.
 func musicMotion(_ style:MusicMove,_ note:CALayer,_ mid:CGFloat,_ d:CGFloat,_ shift:Double){
  guard shift>0 else{return}
  typealias Beat=(time:Double,x:CGFloat,y:CGFloat,angle:CGFloat)
  let beats:[Beat]
  switch style {
  case .sway:
   beats=[(7.86,-1.2,-0.6,-0.27),(8.37,0,-1.8,0),(8.87,1.2,-0.6,0.24),
          (9.41,-1,-1,-0.16),(9.98,0.6,-0.2,0.12)]
  case .skip:
   beats=[(7.67,0,1.5,0.09),(8.14,0,-3.8,-0.15),(8.55,0,1.1,0.08),
          (8.99,0,-2.5,0.13),(9.34,0,0.6,-0.04),(9.69,0,-1.6,0.05),(10.03,0,0.3,0)]
  case .orbit:
   beats=[(7.68,-2.5,1,-0.12),(8.12,-3.8,-1.1,-0.28),(8.65,-1.4,-3.4,-0.2),
          (9.1,2.3,-2.6,0.12),(9.57,3.7,0.5,0.27),(10.04,1.6,1.8,0.06)]
  case .echo:
   beats=[(7.83,-2.9,0.5,0.04),(8.24,-3.2,-1.8,-0.11),(8.72,-3,0.9,-0.03),
          (9.15,-3.2,-1.5,0.08),(9.72,-2.4,0.3,0.03),(10.09,-1,-0.4,0)]
   if let glyph=note.sublayers?.first as? CAShapeLayer {
    for start in [7.76,8.69] {
     let echo=CAShapeLayer()
     echo.path=glyph.path;echo.contentsScale=2;echo.fillColor=glyph.fillColor
     echo.position=CGPoint(x:12.3*d,y:0);echo.opacity=0
     echo.setAffineTransform(CGAffineTransform(scaleX:0.51,y:0.51))
     note.addSublayer(echo)
     track(echo,"opacity",[(0,0),(start,0),(start+0.31,0.88),(start+0.71,0.71),(start+1.02,0),(12,0)],shift)
     track(echo,"position.y",[(0,2),(start,2),(start+1.08,-6.5),(12,-6.5)],shift)
    }
   }
  case .twinkle:
   beats=[(7.74,0,0.4,0.05),(8.28,0,-1.6,-0.17),(8.86,0,0.3,0.03),
          (9.38,0,-1.7,0.14),(9.87,0,0.6,-0.04)]
   for i in 0...1 {
    let path=CGMutablePath()
    path.move(to:CGPoint(x:0,y:-3.6))
    for tip in [CGPoint(x:3.3,y:0),CGPoint(x:0,y:3.6),CGPoint(x:-3.3,y:0),CGPoint(x:0,y:-3.6)]{
     path.addQuadCurve(to:tip,control:.zero)
    }
    let star=CAShapeLayer();star.path=path;star.fillColor=NSColor.white.cgColor
    star.contentsScale=2;star.opacity=0
    star.position=CGPoint(x:(i==0 ? 11.4:-11.4)*d,y:i==0 ? 3:-3.5)
    note.addSublayer(star)
    let start:Double=i==0 ? 7.72:8.69
    track(star,"opacity",[(0,0),(start,0),(start+0.38,1),(start+0.77,0.85),(start+1.22,0),(12,0)],shift)
    track(star,"transform.scale",[(0,0.1),(start,0.1),(start+0.46,1.04),(start+0.87,0.61),(start+1.2,0.12),(12,0.12)],shift)
   }
  }
  let score:[Beat]=[(0,0,0,0),(7.21,0,0,0)]+beats+[(10.52,0,0,0),(12,0,0,0)]
  let base=note.position.x
  track(note,"position.x",score.map{($0.time,base+d*$0.x)},shift)
  track(note,"position.y",score.map{($0.time,mid+$0.y)},shift)
  track(note,"transform.rotation.z",score.map{($0.time,d*$0.angle)},shift)
 }

 // Timing matches each companion's performance on the opposite wing.
 func newHeadMotion(_ mood:Mood,_ head:CALayer,_ face:CALayer,_ mid:CGFloat,_ d:CGFloat,_ shift:Double)->Bool {
  typealias Pose=(time:Double,drop:CGFloat,tilt:CGFloat,look:CGFloat,pitch:CGFloat)
  let poses:[Pose]
  switch mood {
  case .yarn:
   // Follow the ball along the floor, then catch its little bounce.
   poses=[(1.53,0.7,0.09,1.65,0.5),(2.71,1.8,0.2,0.6,1.2),(3.13,-0.6,-0.08,1.25,-0.2),
          (3.57,1.5,0.16,1.3,0.9),(4.12,0.6,0.09,0.8,0.55)]
  case .plane:
   poses=[(1.5,1.1,0.13,1.6,0.9),(2.56,-1.4,-0.22,1.3,-1),
          (3.32,0.2,0.04,1.1,0.25),(4.05,-1.8,-0.28,1,-1.2)]
  case .sprout:
   poses=[(1.63,2,0.19,1.75,1.25),(2.48,-0.45,-0.04,1.6,-0.42),
          (3.2,-1.2,-0.18,1.1,-1),(3.77,-0.6,0.12,1.6,-0.6),(4.21,0,0.03,0.9,0)]
  case .rain:
   poses=[(1.58,-0.71,-0.12,1.25,-0.8),(2.29,1.1,0.14,1.4,1),
          (2.68,-0.92,-0.09,1.28,-0.8),(3.21,1.4,0.19,1.45,1.15),
          (3.55,-0.4,-0.1,1,-0.6),(3.93,0.8,0.1,1.1,0.7)]
  case .comet:
   poses=[(1.57,1.05,0.15,1.53,0.9),(2.67,0.22,0.03,1,0.22),
          (3.39,-0.32,-0.06,0.9,-0.17),(4.08,-2.44,-0.26,0.42,-1.19)]
  case .kite:
   poses=[(1.61,0.4,0.13,1.66,0.23),(2.48,-1.38,-0.25,0.52,-0.77),
          (3.54,0.63,0.23,1.73,0.51),(4.11,-0.85,-0.12,0.85,-0.46)]
  case .balloon:
   poses=[(1.51,1.11,0.1,1.62,0.88),(2.65,-0.68,-0.04,1.09,-0.35),
          (3.17,0.1,-0.01,1.56,0.01),(4.16,-1.97,-0.25,1.07,-1.27)]
  case .pinwheel:
   poses=[(1.5,-0.88,-0.19,1.27,-0.75),(1.98,-1.37,-0.1,1.94,-0.52),
          (2.48,0.18,0.07,1.83,0.58),(2.99,1.1,0.26,0.65,0.77),
          (3.49,-0.5,0.14,-0.22,-0.24),(4.06,-1.05,-0.11,0.86,-0.65)]
  default:return false
  }
  let score:[Pose]=[(0,0,0.12,0,0),(0.55,0,0,0,0),(1.05,0,0,0,0)]+poses+[
   (4.65,0,0,0,0),(4.85,0,0,0,0),(5.54,0,-0.23,1.8,0),
   (10,0,-0.23,1.8,0),(11.46,0,-0.23,0,0),(12,0,0.12,0,0)]
  track(head,"position.y",score.map{($0.time,mid+$0.drop)},shift)
  track(head,"transform.rotation.z",score.map{($0.time,d*$0.tilt)},shift)
  track(face,"transform.translation.x",score.map{($0.time,d*$0.look)},shift)
  track(face,"transform.translation.y",score.map{($0.time,$0.pitch)},shift)
  return true
 }
}
