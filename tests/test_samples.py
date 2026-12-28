"""Exercise the real sample downloader without contacting the network."""
import hashlib
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError, URLError

import reference


def unavailable(code):
    return HTTPError("https://example.org/sample", code, "unavailable", {}, io.BytesIO())


class SampleDownloads(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name) / "photos"
        self.photo = self.folder / "frame.jpg"
        fixture = {"frame.jpg": hashlib.sha256(b"expected").hexdigest()}
        patcher = patch.object(reference, "HASHES", fixture)
        patcher.start()
        self.addCleanup(patcher.stop)

    @patch("time.sleep")
    def test_transient_errors_recover(self, pause):
        replies = [unavailable(503), URLError(TimeoutError()), io.BytesIO(b"expected")]
        with patch.object(reference, "urlopen", side_effect=replies):
            reference.download_samples(self.folder)
        self.assertEqual(self.photo.read_bytes(), b"expected")
        self.assertEqual(pause.call_count, 2)

    @patch("time.sleep")
    def test_repeated_outage_stops(self, pause):
        with patch.object(reference, "urlopen", side_effect=unavailable(503)) as get:
            with self.assertRaises(HTTPError):
                reference.download_samples(self.folder)
        self.assertEqual(get.call_count, 4)
        self.assertEqual(pause.call_count, 3)
        self.assertFalse(self.photo.exists())

    @patch("time.sleep")
    def test_missing_sample_and_changed_bytes_are_never_retried(self, pause):
        for error, result in [(HTTPError, unavailable(404)), (ValueError, io.BytesIO(b"changed"))]:
            with self.subTest(error=error), patch.object(reference, "urlopen", side_effect=[result]) as get:
                with self.assertRaises(error):
                    reference.download_samples(self.folder)
                self.assertFalse(self.photo.exists())
                self.assertEqual(get.call_count, 1)
                self.folder.rmdir()
        pause.assert_not_called()


if __name__ == "__main__":
    unittest.main()
