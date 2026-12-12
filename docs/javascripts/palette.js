/* Follow the device preference until the reader chooses a palette. */
(() => {
  const system = window.matchMedia('(prefers-color-scheme: dark)');
  let choice;
  try { choice = localStorage.getItem('tip-board-palette'); } catch (_) { /* Storage is optional. */ }
  const isDark = () => choice === 'dark' || (choice !== 'light' && system.matches);
  const apply = () => {
    const dark = isDark();
    document.documentElement.dataset.tipBoardPalette = dark ? 'dark' : 'light';
    document.getElementById('tip-board-dark-palette').media = dark ? 'all' : 'not all';
    document.documentElement.style.colorScheme = dark ? 'dark' : 'light';
    const button = document.getElementById('tip-board-palette-toggle');
    if (button) {
      const label = dark ? 'Switch to light mode' : 'Switch to dark mode';
      button.setAttribute('aria-label', label);
      button.title = label;
      button.hidden = false;
    }
  };
  apply();
  system.addEventListener('change', apply);
  document.addEventListener('DOMContentLoaded', () => {
    apply();
    document.getElementById('tip-board-palette-toggle').addEventListener('click', () => {
      choice = isDark() ? 'light' : 'dark';
      try { localStorage.setItem('tip-board-palette', choice); } catch (_) { /* Storage is optional. */ }
      apply();
    });
    const navigation = document.getElementById('tip-board-navigation');
    if (navigation) {
      const wide = window.matchMedia('(min-width: 70em)');
      navigation.open = wide.matches;
      wide.addEventListener('change', () => { navigation.open = wide.matches; });
    }
  });
})();
