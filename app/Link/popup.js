async function initialize() {
  const status = document.getElementById('status');
  const fields = ['url', 'title'].map(key => ({
    key,
    text: document.getElementById(key + '-text'),
    button: document.getElementById('copy-' + key + '-btn')
  }));
  let tab;
  try {
    [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  } catch {
    status.textContent = '현재 탭 정보를 불러오지 못했습니다.';
  }

  for (const { key, text, button } of fields) {
    const value = tab?.[key] || '';
    text.textContent = value || '정보 없음';
    button.disabled = !value;
    button.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(value);
        status.textContent = key === 'url' ? 'URL을 복사했습니다.' : '제목을 복사했습니다.';
      } catch {
        status.textContent = '자동 복사에 실패했습니다. 필드의 텍스트를 선택해 Ctrl+C를 누르세요.';
      }
    });
    text.addEventListener('keydown', event => {
      if (!value || !(event.ctrlKey || event.metaKey) || event.key.toLowerCase() !== 'a') return;
      event.preventDefault();
      const selection = window.getSelection();
      const range = document.createRange();
      range.selectNodeContents(text);
      selection.removeAllRanges();
      selection.addRange(range);
    });
  }
}

initialize();
