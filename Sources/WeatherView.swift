import AppKit

let weatherHeight:CGFloat=192
final class WeatherView:NSView {
 let feed=WeatherFeed()
 var shade=0
 var customGlass:Double?
 override var isFlipped:Bool{true}
 override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
 let beijing=R(x:14,y:8,width:48,height:28),shanghai=R(x:62,y:8,width:48,height:28)
 let reload=R(x:306,y:4,width:40,height:36),credit=R(x:115,y:7,width:100,height:29)
 func install(){
  feed.changed={[weak self] in self?.refreshView()}
  refreshView()
 }
 func refreshView(){
  needsDisplay=true
  removeAllToolTips()
  func hint(_ rect:R,_ name:String){
   addToolTip(rect,owner:self,userData:nil)
   help.append((rect,name))
  }
  help.removeAll()
  hint(beijing,"北京市区");hint(shanghai,"上海市区")
  hint(reload,"刷新天气 · 每 30 分钟自动更新")
  hint(credit,"天气数据 Open-Meteo · CC BY 4.0 · 气温取整，天气代码转为中文和图标。点按查看数据源，右键查看许可。")
  if let f=feed.forecast{
   hint(R(x:0,y:40,width:352,height:54),feed.city.site+" · 北京时间 "+Forecast.clock(f.current.time,"M 月 d 日 HH:mm")+" · 温度单位 ℃")
   for (i,j) in f.nextHours.enumerated(){
    let h=f.hourly
    let weather=Forecast.condition(h.weather_code[j],h.is_day[j])
    let rain=h.precipitation_probability[j].map{"降水概率 \($0)%"} ?? "暂无降水概率"
    hint(R(x:11+55*CGFloat(i),y:97,width:55,height:87),Forecast.clock(h.time[j],"M/d HH:mm")+"  "+weather.label+"  "+rain)
   }
  }
 }
 var help:[(R,String)]=[]
 @objc func view(_ view:NSView,stringForToolTip tag:NSView.ToolTipTag,point:NSPoint,userData:UnsafeMutableRawPointer?)->String {
  help.first{$0.0.contains(point)}?.1 ?? ""
 }
 override func resetCursorRects(){
  for r in [beijing,shanghai,reload,credit]{addCursorRect(r,cursor:.pointingHand)}
  addCursorRect(R(x:12,y:40,width:328,height:140),cursor:.openHand)
 }
 @objc func source(){NSWorkspace.shared.open(URL(string:"https://open-meteo.com/")!)}
 @objc func license(){NSWorkspace.shared.open(URL(string:"https://creativecommons.org/licenses/by/4.0/")!)}
 override func rightMouseDown(with event:NSEvent){
  let menu=NSMenu()
  let i=menu.addItem(withTitle:"天气数据 · Open-Meteo ↗",action:#selector(source),keyEquivalent:"");i.target=self
  let l=menu.addItem(withTitle:"许可 · CC BY 4.0 ↗",action:#selector(license),keyEquivalent:"");l.target=self
  menu.addItem(withTitle:"气温取整，天气代码转为中文和图标",action:nil,keyEquivalent:"")
  NSMenu.popUpContextMenu(menu,with:event,for:self)
 }
 func activate(_ pt:CGPoint)->Bool{
  if beijing.contains(pt){feed.choose(.beijing)}
  else if shanghai.contains(pt){feed.choose(.shanghai)}
  else if reload.contains(pt){feed.refresh(force:true)}
  else if credit.contains(pt){source()}
  else{return false}
  return true
 }
 override func mouseDown(with event:NSEvent){
  if !activate(convert(event.locationInWindow,from:nil)){window?.performDrag(with:event)}
 }
 override func draw(_ rect:R) {
  NSGraphicsContext.saveGraphicsState()
  defer{NSGraphicsContext.restoreGraphicsState()}
  desktopGlass(bounds,shade,customGlass)
  let selected=feed.city == .beijing ? beijing:shanghai
  box(beijing.union(shanghai).insetBy(dx:0,dy:1),13,white(0.065),0.1)
  box(selected.insetBy(dx:1.5,dy:2.5),11.5,white(0.17))
  for (r,id) in [(beijing,WeatherCity.beijing),(shanghai,.shanghai)]{
   text(id.rawValue,r.midX,14,12,feed.city==id ? light:quiet,feed.city==id ? .semibold:.medium,.center)
  }
  text("Open-Meteo",124,15,10.5,quiet,.medium);sym("arrow.up.right",196,22,8,quiet)
  var stamp=feed.failed ? "暂不可用":"更新中…"
  if !feed.loading,let f=feed.forecast{
   stamp=feed.stale ? "缓存 "+Forecast.clock(f.current.time,"M/d HH:mm"):"北京时间 "+Forecast.clock(f.current.time)
  }
  text(stamp,304,15,10.5,quiet,.medium,.right)
  sym("arrow.clockwise",324,22,12,quiet)
  guard let f=feed.forecast else{
   sym(feed.failed ? "wifi.exclamationmark":"cloud.sun",176,89,25,quiet)
   text(feed.failed ? "天气暂不可用，点右上角重试":"正在读取"+feed.city.rawValue+"天气…",176,121,12.5,quiet,.medium,.center)
   return
  }
  let c=f.current,weather=Forecast.condition(c.weather_code,c.is_day)
  let temp=Forecast.degrees(c.temperature_2m)
  text(temp,18,temp.count>3 ? 46:41,temp.count>3 ? 31:37,light,.medium)
  sym(weather.icon,109,64,24)
  text(weather.label,137,44,14,light,.semibold)
  let high=Forecast.degrees(f.daily.temperature_2m_max[f.day]),low=Forecast.degrees(f.daily.temperature_2m_min[f.day])
  text("高 "+high+"  低 "+low,137,66,11.5,quiet,.medium)
  text("体感 "+Forecast.degrees(c.apparent_temperature),333,46,12,light,.medium,.right)
  text("湿度 \(c.relative_humidity_2m)%",333,66,11.5,quiet,.medium,.right)
  box(R(x:18,y:94,width:316,height:0.5),0,white(0.16))
  let h=f.hourly
  for (i,j) in f.nextHours.enumerated(){
   let x=38.5+CGFloat(i)*55
   let hour=Forecast.clock(h.time[j],"HH")
   text(hour=="00" ? "午夜":hour+"时",x,103,11,quiet,.medium,.center)
   sym(Forecast.condition(h.weather_code[j],h.is_day[j]).icon,x,131,14)
   text(Forecast.degrees(h.temperature_2m[j]),x,143,13.5,light,.semibold,.center,mono:true)
   if let n=h.precipitation_probability[j]{
    let t="\(n)%"
    let color=n>=40 ? light:quiet
    sym(n>=40 ? "drop.fill":"drop",x-(n<10 ? 10: n<100 ? 13:16),170,7.5,color)
    text(t,x+5,164,10,color,.medium,.center,mono:true)
   }
  }
 }
}
