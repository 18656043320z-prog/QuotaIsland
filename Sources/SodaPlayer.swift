import AppKit
import ApplicationServices
import ImageIO

// All AX work goes through the player's serial queue. Only visit the music
// app's player controls, never other apps or any AX text inputs.
final class SodaPlayer {
 static let shared=SodaPlayer()
 static let id="com.soda.music"
 private var root:AXUIElement?
 private var pid:pid_t = -1
 private var changed=false
 private var main:AXUIElement?
 private var lastURL:URL?
 private var art:Data?
 private var lastAttempt=Date.distantPast
 private var task:URLSessionDataTask?
 private let lock=NSLock()
 private lazy var session:URLSession={
  let config=URLSessionConfiguration.ephemeral
  config.httpShouldSetCookies=false;config.httpCookieStorage=nil;config.urlCache=nil
  config.urlCredentialStorage=nil;config.timeoutIntervalForRequest=7;config.timeoutIntervalForResource=12
  return URLSession(configuration:config)
 }()
 private func attr(_ e:AXUIElement,_ name:String)->Any?{
  var v:CFTypeRef?
  if AXUIElementCopyAttributeValue(e,name as CFString,&v) == .success{return v}
  return nil
 }
 private func children(_ e:AXUIElement)->[AXUIElement]{attr(e,"AXChildren") as? [AXUIElement] ?? []}
 private func classes(_ e:AXUIElement)->[String]{attr(e,"AXDOMClassList") as? [String] ?? []}
 private func has(_ e:AXUIElement,_ s:String)->Bool{classes(e).contains(s)}
 private func find(_ start:AXUIElement,_ name:String,depth:Int,limit:Int=80)->AXUIElement?{
  var n=0
  func step(_ e:AXUIElement,_ d:Int)->AXUIElement?{
   if n>=limit || d<0{return nil};n+=1
   let labels=classes(e)
   if labels.contains(name){return e}
   guard d>0,labels.allSatisfy({!["sidebar","recommendations","chat","search","lyrics-view","playlist","feed-list"].contains($0)}) else{return nil}
   for c in children(e).prefix(24) {if let hit=step(c,d-1){return hit};if n>=limit{break}}
   return nil
  }
  return step(start,depth)
 }
 private func text(_ e:AXUIElement,depth:Int=3)->String?{
  if attr(e,"AXRole") as? String=="AXStaticText",let v=attr(e,"AXValue") as? String,!v.isEmpty{return String(v.prefix(180))}
  if depth>0{for c in children(e).prefix(6){if let result=text(c,depth:depth-1){return result}}}
  return nil
 }
 static func seconds(_ s:String)->Double?{
  let parts=s.trimmingCharacters(in:.whitespacesAndNewlines).split(separator:":")
  let n=parts.compactMap{Double($0)}
  guard n.count==parts.count,(2...3).contains(n.count),n.allSatisfy({$0.isFinite && $0>=0}),n.dropFirst().allSatisfy({$0<60}) else{return nil}
  return n.reduce(0){60*$0+$1}
 }
 func reset(){
  if let root=root,changed{_=AXUIElementSetAttributeValue(root,"AXManualAccessibility" as CFString,kCFBooleanFalse)}
  main=nil;self.root=nil;changed=false;pid = -1
  lock.lock();task?.cancel();task=nil;lastURL=nil;art=nil;lock.unlock()
 }
 private func nodes()->(AXUIElement,AXUIElement)?{
  guard AXIsProcessTrusted(),let player=NSRunningApplication.runningApplications(withBundleIdentifier:Self.id).first(where:{!$0.isTerminated}) else{return nil}
  if player.processIdentifier != pid {
   reset();pid=player.processIdentifier
   let e=AXUIElementCreateApplication(pid);root=e;AXUIElementSetMessagingTimeout(e,0.2)
   if (attr(e,"AXManualAccessibility") as? Bool)==false{
    changed=AXUIElementSetAttributeValue(e,"AXManualAccessibility" as CFString,kCFBooleanTrue) == .success
   }
  }
  guard let e=root else{return nil}
  if let main=main,let bottom=children(main).first(where:{has($0,"bottom-player")}){return (main,bottom)}
  main=nil
  guard let windows=attr(e,"AXWindows") as? [AXUIElement] else{return nil}
  for w in windows.prefix(3){
   if let container=find(w,"main",depth:12,limit:45),let bottom=children(container).first(where:{has($0,"bottom-player")}){
    main=container;return (container,bottom)
   }
  }
  return nil
 }
 private func artwork(_ url:URL?)->Data?{
  guard let url=url, url.scheme=="https",let h=url.host?.lowercased(),url.user==nil,url.password==nil,url.port==nil,
        ["douyinpic.com","byteimg.com","douyinpic.com.cn","bytecdn.cn"].contains(where:{h.hasSuffix("."+$0)}) else{return nil}
  lock.lock();defer{lock.unlock()}
  if lastURL == url && (art != nil || task != nil || Date().timeIntervalSince(lastAttempt)<30){return art}
  lastAttempt=Date();lastURL=url;task?.cancel();art=nil
  task=session.dataTask(with:url){[weak self] data,response,_ in
   guard let self=self else{return}
   defer{self.lock.lock();if self.lastURL==url{self.task=nil};self.lock.unlock()}
   guard let data=data,data.count<5*1024*1024,(response as? HTTPURLResponse)?.statusCode==200,
    response?.mimeType?.hasPrefix("image/")==true,
    let source=CGImageSourceCreateWithData(data as CFData,nil),
    let bitmap=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:196,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else{return}
   let small=NSBitmapImageRep(cgImage:bitmap).representation(using:.png,properties:[:])
   self.lock.lock();if self.lastURL==url{self.art=small};self.lock.unlock()
  }
  task?.resume()
  return nil
 }
 func buttons(_ bottom:AXUIElement)->[AXUIElement]{
  guard let middle=children(bottom).first(where:{let c=classes($0);return c.contains("controls") && c.contains("center")}) else{return []}
  let keys=children(middle).filter{has($0,"button")}
  return keys.count==3 && has(keys[1],"large") ? keys:[]
 }
 func press(_ action:MusicAction)->Bool{
  let i:Int
  switch action{case .previous:i=0;case .toggle:i=1;case .next:i=2;case .seek:return false}
  guard let (_,bottom)=nodes() else{return false}
  let keys=buttons(bottom)
  guard keys.count==3 else{return false}
  let error=AXUIElementPerformAction(keys[i],kAXPressAction as CFString)
  return error == .success || error == .cannotComplete
 }
 func read(_ base:Song)->Song{
  guard let (container,bottom)=nodes() else{return base}
  let childrenOfBottom=children(bottom)
  var song=base
  let controls=buttons(bottom)
  if controls.count==3 {
   for key in ["AXDescription","AXTitle","AXHelp"]{
    if let label=attr(controls[1],key) as? String,
       ["播放","继续播放","play","resume"].contains(label.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()){
     return base.frozen(at:Date())
    }
   }
  }
  if let indicator=find(bottom,"indicator",depth:4,limit:100),let value=text(indicator){
   let parts=value.components(separatedBy:"/")
   if parts.count==2,let a=Self.seconds(parts[0]),let b=Self.seconds(parts[1]),b>0,a<=b{
    song.elapsed=a;song.duration=b;song.sampled=Date()
   }
  }
  if song.duration==nil,let slider=find(bottom,"slider-track",depth:2,limit:20),
     let fill=children(slider).first(where:{has($0,"slider-fill")}){
   func span(_ e:AXUIElement)->Double{
    var size=CGSize.zero
    if let v=attr(e,"AXSize"){_=AXValueGetValue(v as! AXValue,.cgSize,&size)}
    return size.width
   }
   let w=span(slider)
   if w>1{song.fraction=max(0,min(1,span(fill)/w))}
  }
  var details:AXUIElement?=childrenOfBottom.first(where:{has($0,"track")}) ?? bottom
  if has(bottom,"is-player"),let page=children(container).first(where:{has($0,"page") && has($0,"is-player")}),
     let box=find(page,"player-box",depth:4,limit:20){details=box}
  guard let source=details else{return song}
  let mainInfo=children(source).first(where:{has($0,"info")}) ?? source
  if let title=find(mainInfo,"marquee",depth:5,limit:54).flatMap({text($0)}),!title.isEmpty{
   let artist=find(mainInfo,"artist-link",depth:6,limit:65).flatMap{attr($0,"AXDescription") as? String ?? text($0)}
   if song.title != title {song.artwork=nil;song.lyric=nil}
   song.title=title;song.artist=artist ?? ""
  }
  if let cover=find(mainInfo,"real-image",depth:5,limit:60),has(cover,"visible"),let url=attr(cover,"AXURL") as? URL{
   song.artwork=artwork(url) ?? song.artwork
  }
  song.lyric=nil
  if let lyrics=find(source,"lyrics-container",depth:3,limit:45),
   let view=children(lyrics).first(where:{has($0,"lyrics-view")}),
   let scroll=children(view).first(where:{has($0,"scroller")}){
    for c in children(scroll).prefix(320){
     let list=classes(c)
     if list.contains("paragraph") && list.contains("active"){
      song.lyric=text(c);break
     }
    }
  }
  return song
 }
}
