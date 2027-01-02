import AppKit
import CoreAudio

/// Empty title means an active audio stream was observed, without public track tags.
struct Song: Equatable {
    var title: String
    var artist: String
    let source: String
    var playing: Bool
    var artwork: Data? = nil
    var duration: Double? = nil
    var elapsed: Double? = nil
    var sampled: Date = Date()
    var lyric: String? = nil
    var canSeek: Bool = false
    var speed: Double = 1
    var fraction:Double? = nil
    var coverURL:URL? = nil

    func position(at date: Date) -> Double? {
        guard let elapsed, elapsed.isFinite, elapsed >= 0 else { return nil }
        let delta = playing ? max(0,date.timeIntervalSince(sampled)) * max(0,speed) : 0
        let value = elapsed + delta
        if let duration, duration.isFinite, duration > 0 { return min(duration,value) }
        return value
    }

    func frozen(at date: Date) -> Song {
        var copy = self
        copy.elapsed = position(at:date)
        copy.sampled = date
        copy.playing = false
        return copy
    }
}

enum MusicAction { case previous, toggle, next, seek(Double) }

private enum PlaybackSource {
    // Only known playback applications. Do not surface meetings, system sounds, or other processes.
    static let players = [
        ("com.soda.music", "汽水音乐"), ("com.apple.music", "Apple Music"),
        ("com.spotify.client", "Spotify"), ("com.netease.163music", "网易云音乐"),
        ("com.tencent.qqmusic", "QQ音乐"), ("com.apple.podcasts", "播客"),
        ("com.apple.quicktimeplayerx", "QuickTime Player"), ("org.videolan.vlc", "VLC"),
        ("com.colliderli.iina", "IINA"), ("com.apple.tv", "Apple TV"),
        ("com.google.chrome", "Chrome"), ("com.apple.safari", "Safari"),
        ("com.apple.webkit.webcontent", "网页媒体"), ("com.apple.webkit.gpu", "网页媒体"),
        ("org.mozilla.firefox", "Firefox"), ("com.microsoft.edgemac","Microsoft Edge"),
        ("com.brave.browser", "Brave"), ("company.thebrowser.browser", "Arc")
    ]

    static func name(for identifier: String) -> String? {
        let key = identifier.lowercased()
        return players.first { key == $0.0 || key.hasPrefix($0.0 + ".") || key.hasPrefix($0.0 + " ") }?.1
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    // Inspect only the active-output flag and app identifier. No taps or audio recording.
    static func active() -> [String] {
        guard #available(macOS 14.2, *) else { return [] }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var selector = address(kAudioHardwarePropertyProcessObjectList)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &selector, 0, nil, &bytes) == noErr,
              bytes > 0, bytes < 1048576 else { return [] }
        let stride = MemoryLayout<AudioObjectID>.stride
        var ids = [AudioObjectID](repeating: 0, count: Int(bytes)/stride)
        guard AudioObjectGetPropertyData(system, &selector, 0, nil, &bytes, &ids) == noErr else {return []}
        var found = Set<String>()
        for object in ids.prefix(Int(bytes)/stride) {
            var flag: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
            var prop = address(kAudioProcessPropertyIsRunningOutput)
            guard AudioObjectGetPropertyData(object, &prop, 0, nil, &size, &flag) == noErr, flag != 0 else {continue}
            var value: Unmanaged<CFString>?
            prop = address(kAudioProcessPropertyBundleID)
            var n = UInt32(MemoryLayout.size(ofValue: value))
            guard AudioObjectGetPropertyData(object, &prop, 0, nil, &n, &value) == noErr,
                  let key = value?.takeRetainedValue() as String?, let source = name(for:key) else {continue}
            found.insert(source)
        }
        return players.compactMap { found.remove($0.1) }
    }
}

private enum MusicField {
    static func text(_ raw: Any?) -> String {
        guard let s=raw as? String else{return ""}
        return String(s.prefix(180)).components(separatedBy:.newlines).joined(separator:" ").trimmingCharacters(in:.whitespaces)
    }
    static func seconds(_ raw:Any?) -> Double? {
        guard let n=(raw as? NSNumber)?.doubleValue, n.isFinite, n>=0 else {return nil}
        return n
    }
    static func image(_ raw:Any?) -> Data? {
        guard let data=raw as? Data, !data.isEmpty, data.count <= 5*1024*1024 else{return nil}
        return data
    }
}

/// Retain recent player notifications only. Paused tracks do not keep the island open.
private final class PlaybackTags: @unchecked Sendable {
    static let current = PlaybackTags()
    private var tokens: [NSObjectProtocol] = []
    private let lock = NSLock()
    private var notifications: [String:Song] = [:]
    private var enabled=true
    func setEnabled(_ value:Bool){
        lock.lock();defer{lock.unlock()}
        enabled=value
        if !enabled{notifications.removeAll()}
    }
    private init() {
        DispatchQueue.main.async { [weak self] in self?.listen() }
    }

