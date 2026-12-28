const qualitySelect = document.getElementById('qualitySelect');
const thumbCheck = document.getElementById('thumbCheck');
function updateAudioOptions() {
  thumbCheck.disabled = !['original', 'mp3'].includes(qualitySelect.value);
}
qualitySelect.addEventListener('change', updateAudioOptions);
updateAudioOptions();

function audioOptions() {
  return {
    quality: document.getElementById('qualitySelect').value,
    cover: !thumbCheck.disabled && thumbCheck.checked
  };
}

function requestMusicHost(payload) {
  return new Promise((resolve, reject) => {
    chrome.runtime.sendNativeMessage('com.media_toolkit.music', payload, response => {
      const error = chrome.runtime.lastError?.message;
      if (error || response?.status !== 'ok') {
        reject(new Error(error || response?.error || '호스트가 응답을 반환하지 않았습니다.'));
        return;
      }
      resolve(response);
    });
  });
}

let currentInfo = null;

async function sendContentMessage(tab, message) {
  try {
    return await chrome.tabs.sendMessage(tab.id, message);
  } catch (firstError) {
    // The tab may have been open before the extension was installed or reloaded.
    await chrome.scripting.executeScript({
      target: { tabId: tab.id },
      files: ['Music/timeline.js', 'Music/Content.js']
    });
    return await chrome.tabs.sendMessage(tab.id, message);
  }
}

function renderTracks(tracks) {
  const infoEl = document.getElementById('parseInfo');
  if (!tracks.length) {
    infoEl.textContent = '0 트랙';
    return;
  }
  infoEl.textContent = tracks.length + ' 트랙';
}

async function loadDescriptionTimeline(tab) {
  const info = await sendContentMessage(tab, { type: 'GET_DESCRIPTION_TIMELINE' });
  const tracks = parseTimeline(info?.timelineSource || '');
  if (tracks.length) {
    const input = document.getElementById('timelineInput');
    input.value = tracks.map(({time, name}) => time + ' ' + name).join('\n');
  }
  renderTracks(tracks);
  return tracks;
}

let pendingDownload = null;

function showConfirmModal(tracks, safeTitle){
  return new Promise(function(resolve){
    const modal = document.getElementById('confirmModal');
    const title = document.getElementById('modalTitle');
    const list = document.getElementById('modalList');
    title.textContent = tracks.length + '개 트랙을 저장할까요?';
    list.replaceChildren();
    tracks.forEach((track, index) => {
      const row = document.createElement('div');
      row.style.cssText = 'padding:4px 0; border-bottom:1px solid #f0f0f0; overflow-wrap:anywhere';
      const time = document.createElement('span');
      time.style.color = '#777';
      time.textContent = ' (' + track.time + ')';
      row.append(String(index + 1).padStart(2, '0') + '. ' + track.name, time);
      list.append(row);
    });
    const destination = document.createElement('div');
    destination.style.marginTop = '8px';
    destination.textContent = '저장폴더: Downloads/Youtube Download/Audio' + (safeTitle ? '/' + safeTitle : '');
    list.append(destination);
    if (qualitySelect.value === 'original' && tracks.length > 1) {
      const note = document.createElement('div');
      note.textContent = '원본 분할은 재인코딩하지 않아 오디오 패킷 경계에 따라 절단 시점이 조금 달라질 수 있습니다.';
      list.append(note);
    }
    modal.classList.remove('hidden');
    pendingDownload = resolve;
  });
}

function closeConfirmModal(result){
  const modal = document.getElementById('confirmModal');
  if(modal) modal.classList.add('hidden');
  if(pendingDownload){ pendingDownload(result); pendingDownload = null; }
}

