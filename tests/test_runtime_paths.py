from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app" / "hosts"))
from runtime_paths import MEDIA_TOOLS, media_bin


class RuntimePathTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="Media Toolkit ")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve() / "app"
        self.shared = self.root / "runtime" / "bin"
        self.shared.mkdir(parents=True)
        self.hosts = [self.root / "hosts" / name for name in ("music", "video")]
        for host in self.hosts:
            host.mkdir(parents=True)

    def populate(self, directory, names=MEDIA_TOOLS):
        for name in names:
            (directory / name).touch()

    def test_complete_shared_runtime_preferred(self):
        self.populate(self.shared)
        for host in self.hosts:
            self.populate(host)
            self.assertEqual(media_bin(host), self.shared)

    def test_legacy_runtime_preserved(self):
        (self.shared / "deno.exe").touch()
        for host in self.hosts:
            self.populate(host)
            self.assertEqual(media_bin(host), host)

    def test_partial_shared_runtime_never_mixes_tools(self):
        self.populate(self.shared, MEDIA_TOOLS[:2])
        for host in self.hosts:
            self.populate(host)
            self.assertEqual(media_bin(host), host)

    def test_directory_named_like_executable_not_accepted(self):
        self.populate(self.shared, MEDIA_TOOLS[:2])
        (self.shared / MEDIA_TOOLS[2]).mkdir()
        self.assertEqual(media_bin(self.hosts[0]), self.hosts[0])

    def test_missing_runtime_keeps_legacy_error_path(self):
        self.assertEqual(media_bin(self.hosts[0]), self.hosts[0])


if __name__ == "__main__":
    unittest.main()
