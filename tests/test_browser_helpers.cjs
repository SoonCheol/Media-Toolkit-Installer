const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const root = path.resolve(__dirname, '..');
const context = vm.createContext({ URL, URLSearchParams });
for (const file of ['app/youtube-url.js', 'app/Music/timeline.js']) {
  vm.runInContext(fs.readFileSync(path.join(root, file), 'utf8'), context);
}
const fixtures = JSON.parse(fs.readFileSync(path.join(__dirname, 'youtube_url_fixtures.json'), 'utf8'));
for (const fixture of fixtures) {
  const result = context.parseMediaUrl(fixture.input);
  assert.deepEqual(JSON.parse(JSON.stringify(result)), fixture.expected, String(fixture.input));
}
for (const url of [
  'https://www.youtube.com/watch?v=abcdefghijk',
  'https://youtube.com/watch?v=abcdefghijk'
]) assert.equal(context.isYouTubeWatchUrl(url), true, url);
for (const url of [
  'http://youtube.com/watch?v=abcdefghijk',
  'https://m.youtube.com/watch?v=abcdefghijk',
  'https://youtube.com/shorts/abcdefghijk'
]) assert.equal(context.isYouTubeWatchUrl(url), false, url);
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'app/manifest.json'), 'utf8'));
assert(manifest.content_scripts[0].matches.includes('https://youtube.com/*'));
assert(manifest.content_scripts[0].matches.includes('https://www.youtube.com/*'));
const tracks = context.parseTimeline('03:00 Third\n01:00 A\nFirst song - 00:00\n[01:00] Longer title\n9999:59:59 Huge\ninvalid\n');
assert.deepEqual(JSON.parse(JSON.stringify(tracks)).map(t => [t.time, t.name]), [
  ['00:00','First song'], ['01:00','Longer title'], ['03:00','Third'], ['9999:59:59','Huge']
]);
console.log('PASS: ' + fixtures.length + ' shared URL fixtures and timeline regression');

const manifestSource = JSON.parse(fs.readFileSync(path.join(root, 'app/manifest.json'), 'utf8'));
assert(manifestSource.permissions.includes('scripting'), 'dynamic injection permission required');
const popupSource = fs.readFileSync(path.join(root, 'app/Music/Popup.js'), 'utf8');
assert(popupSource.includes('chrome.scripting.executeScript'), 'existing tabs must receive content script on demand');
assert(popupSource.includes("files: ['Music/timeline.js', 'Music/Content.js']"));
assert(popupSource.includes("sendContentMessage(tab, { type: 'GET_VIDEO_INFO' })"));
assert(popupSource.includes("sendContentMessage(tab, { type: 'GET_DESCRIPTION_TIMELINE' })"));
const contentSource = fs.readFileSync(path.join(root, 'app/Music/Content.js'), 'utf8');
assert(contentSource.includes('__mediaToolkitMusicContentInstalled'), 'dynamic injection must be idempotent');

const chapterDescription = [
  '01. 별이 빛나는 밤에 (Merci Cherie) (00:00)',
  '02. 밤의 디스코 쇼 (Adieu, Jolie Candy) (02:54)',
  '03. 밤의 플랫폼 (Isadora) (05:48)',
  '04. 밤을 잊은 그대에게 (Le Reine de Saba) (08:46)'
].join('\\n');
assert.deepEqual(
  JSON.parse(JSON.stringify(context.parseTimeline(chapterDescription))).map(t => [t.time, t.name]),
  [
    ['00:00', '별이 빛나는 밤에 (Merci Cherie)'],
    ['02:54', '밤의 디스코 쇼 (Adieu, Jolie Candy)'],
    ['05:48', '밤의 플랫폼 (Isadora)'],
    ['08:46', '밤을 잊은 그대에게 (Le Reine de Saba)']
  ],
  'YouTube chapter timestamps in trailing parentheses must parse'
);
const musicPopupSource = fs.readFileSync(path.join(root, 'app/Music/Popup.js'), 'utf8');
assert(musicPopupSource.includes('await loadDescriptionTimeline(tab)'), 'auto extraction should run after video info');
assert(musicPopupSource.includes('const parsedTracks = await loadDescriptionTimeline(tab)'), 'manual button should share the same extraction path');
