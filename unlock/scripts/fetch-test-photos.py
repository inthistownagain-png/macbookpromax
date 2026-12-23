"""Downloads public photos for PhotoTests into the given folder. They are never committed.

  pip install pyarrow && python3 scripts/fetch-test-photos.py /tmp/photos
  FACELATCH_PHOTOS=/tmp/photos swift test --filter PhotoTests
"""
import collections, pathlib, sys, urllib.request
import pyarrow.parquet as pq

LFW = "https://huggingface.co/datasets/bitmind/lfw/resolve/main/data/train-00000-of-00001.parquet"
SAMPLES = "https://raw.githubusercontent.com/minivision-ai/Silent-Face-Anti-Spoofing/master/images/sample/"
PEOPLE, PHOTOS = 60, 9

root = pathlib.Path(sys.argv[1])
(root / "people").mkdir(parents=True, exist_ok=True)
(root / "liveness").mkdir(exist_ok=True)
for name in ("image_T1.jpg", "image_F1.jpg", "image_F2.jpg"):
    urllib.request.urlretrieve(SAMPLES + name, root / "liveness" / name)

archive = root / "lfw.parquet"
if not archive.exists():
    urllib.request.urlretrieve(LFW, archive)
rows = pq.read_table(archive).to_pydict()
people = collections.defaultdict(list)
for name, image in zip(rows["filename"], rows["image"]):
    people[pathlib.Path(name).stem.rsplit("_", 1)[0]].append((pathlib.Path(name).name, image["bytes"]))
chosen = sorted(p for p, photos in people.items() if len(photos) >= PHOTOS)[:PEOPLE]
for person in chosen:
    for name, data in sorted(people[person])[:PHOTOS]:
        (root / "people" / name).write_bytes(data)
print(len(chosen), "people")
