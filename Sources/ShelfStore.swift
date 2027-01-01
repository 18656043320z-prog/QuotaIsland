import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ShelfContent:Equatable {
 case text(String)
 case picture(Data,NSPasteboard.PasteboardType)
 case file(URL)
 case pending(String,String,Bool)
 var cost:Int {
  switch self {case .text(let value):return value.utf8.count;case .picture(let data,_):return data.count;case .file,.pending:return 0}
 }
 var file:URL?{if case let .file(url)=self{return url};return nil}
 var fileIsImage:Bool{
  guard let url=file,let kind=UTType(filenameExtension:url.pathExtension) else{return false}
  return kind.conforms(to:.image)
 }
 var title:String{
  switch self {
  case .text(let value):return String(value.prefix(120)).split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
  case .file(let url):return url.lastPathComponent
  case .picture:return "剪贴图片"
  case .pending(_,let name,_):return name
  }
 }
 var symbol:String{
  switch self{
  case .file(let u):return fileIsImage ? "photo":u.hasDirectoryPath ? "folder":"doc"
  case .picture:return "photo"
  case .pending(_,_,let pic):return pic ? "photo":"doc"
  case .text(let v):return (v.hasPrefix("https://") || v.hasPrefix("http://")) ? "link":"text.alignleft"
  }
 }
 func writer(imageOnly:Bool=false)->NSPasteboardWriting?{
  switch self {
  case .file(let url):
   guard url.isFileURL,FileManager.default.fileExists(atPath:url.path) else{return nil}
   if imageOnly{
    guard fileIsImage,let f=try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),f.isRegularFile==true,
         let size=f.fileSize,size<=ShelfStore.maxBytes,let data=try? Data(contentsOf:url,options:.mappedIfSafe),
         let source=ShelfEntry.safeImage(data),CGImageSourceGetCount(source)>0 else{return nil}
    return NSImage(data:data)
   }
   return url as NSURL
  case .pending:return nil
  case .text(let v):return v as NSString
  case .picture(let data,_):return NSImage(data:data)
  }
 }
}

final class ShelfEntry {
 let id=UUID()
 let content:ShelfContent
 var detail:String
 var fromPhone=false
 var pendingKey:String?{if case let .pending(key,_,_)=content{return key};return nil}
 var thumb:NSImage?
 init(_ content:ShelfContent,thumb:NSImage?=nil,size:String?=nil){
  self.content=content;self.thumb=thumb
  switch content{
  case .pending(_,_,let image):detail=image ? "图片 · 点按下载并复制":"文件 · 点按下载并复制"
  case .text(let s):detail="文字 · \(s.count) 字"
  case .picture:detail="图片"+(size.map{" · "+$0} ?? "")
  case .file(let u):
   if u.hasDirectoryPath {detail="文件夹"}
   else{detail=content.fileIsImage ? "图片文件":u.pathExtension.isEmpty ? "文件":String(u.pathExtension.uppercased().prefix(9))+" 文件"}
  }
 }
 static func safeImage(_ data:Data)->CGImageSource?{
  guard data.count<=ShelfStore.maxBytes,
        let source=CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
        let dims=dimensions(source),dims.0>0,dims.1>0,dims.0<=32000,dims.1<=32000,dims.0*dims.1<=18000000 else{return nil}
  return source
 }
 static func dimensions(_ source:CGImageSource)->(Int,Int)?{
  guard let p=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],let w=p[kCGImagePropertyPixelWidth] as? Int,let h=p[kCGImagePropertyPixelHeight] as? Int else{return nil}
  return (w,h)
 }
 static func thumbnail(_ source:CGImageSource)->NSImage?{
  let opts=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:64,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true] as CFDictionary
  guard let bitmap=CGImageSourceCreateThumbnailAtIndex(source,0,opts) else{return nil}
  return NSImage(cgImage:bitmap,size:NSSize(width:bitmap.width,height:bitmap.height))
 }
}

