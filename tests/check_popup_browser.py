"""Run the actual popup HTML/CSS/JS in headless Chrome with a mocked extension API."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import os
import re
from pathlib import Path
import subprocess
import tempfile
import threading

ROOT = Path(__file__).resolve().parents[1]
MOCK = b"""<script>
window.chrome = window.chrome || {};
chrome.tabs = {
  query(opts, cb) {
    const tabs = [window.top.fixtureTab];
    if (cb) { cb(tabs); return; }
    return Promise.resolve(tabs);
  },
  sendMessage(id, message) {
    if (message.type === 'GET_DESCRIPTION_TIMELINE') {
      return Promise.resolve({timelineSource: window.top.fixtureTimeline});
    }
    return Promise.resolve({videoId:'abcdefghijk',title:'Fixture',safeTitle:'Fixture'});
  }
};
chrome.runtime = chrome.runtime || {};
</script>"""
PAGE = """<!doctype html><html><body>
<pre id="result">PENDING</pre>
<script>
window.fixtureTab = {id:1,url:'https://music.youtube.com/watch?v=abcdefghijk&list=PLexample',title:'Fixture - YouTube Music'};
window.fixtureClosed = false;
window.fixtureTimeline = ['00:00 Intro', '02:30 Second'].join('\\n');
window.close = () => { window.fixtureClosed = true; };
async function verify() {
  const result = document.getElementById('result');
  const assert = (condition, label) => { if (!condition) throw Error(label); };
  try {
    const shell = document.getElementById('shell').contentDocument;
    const musicFrame = shell.querySelector('iframe[title="Music"]');
    const videoFrame = shell.querySelector('iframe[title="Video"]');
    const linkFrame = shell.querySelector('iframe[title="Link"]');
    const music = musicFrame.contentDocument;
    const video = videoFrame.contentDocument;
    const link = linkFrame.contentDocument;
    await musicFrame.contentWindow.loadVideoInfo();
    assert(!music.getElementById('extractCurrent').disabled, 'Music current video disabled');
    assert(!music.getElementById('extractPlaylist').disabled, 'Music playlist disabled');
    assert(music.getElementById('fetchDescBtn').disabled, 'Unsupported description extraction enabled');
    assert(music.getElementById('parseInfo').textContent === '0 트랙', 'Fake track count');
    assert(!video.getElementById('singleBtn').disabled, 'Video current video disabled');
    assert(!video.getElementById('playlistBtn').disabled, 'Video playlist disabled');
    assert(!link.getElementById('copy-url-btn').disabled, 'Link copy disabled');
    assert(musicFrame.contentWindow.getComputedStyle(music.body).overflowY !== 'hidden', 'Popup body clips content');
    assert(shell.defaultView.getComputedStyle(shell.documentElement).overflowY === 'hidden', 'Outer popup scrollbar not disabled');
    assert(shell.body.scrollHeight <= shell.body.clientHeight, 'Outer popup content overflows');
    for (const frame of [musicFrame, videoFrame, linkFrame]) {
      const doc = frame.contentDocument;
      const win = frame.contentWindow;
      assert(win.getComputedStyle(doc.documentElement).scrollbarWidth === 'none', frame.title + ' panel scrollbar visible');
    }
    assert(musicFrame.contentWindow.getComputedStyle(music.getElementById('timelineInput')).scrollbarWidth === 'none', 'Timeline scrollbar visible');
    const footer = music.querySelector('.footer');
    const extra = music.createElement('div');
    extra.style.height = '350px';
    footer.before(extra);
    musicFrame.contentWindow.scrollTo(0, music.scrollingElement.scrollHeight);
    assert(footer.getBoundingClientRect().bottom <= musicFrame.clientHeight + 2, 'Footer unreachable by scrolling');
    shell.querySelector('[data-tab="Video"]').click();
    assert(!videoFrame.hidden && musicFrame.hidden && linkFrame.hidden, 'Video tab switch');
    shell.querySelector('[data-tab="Link"]').click();
    assert(!linkFrame.hidden && musicFrame.hidden && videoFrame.hidden, 'Link tab switch');
    shell.querySelector('[data-tab="Music"]').click();
    assert(!musicFrame.hidden && videoFrame.hidden && linkFrame.hidden, 'Music tab switch');
    music.getElementById('closeBtn').click();
    assert(window.fixtureClosed, 'Close did not target top-level popup');
    window.fixtureTab = {id:1,url:'https://www.youtube.com/watch?v=abcdefghijk',title:'Fixture'};
    await musicFrame.contentWindow.loadVideoInfo();
    const timeline = music.getElementById('timelineInput');
    assert(!music.getElementById('fetchDescBtn').disabled, 'Description button disabled');
    assert(timeline.value === window.fixtureTimeline, 'Automatic description extraction failed');
    window.fixtureTimeline = ['00:00 New intro', '01:15 New second'].join('\\n');
    music.getElementById('fetchDescBtn').click();
    await new Promise(resolve => setTimeout(resolve, 50));
    assert(timeline.value === window.fixtureTimeline, 'Manual description extraction failed');
    assert(music.getElementById('parseInfo').textContent === '2 트랙', 'Description track count incorrect');
    window.fixtureTab = {id:1,url:'https://example.invalid/',title:'Invalid'};
    await musicFrame.contentWindow.loadVideoInfo();
    assert(music.getElementById('extractCurrent').disabled, 'Non-YouTube download enabled');
    assert(music.getElementById('extractPlaylist').disabled, 'Non-YouTube playlist enabled');
    result.textContent = 'PASS: popup URL controls, tabs, hidden scrollbars, footer scrolling and top-level close';
  } catch (e) { result.textContent = 'FAIL: ' + e.message; }
}
</script>
<iframe id="shell" width="500" height="600" src="/app/shell.html" onload="verify()"></iframe>
</body></html>"""

class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/fixture":
            data = PAGE.encode("utf-8")
        elif self.path in ("/app/Music/popup.html", "/app/Video/Popup.html", "/app/Link/popup.html"):
            data = (ROOT / self.path.lstrip("/")).read_bytes().replace(b"<head>", b"<head>" + MOCK, 1)
        else:
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

def main():
    candidates = [
        Path(os.environ.get("ProgramFiles", "")) / "Google/Chrome/Application/chrome.exe",
        Path(os.environ.get("ProgramFiles(x86)", "")) / "Google/Chrome/Application/chrome.exe",
        Path(os.environ.get("LOCALAPPDATA", "")) / "Google/Chrome/Application/chrome.exe",
    ]
    chrome = next((p for p in candidates if p.is_file()), None)
    if chrome is None:
        raise RuntimeError("Chrome not installed on test runner")
    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=str(ROOT)))
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        with tempfile.TemporaryDirectory(prefix="mt-browser-") as profile:
            cmd = [str(chrome), "--headless", "--disable-gpu", "--disable-background-networking",
                   "--no-first-run", "--no-proxy-server", "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1",
                   "--user-data-dir=" + profile, "--dump-dom", "--virtual-time-budget=10000",
                   f"http://127.0.0.1:{server.server_port}/fixture"]
            run = subprocess.run(cmd, capture_output=True, encoding="utf-8", errors="replace", timeout=90)
            match = re.search(r'<pre id="result">(.*?)</pre>', run.stdout, re.S)
            summary = match.group(1) if match else 'No result returned'
            print(summary.encode('ascii', 'backslashreplace').decode('ascii'))
            if run.returncode or not summary.startswith('PASS:'):
                print(run.stderr.encode('ascii', 'backslashreplace').decode('ascii'))
                raise RuntimeError("Popup browser fixture failed")
    finally:
        server.shutdown()
        server.server_close()

if __name__ == "__main__":
    main()
