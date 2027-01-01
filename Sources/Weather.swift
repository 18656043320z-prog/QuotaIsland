import AppKit

enum WeatherCity: String, CaseIterable {
 case beijing="北京", shanghai="上海"
 var cacheKey:String { "forecast-v1."+rawValue }
 var site:String { self == .beijing ? "北京市区":"上海市区" }
 var url:URL {
  let coordinates=self == .beijing ? "latitude=39.9042&longitude=116.4074":"latitude=31.2304&longitude=121.4737"
  return URL(string:"https://api.open-meteo.com/v1/forecast?"+coordinates+"&timezone=Asia%2FShanghai&timeformat=unixtime&forecast_days=2&current=temperature_2m,apparent_temperature,weather_code,is_day,relative_humidity_2m&hourly=temperature_2m,weather_code,is_day,precipitation_probability&daily=temperature_2m_max,temperature_2m_min")!
 }
}

struct Forecast: Decodable {
 struct Current: Decodable {
  let time:Double, temperature_2m:Double, apparent_temperature:Double, weather_code:Int, is_day:Int, relative_humidity_2m:Int
 }
 struct Hourly: Decodable {
  let time:[Double], temperature_2m:[Double?], weather_code:[Int?], is_day:[Int?], precipitation_probability:[Int?]
 }
 struct Daily: Decodable {
  let time:[Double], temperature_2m_max:[Double?], temperature_2m_min:[Double?]
 }
 let current:Current, hourly:Hourly, daily:Daily
 static let beijing=TimeZone(identifier:"Asia/Shanghai")!
 static func clock(_ unix:Double, _ format:String="HH:mm")->String {
  let f=DateFormatter();f.locale=Locale(identifier:"zh_CN");f.timeZone=beijing;f.dateFormat=format
  return f.string(from:Date(timeIntervalSince1970:unix))
 }
 static func degrees(_ n:Double?)->String {
  guard let n=n,abs(n)<160 else{return "—"}
  return String(Int(n.rounded())).replacingOccurrences(of:"-",with:"−")+"°"
 }
 var nextHours:[Int] {Array(hourly.time.indices.filter{hourly.time[$0]>current.time}.prefix(6))}
 var day:Int{daily.time.lastIndex(where:{$0<=current.time}) ?? 0}
 static func parse(_ data:Data) -> Self? {
  guard data.count<160000,let f=try? JSONDecoder().decode(Self.self,from:data) else{return nil}
  let h=f.hourly,d=f.daily,n=h.time.count
  guard [h.temperature_2m.count,h.weather_code.count,h.is_day.count,h.precipitation_probability.count].allSatisfy({$0==n}),
        !d.time.isEmpty,d.temperature_2m_min.count==d.time.count,d.temperature_2m_max.count==d.time.count,
        abs(f.current.temperature_2m)<100, f.nextHours.count==6 else{return nil}
  return f
 }
 static func condition(_ code:Int?,_ day:Int?) -> (label:String,icon:String) {
  let sun=day == 1
  switch code ?? -1 {
  case 0: return ("晴",sun ? "sun.max.fill":"moon.stars.fill")
  case 1,2: return (code==1 ? "少云":"多云",sun ? "cloud.sun.fill":"cloud.moon.fill")
  case 3: return ("阴","cloud.fill")
  case 45,48: return ("雾","cloud.fog.fill")
  case 51,53,55: return ("毛毛雨","cloud.drizzle.fill")
  case 56,57,66,67: return ("冻雨","cloud.sleet.fill")
  case 61,63,65: return (code==61 ? "小雨":code==63 ? "中雨":"大雨",code==65 ? "cloud.heavyrain.fill":"cloud.rain.fill")
  case 71,73,75,77: return ("降雪","cloud.snow.fill")
  case 80...82: return ("阵雨","cloud.rain.fill")
  case 85,86: return ("阵雪","cloud.snow.fill")
  case 95...99: return (code==96 || code==99 ? "雷暴冰雹":"雷雨","cloud.bolt.rain.fill")
  default: return ("—","questionmark.circle")
  }
 }
}

// Only city-centre coordinates go to the forecast service. Never access Core Location.
final class WeatherFeed {
 private static let session:URLSession = {
  let c=URLSessionConfiguration.ephemeral
  c.urlCache=nil;c.httpCookieStorage=nil;c.urlCredentialStorage=nil;c.httpShouldSetCookies=false
  c.timeoutIntervalForRequest=12;c.timeoutIntervalForResource=20
  return URLSession(configuration:c)
 }()
 static func request(_ city:WeatherCity, done:@escaping(Data?)->Void)->URLSessionDataTask {
  let task=session.dataTask(with:city.url){ data,response,_ in
   let valid=(response as? HTTPURLResponse)?.statusCode==200 && response?.url?.host=="api.open-meteo.com"
   DispatchQueue.main.async{done(valid ? data:nil)}
  }
  task.resume()
  return task
 }
 private(set) var city=WeatherCity(rawValue:UserDefaults.standard.string(forKey:"weatherCity") ?? "") ?? .beijing
 private(set) var forecast:Forecast?
 private(set) var failed=false
 private var tasks=[WeatherCity:URLSessionDataTask]()
 private var attempts=[WeatherCity:Date]()
 var changed:(()->Void)?
 var loading:Bool {tasks[city] != nil}
 var stale:Bool {failed || (forecast.map{Date().timeIntervalSince1970-$0.current.time>3600} ?? false)}
 init(){restore()}
 private func restore(){
  forecast=UserDefaults.standard.data(forKey:city.cacheKey).flatMap{Forecast.parse($0)}
  failed=false
 }
 func choose(_ next:WeatherCity){
  guard next != city else{return}
  city=next
  if !testing{UserDefaults.standard.set(city.rawValue,forKey:"weatherCity")}
  restore();changed?();refresh()
 }
 func pause(){
  for (id,task) in tasks{task.cancel();attempts[id]=nil}
  tasks.removeAll()
 }
 func refresh(force:Bool=false){
  guard !testing,!loading else{return}
  let id=city,now=Date()
  if let last=attempts[id],now>=last,now.timeIntervalSince(last)<(force ? 5:300){return}
  if !force,let saved=UserDefaults.standard.object(forKey:id.cacheKey+".fetched") as? Date,
     let f=forecast,now>=saved,now.timeIntervalSince(saved)<1800,
     now.timeIntervalSince1970-f.current.time<3600,
     Forecast.clock(now.timeIntervalSince1970,"yyyyMMdd")==Forecast.clock(f.current.time,"yyyyMMdd"){return}
  attempts[id]=now
  tasks[id]=Self.request(id){[weak self] data in
   guard let self=self,self.attempts[id]==now else{return}
   self.tasks[id]=nil
   if let data=data,let f=Forecast.parse(data),abs(Date().timeIntervalSince1970-f.current.time)<5400 {
    UserDefaults.standard.set(data,forKey:id.cacheKey)
    UserDefaults.standard.set(Date(),forKey:id.cacheKey+".fetched")
    if self.city==id{self.forecast=f;self.failed=false}
   }else if self.city==id{self.failed=true}
   if self.city==id{self.changed?()}
  }
  changed?()
 }
}
