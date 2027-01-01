import Foundation

// An isolated, top-frame-only view of the official transfer assistant.
// Never inspect cookies, storage, network requests or the QR image.
let transferPageScript = #"""
(() => {
 const css=document.createElement('style');
 css.textContent =
 'html:has(.login-scan__panel),body:has(.login-scan__panel),.page__login:has(.login-scan__panel){background:transparent!important;overflow:hidden!important;min-width:0!important;min-height:0!important}' +
 '.page__login:has(.login-scan__panel) .logo,.page__login:has(.login-scan__panel) .title,.page__login:has(.login-scan__panel) .footer{display:none!important}' +
 '.login-scan__panel{position:fixed!important;left:0!important;top:0!important;z-index:2;width:100%!important;height:100%!important;box-sizing:border-box!important;padding:12px 6px 6px!important;margin:0!important;border-radius:12px!important;overflow:auto!important}' +
 '.login-scan__panel .login-scan__title{font-size:14px!important}.login-scan__panel .qrcode{margin-top:10px!important;width:180px!important;height:180px!important}' +
 '.login-scan__panel .login-scan__extend{font-size:11px!important;margin-top:8px!important;color:#606060!important}';
 document.head.appendChild(css);
 const post = value => window.webkit.messageHandlers.islandTransfers.postMessage(value);
 const known=new WeakMap(),records=new Map();
 let sequence=0,last='',tick=0;
 function state(kind){if(kind!==last){post({kind});last=kind}}
 function read(){
  tick=0;
  const panel=document.querySelector('.chat-panel__body');
  if(!panel){
   if(document.querySelector('.login-scan__panel'))state('login');
   else if(document.querySelector('#pageRecommendBrowser')?.offsetHeight || document.querySelector('#pageUpgrade')?.offsetHeight)state('unavailable');
   return;
  }
  state('ready');
  const rows=Array.from(panel.querySelectorAll('.msg-item')).slice(-12);
  for(const row of rows){
   if(known.has(row))continue;
   const msg=row.querySelector('.msg-text'),file=row.querySelector('.msg-file'),photo=row.querySelector('.msg-image');
   let result;
   if(msg){
    const value=msg.innerText || msg.textContent || '';
    if(!value.trim()||value.length>524288)continue;
    result={kind:'text',value};
   }else if(file){
    const title=file.querySelector('.msg-file__title');
    const name=(title?.textContent||title?.title||'').trim();
    if(!name)continue;
    result={kind:'file',name:name.slice(0,256),info:(file.querySelector('.msg-file__desc')?.innerText||'').slice(0,40)};
   }else if(photo){
    const pic=photo.matches('img')?photo:photo.querySelector('img');
    if(pic && !pic.complete)continue;
    result={kind:'photo',name:'微信图片'};
    // Read only the displayed image. If cross-origin protected, keep a download card.
    if(pic && pic.naturalWidth>0 && pic.naturalHeight>0 && pic.naturalWidth*pic.naturalHeight<=9000000){
     try{
      const c=document.createElement('canvas');c.width=pic.naturalWidth;c.height=pic.naturalHeight;
      c.getContext('2d').drawImage(pic,0,0);
      const encoded=c.toDataURL('image/png');
      if(encoded.length<10000000)result.png=encoded.slice(22);
      c.width=c.height=0;
     }catch(_){}
    }
   }else continue;
   const key=String(++sequence);
   known.set(row,key);records.set(key,row);
   if(records.size>32)records.delete(records.keys().next().value);
   post({...result,key});
  }
 }
 function schedule(){if(!tick)tick=setTimeout(read,100)}
 new MutationObserver(schedule).observe(document.body,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:['class','src']});
 document.addEventListener('load',schedule,true);
 window.receiveIslandItem=key=>{
  const row=records.get(String(key));
  if(!row?.isConnected)return false;
  const action=row.querySelector('.status-download,.icon__download,a[download]');
  if(action){action.click();return true}
  const file=row.querySelector('.msg-file');
  if(file){file.click();return true}
  const pic=row.querySelector('.msg-image');
  if(!pic)return false;
  pic.click();
  let tries=0;
  const check=setInterval(()=>{
   const button=document.querySelector('.image-preview__operation .icon__download,.image-preview .icon__download,.image-preview__operation a[download]');
   if(button){clearInterval(check);button.click()}
   else if(++tries>=20)clearInterval(check);
  },250);
  return true
 };
 read();
})()
"""#
