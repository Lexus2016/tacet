// Keep the one-time capability out of history and referrers before other scripts.
// Прибираємо одноразовий код з історії та посилань до запуску інших скриптів.
(() => {
  const key = 'tacet-connection-nonce-v1';
  const nonce = location.hash.slice(1);
  if (/^[A-Za-z0-9_-]{43}$/.test(nonce)) {
    window.tacetConnectionNonce = nonce;
    try { sessionStorage.setItem(key, nonce); } catch {}
  } else { try { window.tacetConnectionNonce = sessionStorage.getItem(key); } catch {} }
  if (location.hash) history.replaceState(null, '', location.pathname + location.search);
})();
