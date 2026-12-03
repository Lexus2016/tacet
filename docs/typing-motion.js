(() => {
  const section = document.querySelector('#keyboard-suggestions');
  if (!section) return;
  const modes = [...section.querySelectorAll('[data-tk-mode]')];
  const panels = [...section.querySelectorAll('.tk-case')];
  const preference = matchMedia('(prefers-reduced-motion: reduce)');
  let animations = [];
  let activeIndex = 0;

  function stopMotion() {
    animations.forEach(animation => animation.cancel());
    animations = [];
  }

  function showTyping(panel) {
    if (preference.matches || !panel.animate) return;
    const run = (element, frames, options) => {
      animations.push(element.animate(frames, {...options, fill:'backwards'}));
    };
    const letters = Math.min(7, panel.dataset.tkBefore.trim().length);
    run(panel.querySelector('.tk-display span'),
        [{clipPath:'inset(0 100% 0 0)'},{clipPath:'inset(0 0 0 0)'}],
        {duration:480,easing:`steps(${letters},end)`});
    run(panel.querySelector('.tk-display i'),[{opacity:0},{opacity:1}],{duration:480});
    run(panel.querySelector('.tk-suggestions'),
        [{opacity:0,transform:'translateY(3px)'},{opacity:1,transform:'none'}],
        {duration:200,delay:260});
  }

  function activate(index, animate) {
    stopMotion();
    activeIndex = index;
    panels.forEach((panel, i) => { panel.hidden = i !== index; });
    modes.forEach((mode, i) => { mode.setAttribute('aria-pressed', String(i === index)); });
    const panel = panels[index];
    panel.querySelector('.tk-display span').textContent = panel.dataset.tkBefore;
    panel.classList.remove('tk-done');
    panel.querySelector('.tk-suggestions').hidden = false;
    panel.querySelector('.tk-retry').hidden = true;
    if (animate) showTyping(panel);
  }
  modes.forEach((mode, i) => mode.addEventListener('click', () => activate(i, true)));
  panels.forEach((panel, i) => {
    const retry = panel.querySelector('.tk-retry');
    for (const chip of panel.querySelectorAll('[data-tk-word]')) {
      chip.addEventListener('click', () => {
        stopMotion();
        panel.querySelector('.tk-display span').textContent = panel.dataset.tkPrefix + chip.dataset.tkWord;
        panel.classList.add('tk-done');
        panel.querySelector('.tk-suggestions').hidden = true;
        retry.hidden = false;
        retry.focus({preventScroll:true});
      });
    }
    retry.addEventListener('click', () => {
      activate(i, true);
      panel.querySelector('.tk-pick').focus({preventScroll:true});
    });
  });
  activate(0, false);
  section.querySelector('.tk-modes').hidden = false;
  section.querySelector('.tk-stage').hidden = false;
  section.querySelector('.tk-fallback').hidden = true;
  if ('IntersectionObserver' in window) {
    const observer = new IntersectionObserver(entries => {
      if (!entries.some(entry => entry.isIntersecting)) return;
      if (!panels[activeIndex].classList.contains('tk-done')) showTyping(panels[activeIndex]);
      observer.disconnect();
    }, {threshold:.35});
    observer.observe(section.querySelector('.tk-stage'));
  }
})();
