// Keep this contract in sync with app/hosts/native.py using shared test fixtures.
function parseMediaUrl(value) {
  if (typeof value !== 'string') return null;
  value = value.trim();
  if (/[\x00-\x20\\]/.test(value)) return null;
  const authority = value.match(/^https?:\/\/([A-Za-z0-9.-]+(?::[0-9]+)?)(?=\/|[?#]|$)/i);
  if (!authority) return null;
  let url;
  try { url = new URL(value); } catch { return null; }
  const hosts = ['www.youtube.com', 'youtube.com', 'm.youtube.com', 'music.youtube.com', 'youtu.be'];
  if (!hosts.includes(url.hostname) || url.port || url.username || url.password) return null;
  const rawPath = value.slice(authority[0].length).split(/[?#]/, 1)[0];
  if (rawPath !== url.pathname && rawPath !== '') return null;
  const path = url.pathname;
  let videoId = '';
  if (url.hostname === 'youtu.be') {
    videoId = path.match(/^\/([A-Za-z0-9_-]{11})\/?$/)?.[1] || '';
  } else if (path === '/watch') {
    videoId = url.searchParams.get('v') || '';
  } else {
    videoId = path.match(/^\/(?:shorts|live|embed)\/([A-Za-z0-9_-]{11})\/?$/)?.[1] || '';
  }
  if (!/^[A-Za-z0-9_-]{11}$/.test(videoId)) videoId = '';
  let playlistId = url.searchParams.get('list') || '';
  if (!(videoId || (url.hostname !== 'youtu.be' && ['/watch', '/playlist'].includes(path))) ||
      !/^[A-Za-z0-9_-]{1,128}$/.test(playlistId)) playlistId = '';
  if (!videoId && !playlistId) return null;
  return {
    videoId, playlistId,
    videoUrl: videoId ? 'https://www.youtube.com/watch?v=' + videoId : '',
    playlistUrl: playlistId ? 'https://www.youtube.com/playlist?list=' + playlistId : ''
  };
}

// Description extraction content script is injected on both canonical YouTube hosts.
function isYouTubeWatchUrl(value) {
  try {
    const url = new URL(value);
    return url.protocol === 'https:' &&
      ['www.youtube.com', 'youtube.com'].includes(url.hostname) &&
      url.pathname === '/watch';
  } catch { return false; }
}
