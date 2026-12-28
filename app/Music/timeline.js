function parseTimeline(text) {
  const tracks = new Map();
  for (const line of text.split(/\r?\n/)) {
    let match = line.match(/^\s*(?:\d{1,3}\.\s*)?\[?(\d{1,4}:[0-5]\d(?::[0-5]\d)?)\]?(?![\d:])(?:\s*[-–·•]\s*|\s*)\s*(.*)$/);
    if (!match) {
      const suffix = line.match(/^\s*(.+?)\s+(?:[-–·•]\s*)?(?:\(\s*)?\[?(\d{1,4}:[0-5]\d(?::[0-5]\d)?)\]?(?:\s*\))?\s*$/);
      if (suffix) match = [suffix[0], suffix[2], suffix[1].replace(/\s*[-–·•]\s*$/, '')];
    }
    if (!match) continue;
    const [, stamp, rest] = match;
    const seconds = stamp.split(':').reduce((sum, part) => sum * 60 + Number(part), 0);
    const name = rest.replace(/^(?:\s*\[\s*\]|\s*\d{1,3}\.\s*|\s*[-–·•]\s*)+/, '').trim();
    if (!name) continue;
    const minutes = Math.floor(seconds / 60);
    const pad = value => String(value).padStart(2, '0');
    const time = minutes > 9999
      ? pad(Math.floor(minutes / 60)) + ':' + pad(minutes % 60) + ':' + pad(seconds % 60)
      : pad(minutes) + ':' + pad(seconds % 60);
    if (!tracks.has(seconds) || tracks.get(seconds).name.length < name.length) {
      tracks.set(seconds, { time, seconds, name });
    }
  }
  return [...tracks.values()].sort((a, b) => a.seconds - b.seconds);
}
