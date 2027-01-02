import Foundation
import Darwin

final class PhoneInbox:PhoneReceiving {
 enum Item {case text(String),file(URL)}
 struct Status {
  var count=0
  var percent:Int?
 }
 let nonce=UUID().uuidString.replacingOccurrences(of:"-",with:"")
 private let folder:URL
 private let received:(Item)->Void
 private let lock=NSLock()
 private var state=Status(),closed=false
 private var total=0
 var status:Status {lock.lock();defer{lock.unlock()};return state}
 init(folder:URL,received:@escaping (Item)->Void){self.folder=folder;self.received=received}
 func cancel(){lock.lock();closed=true;lock.unlock()}

 private func safeName(_ encoded:String?)->String? {
  guard let name=encoded?.removingPercentEncoding,!name.isEmpty,name.utf8.count<=220,
        name==name.trimmingCharacters(in:.whitespacesAndNewlines),!name.hasPrefix("."),!name.hasSuffix("."),
        name.rangeOfCharacter(from:CharacterSet.controlCharacters.union(CharacterSet(charactersIn:"/\\:")))==nil else{return nil}
  return name
 }

 func accept(_ fd:Int32,headers:[String:String],initial:Data,started:()->Void)->String {
  let bad="400 Bad Request",full="507 Insufficient Storage",denied="403 Forbidden"
  let isFile=headers["x-island-kind"]=="file"
  let name=safeName(headers["x-island-name"])
  guard (isFile ? name != nil:headers["x-island-kind"]=="text"),
        let raw=headers["content-length"],raw.utf8.allSatisfy({(48...57).contains($0)}),
        let length=Int(raw),length>=initial.count,length>0 else{return bad}
  lock.lock()
  guard !closed,state.percent==nil else{lock.unlock();return "409 Conflict"}
  guard state.count<12,length<=16*1024*1024*1024-total,isFile || length<=1024*1024 else{lock.unlock();return "413 Payload Too Large"}
  state.percent=0;lock.unlock()
  defer{lock.lock();state.percent=nil;lock.unlock()}

  var dir:Int32 = -1,file:Int32 = -1
  let tmp=".island-"+UUID().uuidString+".part"
  defer{
   if file>=0{close(file);unlinkat(dir,tmp,0)}
   if dir>=0{close(dir)}
  }
  if isFile {
   do{try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
   catch{return denied}
   dir=open(folder.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)
   guard dir>=0 else{return denied}
   var volume=statfs()
   guard fstatfs(dir,&volume)==0,Int64(volume.f_bavail)*Int64(volume.f_bsize)>Int64(length)+536870912 else{return full}
   file=openat(dir,tmp,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
   guard file>=0 else{return errno==ENOSPC ? full:denied}
  }

  started()
  var text=Data(),done=0
  let deadline=ProcessInfo.processInfo.systemUptime+3600
  let buffer=UnsafeMutableRawPointer.allocate(byteCount:262144,alignment:16)
  defer{buffer.deallocate()}
  initial.copyBytes(to:buffer.assumingMemoryBound(to:UInt8.self),count:initial.count)
  while done<length {
   var n=done==0 ? initial.count:0
   if n==0 {
    n=recv(fd,buffer,min(length-done,262144),0)
    if n<0 && errno==EINTR{continue}
    guard n>0 else{return "408 Request Timeout"}
   }
   if isFile {
    var pos=0
    while pos<n {
     let result=Darwin.write(file,buffer.advanced(by:pos),n-pos)
     if result<0 && errno==EINTR{continue}
     guard result>0 else{return full}
     pos+=result
    }
   }else{text.append(buffer.assumingMemoryBound(to:UInt8.self),count:n)}
   done+=n
   lock.lock();let stop=closed;state.percent=done*100/length;lock.unlock()
   guard !stop,ProcessInfo.processInfo.systemUptime<deadline else{return "408 Request Timeout"}
  }
  // Keep the temporary file private until all bytes arrive. Link atomically, never replace.
  if isFile {
   let mark="0081;"+String(Int(Date().timeIntervalSince1970),radix:16)+";QuotaIsland;"+UUID().uuidString
   guard mark.withCString({fsetxattr(file,"com.apple.quarantine",$0,strlen($0),0,0)})==0 else{return denied}
   guard fsync(file)==0 else{return full}
  }
  lock.lock();defer{lock.unlock()}
  guard !closed else{return "410 Gone"}
  let item:Item
  if isFile,let name=name {
   let base=(name as NSString).deletingPathExtension,ext=(name as NSString).pathExtension
   var output:URL?
   for i in 1...999 {
    let leaf=i==1 ? name:base+" (\(i))"+(ext.isEmpty ? "":"."+ext)
    if linkat(dir,tmp,dir,leaf,0)==0{output=folder.appendingPathComponent(leaf,isDirectory:false);break}
    if errno != EEXIST{return errno==ENOSPC ? full:denied}
   }
   guard let url=output else{return "409 Conflict"}
   item = .file(url)
  }else{
   guard let value=String(data:text,encoding:.utf8),!value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return bad}
   item = .text(value)
  }
  state.count+=1;total+=length
  DispatchQueue.main.async{[received] in received(item)}
  return "201 Created"
 }
}

extension PhoneInbox {
 var html:String {#"""
<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>额度岛 · 传到 Mac</title>
<style>
*{box-sizing:border-box}body{margin:0;background:radial-gradient(ellipse at 95% 0,#345064,transparent 60%),linear-gradient(140deg,#132938,#101421);min-height:100vh;color:#f6fbff;font:16px/1.5 system-ui}
main{margin:auto;max-width:490px;padding:8vh 20px 32px}h1{font-size:31px;margin:6px 0 22px;font-weight:650}small,p{color:#cadcea;font-size:13px}section{border-radius:26px;background:#ffffff0d;border:1px solid #ffffff26;padding:16px}
textarea{width:100%;resize:vertical;border:0;border-radius:15px;background:#070f1d52;min-height:116px;font:inherit;color:inherit;padding:13px}textarea::placeholder{color:#c0d2e4}
div{display:flex;gap:10px;margin:10px 0}button{border:0;font:600 15px system-ui;background:#ffffff17;color:inherit;border-radius:15px;min-height:48px;flex:1}button:active{opacity:.65}#send{background:#e2f3ff;color:#10283d;width:100%;font-size:17px;margin-top:10px;min-height:52px}button:disabled{opacity:.5}
#queue{font-size:14px;overflow-wrap:anywhere;padding:0;margin:0;list-style:none}li{display:flex;align-items:center;border-bottom:1px solid #ffffff18;padding:7px 0;gap:10px}span{flex:1}li button{flex:none;min-height:36px;width:36px;border-radius:50%;font-size:18px}progress{width:100%;accent-color:#cbe9ff}#state{overflow-wrap:anywhere;font-size:15px}p{line-height:1.8;margin:15px 4px}
</style>
<main><small>额度岛　/　暂存站</small><h1>传到 Mac</h1>
<section><textarea id="text" placeholder="在这里输入或粘贴文字" aria-label="发送文字" autocomplete="off"></textarea>
<input type="file" hidden multiple accept="image/*,video/*" id="album"><input type="file" hidden multiple id="files">
<div><button id="media">照片和视频</button><button id="pick">选择文件</button></div>
<ul id="queue"></ul><progress id="bar" value="0" max="100" hidden></progress>
<button id="send" disabled>发送到 Mac</button></section>
<p id="state" role="status" aria-live="polite">扫码后可连续发送。传输时请保持此页在前台。</p>
<p>文字放入暂存站，文件保存到 Mac「下载 / 额度岛收件」。每个码最多 12 项，共 16 GiB。<br>仅在可信 Wi-Fi 使用，传输未加密。用完请在 Mac 上关闭二维码。</p></main>
<script nonce="\#(nonce)">
'use strict';
const $=id=>document.getElementById(id), msg=s=>$('state').textContent=s;
let queue=[],busy=false,done=0;
function render(){
 const n=queue.length+Number(!!$('text').value.trim());
 for(const id of ['media','pick','text'])$(id).disabled=busy;
 $('send').disabled=busy||!n;$('send').textContent=busy?'正在发送…':'发送到 Mac'+(n?' · '+n+' 项':'');
 $('queue').replaceChildren();
 queue.forEach((f,i)=>{
  const row=document.createElement('li'),label=document.createElement('span'),remove=document.createElement('button');
  label.textContent=f.name+' · '+(f.size<1048576?Math.ceil(f.size/1024)+' KB':(f.size/1048576).toFixed(1)+' MB');
  remove.textContent='×';remove.setAttribute('aria-label','移除 '+f.name);remove.disabled=busy;
  remove.onclick=()=>{queue.splice(i,1);render()};row.append(label,remove);$('queue').append(row);
 });
}
for(const [button,input] of [['media','album'],['pick','files']]){
 $(button).onclick=()=>$(input).click();
 $(input).onchange=()=>{const batch=Array.from($(input).files);$(input).value='';
 if(done+queue.length+batch.length>12)return msg('选得太多了，本次还能添加 '+(12-done-queue.length)+' 个文件。');
 queue.push(...batch);render();msg('确认后点「发送到 Mac」。')};
}
$('text').oninput=render;
function send(data,file){
 return new Promise((resolve,reject)=>{
 const req=new XMLHttpRequest();req.open('POST',location.pathname.replace(/\/$/,'')+'/send');
 req.setRequestHeader('X-Island-Kind',file?'file':'text');
 if(file)req.setRequestHeader('X-Island-Name',encodeURIComponent(file.name));
 $('bar').value=0;
 req.upload.onprogress=e=>{if(e.lengthComputable)$('bar').value=100*e.loaded/e.total};
 req.onerror=()=>reject('连接中断，请检查 Wi-Fi 和 Mac 上的二维码。');
 req.onload=()=>req.status===201?resolve():reject(({400:'内容为空或文件名不支持，请检查后重试。',403:'请检查额度岛的下载文件夹权限，或用系统浏览器重新扫码。',409:'Mac 正在接收其他文件，请稍后重试。',413:'超出接收上限，请缩短文字或重新开码。',507:'Mac 磁盘可用空间不足。'})[req.status]||'请在 Mac 上重新打开「传入」并扫码。');
 req.send(data);
 });
}
$('send').onclick=async()=>{
 if(busy)return;
 const value=$('text').value,hasText=!!value.trim(),n=queue.length+Number(hasText);
 if(n+done>12)return msg('本次还可发送 '+(12-done)+' 项，或在 Mac 上重新开码。');
 let sent=0;busy=true;render();$('bar').hidden=false;
 try{
 if(hasText){msg('正在发送文字…');await send(new Blob([value]));$('text').value='';sent++;done++}
 while(queue.length){
 const file=queue[0];msg('正在发送 '+(sent+1)+' / '+n+' · '+file.name);
 await send(file,file);queue.shift();sent++;done++;render();
 }
 msg('已送达 '+sent+' 项。点 Mac 二维码旁的 ×，回到暂存站。');
 }catch(err){msg((sent?'已送达 '+sent+' 项。':'')+String(err))}
 finally{busy=false;$('bar').hidden=true;render()}
};
render();
</script></html>
"""#}
}
