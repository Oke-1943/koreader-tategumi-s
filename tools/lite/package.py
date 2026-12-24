#!/usr/bin/env python3
"""Build the installable packages of this fork.

Everything native comes unchanged from the release packages of koreader-tategumi:
only the Lua part is replaced, so no cross-compiler is needed.

    package.py android <upstream .apk> <output .apk> --build-tools DIR --keystore FILE
    package.py kindle  <upstream .zip> <output .zip>

Android also needs 7z, zipalign and apksigner (build-tools), and java in the PATH.
The keystore password is read from the environment variable LITE_KEYSTORE_PASS.
"""

import argparse
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile
import zlib
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
LITE_VERSION = (REPO / "tools/lite/VERSION").read_text().strip()
SOURCES = ["reader.lua", "datastorage.lua", "defaults.lua", "frontend"]
LANGUAGES = {"ja", "templates"}

# Same length as the original ones, so that no table has to be rebuilt.
APP_ID = ("org.koreader.launcher", "org.koreader.tatelite")
APP_NAME = "KOReader-s"
APP_LABEL = ("KOReader", APP_NAME) # (any length)


def overlay(payload: Path) -> str:
    """Replace the Lua part of an extracted release, and drop what is not needed.
    Returns the new revision."""
    for name in SOURCES:
        target = payload / name
        if target.is_dir():
            shutil.rmtree(target)
            shutil.copytree(REPO / name, target)
        else:
            shutil.copyfile(REPO / name, target)
    # The plugins are the ones of the release (which excludes some, by platform)
    for plugin in (payload / "plugins").iterdir():
        source = REPO / "plugins" / plugin.name
        if source.is_dir():
            shutil.copytree(source, plugin, dirs_exist_ok=True)
    for language in (payload / "l10n").iterdir():
        if language.is_dir() and language.name not in LANGUAGES:
            shutil.rmtree(language)
    shutil.copytree(REPO / "resources/dict", payload / "resources/dict")
    revision = payload / "git-rev"
    text = f"{revision.read_text().strip()}_lite{LITE_VERSION}"
    revision.write_text(text + "\n", newline="\n")
    return text


def replace_once(data: bytes, old: bytes, new: bytes) -> bytes:
    if len(old) != len(new) or data.count(old) != 1:
        raise SystemExit(f"unexpected content: {old!r} found {data.count(old)} times")
    return data.replace(old, new)


def replace_string(data: bytes, old: str, new: str) -> bytes:
    """Replace a string of the UTF-16 pool at the start of a binary XML file."""
    kind, _, total = struct.unpack_from("<HHI", data, 0)
    pool, _, size, count, styles, flags, start, _ = struct.unpack_from("<HHIIIIII", data, 8)
    if (kind, pool) != (3, 1) or styles or flags & 0x100 or total != len(data):
        raise SystemExit("unexpected manifest format")
    strings = []
    for offset in struct.unpack_from(f"<{count}I", data, 8 + 28):
        at = 8 + start + offset
        length = struct.unpack_from("<H", data, at)[0]
        if length & 0x8000:
            raise SystemExit("unexpected long string in the manifest")
        strings.append(data[at + 2:at + 2 + length * 2].decode("utf-16le"))
    if strings.count(old) != 1:
        raise SystemExit(f"unexpected content: {old!r} found {strings.count(old)} times")
    strings[strings.index(old)] = new
    offsets, content = [], b""
    for text in strings:
        offsets.append(len(content))
        content += struct.pack("<H", len(text)) + text.encode("utf-16le") + b"\0\0"
    content += b"\0" * (-len(content) % 4)
    start = 28 + 4 * count
    header = struct.pack("<HHIIIIII", 1, 28, start + len(content), count, 0, flags, start, 0)
    body = header + struct.pack(f"<{count}I", *offsets) + content + data[8 + size:]
    return struct.pack("<HHI", 3, 8, 8 + len(body)) + body


def patch_manifest(data: bytes) -> bytes:
    def entry(text):  # entry of a UTF-16 string pool
        return struct.pack("<H", len(text)) + text.encode("utf-16le") + b"\0\0"
    data = replace_once(data, entry(APP_ID[0]), entry(APP_ID[1]))
    data = replace_once(data, entry(APP_ID[0] + ".provider"), entry(APP_ID[1] + ".provider"))
    return replace_string(data, *APP_LABEL)


def patch_dex(data: bytes) -> bytes:
    # (The new names sort at the same place in the string table)
    for suffix in ("", ".provider"):
        old, new = ((name + suffix).encode() for name in APP_ID)
        data = replace_once(data, bytes([len(old)]) + old + b"\0", bytes([len(new)]) + new + b"\0")
    data = data[:12] + hashlib.sha1(data[32:]).digest() + data[32:]
    return data[:8] + struct.pack("<I", zlib.adler32(data[12:])) + data[12:]


