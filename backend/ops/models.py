"""Prepare or verify the model files used by the Vela personal service (Python 3.11+)."""
import argparse
from dataclasses import dataclass
import hashlib
import os
from pathlib import Path
from tempfile import NamedTemporaryFile
from urllib.request import urlopen


@dataclass(frozen=True)
class Asset:
    name: str
    size: int
    digest: str
    url: str


QWEN = "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/91cad51170dc346986eccefdc2dd33a9da36ead9/"
E5 = "https://huggingface.co/Xenova/multilingual-e5-small/resolve/761b726dd34fb83930e26aab4e9ac3899aa1fa78/"
ASSETS = (
    Asset("qwen.gguf", 1117320736, "6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e",
          QWEN + "qwen2.5-1.5b-instruct-q4_k_m.gguf"),
    Asset("e5.onnx", 118308185, "f80102d3f2a1229f387d3c81909990d8945513e347b0eab049f7de3c6f98c193",
          E5 + "onnx/model_quantized.onnx"),
    Asset("e5-tokenizer.json", 17082730, "0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39",
          E5 + "tokenizer.json"),
)


def matches(path, asset):
    if not path.is_file() or path.stat().st_size != asset.size:
        return False
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest() == asset.digest


def verify_models(directory):
    for asset in ASSETS:
        if not matches(directory / asset.name, asset):
            raise ValueError(f"Missing or incorrect model file: {directory / asset.name}")


def prepare(directory, source=None):
    directory.mkdir(parents=True, exist_ok=True)
    for asset in ASSETS:
        target = directory / asset.name
        if matches(target, asset):
            continue
        stream = (source / asset.name).open("rb") if source else urlopen(asset.url, timeout=60)
        with stream:
            temp = NamedTemporaryFile(dir=directory, prefix=asset.name + "-", suffix=".part", delete=False)
            temporary = Path(temp.name)
            try:
                with temp:
                    digest = hashlib.sha256()
                    size = 0
                    while chunk := stream.read(1024 * 1024):
                        size += len(chunk)
                        if size > asset.size:
                            raise ValueError(f"Model exceeds release size: {asset.name}")
                        temp.write(chunk)
                        digest.update(chunk)
                    if size != asset.size or digest.hexdigest() != asset.digest:
                        raise ValueError(f"Model size or SHA-256 mismatch: {asset.name}")
                    temp.flush()
                    os.fsync(temp.fileno())
                # Public weights are bind-mounted by the non-root API on Linux.
                temporary.chmod(0o644)
                temporary.replace(target)
            finally:
                temporary.unlink(missing_ok=True)
        print(f"Installed {asset.name}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="Persistent model directory for this release")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--from-directory", type=Path, help="Import from an existing offline copy")
    mode.add_argument("--verify", action="store_true", help="Verify the installed files without downloading")
    args = parser.parse_args()
    try:
        if args.verify:
            verify_models(args.directory)
        else:
            prepare(args.directory, args.from_directory)
    except (ValueError, OSError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Release model files verified in {args.directory}")
