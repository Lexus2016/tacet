// Advertising data is created only after optional consent. No third-party script.
// Рекламні дані створюються лише після добровільної згоди. Сторонніх скриптів немає.
(() => {
  const api = 'https://tacetapi.murable.ai/v1/measurement/';
  const key = 'tacet-ad-visit-v1', revokeKey = 'tacet-ad-revocation-v1';
  const version = '2026-12-03', day = 86400_000;
  const read = name => { try { return JSON.parse(localStorage.getItem(name)); } catch { return null; } };
  const write = (name,value) => { try { localStorage.setItem(name,JSON.stringify(value)); return true; } catch { return false; } };
  const remove = name => { try { localStorage.removeItem(name); } catch {} };
  const allowed = () => window.tacetPrivacy?.() === true;
  const canonical = document.querySelector('link[rel=canonical]')?.href;
  const connection = document.documentElement.dataset.page === 'connect';
  let pageSent = false;
  const uuid = () => globalThis.crypto?.randomUUID?.();
  async function post(path,body) {
    const response = await fetch(api+path,{method:'POST',headers:{'Content-Type':'application/json'},
      body:JSON.stringify(body),credentials:'omit',referrerPolicy:'no-referrer',keepalive:true,signal:AbortSignal.timeout(10000)});
    if (!response.ok) throw Error('measurement_unavailable');
    return response.json();
  }
  function visit() {
    if (!allowed()) return null;
    let value = read(key);
    if (!value || value.expires < Date.now() || !/^[a-f0-9-]{36}$/i.test(value.id)) {
      const id = uuid(); if (!id) return null;
      value = {id,expires:Date.now()+30*day,attribution:{}};
    }
    const query = new URL(location.href).searchParams;
    const click = query.get('fbclid');
    if (click && /^[A-Za-z0-9_-]{1,500}$/.test(click) && value.click !== click) {
      value.click = click; value.attribution = {fbc:'fb.1.'+Date.now()+'.'+click};
    }
    for (const name of ['utm_source','utm_medium','utm_campaign','utm_term','utm_content','utm_id']) {
      const text = query.get(name);
      if (text && /^[\p{L}\p{N}_.: -]{1,200}$/u.test(text)) value.attribution[name] = text;
    }
    return write(key,value) ? value : null;
  }
  async function flushRevoke() {
    const visitorID = read(revokeKey);
    if (!visitorID) return;
    try { await post('revoke',{visitorID}); if(read(revokeKey)===visitorID) remove(revokeKey); } catch {}
  }
  function event(name) {
    const value=visit(), eventID=uuid(); if(!value || !eventID || connection) return;
    post('site',{visitorID:value.id,eventID,consent:true,version,name,page:canonical,attribution:value.attribution}).catch(()=>{});
  }
  function changed() {
    if (allowed()) {
      if(!pageSent) { pageSent=true; event('PageView'); }
    } else {
      const value=read(key);
      if(value?.id) write(revokeKey,value.id);
      remove(key); pageSent=false; flushRevoke();
    }
  }
  window.addEventListener('tacet:privacy',changed);
  window.addEventListener('online',()=>{flushRevoke();changed();});
  document.addEventListener('click',eventObject=>{
    const anchor=eventObject.target.closest('a[href]');
    if (anchor && /^https:\/\/github\.com\/Lexus2016\/tacet\/releases\/download\/[^/]+\/Tacet-[^/]+\.dmg$/.test(anchor.href)) event('MacDownloadClick');
  });
  if(connection) {
    const confirm=document.querySelector('[data-connect-confirm]'), skip=document.querySelector('[data-connect-skip]'), status=document.querySelector('[data-connect-status]');
    const finish=()=>{try{sessionStorage.removeItem('tacet-connection-nonce-v1');}catch{} window.tacetConnectionNonce=null;};
    confirm.addEventListener('click',async()=>{
      if(!allowed()) {document.querySelector('.connection-privacy').click();return;}
      const value=visit(),nonce=window.tacetConnectionNonce;
      if(!value || !nonce) {status.textContent=status.dataset.failure;return;}
      confirm.disabled=true;skip.disabled=true;
      try {await post('claim',{nonce,visitorID:value.id,consent:true,version,attribution:value.attribution});finish();status.textContent=status.dataset.success;}
      catch {status.textContent=status.dataset.failure;confirm.disabled=false;skip.disabled=false;}
    });
    skip.addEventListener('click',()=>{finish();confirm.disabled=true;skip.disabled=true;status.textContent=status.dataset.success;});
  }
  flushRevoke();changed();
})();