def run(*command):
    subprocess.run([str(part) for part in command], check=True, stdout=subprocess.DEVNULL)


def tool(directory: Path, name: str) -> Path:
    for candidate in (name, name + ".exe", name + ".bat"):
        if (directory / candidate).is_file():
            return directory / candidate
    raise SystemExit(f"{name} not found in {directory}")


def android(args):
    seven_zip = args.seven_zip or shutil.which("7z") or shutil.which("7za")
    if not seven_zip:
        raise SystemExit("7z not found")
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        payload = tmp / "payload"
        archive = tmp / "koreader.7z"
        unsigned = tmp / "unsigned.apk"
        aligned = tmp / "aligned.apk"
        with zipfile.ZipFile(args.source) as source:
            archive.write_bytes(source.read("assets/module/koreader.7z"))
            run(seven_zip, "x", "-y", f"-o{payload}", archive)
            archive.unlink()
            revision = overlay(payload)
            # "git-rev" goes last: if the first start is interrupted, what was extracted
            # must not look complete
            items = sorted(item.name for item in payload.iterdir() if item.name != "git-rev")
            for part in (items, ["git-rev"]):
                subprocess.run([seven_zip, "a", "-mx=9", "-ms=on", "-m0=lzma2", str(archive), *part],
                               cwd=payload, check=True, stdout=subprocess.DEVNULL)
            with zipfile.ZipFile(unsigned, "w") as target:
                for info in source.infolist():
                    name = info.filename
                    if name.startswith("META-INF/") and name.endswith((".SF", ".RSA", ".MF", ".EC")):
                        continue
                    data = source.read(name)
                    if name == "AndroidManifest.xml":
                        data = patch_manifest(data)
                    elif name == "classes.dex":
                        data = patch_dex(data)
                    elif name == "assets/module/koreader.7z":
                        data = archive.read_bytes()
                    elif name == "assets/module/version.txt":
                        # The payload is extracted again on every start where this is not
                        # the content of its "git-rev"
                        data = f"{revision}\n".encode()
                    entry = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
                    entry.compress_type = info.compress_type
                    target.writestr(entry, data)
        run(tool(args.build_tools, "zipalign"), "-f", "-p", "4", unsigned, aligned)
        signer = args.build_tools / "lib" / "apksigner.jar"
        run("java", "-jar", signer, "sign", "--ks", args.keystore, "--ks-pass", "env:LITE_KEYSTORE_PASS",
            "--v4-signing-enabled", "false", "--out", args.output, aligned)
        run("java", "-jar", signer, "verify", args.output)


KUAL_MENU = {
    "items": [
        {
            "name": APP_NAME,
            "priority": 0,
            "action": "/mnt/us/koreader-lite/koreader.sh",
            "params": "--kual",
            "status": False,
            "internal": f"status Start {APP_NAME}",
        },
    ],
}


def kindle(args):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        modes = {}
        with zipfile.ZipFile(args.source) as source:
            source.extractall(root)
            for info in source.infolist():
                modes[info.filename.replace("koreader/", "koreader-lite/", 1)] = info.external_attr
        payload = root / "koreader-lite"
        (root / "koreader").rename(payload)
        overlay(payload)
        # Next to an upstream installation, not over it
        shutil.rmtree(root / "extensions")
        extension = root / "extensions" / "koreader-lite"
        extension.mkdir(parents=True)
        (extension / "menu.json").write_text(json.dumps(KUAL_MENU, indent=4) + "\n", newline="\n")
        (extension / "config.xml").write_text("""<?xml version="1.0" encoding="UTF-8"?>
<extension>
    <information>
        <name>%s</name>
        <version>%s</version>
        <author>koreader-tategumi-s</author>
        <id>koreader-lite</id>
    </information>
    <menus>
        <menu type="json" dynamic="true">menu.json</menu>
    </menus>
</extension>
""" % (APP_NAME, LITE_VERSION), newline="\n")
        Path(args.output).unlink(missing_ok=True)
        with zipfile.ZipFile(args.output, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as target:
            for path in sorted(root.rglob("*")):
                if path.is_dir():
                    continue
                name = path.relative_to(root).as_posix()
                entry = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
                entry.create_system = 3
                entry.external_attr = modes.get(name) or (0o100644 << 16)
                entry.compress_type = zipfile.ZIP_DEFLATED
                target.writestr(entry, path.read_bytes())


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(required=True)
    command = commands.add_parser("android")
    command.add_argument("source")
    command.add_argument("output")
    command.add_argument("--build-tools", type=Path, required=True)
    command.add_argument("--keystore", required=True)
    command.add_argument("--seven-zip")
    command.set_defaults(run=android)
    command = commands.add_parser("kindle")
    command.add_argument("source")
    command.add_argument("output")
    command.set_defaults(run=kindle)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    sys.exit(main())
