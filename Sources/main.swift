import AppKit
import ApplicationServices
import os

private let playbackLog=Logger(subsystem:"local.community.QuotaIsland",category:"Playback")

final class IslandPanel:NSPanel{
 var takesFocus=false
 weak var detailView:Board?
 weak var header:Peek?
 private var headerDown=false
 override var canBecomeKey:Bool{takesFocus}
 override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
 override func sendEvent(_ e:NSEvent){
  if e.type == .leftMouseDown,let header=header {
   let p=header.convert(e.locationInWindow,from:nil)
   // At the physical top edge the window coordinate can equal its height.
   headerDown = p.x>=0 && p.x<header.bounds.width && p.y>=0 && p.y<header.bounds.height
   if headerDown {header.action?();return}
  }
  if e.type == .leftMouseUp && headerDown {headerDown=false;return}
  if e.type == .leftMouseDragged && headerDown {return}
  if e.type == .keyDown && e.keyCode==53 { detailView?.cancelOperation(nil);return }
  super.sendEvent(e)
 }
}
func panelForIsland(_ w:CGFloat,_ h:CGFloat)->IslandPanel{
 let p=IslandPanel(contentRect:R(x:0,y:0,width:w,height:h),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
 p.hasShadow=false;p.isOpaque=false;p.backgroundColor = .clear;p.hidesOnDeactivate=false
 p.level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+2)
 p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
 p.isReleasedWhenClosed=false;p.acceptsMouseMovedEvents=true;p.animationBehavior = .none
 return p
}
let args=CommandLine.arguments
let testing=false
final class Island:NSObject,NSApplicationDelegate,NSWindowDelegate{
 let motion=IslandMotion()
 let cleaning=KeyboardCleaning()
 let playback=DispatchQueue(label:"local.community.QuotaIsland.player",qos:.userInitiated,autoreleaseFrequency:.workItem)
 var actionBusy=false
 var reflow:Timer?
 var playerHeight:CGFloat=0
 var sodaActive=false
 var refreshPending=false
 var retriedSoda=false
 var retrySoda:DispatchWorkItem?
 let body=panelForIsland(265,32)
 let shell=IslandContainer(),surface=NotchSurface(),viewport=IslandContainer()
 let topEdge=NSView(frame:.zero)
 let revealMask=CAGradientLayer()
 var revealFade:CGFloat=0
 var anchor=R(x:0,y:0,width:265,height:32)
 var fullWidth:CGFloat{max(width,anchor.width-10)}
 var coreHeight:CGFloat{height+playerHeight}
 let tab=Peek(frame:R(x:0,y:0,width:265,height:32)),board=Board(frame:R(x:0,y:0,width:width,height:height))
 let glass=NSVisualEffectView(frame:R(x:0,y:0,width:width,height:height))
 var animate:Bool { !UserDefaults.standard.bool(forKey:"pauseKitty") }
 let desk=DeskPanel(),widget=Overview(frame:R(origin:.zero,size:deskSize))
 let blur=NSVisualEffectView(frame:R(origin:.zero,size:deskSize))
 let shelf=ShelfView(frame:R(x:0,y:0,width:deskSize.width,height:shelfHeight))
 let shelfBlur=NSVisualEffectView(frame:.zero)
 var shelfShown:Bool{!UserDefaults.standard.bool(forKey:"hideShelf")}
 let duet=DuetView(frame:R(x:0,y:0,width:deskSize.width,height:DuetView.ideal))
 let duetBlur=NSVisualEffectView(frame:.zero)
 var mockShow=false
 var duetShown:Bool{testing ? mockShow:!UserDefaults.standard.bool(forKey:"hideDuet")}
 let weather=WeatherView(frame:R(x:0,y:0,width:deskSize.width,height:weatherHeight))
 let weatherBlur=NSVisualEffectView(frame:.zero)
 var weatherShown:Bool{!UserDefaults.standard.bool(forKey:"hideWeather")}
 var customGlass:Double?{(UserDefaults.standard.object(forKey:"deskDensity") as? Double).map{min(1,max(0,$0))}}
 let strip=MusicStrip(frame:R(x:0,y:0,width:width,height:56))
 var lastPage:Product{Product(rawValue:UserDefaults.standard.string(forKey:"lastPage") ?? "") ?? .gpt}
 var deskShown:Bool{!UserDefaults.standard.bool(forKey:"hideOverview")}
 var musicEnabled:Bool{!UserDefaults.standard.bool(forKey:"hideMusic")}
 var polling=false
 var inMenu=false
 func applyGlass(){
  let index=min(2,max(0,UserDefaults.standard.integer(forKey:"glassShade")))
  duet.shade=index;duet.customGlass=customGlass;duet.needsDisplay=true
  widget.shade=index;weather.shade=index;shelf.shade=index;shelf.customGlass=customGlass;shelf.needsDisplay=true
  widget.customGlass=customGlass;weather.customGlass=customGlass
  let strength=customGlass.map{0.86*$0} ?? [0.28,0.08,0.68][index]
  duetBlur.alphaValue=strength;blur.alphaValue=strength;weatherBlur.alphaValue=strength;shelfBlur.alphaValue=strength
  widget.needsDisplay=true;weather.needsDisplay=true
 }
 func layoutCards(){
  shelf.setFrameSize(NSSize(width:deskSize.width,height:shelf.cardHeight))
  let shelfSpace:CGFloat=shelfShown ? shelf.cardHeight+10:0
  let base=shelfSpace+(weatherShown ? weatherHeight+10:0)
  let screen=desk.screen ?? NSScreen.main
  let available=(screen?.visibleFrame.height ?? 920)-widget.contentHeight-base-10-22
  let n=max(0,min(3,Int((available-79)/31)))
  let duetHeight:CGFloat=n==0 ? 74:79+31*CGFloat(n)
  let gap=base+(duetShown ? duetHeight+10:0)
  duet.frame=R(x:0,y:base,width:deskSize.width,height:duetHeight)
  duetBlur.frame=duet.frame;duetBlur.isHidden = !duetShown;duet.isHidden = !duetShown;duet.clampPage()
  shelfBlur.frame=shelf.frame
  shelf.isHidden = !shelfShown;shelfBlur.isHidden = !shelfShown
  weather.setFrameOrigin(NSPoint(x:0,y:shelfSpace))
  let h=widget.contentHeight+gap
  if desk.frame.height != h{
   var r=desk.frame
   r.origin.y=max(desk.screen?.visibleFrame.minY ?? 0,r.maxY-h)
   r.size.height=h
   desk.setFrame(r,display:false)
  }
  widget.frame=R(x:0,y:gap,width:deskSize.width,height:widget.contentHeight)
  blur.frame=widget.frame;weatherBlur.frame=weather.frame
  weather.isHidden = !weatherShown;weatherBlur.isHidden = !weatherShown
  widget.needsDisplay=true
 }
 @objc func weatherOnWake(_ n:Notification){refreshDesktop();checkSong()}
 @objc func playbackWillSleep(_ n:Notification){
  playback.async{SodaFeed.shared.stop()}
 }
 func refreshDesktop(){
  if deskShown && duetShown{duet.refresh(true)}else{duet.reset()}
  shelf.live(deskShown && shelfShown)
  if deskShown && weatherShown {weather.feed.refresh()}else{weather.feed.pause()}
 }
 func desktop(){
  let host=NSView(frame:widget.frame)
  for layer in [blur,weatherBlur,shelfBlur,duetBlur] {
   layer.material = .hudWindow;layer.blendingMode = .behindWindow;layer.state = .active
   layer.wantsLayer=true;layer.layer?.cornerRadius=23;layer.layer?.masksToBounds=true
   host.addSubview(layer)
  }
  host.addSubview(widget);host.addSubview(duet);host.addSubview(weather);host.addSubview(shelf);desk.contentView=host
  shelf.resized={[weak self] in self?.layoutCards()};shelf.install();shelf.hide={[weak self] in self?.toggleShelf()}
  duet.install();duet.hideCard={[weak self] in self?.toggleDuet()}
  weather.install()
  widget.board=board;widget.open={[weak self] p in self?.show(p)}
  widget.memoryAction={[weak self] p in
   guard let self=self else{return}
   self.tab.respond();self.board.allowsImport=true
   self.board.openMemory(p)
   if !self.motion.open{self.transition(true)}else{self.body.makeKeyAndOrderFront(nil)}
   self.checkSong()
  }
  widget.onRefresh={[weak self] in self?.board.refresh()}
  board.onUpdate={[weak self] in self?.layoutCards()}
  applyGlass();layoutCards();desk.place();desk.delegate=self
 }
 func music(_ song:Song?){
  let current=musicEnabled && song?.playing==true ? song:nil
  if current==nil && strip.song==nil{return}
  let old=strip.wantedHeight
  let switched=strip.song?.title != current?.title || strip.song?.artist != current?.artist || strip.song?.source != current?.source
  let artChanged=strip.song?.artwork != current?.artwork
  strip.song=current;strip.isHidden=current==nil
  tab.setMusic(current?.playing==true,cover:strip.cover)
  if switched || artChanged {
   playbackLog.debug("refresh collapsed=\(!self.motion.open) changed=\(switched) title=\(!(current?.title.isEmpty ?? true)) image=\(self.strip.cover != nil) artChanged=\(artChanged)")
  }
  let title=current.map{[$0.title,$0.artist].filter{!$0.isEmpty}.joined(separator:" · ")} ?? ""
  let tip=title.isEmpty ? nil:title
  if tab.toolTip != tip{tab.toolTip=tip}
  if old != strip.wantedHeight {
   board.needsDisplay=true;updatePlayerSize()
  }
 }
 func applyCover(_ url:URL,_ bytes:Data){
  guard musicEnabled,var track=strip.song,track.playing,track.source=="汽水音乐",
        track.coverURL==url,track.artwork != bytes else{return}
  track.artwork=bytes;music(track)
 }
 func revealPlayer(){
  guard let track=strip.song else{return}
  if track.source=="汽水音乐" && track.title.isEmpty && !AXIsProcessTrusted(){
   let key=kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
   _=AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
   strip.notice("在辅助功能中允许额度岛")
   return
  }
  let ids=["汽水音乐":SodaPlayer.id,"Apple Music":"com.apple.Music","Spotify":"com.spotify.client","QQ音乐":"com.tencent.QQMusic","网易云音乐":"com.netease.163music"]
  if let id=ids[track.source],let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:id){NSWorkspace.shared.open(app)}
 }
 func controlPlayer(_ key:MusicAction){
  guard !testing,let track=strip.song,!actionBusy else{return}
  actionBusy=true
  playback.async {
   let direct=track.source=="汽水音乐" && (SodaFeed.shared.control(key) || SodaPlayer.shared.press(key))
   let ok=direct || musicCommand(key,song:track)
   DispatchQueue.main.async {
    self.actionBusy=false
    if !ok{self.strip.notice("未能控制，请点封面打开播放器");return}
    DispatchQueue.main.asyncAfter(deadline:.now()+0.36){self.checkSong()}
   }
  }
 }
 @objc func playerActivated(_ n:Notification){
  guard (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier==SodaPlayer.id else{return}
  retriedSoda=false
  checkSong()
 }
 func clearSoda(){
  retrySoda?.cancel();retrySoda=nil;retriedSoda=false
  guard sodaActive else{return}
  sodaActive=false
  playback.async{SodaPlayer.shared.reset()}
 }
 func checkSong(periodic:Bool=false){
  guard musicEnabled && !testing else{return}
  if polling {if !periodic{refreshPending=true};return}
  polling=true
  let detail=motion.open
  playback.async { [self] in
   let received=nowPlaying(expanded:detail)
   DispatchQueue.main.async {
    self.polling=false
    let requested=self.refreshPending
    self.refreshPending=false
    if received?.source=="汽水音乐"{self.sodaActive=true}
    guard self.musicEnabled else{self.clearSoda();return}
    let active=received?.source=="汽水音乐" && received?.playing==true
    if !active{self.clearSoda()}
    else if received?.title.isEmpty==true && AXIsProcessTrusted() && !self.retriedSoda{
     self.retriedSoda=true
     let work=DispatchWorkItem{[weak self] in self?.checkSong()}
     self.retrySoda=work
     DispatchQueue.main.asyncAfter(deadline:.now()+0.65,execute:work)
    }else if received?.title.isEmpty==false{
     self.retrySoda?.cancel();self.retrySoda=nil;self.retriedSoda=false
    }
    self.music(received)
    if requested || self.motion.open != detail {self.checkSong();return}

   }
  }
 }
 var ticks=0,weatherTicks=0
 func layout(){
  guard let s=NSScreen.screens.first(where:{$0.safeAreaInsets.top>0}) ?? NSScreen.main else{return}
  let l=s.auxiliaryTopLeftArea,r=s.auxiliaryTopRightArea
  let hasNotch=s.safeAreaInsets.top>0 && l != nil && r != nil
  let x=hasNotch ? (l!.maxX+r!.minX)/2 : s.frame.midX
  let gap=hasNotch ? r!.minX-l!.maxX:0
  let w=gap+80
  let h:CGFloat=hasNotch ? s.safeAreaInsets.top:25
  let top=hasNotch ? s.frame.maxY:s.visibleFrame.maxY
  let frame=R(x:floor(x-w/2),y:top-h,width:w,height:h)
  anchor=frame
  arrangeBody(motion.displayed)
  tab.install(animate,preview:false)
 }
 func prepare(){
  body.contentView=shell;body.detailView=board;body.header=tab;tab.toolTip=nil
  tab.setAccessibilityRole(.button);tab.setAccessibilityLabel("展开或收起额度岛")
  body.appearance=NSAppearance(named:.darkAqua);body.delegate=self
  glass.material = .hudWindow;glass.blendingMode = .behindWindow;glass.state = .active
  glass.wantsLayer=true
  if let saved=UserDefaults.standard.object(forKey:"islandDensity") as? Double{surface.density=min(1,max(0,saved))}
  topEdge.wantsLayer=true;topEdge.layer?.backgroundColor=NSColor.black.cgColor
  surface.wantsLayer=true
  surface.layerContentsRedrawPolicy = .onSetNeedsDisplay
  shell.wantsLayer=true;shell.clipsToBounds=true
  surface.wantsLayer=true;viewport.wantsLayer=true;viewport.clipsToBounds=true
  revealMask.colors=[NSColor.black.cgColor,NSColor.clear.cgColor]
  revealMask.endPoint=CGPoint(x:0.5,y:1)
  for pane in [glass as NSView,viewport] {
   pane.layer?.cornerCurve = .continuous
   pane.layer?.maskedCorners=pane.isFlipped ? [.layerMinXMaxYCorner,.layerMaxXMaxYCorner]:[.layerMinXMinYCorner,.layerMaxXMinYCorner]
   pane.layer?.masksToBounds=true
  }
  shell.addSubview(glass);shell.addSubview(surface);shell.addSubview(topEdge);shell.addSubview(viewport);shell.addSubview(tab)
  strip.command={[weak self] key in self?.controlPlayer(key)}
  strip.openPlayer={[weak self] in self?.revealPlayer()}
  strip.isHidden=true;strip.install();viewport.addSubview(strip);viewport.addSubview(board);board.setup();desktop()
  tab.action={[weak self] in self?.toggle()}
  tab.context={[weak self] e in
   guard let self else{return}
   let menu=NSMenu()
   self.addCleaning(to:menu)
   self.inMenu=true
   NSMenu.popUpContextMenu(menu,with:e,for:self.tab)
   self.inMenu=false
  }
  board.handler={[weak self] id in
   guard let self=self else{return}
   switch id{
   case "open":
    if let p=self.board.selected,p.manual{self.close();NSWorkspace.shared.open(URL(fileURLWithPath:"/Applications/"+p.appName+".app"))}
   case "settings":self.settings()
   case "cleanKeyboard":self.toggleCleaning()
   case "enterMenu":self.inMenu=true
   case "leaveMenu":self.inMenu=false
   case "unpin":break
   default:self.close()
   }
  }
  layout()
 }
 @objc func adjustDensity(_ slider:NSSlider){
  if slider.tag==13{
   surface.density=slider.doubleValue
   if !testing{UserDefaults.standard.set(slider.doubleValue,forKey:"islandDensity")}
   surface.needsDisplay=true;glass.alphaValue=surface.blurStrength
   return
  }
  UserDefaults.standard.set(slider.doubleValue,forKey:"deskDensity")
  applyGlass()
 }
 func densityControl(island:Bool=false)->NSMenuItem{
  let host=NSView(frame:R(x:0,y:0,width:222,height:42))
  let label=NSTextField(labelWithString:island ? "刘海背景":"桌面背景")
  label.font=NSFont.systemFont(ofSize:12,weight:.medium)
  label.frame=R(x:16,y:12,width:60,height:18);host.addSubview(label)
  let value=island ? Double(surface.density):(customGlass ?? [0.33,0.15,0.84][widget.shade])
  let slider=NSSlider(value:value,minValue:0,maxValue:1,target:self,action:#selector(adjustDensity(_:)))
  slider.tag=island ? 13:0
  slider.frame=R(x:78,y:8,width:128,height:26);slider.isContinuous=true
  slider.toolTip=island ? "向左更透明，向右更深。只调整展开后的刘海。":"向左更透明，向右更深。只调整桌面卡片的背景。"
  slider.setAccessibilityLabel(label.stringValue+"浓度")
  if island && surface.reduceTransparency {slider.isEnabled=false;slider.toolTip="已遵循系统的「降低透明度」设置。"}
  host.addSubview(slider)
  let item=NSMenuItem();item.view=host;return item
 }
 @objc func setMusicStyle(_ item:NSMenuItem){
  guard MusicStrip.ProgressStyle.allCases.indices.contains(item.tag) else{return}
  strip.style=MusicStrip.ProgressStyle.allCases[item.tag];strip.needsDisplay=true
  if !testing{UserDefaults.standard.set(strip.style.rawValue,forKey:"progressStyle")}
 }
 func addCleaning(to menu:NSMenu){
  let item=menu.addItem(withTitle:cleaning.active ? "立即解锁键盘":"清洁键盘 · 连按三次空格解锁",action:#selector(toggleCleaning),keyEquivalent:"")
  item.image=NSImage(systemSymbolName:cleaning.active ? "lock.open":"keyboard",accessibilityDescription:nil)
  item.toolTip="连续轻按三次空格解锁，也可用鼠标点解锁。请避开电源键和 Touch ID。"
  item.target=self
 }
 @objc func toggleCleaning(){
  if cleaning.active {cleaning.stop();return}
  guard !testing else{return}
  close()
  DispatchQueue.main.async{[weak self] in
   guard let self else{return}
   self.cleaning.start(anchor:self.anchor)
  }
 }
 func settings(){
  let m=NSMenu()
  addCleaning(to:m)
  m.addItem(.separator())
  for (id,s) in [(2,deskShown ? "隐藏桌面总览":"显示桌面总览"),(10,duetShown ? "隐藏 Duet 任务":"显示 Duet 任务"),(8,weatherShown ? "隐藏天气":"显示天气"),(9,shelfShown ? "隐藏暂存站":"显示暂存站"),(3,"重置桌面位置"),(4,"背景 · 轻透"),(5,"背景 · 更透明"),(6,"背景 · 深色"),(7,musicEnabled ? "隐藏正在播放":"显示正在播放"),(0,animate ? "暂停小猫动画":"恢复小猫动画"),(1,"退出额度岛")]{
   if [4,7,1].contains(id){m.addItem(.separator())}
   if id==4 {m.addItem(densityControl())}
   if id==7 {
    m.addItem(densityControl(island:true))
    let styles=NSMenu()
    for (index,style) in MusicStrip.ProgressStyle.allCases.enumerated(){
     let choice=styles.addItem(withTitle:style.rawValue,action:#selector(setMusicStyle(_:)),keyEquivalent:"")
     choice.tag=index;choice.target=self;choice.state=strip.style==style ? .on:.off
    }
    let item=m.addItem(withTitle:"音乐进度样式",action:nil,keyEquivalent:"")
    item.submenu=styles
   }
   let it=m.addItem(withTitle:s,action:#selector(choice(_:)),keyEquivalent:"");it.target=self;it.tag=id;if customGlass==nil && id==widget.shade+4{it.state = .on}
  }
  inMenu=true;m.popUp(positioning:nil,at:NSPoint(x:246,y:335),in:board);inMenu=false
 }
 func toggleDuet(){
  if testing{mockShow.toggle()}else{UserDefaults.standard.set(duetShown,forKey:"hideDuet")}
  if duetShown && !deskShown && !testing{UserDefaults.standard.set(false,forKey:"hideOverview");desk.orderFrontRegardless();board.refresh()}
  layoutCards()
  if !testing{refreshDesktop()}
 }
 func toggleShelf(){
  UserDefaults.standard.set(shelfShown,forKey:"hideShelf")
  if shelfShown && !deskShown{UserDefaults.standard.set(false,forKey:"hideOverview");desk.orderFrontRegardless();board.refresh()}
  layoutCards();refreshDesktop()
 }
 @objc func choice(_ sender:NSMenuItem){
  switch sender.tag{
  case 1:NSApp.terminate(nil);return
  case 2:
   UserDefaults.standard.set(deskShown,forKey:"hideOverview")
   if deskShown{desk.orderFrontRegardless();board.refresh()}else{desk.orderOut(nil)}
   refreshDesktop();return
  case 3:desk.place(reset:true);widget.savePosition();UserDefaults.standard.set(false,forKey:"hideOverview");desk.orderFrontRegardless();board.refresh();refreshDesktop();return
  case 10:toggleDuet();return
  case 9:toggleShelf();return
  case 8:
   UserDefaults.standard.set(weatherShown,forKey:"hideWeather")
   if weatherShown && !deskShown{UserDefaults.standard.set(false,forKey:"hideOverview");desk.orderFrontRegardless();board.refresh()}
   layoutCards();refreshDesktop();return
  case 4...6:UserDefaults.standard.removeObject(forKey:"deskDensity");UserDefaults.standard.set(sender.tag-4,forKey:"glassShade");applyGlass();return
  case 7:
   UserDefaults.standard.set(musicEnabled,forKey:"hideMusic")
   updateMediaCache(musicEnabled)
   if musicEnabled{checkSong()}else{music(nil);clearSoda();playback.async{SodaFeed.shared.stop()}}
   return
  default:break
  }
  UserDefaults.standard.set(animate,forKey:"pauseKitty");tab.install(animate)
 }
 func close(){
  guard motion.open else{return}
  board.pinned=false;board.hovered=NSPoint(x:-5,y:-5)
  board.allowsImport=false;board.memory.pending=nil
  transition(false)
 }
 func toggle(){
  if cleaning.active{cleaning.stop();return}
  if motion.open{close()}else{show(lastPage)}
 }
 func show(_ page:Product){
  ticks=0;tab.respond();board.memory.sampleHost()
  if !testing{board.refresh()}
  board.allowsImport=true;board.select(page)
  if !motion.open {transition(true)}
  else{body.makeKeyAndOrderFront(nil);body.makeFirstResponder(board)}
  checkSong()
 }
 func windowDidMove(_ n:Notification){
  if n.object as? NSWindow === desk && desk.isVisible{widget.savePosition()}
 }
 func windowDidResignKey(_ n:Notification){
  guard n.object as? NSWindow === body,motion.open,!inMenu,!board.pinned else{return}
  let pass=motion.generation
  DispatchQueue.main.async{[weak self] in
   guard let self=self,self.motion.generation==pass,!self.body.isKeyWindow,
         self.motion.open,!self.inMenu,!self.board.pinned else{return}
   self.close()
  }
 }
 func applicationWillTerminate(_ n:Notification){cleaning.stop();shelf.live(false);playback.sync{SodaFeed.shared.stop();SodaPlayer.shared.reset()}}
 func applicationDidChangeScreenParameters(_ notification:Notification){layout();layoutCards();desk.place()}
 func applicationDidFinishLaunching(_ n:Notification){
  if !testing && NSRunningApplication.runningApplications(withBundleIdentifier:"local.community.QuotaIsland").count>1{NSApp.terminate(nil);return}
  prepare()
  body.orderFrontRegardless()
  if !testing{
   SodaFeed.shared.configure(on:playback){[weak self] in
    DispatchQueue.main.async{[weak self] in self?.checkSong()}
   }
   updateMediaCache(musicEnabled)
   SodaPlayer.shared.artworkReady={[weak self] url,bytes in self?.applyCover(url,bytes)}
   NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(playerActivated(_:)),name:NSWorkspace.didActivateApplicationNotification,object:nil)
   if deskShown{desk.orderFrontRegardless();board.refresh()}
   NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(weatherOnWake(_:)),name:NSWorkspace.didWakeNotification,object:nil)
   NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(playbackWillSleep(_:)),name:NSWorkspace.willSleepNotification,object:nil)
   refreshDesktop();checkSong()
  }
  let t=Timer(timeInterval:1,repeats:true){[weak self] _ in
   guard let self=self else{return}
   self.ticks+=1
   self.weatherTicks+=1
   if self.ticks%15==0 && self.desk.isVisible && self.duetShown {self.duet.refresh()}
   if self.weatherTicks>=60 {
    self.weatherTicks=0
    if self.desk.isVisible && self.weatherShown{self.weather.feed.refresh()}
   }
   if self.motion.open || self.ticks%3==0 || (self.sodaActive){
    self.checkSong(periodic:true)
   }
   if self.motion.open && self.strip.song != nil{self.strip.needsDisplay=true}
   if self.ticks%(self.motion.open ? 10:60)==0 && (self.motion.open || self.desk.isVisible){self.board.refresh()}
   if self.motion.open && self.ticks%5==0 {
    if self.board.memory.visible && self.board.memory.pending==nil && !self.inMenu && self.board.hovered.y < 95 {
     self.board.memory.reload()
    }else{
     self.board.memory.sampleHost()
     if self.board.memory.visible{self.board.needsDisplay=true}
    }
   }
   if self.motion.open && !self.board.editing && !self.board.memory.visible && self.ticks%5==0{self.board.needsDisplay=true}
  }
  t.tolerance=0.18;RunLoop.main.add(t,forMode:.common)
 }
}
if args.contains("--query-google"){
 guard let result=AGQuota.query() else{print("Google usage unavailable");exit(1)}
 print(result.rows.map{$0.label+" "+pct($0)})
 UserDefaults.standard.synchronize();exit(0)
}
// Only enable personal feeds after an explicit choice.
UserDefaults.standard.register(defaults:["pauseClipboardHistory":true,"pauseShots":true,"hideWeather":true,"hideDuet":true])
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
let island=Island()
app.delegate=island
app.run()
