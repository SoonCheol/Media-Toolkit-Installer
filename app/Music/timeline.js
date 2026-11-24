function parseTimeline(text) {
  const tracks = new Map();
  for (const line of text.split(/\r?\n/)) {
    const match = line.match(/^\s*(?:\d{1,3}\.\s*)?\[?(\d{1,4}:[0-5]\d(?::[0-5]\d)?)\]?(?![\d:])(?:\s*[-–·•]\s*|\s*)\s*(.*)$/);
    if (!match) continue;
    const [, stamp, rest] = match;
    const seconds = stamp.split(':').reduce((sum, part) => sum * 60 + Number(part), 0);
    const name = rest.replace(/^(?:\s*\[\s*\]|\s*\d{1,3}\.\s*|\s*[-–·•]\s*)+/, '').trim();
    if (!name) continue;
    const minutes = Math.floor(seconds / 60);
    const time = String(minutes).padStart(2, '0') + ':' + String(seconds % 60).padStart(2, '0');
    if (!tracks.has(seconds) || tracks.get(seconds).name.length < name.length) {
      tracks.set(seconds, { time, seconds, name });
    }
  }
  return [...tracks.values()].sort((a, b) => a.seconds - b.seconds);
}
