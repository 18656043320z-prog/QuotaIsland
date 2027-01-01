import AppKit
import CoreServices

// AppKit owns the entries. File events and the explicit recent lookup are limited
// to the top level of the current macOS screenshot destination.
final class ScreenshotHistory {
    private let store: ShelfStore
    var received: (() -> Void)?
    private var stream: FSEventStreamRef?
    private var folder: URL?
    private var prefix = ""
    private var generation = 0
    private var started = Date()
    private var seen = Set<String>()
    private var pending = Set<URL>()
    private var scheduled = false
    private let queue = DispatchQueue(label:"local.community.QuotaIsland.screenshots", qos:.utility)
    private final class Relay {
        weak var owner: ScreenshotHistory?
        init(_ owner: ScreenshotHistory) { self.owner = owner }
    }
    init(store: ShelfStore) { self.store = store }
    deinit { stop() }

    private static func settings() -> (URL,String)? {
        let values = UserDefaults.standard.persistentDomain(forName:"com.apple.screencapture")
        let location = (values?["location"] as? String) ?? "~/Desktop"
        let name = (values?["name"] as? String) ?? ""
        let path = (location as NSString).expandingTildeInPath
        let url = path.hasPrefix("file://") ? URL(string:path) : (path.hasPrefix("/") ? URL(fileURLWithPath:path,isDirectory:true) : nil)
        guard let url=url, url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else { return nil }
        let folder = url.standardizedFileURL.resolvingSymlinksInPath()
        guard folder.path != "/", folder.path != FileManager.default.homeDirectoryForCurrentUser.path else {return nil}
        return (folder,name)
    }

    func start() {
        guard let (directory,name)=Self.settings() else { return }
        guard stream == nil || folder != directory || prefix != name else { return }
        stop()
        folder = directory; prefix = name; started = Date()
        let relay = Relay(self)
        var context = FSEventStreamContext(version:0, info:Unmanaged.passUnretained(relay).toOpaque(),
            retain:{ info in _ = Unmanaged<Relay>.fromOpaque(info!).retain(); return info },
            release:{ info in Unmanaged<Relay>.fromOpaque(info!).release() }, copyDescription:nil)
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagIgnoreSelf)
        let callback: FSEventStreamCallback = { source, opaque, count, paths, flags, _ in
            guard let opaque=opaque, let owner=Unmanaged<Relay>.fromOpaque(opaque).takeUnretainedValue().owner,
                  owner.stream == source else {return}
            let names = paths.assumingMemoryBound(to:UnsafePointer<CChar>.self)
            for i in 0..<count {
                let bits = Int(flags[i])
                guard bits & kFSEventStreamEventFlagItemIsFile != 0,
                      bits & (kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemXattrMod | kFSEventStreamEventFlagItemModified) != 0,
                      let path=String(validatingUTF8:names[i]) else {continue}
                owner.enqueue(URL(fileURLWithPath:path,isDirectory:false))
            }
        }
        let newStream = withExtendedLifetime(relay) {
            FSEventStreamCreate(nil,callback,&context,[directory.path] as CFArray,
                                FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.4,flags)
        }
        guard let stream=newStream else {return}
        FSEventStreamSetDispatchQueue(stream,DispatchQueue.main)
        if FSEventStreamStart(stream) { self.stream=stream }
        else { FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
    }
    func stop() {
        generation += 1
        if let stream=stream {
            FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream)
        }
        stream=nil; folder=nil; seen.removeAll(); pending.removeAll(); scheduled=false
    }

    private static let formats:Set<String> = ["png","jpg","jpeg","tif","tiff","heic","heif","gif","webp"]
    private static let screenName = try! NSRegularExpression(pattern:
        #"(?i)^(?:截屏|屏幕快照|截图|螢幕快照|螢幕截圖|截圖|screen ?shot|スクリーンショット)\s*\d{4}[-.年]\d{1,2}[-.月]\d{1,2}日?[\s_]+.{0,12}\d{1,2}[:.时時]\d{2}[:.分]\d{2}"#)
    private static func candidate(_ url:URL) -> Bool {
        !url.lastPathComponent.hasPrefix(".") && formats.contains(url.pathExtension.lowercased())
    }
    private static func matches(_ url:URL, prefix:String) -> Bool {
        for attribute in ["com.apple.metadata:kMDItemIsScreenCapture","com.apple.metadata:kMDItemScreenCaptureType"] {
            if url.withUnsafeFileSystemRepresentation({ path in
                guard let path=path else {return false}
                return getxattr(path,attribute,nil,0,0,XATTR_NOFOLLOW) >= 0
            }) { return true }
        }
        var name=url.lastPathComponent
        if !prefix.isEmpty && name.hasPrefix(prefix) { name="Screenshot "+String(name.dropFirst(prefix.count)) }
        return screenName.firstMatch(in:name, range:NSRange(name.startIndex...,in:name)) != nil
    }
    private static func select(_ urls:[URL], prefix:String, since:Date?, limit:Int) -> [URL] {
        var captures=[(Date,URL)]()
        for url in urls where candidate(url) {
            guard let v=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.creationDateKey,.contentModificationDateKey,.fileSizeKey]),
                  v.isRegularFile == true, v.isSymbolicLink != true, (v.fileSize ?? 0)>0,
                  let stamp=v.creationDate ?? v.contentModificationDate,
                  since == nil || stamp >= since!, matches(url,prefix:prefix) else {continue}
            captures.append((stamp,url))
        }
        return captures.sorted { a,b in
            a.0 == b.0 ? a.1.lastPathComponent < b.1.lastPathComponent : a.0 < b.0
        }.suffix(limit).map{$0.1}
    }
    private func enqueue(_ url:URL) {
        guard Self.candidate(url),url.deletingLastPathComponent().path == folder?.path,!seen.contains(url.path) else {return}
        pending.insert(url)
        guard !scheduled else {return}
        scheduled=true
        let token=generation
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5) { [weak self] in
            guard let self=self,self.generation==token else {return}
            let batch=Array(self.pending),name=self.prefix,cutoff=self.started
            self.pending.removeAll();self.scheduled=false
            self.queue.async { [weak self] in
                let shots=Self.select(batch,prefix:name,since:cutoff,limit:ShelfStore.limit)
                DispatchQueue.main.async { [weak self] in
                    guard let self=self,self.generation==token else {return}
                    _=self.insert(shots.filter{!self.seen.contains($0.path)})
                }
            }
        }
    }
    @discardableResult private func insert(_ urls:[URL])->Int {
        var count=0
        for url in urls where store.put(.file(url)) {
            store.entries.first?.detail="截图 · 点按复制图片"
            if seen.count>=128 {seen.removeAll()}
            seen.insert(url.path);count+=1
        }
        if count>0 {store.changed?();received?()}
        return count
    }
    func importRecent(_ done:@escaping(Int)->Void) {
        guard let (dir,name)=Self.settings() else {done(0);return}
        let token=generation
        queue.async { [weak self] in
            let items=(try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil,options:[.skipsHiddenFiles])) ?? []
            let shots=Self.select(items,prefix:name,since:nil,limit:3)
            DispatchQueue.main.async { [weak self] in
                guard let self=self,self.generation==token else {done(0);return}
                done(self.insert(shots))
            }
        }
    }
}
