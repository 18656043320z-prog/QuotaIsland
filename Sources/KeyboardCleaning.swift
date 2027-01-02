import AppKit
import ApplicationServices

// Only the space/non-space distinction and tap timing live in memory.
struct SpaceUnlock {
 private var down:TimeInterval?
 private var first:TimeInterval?
 private var taps=0
 mutating func reset(){self=SpaceUnlock()}
 mutating func press(space:Bool,repeating:Bool,at now:TimeInterval){
  guard space,!repeating,down==nil else{reset();return}
  if let first,now-first>1.6{reset()}
  down=now
 }
 mutating func release(at now:TimeInterval)->Bool{
  guard let down,now>=down,now-down<=0.65 else{reset();return false}
  self.down=nil
  if first==nil || now-(first ?? now)>1.6{first=down;taps=0}
  taps+=1
  if taps==3{reset();return true}
  return false
 }
}

final class KeyboardCleaning: NSObject {
 private static let systemKey=CGEventType(rawValue:14)!
 private var tap:CFMachPort?
 private var source:CFRunLoopSource?
 private var unlock=SpaceUnlock()
 private var panel:NSPanel?
 private(set) var active=false
 static func blocks(_ type:CGEventType)->Bool{
  type == .keyDown || type == .keyUp || type == .flagsChanged
 }
 private func suppress(_ type:CGEventType,_ event:CGEvent)->Bool{
  if type==Self.systemKey{
   guard NSEvent(cgEvent:event)?.subtype.rawValue==8 else{return false}
   unlock.reset();return true
  }
  guard Self.blocks(type) else{return false}
  let now=ProcessInfo.processInfo.systemUptime
  let modified = !event.flags.intersection([.maskCommand,.maskControl,.maskAlternate,.maskShift,.maskSecondaryFn]).isEmpty
  if type == .flagsChanged || modified {unlock.reset();return true}
  let space=event.getIntegerValueField(.keyboardEventKeycode)==49
  if type == .keyDown {
   unlock.press(space:space,repeating:event.getIntegerValueField(.keyboardEventAutorepeat) != 0,at:now)
  }else if !space {unlock.reset()}
  else if unlock.release(at:now) {
   // Swallow the final release before detaching the event tap.
   DispatchQueue.main.async{[weak self] in self?.stop()}
  }
  return true
 }
 private static let filter:CGEventTapCallBack={ _,type,event,context in
  guard let context else{return Unmanaged.passUnretained(event)}
  let owner=Unmanaged<KeyboardCleaning>.fromOpaque(context).takeUnretainedValue()
  if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
   DispatchQueue.main.async{[weak owner] in owner?.stop()}
   return Unmanaged.passUnretained(event)
  }
  guard owner.active,owner.suppress(type,event) else{
   return Unmanaged.passUnretained(event)
  }
  return nil
 }
 private func attach()->Bool{
  let mask=[CGEventType.keyDown,.keyUp,.flagsChanged,Self.systemKey].reduce(CGEventMask(0)){$0 | (CGEventMask(1)<<$1.rawValue)}
  guard let t=CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,options:.defaultTap,
        eventsOfInterest:mask,callback:Self.filter,userInfo:Unmanaged.passUnretained(self).toOpaque()) else{return false}
  guard let r=CFMachPortCreateRunLoopSource(nil,t,0) else{CFMachPortInvalidate(t);return false}
  tap=t;source=r
  CFRunLoopAddSource(CFRunLoopGetMain(),r,.commonModes)
  CGEvent.tapEnable(tap:t,enable:true)
  guard CGEvent.tapIsEnabled(tap:t) else{stop();return false}
  return true
 }
 func start(anchor:NSRect){
  guard !active else{return}
  guard attach() else{
   let alert=NSAlert()
   alert.messageText="键盘仍可输入"
   alert.informativeText="macOS 没有允许额度岛临时拦截键盘。可在系统设置中检查额度岛的辅助功能权限，然后重新点「清洁键盘」。"
   alert.addButton(withTitle:"打开系统设置")
   alert.addButton(withTitle:"取消")
   if alert.runModal() == .alertFirstButtonReturn,let u=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"){NSWorkspace.shared.open(u)}
   return
  }
  present(anchor:anchor)
 }
 private func present(anchor:NSRect){
  let w:CGFloat=320,h:CGFloat=44
  let f=NSRect(x:round(anchor.midX-w/2),y:anchor.minY-h-4,width:w,height:h)
  let p=NSPanel(contentRect:f,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
  p.hidesOnDeactivate=false;p.isReleasedWhenClosed=false;p.isOpaque=false;p.backgroundColor = .clear
  p.level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+3)
  p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
  p.appearance=NSAppearance(named:.darkAqua)
  let bg=NSVisualEffectView(frame:NSRect(origin:.zero,size:f.size))
  bg.material = .hudWindow;bg.state = .active;bg.blendingMode = .behindWindow
  bg.wantsLayer=true;bg.layer?.cornerRadius=19;bg.layer?.cornerCurve = .continuous;bg.layer?.masksToBounds=true
  p.contentView=bg
  let icon=NSImageView(frame:NSRect(x:14,y:12,width:21,height:20))
  icon.image=NSImage(systemSymbolName:"keyboard",accessibilityDescription:"键盘");icon.contentTintColor = .white
  bg.addSubview(icon)
  let title=NSTextField(labelWithString:"清洁中  ·  连按三次空格解锁")
  title.font = .systemFont(ofSize:13,weight:.medium);title.frame=NSRect(x:41,y:13,width:190,height:18)
  bg.addSubview(title)
  let button=NSButton(title:"解锁",target:self,action:#selector(stop))
  button.bezelStyle = .rounded;button.frame=NSRect(x:239,y:6,width:72,height:32);bg.addSubview(button)
  panel=p
  let nc=NSWorkspace.shared.notificationCenter
  for event in [NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification,NSWorkspace.sessionDidResignActiveNotification,NSWorkspace.didWakeNotification]{
   nc.addObserver(self,selector:#selector(interrupted(_:)),name:event,object:nil)
  }
  NotificationCenter.default.addObserver(self,selector:#selector(interrupted(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
  unlock.reset();active=true
  p.orderFrontRegardless()
 }
 @objc private func interrupted(_ notification:Notification){stop()}
 @objc func stop(){
  active=false;unlock.reset()
  if let t=tap {CGEvent.tapEnable(tap:t,enable:false);CFMachPortInvalidate(t)}
  if let r=source{CFRunLoopRemoveSource(CFRunLoopGetMain(),r,.commonModes)}
  tap=nil;source=nil
  NSWorkspace.shared.notificationCenter.removeObserver(self)
  NotificationCenter.default.removeObserver(self)
  panel?.orderOut(nil);panel=nil
 }
}
