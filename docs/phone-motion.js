(() => {
  const section = document.querySelector('[data-phone-motion]');
  if (!section) return;

  const choices = section.querySelector('.pm-languages');
  const stage = section.querySelector('.pm-stage');
  const text = section.querySelector('[data-pm-text]');
  const language = section.querySelector('[data-pm-language]');
  const keyboard = section.querySelector('.pm-keys img');
  const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');

  function demonstrate() {
    if (reduceMotion.matches) return;
    stage.classList.remove('pm-playing');
    void stage.offsetWidth;
    stage.classList.add('pm-playing');
  }

  choices.hidden = false;
  choices.addEventListener('change', event => {
    const choice = event.target;
    if (!choice.matches('input:checked')) return;
    language.textContent = choice.labels[0].textContent.trim();
    text.lang = choice.value;
    text.textContent = choice.dataset.translation;
    keyboard.src = choice.dataset.keyboard;
    demonstrate();
  });

  if ('IntersectionObserver' in window && !reduceMotion.matches) {
    const observer = new IntersectionObserver(entries => {
      if (entries.some(entry => entry.isIntersecting)) {
        demonstrate();
        observer.disconnect();
      }
    }, {threshold: 0.5});
    observer.observe(stage);
  }
})();