    private func listen() {
        let bus = DistributedNotificationCenter.default()
        for (name, source) in [("com.apple.Music.playerInfo", "Apple Music"),
                               ("com.apple.iTunes.playerInfo", "Apple Music"),
                               ("com.spotify.client.PlaybackStateChanged", "Spotify"),
                               ("com.soda.music.playerInfo","汽水音乐"),
                               ("com.soda.music.PlaybackStateChanged","汽水音乐"),
                               ("com.netease.163music.playerInfo","网易云音乐"),
                               ("com.tencent.qqmusic.playerInfo","QQ音乐")] {
            tokens.append(bus.addObserver(forName: Notification.Name(name), object:nil, queue:.main) {
                [weak self] n in
                guard let self, let info = n.userInfo else {return}
                let title=MusicField.text(info["Name"] ?? info["Title"])
                let state=MusicField.text(info["Player State"]).lowercased()
                self.lock.lock(); defer {self.lock.unlock()}
                guard self.enabled else{return}
                if state=="stopped" {
                    self.notifications.removeValue(forKey:source)
                    return
                }
                guard ["playing","paused"].contains(state) else{return}
                guard !title.isEmpty else {
                    if state=="paused",let previous=self.notifications[source] {
                        self.notifications[source]=previous.frozen(at:Date())
                    }
                    return
                }
                let milliseconds=MusicField.seconds(info["Total Time"] ?? info["Duration"])
                let duration=milliseconds.flatMap{$0 > 0 ? $0/1000:nil}
                let elapsed=MusicField.seconds(info["Playback Position"]).map{$0/1000}
                var item=Song(title:title,artist:MusicField.text(info["Artist"]),source:source,playing:state=="playing",
                              artwork:MusicField.image(info["Artwork Data"] ?? info["Artwork"]),
                              duration:duration,elapsed:elapsed)
                if let previous=self.notifications[source],previous.title==title,previous.artist==item.artist{
                    item.elapsed=item.elapsed ?? previous.position(at:item.sampled)
                    item.duration=item.duration ?? previous.duration
                    item.artwork=item.artwork ?? previous.artwork
                }
                self.notifications[source]=item
            })
        }
    }

