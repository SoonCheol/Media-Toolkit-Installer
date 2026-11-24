chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  const playlist = msg.type === 'DOWNLOAD_PLAYLIST' || msg.type === 'LIST_PLAYLIST';
  if (!playlist && msg.type !== 'DOWNLOAD_WITH_YTDLP' && msg.type !== 'DOWNLOAD_TRACKS') return;
  chrome.runtime.sendNativeMessage('com.media_toolkit.music', {
    url: msg.payload.videoUrl,
    playlist,
    listOnly: msg.type === 'LIST_PLAYLIST',
    selectedIds: msg.payload.selectedIds,
    title: msg.payload.safeTitle,
    tracks: msg.payload.tracks?.map(({ time, name }) => [time, name])
  }, response => {
    const error = chrome.runtime.lastError?.message;
    if (error || response?.status !== 'ok') {
      sendResponse({ success: false, error: error || response?.error || 'Native host returned no response' });
      return;
    }
    sendResponse({ success: true, count: response.count, folder: response.folder, entries: response.entries });
  });
  return true;
});



