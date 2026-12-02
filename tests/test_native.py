import io
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app" / "hosts"))
from native import (MAX_MESSAGE, read_message, write_message, youtube_url,
                    valid_video_id, validate_titles, validate_tracks)


class NativeTests(unittest.TestCase):
    def test_roundtrip(self):
        stream = io.BytesIO()
        data = {"title": "한글 🎵", "tracks": [["0:00", "첫 곡"]]}
        write_message(data, stream)
        stream.seek(0)
        self.assertEqual(read_message(stream), data)

    def test_invalid_frames(self):
        for data in (b"", b"\x01", b"\0" * 4, (MAX_MESSAGE + 1).to_bytes(4, "little"),
                     b"\x04\0\0\0{}", b"\x02\0\0\0[]", b"\x01\0\0\0\xff"):
            with self.subTest(data=data), self.assertRaises(ValueError):
                read_message(io.BytesIO(data))

    def test_large_unicode_response(self):
        stream = io.BytesIO()
        data = {"title": "한" * 200_000}
        write_message(data, stream)
        self.assertLess(len(stream.getvalue()), MAX_MESSAGE)
        stream.seek(0)
        self.assertEqual(read_message(stream), data)

    def test_oversize_response(self):
        stream = io.BytesIO()
        with self.assertRaises(ValueError):
            write_message({"title": "x" * MAX_MESSAGE}, stream)
        self.assertEqual(stream.getvalue(), b"")

    def test_urls(self):
        hosts = {"www.youtube.com", "youtu.be"}
        self.assertEqual(youtube_url("https://www.youtube.com/watch?v=abcdefghijk", hosts).hostname,
                         "www.youtube.com")
        for value in (None, [], "https://youtube.com.evil.test/", "https://a@youtu.be/",
                      "https://youtu.be:999/", "http://youtu.be/"):
            with self.subTest(value=value), self.assertRaises(ValueError):
                youtube_url(value, hosts)
        self.assertEqual(youtube_url("http://youtu.be/abcdefghijk", hosts, ("https", "http")).scheme, "http")

    def test_tracks_and_titles(self):
        self.assertEqual(validate_tracks([["0:00", "Title"]]), [["0:00", "Title"]])
        self.assertEqual(validate_titles({"abcdefghijk": "Title"}), {"abcdefghijk": "Title"})
        self.assertTrue(valid_video_id("abcdefghijk"))
        for value in (None, {}, [["0:00"]], [[0, "Title"]], "bad"):
            with self.assertRaises(ValueError):
                validate_tracks(value)
        for value in (None, [], {"short": "Title"}, {"abcdefghijk": []}):
            with self.assertRaises(ValueError):
                validate_titles(value)


if __name__ == "__main__":
    unittest.main()
