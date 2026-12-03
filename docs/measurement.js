// Advertising data is created only after optional consent. No third-party script.
// Рекламні дані створюються лише після добровільної згоди. Сторонніх скриптів немає.
(() => {
  if (typeof window.tacetPrivacy !== 'function') return;
  const api = 'https://tacetapi.murable.ai/v1/measurement/';
  const key = 'tacet-ad-visit-v1', revokeKey = 'tacet-ad-revocation-v1';
  const revokePrefix = 'tacet-ad-revocation-v2:';
  const version = '2026-12-03', day = 86400_000;
  const read = name => { try { return JSON.parse(localStorage.getItem(name)); } catch { return null; } };
  const write = (name,value) => { try { localStorage.setItem(name,JSON.stringify(value)); return true; } catch { return false; } };
  const remove = name => { try { localStorage.removeItem(name); } catch {} };
  const allowed = () => window.tacetPrivacy?.() === true;
  const canonical = document.querySelector('link[rel=canonical]')?.href;
  const connection = document.documentElement.dataset.page === 'connect';
  let pageSent = false;
  let flushing = false, retryTimer, retryDelay = 1000;
  const unsaved = new Set();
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
    if (value?.withdrawal || unsaved.has(value?.id)) {
      if (!queueRevoke(value.id)) return null;
      remove(key); value = null;
    }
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
  function queueRevoke(visitorID) {
    unsaved.add(visitorID);
    if (read(revokePrefix + visitorID)?.visitorID === visitorID) return true;
    return write(revokePrefix + visitorID, {visitorID});
  }
  function pendingRevokes() {
    const pending = new Set(unsaved), legacy = read(revokeKey), active = read(key);
    if (typeof legacy === 'string') pending.add(legacy);
    if (active?.withdrawal) pending.add(active.id);
    try {
      for (let i=0; i<localStorage.length; i++) {
        const name = localStorage.key(i);
        if (name?.startsWith(revokePrefix)) {
          const value = read(name);
          if (value?.visitorID && name === revokePrefix + value.visitorID) pending.add(value.visitorID);
        }
      }
    } catch {}
    return pending;
  }
  async function flushRevoke() {
    if (flushing) return;
    flushing = true;
    clearTimeout(retryTimer);
    const attempted = new Set();
    try {
      // Separate keys prevent tabs from overwriting one another's withdrawals.
      // Окремі ключі захищають відкликання від перезапису іншими вкладками.
      for (;;) {
        const visitorID = [...pendingRevokes()].find(id => !attempted.has(id));
        if (!visitorID) break;
        attempted.add(visitorID);
        queueRevoke(visitorID);
        try {
          const result = await post('revoke',{visitorID});
          if (result?.ok !== true) continue;
          if (read(revokePrefix + visitorID)?.visitorID === visitorID) remove(revokePrefix + visitorID);
          if (read(revokeKey) === visitorID) remove(revokeKey);
          const active = read(key);
          if (active?.id === visitorID) remove(key);
          unsaved.delete(visitorID);
        } catch {}
      }
    } finally {
      flushing = false;
      if (pendingRevokes().size) {
        retryTimer = setTimeout(flushRevoke, retryDelay);
        retryDelay = Math.min(retryDelay * 2, 60000);
      } else retryDelay = 1000;
    }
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
      if(value?.id) {
        if (queueRevoke(value.id)) remove(key);
        else write(key,{id:value.id,withdrawal:true});
      }
      pageSent=false; flushRevoke();
    }
  }
  window.addEventListener('tacet:privacy',changed);
  window.addEventListener('online',()=>{flushRevoke();changed();});
  window.addEventListener('storage',eventObject=>{
    if (eventObject.key === revokeKey || eventObject.key?.startsWith(revokePrefix)) flushRevoke();
  });
  document.addEventListener('click',eventObject=>{
    const anchor=eventObject.target.closest('a[href]');
    if (anchor && /^https:\/\/github\.com\/Lexus2016\/tacet\/releases\/download\/[^/]+\/Tacet-[^/]+\.dmg$/.test(anchor.href)) event('MacDownloadClick');
  });
  if(connection) {
    const confirm=document.querySelector('[data-connect-confirm]'), skip=document.querySelector('[data-connect-skip]'), status=document.querySelector('[data-connect-status]');
    if (!allowed()) { confirm.disabled=true; status.textContent=status.dataset.unavailable; }
    const finish=()=>{try{sessionStorage.removeItem('tacet-connection-nonce-v1');}catch{} window.tacetConnectionNonce=null;};
    confirm.addEventListener('click',async()=>{
      if(!allowed()) {confirm.disabled=true;status.textContent=status.dataset.unavailable;return;}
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
