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
 // Only a paper-plane click supplies a payload. Login and delivery stay with the page.
 const outgoingRows=new WeakSet();
 const watched=new Set();
 let sending=null;
 window.sendIslandItem=async(item,ticket,localTest)=>{
  if(window!==window.top || !(location.origin==='https://filehelper.weixin.qq.com' || (localTest && location.href==='about:blank')))return 'unsupported';
  const body=document.querySelector('.chat-panel .chat-panel__body');
  if(!body || document.querySelector('.login-scan__panel')?.offsetHeight || sending || (!navigator.onLine && !localTest))return 'unsupported';
  const input=document.querySelector('.chat-panel input#btnFile[type=file]');
  const field=document.querySelector('.chat-panel textarea.chat-panel__input-container');
  const button=document.querySelector('.chat-panel .chat-send__button');
  const {kind,value,mime,name,video}=item;
  let url='',file;
  if(kind==='text'){
   if(!field || !button || field.disabled || !value.trim() || value.length>2049)return 'unsupported';
   if(field.value)return 'draft';
  }else{
   if(!input || input.disabled || input.files.length)return 'unsupported';
   if(kind==='image'){
    const ext={'image/png':'png','image/jpeg':'jpg','image/gif':'gif'}[mime];
    if(!ext || value.length>27962028)return 'unsupported';
    url='data:'+mime+';base64,'+value;
    file=new File([Uint8Array.fromBase64 ? Uint8Array.fromBase64(value) : Uint8Array.from(atob(value),c=>c.charCodeAt(0))],'Image-'+ticket.slice(0,8)+'.'+ext,{type:mime});
   }else if(kind==='document'){
    file=new File([value],name,{type:'text/plain;charset=utf-8'});
   }else if(kind!=='file')return 'unsupported';
  }
  return await new Promise(resolve=>{
   const timer=setTimeout(()=>finish('unknown'),14000);
   function finish(status){
    if(sending?.finish!==finish)return;
    clearTimeout(timer);sending=null;resolve(status);
   }
   sending={kind,name,video,url,text:kind==='text'?value:null,finish,before:new WeakSet(body.querySelectorAll('.msg-item'))};
   try{
    if(kind==='text'){
     const update=v=>{field.value=v;field.dispatchEvent(new Event('input',{bubbles:true}))};
     update(value);
     queueMicrotask(()=>{
      if(sending?.finish!==finish)return;
      if(field.value!==value || button.classList.contains('chat-send__button__disabled')){
       if(field.value===value)update('');
       finish('unsupported');return;
      }
      button.click();
      setTimeout(()=>{
       if(sending?.finish===finish && field.value===value){update('');finish('unknown')}
      },900);
     });
    }else if(kind==='file'){
     input.click();
    }else{
     const transfer=new DataTransfer();transfer.items.add(file);input.files=transfer.files;
     if(input.files.length!==1){finish('unsupported');return}
     input.dispatchEvent(new Event('change',{bubbles:true}));
     if(input.files.length){input.value='';finish('unsupported')}
    }
   }catch(_){finish('unknown')}
  });
 };
 function matchesSent(row,job){
  if(job.kind==='image')return row.querySelector('.msg-image img, img.msg-image')?.src===job.url;
  if(job.kind==='text'){
   const msg=row.querySelector('.msg-text');
   if(!msg)return false;
   const normalize=v=>v.replace(/\s+/g,' ').trim();
   return [msg.innerText,msg.textContent].some(t=>t && normalize(t)===normalize(job.text));
  }
  if(job.video && row.querySelector('.msg-video-preview__container'))return true;
  const file=row.querySelector('.msg-file__title');
  if(!file)return false;
  const expected=job.name.normalize();
  return [file.title,file.textContent].some(v=>{
   if(!v)return false;
   const name=v.normalize();
   if(name===expected)return true;
   const parts=name.split(/\.\.\.|…/);
   return parts.length===2 && parts[0] && parts[1] && expected.startsWith(parts[0]) && expected.endsWith(parts[1]);
  });
 }
 function trackSent(panel){
  for(const item of watched){
   if(!item.isConnected)watched.delete(item);
   else if(item.querySelector('.status-fail')){watched.delete(item);post({kind:'sendFailed'})}
  }
  if(!sending)return;
  for(const item of Array.from(panel.querySelectorAll('.msg-item')).reverse()){
   if(sending.before.has(item) || !matchesSent(item,sending))continue;
   outgoingRows.add(item);
   const failed=!!item.querySelector('.status-fail');
   if(!failed){
    watched.add(item);
    setTimeout(()=>watched.delete(item),90000);
   }
   sending.finish(failed?'failed':'submitted');
   break;
  }
 }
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
  trackSent(panel);
  const rows=Array.from(panel.querySelectorAll('.msg-item')).slice(-12);
  for(const row of rows){
   if(known.has(row)||outgoingRows.has(row))continue;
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
