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
const tracks = context.parseTimeline('03:00 Third\n01:00 A\nFirst song - 00:00\n[01:00] Longer title\n9999:59:59 Huge\ninvalid\n');
assert.deepEqual(JSON.parse(JSON.stringify(tracks)).map(t => [t.time, t.name]), [
  ['00:00','First song'], ['01:00','Longer title'], ['03:00','Third'], ['9999:59:59','Huge']
]);
console.log('PASS: ' + fixtures.length + ' shared URL fixtures and timeline regression');
