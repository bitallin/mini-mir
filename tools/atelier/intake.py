"""Append an immutable candidate revision after review of the source and its license."""
import argparse
from contextlib import contextmanager
import os
import sys

from jsonschema import ValidationError
from datetime import date
from pathlib import Path
import shutil
import tempfile

from library import OUT, ROOT, SOURCE, build, digest, gltf, json_bytes, load_schema, read_json, write_atomic


def register(path, evidence, fields, directory=None):
    directory = directory or SOURCE/"incoming"
    digest.cache_clear()
    record = dict(fields, license_sha256=digest(evidence), date=date.today().isoformat(), file="original"+path.suffix.lower(),
                  sha256=digest(path))
    load_schema(ROOT/"shared/schemas/art-source.schema.json").validate(record)
    if not evidence.read_text(encoding="utf-8").strip():
        raise ValueError("empty license evidence")
    suffix = path.suffix.lower()
    with path.open("rb") as stream:
        header = stream.read(12)
    signatures = {".png":(b"\x89PNG\r\n\x1a\n",), ".jpg":(b"\xff\xd8\xff",),
                  ".ttf":(b"\x00\x01\x00\x00",b"true"), ".otf":(b"OTTO",),
                  ".blend":(b"BLENDER",b"\x1f\x8b",b"\x28\xb5\x2f\xfd")}
    if suffix in signatures and not header.startswith(signatures[suffix]):
        raise ValueError("文件内容与扩展名不符")
    if suffix in (".webp",".wav"):
        kind = b"WEBP" if suffix == ".webp" else b"WAVE"
        if not header.startswith(b"RIFF") or header[8:12] != kind:
            raise ValueError("无效的图片或声音文件")
    if record["file"].endswith(".glb"):
        data = gltf(path)
        if any("uri" in item for key in ("images","buffers") for item in data.get(key,[])):
            raise ValueError("only self-contained GLB files are accepted")
    for existing in directory.glob("*/*/record.json"):
        if read_json(existing)["sha256"] == record["sha256"]:
            raise ValueError(f"reuse existing asset: {existing}")
    dest = directory/record["id"]/str(record["version"])
    if dest.exists():
        raise ValueError("该 ID 与版本已存在，请增加版本号")
    dest.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=directory) as tmp:
        staging = Path(tmp)/"revision"
        staging.mkdir()
        shutil.copyfile(path, staging/record["file"])
        if digest(staging/record["file"]) != record["sha256"]:
            raise ValueError("source changed during staging")
        shutil.copyfile(evidence, staging/"LICENSE.txt")
        if digest(staging/"LICENSE.txt") != record["license_sha256"]:
            raise ValueError("license changed during staging")
        (staging/"record.json").write_bytes(json_bytes(record))
        staging.rename(dest)
    return dest


@contextmanager
def exclusive_intake():
    # Independent workbench windows share one catalog. Serialize duplicate checks and writes.
    OUT.mkdir(parents=True,exist_ok=True)
    with (OUT/"intake.lock").open("a+b") as lock:
        if os.name == "nt":
            import msvcrt
            lock.seek(0, os.SEEK_END)
            if lock.tell() == 0:
                lock.write(b"\0")
                lock.flush()
            lock.seek(0)
            msvcrt.locking(lock.fileno(), msvcrt.LK_LOCK, 1)
            try:
                yield
            finally:
                lock.seek(0)
                msvcrt.locking(lock.fileno(), msvcrt.LK_UNLCK, 1)
        else:
            import fcntl
            fcntl.flock(lock, fcntl.LOCK_EX)
            try:
                yield
            finally:
                fcntl.flock(lock, fcntl.LOCK_UN)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--preview", action="store_true")
    mode.add_argument("--index", action="store_true")
    parser.add_argument("source",type=Path)
    parser.add_argument("license_text",type=Path)
    for field in ("id","name","kind","author","url","license","usage"):
        parser.add_argument("--"+field, required=True)
    parser.add_argument("--version",type=int,default=1)
    parser.add_argument("--tags",nargs="*",default=[])
    values = vars(parser.parse_args())
    preview, refresh = values.pop("preview"), values.pop("index")
    source, license_text = values.pop("source"),values.pop("license_text")
    if preview:
        with tempfile.TemporaryDirectory() as tmp:
            register(source,license_text,values,Path(tmp))
        return
    with exclusive_intake():
        dest = register(source,license_text,values)
        if refresh:
            try:
                write_atomic(OUT/"library.json",json_bytes(build()))
            except Exception as exc:
                raise RuntimeError(f"原件已登记，请修复以下问题后执行 make art-index  /  {exc}") from exc
        print(dest)


if __name__ == "__main__":
    try:
        main()
    except ValidationError as exc:
        sys.exit(f"字段格式或素材类型不匹配  /  {exc.message}")
    except (OSError,ValueError,RuntimeError) as exc:
        sys.exit(str(exc))
