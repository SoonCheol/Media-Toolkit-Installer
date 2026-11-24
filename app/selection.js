function choosePlaylistEntries(entries) {
  const slot = document.getElementById('playlist-slot');
  const original = document.getElementById('playlist-original');
  const trigger = document.getElementById('extractPlaylist') || document.getElementById('playlistBtn');
  return new Promise(resolve => {
    const toolbar = document.createElement('div');
    toolbar.className = 'inline-playlist-toolbar';
    const label = document.createElement('label');
    const all = document.createElement('input');
    all.type = 'checkbox';
    label.append(all, ' 전체 선택');
    const cancel = document.createElement('button');
    cancel.textContent = '목록 닫기';
    const download = document.createElement('button');
    download.className = 'inline-playlist-save';
    const list = document.createElement('div');
    list.className = 'inline-playlist-rows';
    const boxes = entries.map(entry => {
      const row = document.createElement('label');
      const box = document.createElement('input');
      box.type = 'checkbox';
      box.checked = true;
      row.append(box, document.createTextNode(entry.title));
      list.append(row);
      return box;
    });
    function refresh() {
      const count = boxes.filter(box => box.checked).length;
      all.checked = count === boxes.length;
      all.indeterminate = count > 0 && count < boxes.length;
      download.disabled = !count;
      download.textContent = count + (original ? '개 음악 저장' : '개 영상 다운로드');
    }
    function close(ids) {
      slot.hidden = true;
      slot.replaceChildren();
      if (original) original.hidden = false;
      resolve(ids);
    }
    all.onchange = () => {
      for (const box of boxes) box.checked = all.checked;
      refresh();
    };
    list.onchange = refresh;
    cancel.onclick = () => close([]);
    download.onclick = () => close(entries.filter((_, index) => boxes[index].checked).map(entry => entry.id));
    toolbar.append(label, cancel, download);
    slot.replaceChildren(toolbar, list);
    if (original) original.hidden = true;
    slot.hidden = false;
    refresh();
    cancel.focus();
  });
}

