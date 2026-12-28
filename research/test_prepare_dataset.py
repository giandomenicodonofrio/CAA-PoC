import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile

from prepare_dataset import extract_dataset


class DatasetZipTests(unittest.TestCase):
    def test_allowed_members_and_no_overwrite(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            archive = root / "data.zip"
            with ZipFile(archive, "w") as z:
                z.writestr("manifest.csv", "file,participant_id\n")
                z.writestr("sessions/0123456789abcdef.csv", "sample")
            dest = root / "data"
            self.assertEqual(extract_dataset(archive, dest), dest / "manifest.csv")
            self.assertEqual((dest / "sessions/0123456789abcdef.csv").read_text(), "sample")
            with self.assertRaises(FileExistsError):
                extract_dataset(archive, dest)

    def test_traversal_rejected_without_extraction(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            archive = root / "data.zip"
            with ZipFile(archive, "w") as z:
                z.writestr("manifest.csv", "test")
                z.writestr("../outside.csv", "test")
            with self.assertRaises(ValueError):
                extract_dataset(archive, root / "data")
            self.assertFalse((root / "outside.csv").exists())
            self.assertFalse((root / "data").exists())
