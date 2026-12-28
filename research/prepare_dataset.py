"""Extract only recognized CAA dataset ZIP members, into a new local directory."""
import argparse
from pathlib import Path
import re
import shutil
import stat
import zipfile


def extract_dataset(archive, destination):
    destination = Path(destination)
    limit = 64 * 1024 * 1024
    with zipfile.ZipFile(archive) as z:
        members = z.infolist()
        names = [m.filename for m in members]
        if (len(members) > 1024 or len(names) != len(set(names)) or
                "manifest.csv" not in names or
                sum(m.file_size for m in members) > limit):
            raise ValueError("Invalid archive or size limit exceeded")
        for m in members:
            if (m.is_dir() or stat.S_ISLNK(m.external_attr >> 16) or
                    not (m.filename in {"manifest.csv", "quality.csv", "README.txt"} or
                         re.fullmatch(r"sessions/[0-9a-f]{16}\.csv", m.filename))):
                raise ValueError("Unexpected ZIP entry")
        destination.mkdir(parents=True, exist_ok=False)
        try:
            remaining = limit
            for m in members:
                target = destination / m.filename
                target.parent.mkdir(parents=True, exist_ok=True)
                with z.open(m) as source, target.open("xb") as out:
                    while True:
                        block = source.read(65536)
                        if not block:
                            break
                        remaining -= len(block)
                        if remaining < 0:
                            raise ValueError("Extracted size limit exceeded")
                        out.write(block)
        except Exception:
            shutil.rmtree(destination)
            raise
    return destination / "manifest.csv"


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--zip", type=Path, required=True)
    p.add_argument("--output", type=Path, required=True)
    args = p.parse_args()
    print(extract_dataset(args.zip, args.output))