async function loadVideoInfo() {
  const extract = document.getElementById('extractCurrent');
  const playlistButton = document.getElementById('extractPlaylist');
  const fetchButton = document.getElementById('fetchDescBtn');
  currentInfo = null;
  extract.disabled = true;
  playlistButton.disabled = true;
  fetchButton.disabled = true;
  delete playlistButton.dataset.url;
  let tab;
  try { [tab] = await chrome.tabs.query({ active: true, currentWindow: true }); } catch {}
  const media = parseMediaUrl(tab?.url);
  renderTracks(parseTimeline(document.getElementById('timelineInput').value));
  if (media?.playlistId) {
    playlistButton.dataset.url = media.playlistUrl;
    playlistButton.disabled = false;
  }
  if (!media?.videoId) {
    document.getElementById('videoTitle').textContent = media?.playlistId ? (tab.title || '플레이리스트') : '유튜브 영상 페이지에서 실행하세요';
    document.getElementById('videoUrl').textContent = media?.playlistUrl || '';
    return;
  }
  const title = (tab.title || 'YouTube_Music').replace(/\s*-\s*YouTube(?: Music)?$/, '');
  const hasDescription = isYouTubeWatchUrl(tab.url);
  currentInfo = {
    url: media.videoUrl, videoId: media.videoId, title,
    safeTitle: title.replace(/[\\/:*?"<>|]/g, '_'),
    thumbnail: 'https://i.ytimg.com/vi/' + media.videoId + '/hqdefault.jpg'
  };
  if (hasDescription) {
    try {
      const info = await sendContentMessage(tab, { type: 'GET_VIDEO_INFO' });
      if (info?.videoId === media.videoId) {
        currentInfo.title = info.title || title;
        currentInfo.safeTitle = (info.safeTitle || currentInfo.safeTitle).replace(/[\\/:*?"<>|]/g, '_');
        fetchButton.disabled = false;
        try { await loadDescriptionTimeline(tab); } catch (e) { console.error('설명란 타임스탬프 자동 불러오기 실패:', e); }
      }
    } catch (e) { console.error(e); }
  }
  document.getElementById('thumbnail').src = currentInfo.thumbnail;
  document.getElementById('videoTitle').textContent = currentInfo.title;
  document.getElementById('videoUrl').textContent = 'youtube.com/watch?v=' + media.videoId;
  extract.disabled = false;
}

document.getElementById('timelineInput').addEventListener('input', function(e) {
  renderTracks(parseTimeline(e.target.value));
});

const textarea = document.getElementById('timelineInput');
textarea.addEventListener('dragover', function(e){ e.preventDefault(); textarea.style.borderColor = '#7C4DFF'; });
textarea.addEventListener('dragleave', function(e){ textarea.style.borderColor = '#ddd'; });
textarea.addEventListener('drop', async function(e){
  e.preventDefault();
  textarea.style.borderColor = '#ddd';
  const file = e.dataTransfer.files[0];
  if (file && file.name.toLowerCase().endsWith('.txt')) {
    const text = await file.text();
    textarea.value = text;
    renderTracks(parseTimeline(text));
  }
});

document.getElementById('fetchDescBtn').addEventListener('click', async function() {
  const btn = document.getElementById('fetchDescBtn');
  const originalText = btn.textContent;
  btn.textContent = '가져오는 중...';
  btn.disabled = true;
  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    const parsedTracks = await loadDescriptionTimeline(tab);
    if (!parsedTracks.length) {
      btn.textContent = '타임스탬프를 찾지 못했습니다';
      return;
    }
  } catch(e) {
    console.error(e);
  } finally {
    btn.textContent = originalText;
    btn.disabled = false;
  }
});

document.getElementById('clearBtn')?.addEventListener('click', async function() {
  const taClear = document.getElementById('timelineInput');
  if (taClear) {
    taClear.value = '';
    renderTracks([]);
    taClear.focus();
  }
});

document.getElementById('extractCurrent').addEventListener('click', async function() {
  const btn = document.getElementById('extractCurrent');
  const textArea = document.getElementById('timelineInput');
  
  if (!currentInfo) return;

  const split = document.getElementById('splitToggle').checked;
  const parsed = split ? parseTimeline(textArea.value) : [];
  const shouldSplit = parsed.length > 0;
  
  const tracksToSave = shouldSplit ? parsed : [{ time: "00:00", name: currentInfo.title }];

  const safeTitle = currentInfo.safeTitle || 'YouTube_Music';

  const confirmed = await showConfirmModal(tracksToSave, shouldSplit ? safeTitle : "");
  if (!confirmed) return;

  btn.disabled = true;
  btn.textContent = tracksToSave.length + '개 저장 시작...';

  try {
    const result = await requestMusicHost({
      url: currentInfo.url, title: currentInfo.title, split: shouldSplit,
      tracks: tracksToSave.map(({time, name}) => [time, name]), ...audioOptions()
    });
    btn.textContent = result.count + '개 처리 요청됨';
    setTimeout(function(){
      btn.disabled = false;
      btn.textContent = '현재 영상의 음악 추출';
    }, 2000);
    const msg = document.createElement('div');
    msg.style.cssText = 'position:fixed;bottom:10px;left:10px;right:10px;background:#7C4DFF;color:white;padding:12px;border-radius:10px;font-size:11px;z-index:9999';
    msg.textContent = '처리 창에서 완료 여부를 확인하세요. 저장 위치: ' + result.folder;
    document.body.appendChild(msg);
    setTimeout(function(){ msg.remove(); }, 5000);
  } catch(e) {
    console.error(e);
    alert('다운로드 실패: ' + (e.message || '백그라운드 통신 오류'));
    btn.disabled = false;
    btn.textContent = '현재 영상의 음악 추출';
  }
});

document.getElementById('modalCancel')?.addEventListener('click', function(){ closeConfirmModal(false); });
document.getElementById('modalConfirm')?.addEventListener('click', function(){ closeConfirmModal(true); });
document.getElementById('confirmModal')?.addEventListener('click', function(e){ if(e.target.id==='confirmModal') closeConfirmModal(false); });
document.getElementById('closeBtn')?.addEventListener('click', function(){ window.top.close(); });
document.addEventListener('DOMContentLoaded', loadVideoInfo);




document.getElementById('extractPlaylist').addEventListener('click', async function () {
  if (!this.dataset.url) return;
  this.disabled = true;
  const originalText = this.textContent;
  try {
    this.textContent = '플레이리스트 목록 불러오는 중…';
    const playlist = await requestMusicHost({
      url: this.dataset.url, playlist: true, listOnly: true
    });
    this.textContent = originalText;
    const selectedIds = await choosePlaylistEntries(playlist.entries);
    if (!selectedIds.length) return;
    const result = await requestMusicHost({
      url: this.dataset.url, playlist: true, selectedIds, playlistTitle: playlist.playlistTitle,
      titles: Object.fromEntries(playlist.entries.filter(entry => selectedIds.includes(entry.id)).map(entry => [entry.id, entry.title])),
      ...audioOptions()
    });
    alert('선택한 영상의 처리 요청을 보냈습니다. 완료 여부는 명령창에서 확인하세요.\n' + result.folder);
  } catch (error) {
    alert('플레이리스트 처리 실패: ' + error.message);
  } finally {
    this.textContent = originalText;
    this.disabled = false;
  }
});










