import AppKit
import os.log

final class DuetView:NSView {
    static let ideal:CGFloat=172
    let feed=DuetFeed()
    var shade=0
    var customGlass:Double?
    var hideCard:(()->Void)?
    private(set) var state=DuetSummary.noData
    private(set) var filter=0,page=0
    private(set) var masked = !testing && UserDefaults.standard.bool(forKey:"duetMask")
    private var hover=CGPoint(x:-20,y:-20)
    private var note:String?
    private let launch=R(x:10,y:5,width:140,height:32)
    private let eye=R(x:276,y:5,width:32,height:32)
    private let update=R(x:308,y:5,width:32,height:32)
    private let back=R(x:245,y:38,width:28,height:28)
    private let forward=R(x:311,y:38,width:28,height:28)
    private let chips=[R(x:15,y:40,width:61,height:24),R(x:77,y:40,width:76,height:24),R(x:154,y:40,width:76,height:24)]
    var capacity:Int {min(3,max(0,Int((bounds.height-79)/31)))}
    var visibleItems:[DuetSummary.Item] {
        if filter==0{return state.items}
        return state.items.filter{$0.state==(filter==1 ? .input:.review)}
    }
    var pages:Int {let n=max(capacity,1);return max(1,(visibleItems.count+n-1)/n)}
    var rows:[DuetSummary.Item]{Array(visibleItems.dropFirst(page*capacity).prefix(capacity))}
    override var isFlipped:Bool{true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
    func install(){
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.mouseEnteredAndExited,.mouseMoved,.inVisibleRect],owner:self,userInfo:nil))
        for rect in [launch,eye,update,back,forward]{addToolTip(rect,owner:self,userData:nil)}
    }
    @objc func view(_ view:NSView,stringForToolTip tag:NSView.ToolTipTag,point p:NSPoint,userData:UnsafeMutableRawPointer?)->String {
        if launch.contains(p){return "打开 Claude Duet"}
        if eye.contains(p){return masked ? "显示标题":"隐藏任务标题"}
        if update.contains(p){return "重读 Duet 小组件的本机快照，不联网"}
        return back.contains(p) ? "上一页":"下一页"
    }
    func reset(){
        state = .noData; feed.clear(); filter=0;page=0;note=nil;needsDisplay=true
    }
    func show(_ s:DuetSummary) {
        state=s;note=nil
        if state.items.isEmpty{filter=0}
        clampPage()
    }
    private var checkedFirst=false
    private var choosing=false
    private var connectHint="选择 Duet 的本机快照文件"
    private var needsConnection:Bool{feed.refused && state.items.isEmpty && !masked}
    private func connect(){
        guard !testing,!choosing else{return}
        NSApp.activate(ignoringOtherApps:true)
        refresh(true)
        guard needsConnection else{return}
        let panel=NSOpenPanel()
        let target=DuetFeed.source
        panel.title="连接 Claude Duet"
        panel.message="请选择 "+target.lastPathComponent+"。额度岛只在本机读取小组件任务，无需选择整个文件夹。"
        panel.directoryURL=target.deletingLastPathComponent()
        panel.nameFieldStringValue=target.lastPathComponent
        panel.canChooseDirectories=false;panel.canChooseFiles=true
        panel.allowsMultipleSelection=false;panel.resolvesAliases=false
        panel.prompt="连接";panel.level = .floating
        choosing=true
        panel.begin{[weak self] result in
            guard let self=self else{return}
            self.choosing=false
            guard result == .OK,let url=panel.url,!self.isHidden,self.window?.isVisible==true else{return}
            guard DuetFeed.validSelection(url) else{
                self.connectHint="文件不匹配，请重新选择";self.needsDisplay=true;return
            }
            self.feed.select(url)
            self.refresh(true)
            if self.feed.refused{self.connectHint="系统仍限制读取，可点左上角打开 Duet"}
            self.needsDisplay=true
        }
    }
    func refresh(_ force:Bool=false){
        guard !testing else{return}
        if feed.refresh(force:force){show(feed.summary)}
        else if state.stamp != lastTime{needsDisplay=true}
        if !checkedFirst || force {
            checkedFirst=true
            os_log("Duet card local snapshot decoded=%{public}d error=%{public}d",type:.default,state.time != nil ? 1 : 0,feed.readCode)
        }
    }
    func clampPage(){page=min(page,pages-1);needsDisplay=true}
    func row(_ i:Int)->R{R(x:11,y:69+CGFloat(i)*31,width:330,height:31)}
    func open(_ item:DuetSummary.Item?=nil){
        guard !testing else{return}
        refresh(true)
        if let item=item, !state.items.contains(item) || masked {return}
        let app=DuetFeed.app
        guard Bundle(url:app)?.bundleIdentifier=="com.anthropic.aibo.macOS" else{note="未找到 Duet";needsDisplay=true;return}
        let conf=NSWorkspace.OpenConfiguration()
        let done:(NSRunningApplication?,Error?)->Void = { [weak self] _,err in
            if err != nil {DispatchQueue.main.async{self?.note="打开失败";self?.needsDisplay=true}}
        }
        if let url=item?.link{NSWorkspace.shared.open([url],withApplicationAt:app,configuration:conf,completionHandler:done)}
        else{NSWorkspace.shared.openApplication(at:app,configuration:conf,completionHandler:done)}
    }
    func activate(_ p:CGPoint)->Bool{
        if eye.contains(p){
            masked.toggle()
            if !testing{UserDefaults.standard.set(masked,forKey:"duetMask")}
        }else if needsConnection && (update.contains(p) || p.y>=38){connect()}
        else if update.contains(p){refresh(true)}
        else if launch.contains(p){open()}
        else if let option=chips.firstIndex(where:{$0.contains(p)}){filter=option;page=0}
        else if back.contains(p){page=max(0,page-1)}
        else if forward.contains(p){page=min(pages-1,page+1)}
        else if p.y>=68 && (masked || rows.isEmpty){open()}
        else if let i=rows.indices.first(where:{row($0).contains(p)}){open(rows[i])}
        else{return false}
        needsDisplay=true;return true
    }
    override func mouseDown(with event:NSEvent){if !activate(convert(event.locationInWindow,from:nil)){window?.performDrag(with:event)}}
    @objc func hideDuet(){hideCard?()}
    override func rightMouseDown(with event:NSEvent){
        let menu=NSMenu()
        let item=menu.addItem(withTitle:"隐藏 Duet 卡片",action:#selector(hideDuet),keyEquivalent:"");item.target=self
        NSMenu.popUpContextMenu(menu,with:event,for:self)
    }
    override func mouseMoved(with event:NSEvent){
        let old=hover;hover=convert(event.locationInWindow,from:nil)
        if hover.y<38 && hover.x>150 && hover.x<276 {NSCursor.openHand.set()}else{NSCursor.pointingHand.set()}
        func crossed(_ r:R)->Bool{r.contains(old) != r.contains(hover)}
        let cy:CGFloat=capacity==0 ? 51:(bounds.height+18)/2
        if [eye,update,back,forward,launch].contains(where:crossed) || chips.contains(where:crossed)
          || (0..<capacity).contains(where:{crossed(row($0))})
          || (needsConnection && crossed(R(x:101,y:cy-14,width:150,height:28))){needsDisplay=true}
    }
    override func mouseExited(with event:NSEvent){hover=CGPoint(x:-20,y:-20);NSCursor.arrow.set();needsDisplay=true}
    private var lastTime=""
    private func line(_ value:String,_ bounds:R){
        let para=NSMutableParagraphStyle();para.lineBreakMode = .byTruncatingTail
        (value as NSString).draw(in:bounds,withAttributes:[.foregroundColor:light,.font:NSFont.systemFont(ofSize:12.5,weight:.medium),.paragraphStyle:para])
    }
    override func draw(_ rect:R){
        NSGraphicsContext.saveGraphicsState();defer{NSGraphicsContext.restoreGraphicsState()}
        desktopGlass(bounds,shade,customGlass)
        for r in [eye,update,back,forward,launch] where r.contains(hover){box(r.insetBy(dx:1,dy:1),10,white(0.11))}
        logo(.claude,18,12,18)
        text("Claude Duet",42,12,14,light,.semibold)
        sym("arrow.up.right",137,21,9,quiet)
        lastTime=state.stamp
        text(note ?? lastTime,272,14,11,quiet,.medium,.right,mono:true)
        sym(masked ? "eye.slash":"eye",292,21,12,masked ? light:quiet)
        sym("arrow.clockwise",324,21,12,quiet)
        if needsConnection {
            let cy:CGFloat=capacity==0 ? 51:(bounds.height+18)/2
            let button=R(x:101,y:cy-14,width:150,height:28)
            box(button,14,white(button.contains(hover) ? 0.22:0.13),0.15)
            sym("folder.badge.plus",122,cy,13,light)
            text("连接本机快照",188,cy-8,12.5,light,.medium,.center)
            if capacity>0{text(connectHint,176,cy+21,11,quiet,.medium,.center)}
            return
        }
        let counts=[state.items.count,state.items.filter{$0.state == .input}.count,state.items.filter{$0.state == .review}.count]
        let labels=["全部","待处理","待查看"]
        box(chips[0].union(chips[2]),12,white(0.065),0.1)
        for (i,r) in chips.enumerated(){
            if i==filter || r.contains(hover){box(r,12,white(i==filter ? 0.2:0.09))}
            text(labels[i]+"  "+String(counts[i]),r.midX,45,11.5,i==filter ? light:quiet,.medium,.center,mono:true)
        }
        if !masked && capacity>0 && pages>1{
            sym("chevron.left",259,52,10,page>0 ? light:white(0.3))
            text(String(page+1)+"/"+String(pages),292,45,11,quiet,.medium,.center,mono:true)
            sym("chevron.right",325,52,10,page+1<pages ? light:white(0.3))
        }
        if capacity==0{return}
        let shown=rows
        if shown.isEmpty || masked {
            let label=masked ? "标题已隐藏  ·  点右上角眼睛查看":(state.message ?? "此分类暂无任务")
            text(label,176,(bounds.height+67)/2-8,12,quiet,.medium,.center)
            return
        }
        for (i,item) in shown.enumerated(){
            let r=row(i)
            if r.contains(hover){box(r,10,white(0.10))}
            if i>0{box(R(x:44,y:r.minY,width:287,height:0.5),0,white(0.13))}
            let primary=item.state == .input
            sym(item.state.glyph,26,r.midY,13,primary ? light:quiet)
            line(item.title,R(x:44,y:r.midY-8,width:212,height:17))
            text(item.state.rawValue,305,r.midY-7,11,primary ? light:quiet,.medium,.right)
            sym("chevron.right",324,r.midY,9,quiet)
        }
    }
}
