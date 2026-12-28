if (!globalThis.__mediaToolkitMusicContentInstalled) {
globalThis.__mediaToolkitMusicContentInstalled = true;
// Content Script - v1.2 - 자동로드 제거 버전 (수동 버튼으로만 불러오기)
function sanitizeTitle(title) {
  if (!title) return 'YouTube_Music';
  let s = title.replace(/[\\/:*?"<>|]/g, '_');
  s = s.replace(/[^\w\s\-가-힣()\[\].]/g, '_');
  s = s.replace(/\s+/g, ' ').trim();
  s = s.replace(/^_+|_+$/g,'');
  return s.substring(0, 50) || 'YouTube_Music';
}

function forceExpandDescription() {
  try {
    const btnSelectors = [
      '#description-inline-expander tp-yt-paper-button#expand',
      'ytd-text-inline-expander tp-yt-paper-button#expand',
      'ytd-expander#description tp-yt-paper-button#expand',
      '#description tp-yt-paper-button#expand',
      'ytd-watch-metadata tp-yt-paper-button#expand',
      '#description #expand',
      'tp-yt-paper-button#expand'
    ];
    for (const sel of btnSelectors) {
      const btn = document.querySelector(sel);
      if (btn && btn.offsetParent !== null) {
        btn.click();
        return true;
      }
    }
  } catch(e){}
  return false;
}

function getDescriptionText() {
  let text = '';
  const selectors = [
    '#description #description-inline-expander yt-attributed-string',
    '#description-inline-expander yt-attributed-string',
    '#description #description-inline-expander',
    '#description yt-formatted-string#content',
    'ytd-expander#description #content yt-attributed-string',
    'ytd-expander#description #content',
    '#description #content',
    'ytd-watch-metadata #description yt-attributed-string',
    'ytd-watch-metadata #description',
    '#description'
  ];
  
  for (const sel of selectors) {
    try {
      const el = document.querySelector(sel);
      if (el) {
        const candidate = (el.innerText || el.textContent || '').trim();
        if (candidate && candidate.length > text.length) {
          text = candidate;
        }
      }
    } catch(e) {}
  }
  
  if (!text) {
    try {
      const meta = document.querySelector('meta[name="description"]');
      if (meta) text = meta.content || '';
    } catch(e) {}
  }
  
  return text;
}

function cleanTimeline(rawText) {
  return parseTimeline(rawText || '').map(({time, name}) => time + ' ' + name).join('\n');
}

function extractBasicInfo() {
  const url = location.href;
  const urlParams = new URLSearchParams(location.search);
  const videoId = urlParams.get('v') || '';
  let title = '';
  try {
    const h1 = document.querySelector('h1.ytd-watch-metadata yt-formatted-string');
    if (h1 && h1.innerText) title = h1.innerText;
  } catch(e){}
  if (!title) {
    try { title = document.querySelector('meta[name="title"]')?.content || ''; } catch(e){}
  }
  if (!title) title = document.title.replace(' - YouTube', '').trim();
  const thumbnail = videoId ? 'https://i.ytimg.com/vi/' + videoId + '/hqdefault.jpg' : '';
  
  return { 
    url: url, 
    videoId: videoId, 
    title: title, 
    safeTitle: sanitizeTitle(title), 
    thumbnail: thumbnail, 
    timelineSource: '',
    rawDescription: ''
  };
}

chrome.runtime.onMessage.addListener(function(msg, sender, sendResponse){
  if (msg.type === 'GET_VIDEO_INFO') {
    try {
      const info = extractBasicInfo();
      sendResponse(info);
    } catch(e) {
      sendResponse({ url: location.href, videoId: '', title: document.title, safeTitle: 'YouTube_Music', thumbnail: '', timelineSource: '' });
    }
    return true;
  }
  if (msg.type === 'GET_DESCRIPTION_TIMELINE') {
    try {
      forceExpandDescription();
      setTimeout(function(){
        try {
          const desc = getDescriptionText();
          const cleaned = cleanTimeline(desc);
          sendResponse({ timelineSource: cleaned, rawDescription: desc });
        } catch(e) {
          sendResponse({ timelineSource: '' });
        }
      }, 500);
      return true;
    } catch(e) {
      sendResponse({ timelineSource: '' });
    }
  }
});


}
