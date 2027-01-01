import AppKit
import Vision
// Nothing reads the clipboard until the user invokes the import command.
enum UsagePaste {
 static func parse(_ raw:String)->[(Int,Bool)] {
  let string=raw.replacingOccurrences(of:"％",with:"%").lowercased() as NSString
  let re=try! NSRegularExpression(pattern:#"(?<![0-9.])([0-9]{1,3}(?:\.[0-9]+)?)\s*%"#)
  let matches=re.matches(in:string as String,range:NSRange(location:0,length:string.length))
  guard matches.count<=6 else{return []}
  var rows:[(Int,Bool)]=[]
  for (i,r) in matches.enumerated(){
   guard let n=Double(string.substring(with:r.range(at:1))),n<=100 else{continue}
   let l=max(i>0 ? NSMaxRange(matches[i-1].range):0,r.range.location-10)
   let h=min(i+1<matches.count ? matches[i+1].range.location:string.length,NSMaxRange(r.range)+12)
   let words=string.substring(with:NSRange(location:l,length:h-l))
   let used=["已用","使用了","已使用","used","spent","consumed"].contains{words.contains($0)}
   let left=["剩余","剩下","可用","remaining","left","available"].contains{words.contains($0)}
   rows.append((Int(n.rounded()),used && !left))
  }
  return rows
 }
 static func read(_ reply:@escaping ([(Int,Bool)])->Void) {
  let pb=NSPasteboard.general
  if let str=pb.string(forType:.string),str.count<2048,str.contains("%") || str.contains("％"){
   reply(parse(str));return
  }
  guard let data=pb.data(forType:.png) ?? pb.data(forType:.tiff),data.count<60_000_000 else{reply([]);return}
  DispatchQueue.global(qos:.userInitiated).async{
   let request=VNRecognizeTextRequest()
   request.recognitionLanguages=["zh-Hans","en-US"];request.recognitionLevel = .accurate
   let handler=VNImageRequestHandler(data:data,options:[:])
   try? handler.perform([request])
   let lines=request.results?.compactMap{$0.topCandidates(1).first?.string} ?? []
   let values=parse(lines.joined(separator:" "))
   DispatchQueue.main.async{reply(values)}
  }
 }
}
