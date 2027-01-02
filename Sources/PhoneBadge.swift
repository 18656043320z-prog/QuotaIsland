import AppKit
import CoreImage

// Render once per link, keeping the four-module quiet zone inside a single tile.
enum BadgeStyle:String,CaseIterable{
 case rounded="圆角方格"
 case dots="圆点"
 case bars="短胶囊"
 static var current:BadgeStyle{BadgeStyle(rawValue:UserDefaults.standard.string(forKey:"phoneBadgeStyle") ?? "") ?? .rounded}
}
enum PhoneBadge {
 static let padding=4
 static func make(_ link:String, scale:CGFloat,style:BadgeStyle = .current) -> NSImage? {
  guard let generator=CIFilter(name:"CIQRCodeGenerator") else{return nil}
  generator.setValue(Data(link.utf8),forKey:"inputMessage")
  generator.setValue("M",forKey:"inputCorrectionLevel")
  guard let output=generator.outputImage else{return nil}
  let context=CIContext(options:[.useSoftwareRenderer:true,.cacheIntermediates:false])
  guard let bitmap=context.createCGImage(output,from:output.extent) else{return nil}
  let width=bitmap.width
  guard width==bitmap.height,width>=21,
   let gray=CGContext(data:nil,width:width,height:width,bitsPerComponent:8,bytesPerRow:width,
                      space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue),
   let plane=gray.data?.assumingMemoryBound(to:UInt8.self) else{return nil}
  gray.setFillColor(gray:1,alpha:1);gray.fill(CGRect(x:0,y:0,width:width,height:width))
  gray.draw(bitmap,in:CGRect(x:0,y:0,width:width,height:width))
  var edge=0
  while edge<width && plane[edge*width+edge]>127 {edge+=1}
  let n=width-2*edge
  guard n>=21,(n-21)%4==0 else{return nil}
  func dark(_ x:Int,_ y:Int)->Bool{
   x>=0 && y>=0 && x<n && y<n && plane[(y+edge)*width+x+edge]<128
  }
  let count=n+2*padding
  let factor=max(1,scale)
  let unit=max(1,Int(150*factor)/count)
  let side=unit*count
  guard let g=CGContext(data:nil,width:side,height:side,bitsPerComponent:8,bytesPerRow:0,
                        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
  let pitch=CGFloat(unit),span=CGFloat(count)
  g.translateBy(x:0,y:CGFloat(side));g.scaleBy(x:pitch,y:-pitch)
  func color(_ r:CGFloat,_ green:CGFloat,_ b:CGFloat,_ a:CGFloat=1)->CGColor{
   CGColor(srgbRed:r,green:green,blue:b,alpha:a)
  }
  let ink=color(0.038,0.087,0.130)
  let paper=color(0.81,0.87,0.92)
  func rounded(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ radius:CGFloat,_ fill:CGColor){
   g.setFillColor(fill)
   g.addPath(CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:radius,cornerHeight:radius,transform:nil));g.fillPath()
  }
  // A soft edge blends the outer padding into the widget without a second frame.
  rounded(0,0,span,span,4.7,color(0.75,0.82,0.89,0.84))
  g.setBlendMode(.copy)
  for k in 1...12{
   let t=CGFloat(k)/12
   let d=t*1.4
   rounded(d,d,span-2*d,span-2*d,4.7-d,color(0.75+0.06*t,0.82+0.05*t,0.89+0.03*t,0.84+0.16*t))
  }
  g.setBlendMode(.normal)
  g.translateBy(x:CGFloat(padding),y:CGFloat(padding))
  let locators=[(0,0),(n-7,0),(0,n-7)]
  for (x,y) in locators{
   let i=CGFloat(x),j=CGFloat(y)
   rounded(i,j,7,7,1.7,ink)
   rounded(i+1,j+1,5,5,0.95,paper)
   rounded(i+2,j+2,3,3,style == .dots ? 1.5:0.78,ink)
  }
  for y in 0..<n{for x in 0..<n where dark(x,y){
   if locators.contains(where:{x >= $0.0 && x < $0.0+7 && y >= $0.1 && y < $0.1+7}){continue}
   let i=CGFloat(x),j=CGFloat(y)
   if style == .dots {
    rounded(i+0.025,j+0.025,0.95,0.95,0.475,ink)
    continue
   }
   if style == .bars {
    if dark(x,y-1){continue}
    var height=1
    while dark(x,y+height){height+=1}
    rounded(i+0.058,j+0.03,0.884,CGFloat(height)-0.06,0.442,ink)
    continue
   }
   rounded(i,j,1,1,0.26,ink)
   if dark(x+1,y){g.fill(CGRect(x:i+0.5,y:j,width:1,height:1))}
   if dark(x,y+1){g.fill(CGRect(x:i,y:j+0.5,width:1,height:1))}
  }}
  guard let tile=g.makeImage() else{return nil}
  let points=CGFloat(side)/factor
  return NSImage(cgImage:tile,size:NSSize(width:points,height:points))
 }
 static func draw(_ image:NSImage,in bounds:CGRect,scale:CGFloat){
  let x=round((bounds.midX-image.size.width/2)*scale)/scale
  let y=round((bounds.midY-image.size.height/2)*scale)/scale
  NSGraphicsContext.saveGraphicsState();defer{NSGraphicsContext.restoreGraphicsState()}
  NSGraphicsContext.current?.imageInterpolation = .none
  image.draw(in:CGRect(origin:CGPoint(x:x,y:y),size:image.size),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
 }
}
