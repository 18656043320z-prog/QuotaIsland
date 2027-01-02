import AppKit
import ImageIO

// Used only by the serial playback queue. Discard all non-Soda frames.
final class SodaFeed {
 static let shared=SodaFeed()
 private let binary:URL
 private var process:Process?
 private var input:FileHandle?
 private var pending=Data()
 private var failedUntil=Date.distantPast
 private var started=Date.distantPast
 private var needsPictureSince:Date?
 private var retried=false
 private var track:Song?
 private var queue:DispatchQueue?
 private var changed:(()->Void)?
 private var identity:String?
 private var artworkID:Int?
 private var priorArtworkID:Int?
 private var switchedAt=Date.distantPast
 private var suppressed=false
 private var waitingForFirst=false
 private var hasForeignSource=false
 init(binary:URL?=nil){
  self.binary=binary ?? Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/MediaControl/bin/media-control")
 }
 func configure(on queue:DispatchQueue,changed:@escaping ()->Void){
  self.queue=queue;self.changed=changed
 }
 private struct Update:Decodable{
  struct Fields:Decodable{
   let bundleIdentifier:String?
   let title,artist,contentItemIdentifier:String?
   let playing:Bool?
   let durationMicros,elapsedTimeMicros,timestampEpochMicros,playbackRate:Double?
   let artworkData:Data?
  }
  let payload:Fields?
 }
 private static func thumbnail(_ bytes:Data)->Data?{
  guard !bytes.isEmpty,bytes.count<=5*1024*1024,
   let src=CGImageSourceCreateWithData(bytes as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
   let image=CGImageSourceCreateThumbnailAtIndex(src,0,[
     kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:96,
     kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
  else{return nil}
  return NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])
 }
 private func parse(_ data:Data){
  guard let frame=try? JSONDecoder().decode(Update.self,from:data) else{return}
  waitingForFirst=false
  guard let p=frame.payload,p.bundleIdentifier?.lowercased()==SodaPlayer.id else{
   hasForeignSource=true;track=nil;identity=nil;needsPictureSince=nil;changed?();return
  }
  hasForeignSource=false
  guard let name=p.title,!name.isEmpty else{return}
  let title=String(name.prefix(180)),artist=String((p.artist ?? "").prefix(180))
  let same=track?.title==title && track?.artist==artist && identity==p.contentItemIdentifier
  let now=Date()
  let speed=p.playbackRate ?? 1
  let live=p.playing ?? (speed>0)
  let stamp=p.timestampEpochMicros.map{Date(timeIntervalSince1970:$0/1e6)} ?? now
  let songChanged=track?.title != title || track?.artist != artist
  if songChanged{
   switchedAt=now;priorArtworkID=artworkID;artworkID=nil
  }
  // Some players publish the new title together with the previous JPEG.
  // Hold that image briefly. A later re-read permits a shared album cover.
  var cover:Data? = same ? track?.artwork:nil
  if let bytes=p.artworkData,!bytes.isEmpty {
   let id=bytes.hashValue
   if id==artworkID && !songChanged {cover=track?.artwork}
   else if id != priorArtworkID || now.timeIntervalSince(switchedAt)>1.5 {
    if let thumbnail=Self.thumbnail(bytes){cover=thumbnail;artworkID=id}
   }
  }
  var item=Song(title:title,artist:artist,source:"汽水音乐",playing:live,artwork:cover,
                duration:p.durationMicros.flatMap{$0>0 ? $0/1e6:nil},
                elapsed:p.elapsedTimeMicros.map{max(0,$0/1e6)},sampled:stamp,
                speed:speed>0 && speed<16 ? speed:1)
  item.elapsed=item.position(at:now)
  item.sampled=now
  if !same{retried=false}
  if cover != nil{needsPictureSince=nil}
  else if !same || needsPictureSince==nil{needsPictureSince=now}
  identity=p.contentItemIdentifier;track=item
  if !live {suppressed=true;detach()}
  changed?()
 }
 private func append(_ data:Data,from sender:Process){
  guard process===sender else{return}
  guard !data.isEmpty,pending.count+data.count<=8*1024*1024 else{
   detach();track=nil;failedUntil=Date().addingTimeInterval(6);return
  }
  pending.append(data)
  while let i=pending.firstIndex(of:10){
   let frame=Data(pending[..<i])
   pending=Data(pending[pending.index(after:i)...])
   autoreleasepool{parse(frame)}
   if process !== sender {break}
  }
 }
 private func detach(){
  input?.readabilityHandler=nil;input=nil
  if let p=process,p.isRunning{p.terminate()}
  process=nil;pending=Data();waitingForFirst=false
 }
 func stop(){
  detach();track=nil;identity=nil;retried=false;needsPictureSince=nil
  suppressed=false;hasForeignSource=false;artworkID=nil;priorArtworkID=nil;switchedAt = .distantPast
 }
 private func start(){
  guard let queue,FileManager.default.isExecutableFile(atPath:binary.path) else{return}
  let child=Process(),pipe=Pipe()
  child.executableURL=binary
  child.arguments=["stream","--no-diff","--micros","--debounce=160"]
  child.standardOutput=pipe;child.standardError=FileHandle.nullDevice;child.standardInput=FileHandle.nullDevice
  child.environment=["PATH":"/usr/bin:/bin:/usr/sbin:/sbin","HOME":NSHomeDirectory(),"LANG":"en_US.UTF-8"]
  do{try child.run()}catch{failedUntil=Date().addingTimeInterval(45);return}
  process=child;started=Date();waitingForFirst=true
  let f=pipe.fileHandleForReading
  input=f
  f.readabilityHandler={ [weak self,weak child] handle in
   let bytes=handle.availableData
   if bytes.isEmpty{handle.readabilityHandler=nil}
   queue.async{[weak self,weak child] in
    guard let child else{return}
    self?.append(bytes,from:child)
   }
  }
 }
 func current()->Song?{
  let now=Date()
  if suppressed {
   if now.timeIntervalSince(track?.sampled ?? .distantPast)<2{return track}
   stop()
  }
  if now<failedUntil{return nil}
  if process != nil && waitingForFirst && now.timeIntervalSince(started)>5{
   stop();failedUntil=now.addingTimeInterval(15);return nil
  }
  if let since=needsPictureSince,!retried,now.timeIntervalSince(since)>2.2{
   retried=true;detach()
  }
  if process==nil{start()}
  if hasForeignSource{return nil}
  if waitingForFirst && track==nil{return Song(title:"",artist:"",source:"汽水音乐",playing:true)}
  return track
 }
 func control(_ action:MusicAction)->Bool{
  guard process != nil,track?.playing==true,!hasForeignSource else{return false}
  let cmd:String
  switch action{case .next:cmd="next-track";case .previous:cmd="previous-track";case .toggle:cmd="toggle-play-pause";case .seek:return false}
  let p=Process();p.executableURL=binary;p.arguments=[cmd];p.environment=process?.environment
  p.standardInput=FileHandle.nullDevice;p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
  do{try p.run();return true}catch{return false}
 }
}
