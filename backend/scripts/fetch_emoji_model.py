"""Download the emoji suggestion model: EmbeddingGemma 300M (Gemma Terms of Use), 4-bit ONNX,
~200 MB.

    python scripts/fetch_emoji_model.py DIR

Standard library only: the Docker build runs it before the app's dependencies are copied.
Files are pinned by revision and checked by SHA-256; ones already in DIR are kept.
"""

import hashlib
import sys
import urllib.request
from pathlib import Path

REPO = "onnx-community/embeddinggemma-300m-ONNX"
REVISION = "5090578d9565bb06545b4552f76e6bc2c93e4a66"
FILES = {
    "onnx/model_q4.onnx": "ad1dfee81a70f7944b9b9d1cc6e48075b832881cf33fab2f2b248be78f3f0043",
    "onnx/model_q4.onnx_data": "599962c3143b040de2dd05e5975be3e9091dd067cacc6a8f7186e3203bab9e02",
    "tokenizer.model": "1299c11d7cf632ef3b4e11937501358ada021bbdf7c47638d13c0ee982f2e79c",
}


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while chunk := f.read(1 << 20):
            h.update(chunk)
    return h.hexdigest()


def fetch(target: Path) -> None:
    target.mkdir(parents=True, exist_ok=True)
    for name, digest in FILES.items():
        path = target / Path(name).name
        if path.exists() and sha256(path) == digest:
            continue
        url = f"https://huggingface.co/{REPO}/resolve/{REVISION}/{name}"
        print(f"Downloading {url}")
        tmp = path.with_suffix(".part")
        with urllib.request.urlopen(url, timeout=60) as resp, tmp.open("wb") as out:
            while chunk := resp.read(1 << 20):
                out.write(chunk)
        if (got := sha256(tmp)) != digest:
            tmp.unlink()
            sys.exit(f"{name}: SHA-256 {got}, expected {digest}")
        tmp.replace(path)
    print(f"Model in {target}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    fetch(Path(sys.argv[1]))
