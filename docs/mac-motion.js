/* Each scene runs once on entry. / Кожна сцена відтворюється один раз при появі. */
(() => {
  const page = document.querySelector('.mx-page');
  if (!page) return;
  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)');
  const scenes = Array.from(page.querySelectorAll('[data-mx-scene]'));
  const timeouts = new WeakMap();
  const seen = new WeakSet();
  function stop(scene) {
    clearTimeout(timeouts.get(scene));
    scene.removeAttribute('data-running');
  }
  function play(scene) {
    stop(scene);
    if (reduced.matches || scene.hidden) return;
    void scene.offsetWidth;
    scene.setAttribute('data-running', '');
    timeouts.set(scene, setTimeout(() => stop(scene), 3250));
  }
  const modes = page.querySelector('.mx-modes');
  const buttons = Array.from(modes.querySelectorAll('button'));
  const examples = scenes.filter(scene => scene.dataset.mode);
  function select(mode, animate) {
    buttons.forEach(button => button.setAttribute('aria-pressed', String(button.dataset.mxMode === mode)));
    for (const scene of examples) {
      scene.hidden = scene.dataset.mode !== mode;
      stop(scene);
      if (animate && !scene.hidden) {seen.add(scene); play(scene);}
    }
  }
  select('translate', false);
  modes.hidden = false;
  buttons.forEach(button => button.addEventListener('click', () => select(button.dataset.mxMode, true)));
  function preferences() {
    for (const scene of scenes) {
      if (reduced.matches) stop(scene);
      scene.querySelector('.mx-replay').hidden = reduced.matches;
    }
  }
  preferences();
  reduced.addEventListener('change', preferences);
  for (const scene of scenes) scene.querySelector('.mx-replay').addEventListener('click', () => play(scene));
  if ('IntersectionObserver' in window) {
    const observer = new IntersectionObserver(entries => {
      for (const {target, isIntersecting} of entries) {
        if (isIntersecting && !target.hidden && !seen.has(target)) {
          seen.add(target);
          play(target);
          observer.unobserve(target);
        }
      }
    }, {threshold: .4});
    scenes.forEach(scene => observer.observe(scene));
  }
})();
