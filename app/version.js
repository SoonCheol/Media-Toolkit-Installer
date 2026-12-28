// All feature panels read the same installed extension manifest.
(() => {
  const manifest = globalThis.chrome?.runtime?.getManifest?.();
  const version = manifest?.version_name || manifest?.version;
  if (!version) return;
  for (const badge of document.querySelectorAll('[data-app-version]')) {
    badge.textContent = 'v' + version;
    badge.hidden = false;
  }
  document.title += ' — Media Toolkit v' + version;
})();
