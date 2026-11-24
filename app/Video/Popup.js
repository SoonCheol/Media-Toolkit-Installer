const HOST_NAME = "com.media_toolkit.video";

async function sendDownloadRequest(type) {
  const statusDiv = document.getElementById('status');
  const quality = document.getElementById('quality').value;
  statusDiv.className = 'show';
  statusDiv.innerText = 'Checking URL...';
  
  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    if (!tab || !tab.url) { 
      statusDiv.innerText = 'Cannot get tab info'; 
      return; 
    }
    if (!tab.url.includes('youtube.com/') && !tab.url.includes('youtu.be/')) { 
      statusDiv.innerText = 'Works only on YouTube'; 
      return; 
    }
    
    statusDiv.innerText = 'Sending to native host...\n' + tab.url;
    
    // 네이티브 메시징으로 다운로드 요청 전송[cite: 2]
    chrome.runtime.sendNativeMessage(HOST_NAME, { url: tab.url, type: type, quality: quality }, (response) => {
      if (chrome.runtime.lastError) {
        statusDiv.innerText = 'Error: ' + chrome.runtime.lastError.message + '\nRun install.bat again\nHost: ' + HOST_NAME;
        console.error(chrome.runtime.lastError);
      } else if (response && response.status === 'success') {
        statusDiv.innerText = 'Started!\n' + (response.message || '') + '\nSave: ' + (response.path || '');
      } else {
        statusDiv.innerText = 'Fail: ' + (response ? (response.message || JSON.stringify(response)) : 'No response');
      }
    });
  } catch (e) { 
    statusDiv.innerText = 'Exception: ' + e.message; 
  }
}

document.addEventListener('DOMContentLoaded', () => {
  // 1. 유튜브 탭 정보 및 썸네일 로드
  if (typeof chrome !== 'undefined' && chrome.tabs && chrome.tabs.query) {
    chrome.tabs.query({ active: true, currentWindow: true }, (tabs) => {
      if (!tabs || tabs.length === 0) return;
      const tab = tabs[0];
      const url = tab.url || "";
      const title = tab.title || "제목 없음";

      let videoId = "";
      if (url.includes("youtube.com/watch")) {
        try {
          videoId = new URL(url).searchParams.get("v");
        } catch (e) {}
      } else if (url.includes("youtu.be/")) {
        videoId = url.split("youtu.be/")[1]?.split("?")[0];
      } else if (url.includes("youtube.com/shorts/")) {
        videoId = url.split("shorts/")[1]?.split("?")[0];
      }

      if (videoId && videoId.length === 11) {
        document.getElementById('videoThumb').src = `https://img.youtube.com/vi/${videoId}/hqdefault.jpg`;
        let cleanTitle = title
          .replace(/^\(\d+\)\s*/, '')
          .replace(/\s*-\s*YouTube$/, '');
        document.getElementById('videoTitle').innerText = cleanTitle;
        document.getElementById('videoChannel').innerText = url;
      } else {
        document.getElementById('videoThumb').src = "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='300' height='135' fill='%23e2e8f0'><rect width='300' height='135'/><text x='50%' y='50%' dominant-baseline='middle' text-anchor='middle' fill='%2364748b' font-family='sans-serif' font-size='12'>No Preview Available</text></svg>";
        document.getElementById('videoTitle').innerText = title;
        document.getElementById('videoChannel').innerText = url;
      }
    });
  }

  // 2. 버튼 이벤트에 원본 네이티브 전송 함수 연결[cite: 2]
  document.getElementById('singleBtn').addEventListener('click', () => sendDownloadRequest('single'));
  document.getElementById('playlistBtn').addEventListener('click', downloadPlaylist);
});


function requestVideoHost(payload) {
  return new Promise((resolve, reject) => {
    chrome.runtime.sendNativeMessage(HOST_NAME, payload, response => {
      const error = chrome.runtime.lastError?.message;
      if (error || response?.status !== 'success') {
        reject(new Error(error || response?.message || '호스트 응답 없음'));
        return;
      }
      resolve(response);
    });
  });
}

async function downloadPlaylist() {
  const button = document.getElementById('playlistBtn');
  const status = document.getElementById('status');
  button.disabled = true;
  status.className = 'show';
  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    const url = new URL(tab.url);
    if (!['www.youtube.com', 'youtube.com', 'm.youtube.com', 'youtu.be'].includes(url.hostname) || !url.searchParams.has('list')) {
      throw new Error('유튜브 플레이리스트 페이지나 목록에서 재생 중인 영상에서 실행하세요.');
    }
    const quality = document.getElementById('quality').value;
    status.textContent = '플레이리스트 목록 불러오는 중…';
    const playlist = await requestVideoHost({ url: url.href, type: 'list' });
    status.textContent = '';
    const selectedIds = await choosePlaylistEntries(playlist.entries);
    if (!selectedIds.length) return;
    const result = await requestVideoHost({ url: url.href, type: 'selected', selectedIds, quality, playlistTitle: playlist.playlistTitle });
    status.textContent = '선택한 영상 ' + selectedIds.length + '개 처리 요청됨. 진행 상황은 명령창에서 확인하세요. ' + result.path;
  } catch (error) {
    status.textContent = error.message;
  } finally {
    button.disabled = false;
  }
}