    func match(_ active:[String]) -> (String,Song?)? {
        lock.lock(); defer {lock.unlock()}
        let now=Date()
        notifications=notifications.filter{active.contains($0.key) || now.timeIntervalSince($0.value.sampled)<45}
        if let first=active.first {
            let source=active.first(where:{notifications[$0]?.playing == true}) ?? first
            let known=notifications[source]
            if let known, !known.playing, now.timeIntervalSince(known.sampled)>3 {
                notifications[source]=nil
                return (source,nil)
            }
            return (source,known)
        }
        return nil
    }
}

func updateMediaCache(_ enabled:Bool){PlaybackTags.current.setEnabled(enabled)}

// Use the same system media service as earlier releases. Features are optional:
// newer systems and individual players can omit any or all playback metadata.
private enum CurrentMedia {
    typealias Callback = @convention(block) (CFDictionary?) -> Void
    typealias Reader = @convention(c) (DispatchQueue, @escaping Callback) -> Void
    typealias Send = @convention(c) (Int32, CFDictionary?) -> Bool
    typealias Seek = @convention(c) (Double) -> Void
    private static let framework=dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",RTLD_LAZY)
    private static func function<T>(_ name:String,_ type:T.Type) -> T? {
        guard let framework,let function=dlsym(framework,name) else{return nil}
        return unsafeBitCast(function,to:type)
    }
    private static let read=function("MRMediaRemoteGetNowPlayingInfo",Reader.self)
    private static let send=function("MRMediaRemoteSendCommand",Send.self)
    private static let seek=function("MRMediaRemoteSetElapsedTime",Seek.self)
    private static let responses=DispatchQueue(label:"local.community.QuotaIsland.media",qos:.utility)
    static func metadata(for source:String, active:Bool, fallback:Song?) -> Song? {
        guard let read,!Thread.isMainThread else{return nil}
        let done=DispatchSemaphore(value:0)
        var result:Song?
        read(responses) { raw in
            defer {done.signal()}
            guard let tags=raw as? [String:Any] else{return}
            func value(_ key:String) -> Any? {tags["kMRMediaRemoteNowPlayingInfo"+key]}
            if let id=value("ApplicationBundleIdentifier") as? String, PlaybackSource.name(for:id) != source{return}
            let title=MusicField.text(value("Title"))
            let artist=MusicField.text(value("Artist"))
            guard !title.isEmpty else{return}
            if let fallback,!fallback.title.isEmpty,fallback.title != title{return}
            let rate=MusicField.seconds(value("PlaybackRate"))
            let playing=(rate.map{$0>0} ?? active) && active
            let duration=MusicField.seconds(value("Duration")).flatMap{$0>0 ? $0:nil}
            let now=Date()
            let timestamp=value("Timestamp") as? Date ?? now
            let elapsed=MusicField.seconds(value("ElapsedTime"))
            let speed=rate.flatMap{$0>0 && $0<=16 ? $0:nil} ?? 1
            var track=Song(title:title,artist:artist.isEmpty ? fallback?.artist ?? "":artist,source:source,playing:playing,
                           artwork:MusicField.image(value("ArtworkData")) ?? fallback?.artwork,
                           duration:duration ?? fallback?.duration,elapsed:elapsed,
                           sampled:timestamp,speed:speed)
            track.elapsed=track.position(at:now) ?? fallback?.position(at:now)
            track.sampled=now
            let line=MusicField.text(value("CurrentLyricLine"))
            if !line.isEmpty{track.lyric=line}
            track.canSeek=seek != nil && track.duration != nil && track.elapsed != nil &&
                (value("SupportsSeeking") as? NSNumber)?.boolValue==true
            result=track
        }
        guard done.wait(timeout:.now()+0.33) == .success else{return nil}
        return result
    }

    static func control(_ action:MusicAction,_ track:Song)->Bool {
        let command:Int32
        let key:Int
        switch action {
        case .toggle: command=2;key=16
        case .next: command=4;key=17
        case .previous: command=5;key=18
        case .seek(let seconds):
            guard track.canSeek,let seek,seconds.isFinite,let maxValue=track.duration else{return false}
            seek(max(0,min(seconds,maxValue)))
            return true
        }
        if send?(command,nil) == true{return true}
        // Use only pre-authorized system media keys. No permission prompts or
        // global keyboard hooks. Never retry a successful action.
        guard CGPreflightPostEventAccess() else{return false}
        for phase in [0xa,0xb] {
            let event=NSEvent.otherEvent(with:.systemDefined,location:.zero,modifierFlags:NSEvent.ModifierFlags(rawValue:UInt(phase<<8)),
                                         timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:0,context:nil,subtype:8,
                                         data1:(key<<16)|(phase<<8),data2:-1)
            guard let cg=event?.cgEvent else{return false}
            cg.post(tap:.cghidEventTap)
        }
        return true
    }
}

func musicCommand(_ action: MusicAction, song: Song) -> Bool {
    CurrentMedia.control(action,song)
}

/// This is invoked on the background queue at the app's existing polling cadence.
func nowPlaying(expanded:Bool = false) -> Song? {
    let tags=PlaybackTags.current
    let sources=PlaybackSource.active()
    guard let (source,match)=tags.match(sources) else{SodaFeed.shared.stop();return nil}
    if source != "汽水音乐"{SodaFeed.shared.stop()}
    // Minimized Electron windows can retain the previous title indefinitely.
    if source=="汽水音乐",let item=SodaFeed.shared.current(){
        if expanded,item.playing,AXIsProcessTrusted(),SodaPlayer.shared.visibleWindow(){
            let details=SodaPlayer.shared.read(Song(title:"",artist:"",source:source,playing:true),expanded:true,fetchArtwork:false)
            if details.title==item.title && details.artist==item.artist{
                var enriched=item;enriched.lyric=details.lyric;return enriched
            }
        }
        return item
    }
    if source=="汽水音乐", AXIsProcessTrusted() {
        let live=SodaPlayer.shared.read(Song(title:"",artist:"",source:source,playing:true),expanded:expanded)
        if !live.playing || !live.title.isEmpty {return live}
    }
    if sources.count==1,let song=CurrentMedia.metadata(for:source,active:true,fallback:match){
        return song
    }
    return match ?? Song(title:"",artist:"",source:source,playing:true)
}