final class ShelfStore {
 private static let thumbnails=DispatchQueue(label:"local.community.QuotaIsland.thumbnails",qos:.utility,autoreleaseFrequency:.workItem)
 static let maxBytes=24*1024*1024,limit=12
 static let imageTypes:[NSPasteboard.PasteboardType]=[.png,.init("public.jpeg"),.init("public.heic"),.tiff]
 static let readTypes:[NSPasteboard.PasteboardType]=[.fileURL]+imageTypes+[.string,.URL]
 private(set) var entries=[ShelfEntry]()
 var changed:(()->Void)?
 var cost:Int{entries.reduce(0){$0+$1.content.cost}}
 @discardableResult func put(_ c:ShelfContent)->Bool{
  guard c.cost<=Self.maxBytes else{return false}
  if case .text(let s)=c,s.utf8.count>1024*1024 || s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return false}
  if case .file(let u)=c,!u.isFileURL{return false}
  if let existing=entries.firstIndex(where:{$0.content==c}){
   let item=entries.remove(at:existing);entries.insert(item,at:0);changed?();return true
  }
  let item:ShelfEntry
  if case .picture(let data,_)=c{
   guard let source=ShelfEntry.safeImage(data),let dims=ShelfEntry.dimensions(source),let icon=ShelfEntry.thumbnail(source) else{return false}
   item=ShelfEntry(c,thumb:icon,size:"\(dims.0) × \(dims.1)")
  }else{item=ShelfEntry(c)}
  while !entries.isEmpty && (entries.count>=Self.limit || cost+c.cost>Self.maxBytes){entries.removeLast()}
  entries.insert(item,at:0);changed?()
  if let url=c.file,c.fileIsImage {
   Self.thumbnails.async{[weak self,weak item] in
    guard item != nil,let values=try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isUbiquitousItemKey]),
          values.isRegularFile==true,values.isUbiquitousItem != true,(values.fileSize ?? Int.max)<=Self.maxBytes,
          let data=try? Data(contentsOf:url,options:.mappedIfSafe),let source=ShelfEntry.safeImage(data),let thumb=ShelfEntry.thumbnail(source) else{return}
    DispatchQueue.main.async{[weak item,weak self] in guard let item=item else{return};item.thumb=thumb;self?.changed?()}
   }
  }
  return true
 }
 func erase(_ item:ShelfEntry){entries.removeAll{$0 === item};changed?()}
 func clear(){entries.removeAll();changed?()}
 func containsPrivateData(_ pb:NSPasteboard)->Bool{
  let types=Set((pb.types ?? []).map{$0.rawValue})
  return !types.isDisjoint(with:["org.nspasteboard.ConcealedType","org.nspasteboard.TransientType","de.petermaurer.TransientPasteboardType","com.agilebits.onepassword","com.typeit4me.clipping"])
 }
 func files(_ pb:NSPasteboard)->[URL]{
  guard pb.availableType(from:[.fileURL]) != nil else{return []}
  return (pb.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []).filter{$0.isFileURL}
 }
 func receive(_ pb:NSPasteboard)->(Int,String){
  guard !containsPrivateData(pb) else{return (0,"已跳过隐私内容")}
  let urls=files(pb)
  if !urls.isEmpty{
   var accepted=0
   for u in urls.prefix(Self.limit).reversed(){if put(.file(u)){accepted+=1}}
   return (accepted,urls.count>Self.limit ? "已收前 12 项":"已暂存 \(accepted) 项")
  }
  if let kind=pb.availableType(from:Self.imageTypes),let data=pb.data(forType:kind){
   guard put(.picture(data,kind)) else{return (0,"请改拖图片文件")}
   return (1,"图片已暂存")
  }
  if let value=pb.string(forType:.string) ?? pb.string(forType:.URL),!value.isEmpty {
   return put(.text(value)) ? (1,"文字已暂存"):(0,"文字为空或过长")
  }
  return (0,"暂无可粘贴内容")
 }
 @discardableResult func copy(_ item:ShelfEntry,to pb:NSPasteboard,imageOnly:Bool=false)->Bool{
  guard let value=item.content.writer(imageOnly:imageOnly) else{return false}
  pb.clearContents()
  return pb.writeObjects([value])
 }
}
