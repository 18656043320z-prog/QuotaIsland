import AppKit

// Read only the summary Duet leaves for its own widget. No HTTP, database, or IPC.
struct DuetSummary {
    enum Status: String {
        case input="待处理", review="待查看", active="进行中", stopped="已停止", paused="已暂停", other="任务"
        init(_ value: String) {
            switch value {
            case "needsInput": self = .input
            case "readyForReview": self = .review
            case "inProgress", "working", "running": self = .active
            case "stopped": self = .stopped
            case "paused": self = .paused
            default: self = .other
            }
        }
        var glyph: String {
            switch self {
            case .input: return "questionmark.bubble"
            case .review: return "doc.text.magnifyingglass"
            case .active: return "waveform"
            case .stopped: return "stop.circle"
            case .paused: return "pause.circle"
            case .other: return "list.bullet"
            }
        }
    }
    struct Item:Equatable { let title:String; let state:Status; let link:URL? }
    var items=[Item]()
    var time:Date?
    var message:String?
    var isOffline=false
    var stamp:String {
        guard let time=time else {return "本机快照"}
        let clock=dateString(time,Calendar.current.isDateInToday(time) ? "HH:mm":"M/d HH:mm")
        return (isOffline || Date().timeIntervalSince(time)>1200 ? "快照 ":"更新 ")+clock
    }
    static func taskURL(_ text:String?, account:String?) -> URL? {
        guard let s=text,let account=account,!account.isEmpty,s.utf8.count<1024,
              s.range(of:#"^aibo://task/[A-Za-z0-9_-]+/[A-Za-z0-9_-]+\?account=[a-zA-Z0-9_-]+$"#,options:.regularExpression) != nil,
              let parts=URLComponents(string:s),parts.queryItems?.first?.value==account else {return nil}
        return parts.url
    }
    static let noData=DuetSummary(message:"暂无快照，请在 Duet 中查看任务")
    static let restricted=DuetSummary(message:"内容受保护，请在 Duet 中查看")
    static func decode(_ data:Data) -> DuetSummary {
        guard data.count<4*1024*1024,let prefs=(try? PropertyListSerialization.propertyList(from:data,format:nil)) as? [String:Any] else { return noData }
        if prefs["madeWidgetsAreUnderAppLock"] as? Bool == true {return restricted}
        guard let raw=prefs["Aibo-Widget-Snapshot"] as? Data,raw.count<=512*1024,
              let snap=(try? JSONSerialization.jsonObject(with:raw)) as? [String:Any] else {return noData}
        if snap["isLocked"] as? Bool == true || snap["isSignedOut"] as? Bool == true || snap["isHidden"] as? Bool == true {return restricted}
        guard let t=snap["tasks"] as? [String:Any],let rows=t["rows"] as? [[String:Any]] else{return noData}
        var result=DuetSummary()
        if let seconds=snap["writtenAt"] as? Double, seconds>0, seconds<Date().timeIntervalSinceReferenceDate+300 {
            result.time=Date(timeIntervalSinceReferenceDate:seconds)
        }
        if let quit=snap["quitAt"] as? Double,quit>0 { result.isOffline = quit >= (snap["writtenAt"] as? Double ?? 0) }
        for row in rows.prefix(100) {
            guard row["hidden"] as? Bool != true, let title=row["title"] as? String else{continue}
            let line=title.prefix(350).split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
            guard !line.isEmpty else{continue}
            let link=taskURL(row["link"] as? String,account:snap["accountId"] as? String)
            result.items.append(Item(title:line,state:Status(row["state"] as? String ?? ""),link:link))
        }
        if result.items.isEmpty {
            result.message = ((t["total"] as? Int ?? 0)>0 || !rows.isEmpty || (snap["hidden"] as? Int ?? 0)>0) ? "暂无可显示的任务，点此查看 Duet" : "暂时没有待处理的事项"
        }
        return result
    }
}

final class DuetFeed {
    static let app=URL(fileURLWithPath:"/Applications/Claude Duet.app")
    static let suite="Q6L2SF6YDW.com.anthropic.aibo.macOS.v2"
    static let source=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Group Containers/"+suite+"/Library/Preferences/"+suite+".plist")
    private struct Stamp:Equatable {let date:Date;let bytes:Int;let inode:UInt64}
    private var stamp:Stamp?
    private(set) var summary=DuetSummary.noData
    private(set) var refused=false
    private(set) var readCode=0
    private var selection:URL?
    static func validSelection(_ url:URL) -> Bool {
        url.isFileURL && url.standardizedFileURL.path==source.standardizedFileURL.path
    }
    func select(_ url:URL) {
        guard Self.validSelection(url) else{return}
        selection=url
    }
    func clear(){ summary = .noData; stamp=nil }
    @discardableResult func refresh(force:Bool=false) -> Bool {
        let fm=FileManager.default
        guard !refused || force else{return false}
        let source=selection ?? Self.source
        let scoped=selection?.startAccessingSecurityScopedResource() ?? false
        defer { if scoped {source.stopAccessingSecurityScopedResource()} }
        readCode=0
        do {
            guard fm.fileExists(atPath:Self.app.path) else{clear();summary.message="未安装 Claude Duet";return true}
            let a=try fm.attributesOfItem(atPath:source.path)
            guard a[.type] as? FileAttributeType == .typeRegular,let date=a[.modificationDate] as? Date,
                  let bytes=a[.size] as? Int, bytes<=4*1024*1024 else {clear();return true}
            let next=Stamp(date:date,bytes:bytes,inode:a[.systemFileNumber] as? UInt64 ?? 0)
            if !force && stamp==next {return false}
            let data=try Data(contentsOf:source,options:.uncached)
            summary=DuetSummary.decode(data)
            stamp=next;refused=false
        } catch {
            clear()
            let reason=error as NSError
            readCode=reason.code
            if reason.code==NSFileReadNoPermissionError || (reason.domain==NSPOSIXErrorDomain && [Int(EPERM),Int(EACCES)].contains(reason.code)) {
                refused=true;summary.message="尚未获得读取权限"
            }
        }
        return true
    }
}
