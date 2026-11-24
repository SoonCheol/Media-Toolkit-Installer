const buttons = document.querySelectorAll('[data-tab]');
const frames = document.querySelectorAll('iframe');
for (const button of buttons) {
  button.addEventListener('click', () => {
    for (const peer of buttons) peer.setAttribute('aria-pressed', String(peer === button));
    for (const frame of frames) frame.hidden = frame.title !== button.dataset.tab;
  });
}
