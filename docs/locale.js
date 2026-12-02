(() => {
  const html = document.documentElement;
  const locales = ['en','uk','de','es','fr','it','pl','pt','ru','cs','hi','zh-Hans'];
  function match(value) {
    const tag = String(value || '').toLowerCase().replaceAll('_','-');
    const primary = tag.split('-')[0];
    return primary === 'zh' ? 'zh-Hans' : locales.includes(primary) ? primary : undefined;
  }
  const pref = key => { try { return localStorage.getItem(key); } catch { return null; } };
  const save = (key, value) => { try { localStorage.setItem(key, value); } catch {} };
  const address = new URL(location.href);
  const requested = match(address.searchParams.get('lang'));
  const legacy = /^#(uk|en)$/.test(address.hash) && html.dataset.entry === 'auto' ? address.hash.slice(1) : null;
  const browserLocale = [...(navigator.languages || []), navigator.language].map(match).find(Boolean) || 'en';
  const choiceKey = 'tacet-site-language-v2';
  const [savedBrowser, savedChoice] = (pref(choiceKey) || '').split(':');
  if (savedBrowser && savedBrowser !== browserLocale) save(choiceKey, '');
  const explicit = requested || legacy;
  if (explicit) save(choiceKey, browserLocale + ':' + explicit);
  const locale = explicit || (savedBrowser === browserLocale && match(savedChoice)) || browserLocale;
  const neutral = html.dataset.entry === 'auto';
  const needsLanguageParam = explicit && pref(choiceKey) !== browserLocale + ':' + explicit;
  if (neutral || html.lang !== locale || (requested && !needsLanguageParam) || legacy) {
    const page = html.dataset.page === 'index' ? '' : html.dataset.page + '.html';
    const target = new URL((neutral ? './' : '../') + locale + '/' + page, address);
    target.search = address.search;
    if (needsLanguageParam) target.searchParams.set('lang', locale);
    else target.searchParams.delete('lang');
    target.hash = legacy ? '' : address.hash;
    if (target.href !== location.href) { location.replace(target); return; }
  }
  if (['light','dark'].includes(pref('tacet-theme'))) html.dataset.theme = pref('tacet-theme');
  document.addEventListener('DOMContentLoaded', () => {
    const contents = document.querySelector('aside details');
    if (contents && matchMedia('(max-width: 760px)').matches) contents.open = false;
    const picker = document.querySelector('.lang');
    for (const link of picker.querySelectorAll('[data-choice]')) {
      const target = new URL(link.href);
      target.search = address.search;
      target.searchParams.set('lang', link.dataset.choice);
      target.hash = address.hash;
      link.href = target;
    }
    if (needsLanguageParam) {
      for (const link of document.querySelectorAll('a[href]:not([data-choice])')) {
        const url = new URL(link.href);
        if (url.origin === address.origin && url.pathname.startsWith(new URL('./', address).pathname)) {
          url.searchParams.set('lang', locale);
          link.href = url;
        }
      }
    }
    document.addEventListener('click', event => { if (!picker.contains(event.target)) picker.open = false; });
    document.addEventListener('keydown', event => { if(event.key === 'Escape' && picker.open){ picker.open=false;picker.querySelector('summary').focus(); } });
    const layout = document.querySelector('#layout-choice');
    if (layout) {
      const result = document.querySelector('[data-layout-result]');
      const updateResult = () => {
        result.lang = layout.value;
        result.textContent = layout.selectedOptions[0].dataset.result;
      };
      layout.hidden = false;
      document.querySelector('[data-layout-static]').hidden = true;
      layout.addEventListener('change', updateResult);
      updateResult();
    }
    const playFilm = document.querySelector('[data-play-film]');
    if (playFilm) playFilm.addEventListener('click', () => {
      const film = document.querySelector('#film video');
      film.play().catch(() => film.focus());
    });
    const theme = document.querySelector('.theme');
    theme.hidden = false;
    theme.addEventListener('click', () => { html.dataset.theme = html.dataset.theme === 'dark' ? 'light' : 'dark'; save('tacet-theme', html.dataset.theme); });
  });
})();
