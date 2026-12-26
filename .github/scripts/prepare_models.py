#!/usr/bin/env python3
"""Unzip, verify, inspect and organize glTF/GLB models. Run from the repo root."""
import json, os, shutil, struct, sys, zipfile
from pathlib import Path
from urllib.parse import unquote

ROOT = Path.cwd()
OUT = ROOT / "models"
EXTRACT = OUT / "extracted"
MARK = ".generated"

def skipped(p):
    rel = p.relative_to(ROOT)
    if ".git" in rel.parts or "__MACOSX" in rel.parts or p.name.startswith("._"):
        return True
    return EXTRACT in p.parents or any((d / MARK).exists() for d in p.parents if OUT in d.parents)

def find(base, exts):
    return sorted(p for p in base.rglob("*") if p.is_file() and p.suffix.lower() in exts)

def unzip(src, dest):
    shutil.rmtree(dest, ignore_errors=True)
    with zipfile.ZipFile(src) as z:
        bad = z.testzip()
        if bad:
            raise ValueError(f"corrupt entry {bad}")
        z.extractall(dest)  # zipfile strips absolute paths and '..'
    for inner in find(dest, {".zip"}):
        unzip(inner, inner.with_suffix(""))

def load(path, errors):
    data = path.read_bytes()
    if data.startswith(b"version https://git-lfs"):
        raise ValueError("Git LFS pointer, real file not downloaded")
    if path.suffix.lower() == ".gltf":
        return json.loads(data.decode("utf-8-sig")), None
    magic, version, length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2:
        raise ValueError("not a glTF 2.0 binary")
    if length != len(data):
        errors.append(f"header says {length} bytes, file has {len(data)}")
    doc, blob, off = None, None, 12
    while off + 8 <= len(data):
        size, kind = struct.unpack_from("<I4s", data, off)
        chunk = data[off + 8: off + 8 + size]
        if len(chunk) != size:
            errors.append("truncated chunk")
        if kind == b"JSON":
            doc = json.loads(chunk)
        elif kind == b"BIN\0":
            blob = chunk
        off += 8 + size
    if doc is None:
        raise ValueError("no JSON chunk")
    return doc, blob

def inspect(path):
    errors, info = [], {"file": str(path.relative_to(ROOT)), "joints": 0, "skins": 0,
                        "ibm": "-", "anims": [], "errors": []}
    info["errors"] = errors
    try:
        doc, blob = load(path, errors)
        buffers = doc.get("buffers", [])
        for kind in ("buffers", "images"):
            for i, item in enumerate(doc.get(kind, [])):
                uri = item.get("uri")
                size = None
                if uri is None:
                    if kind == "buffers":
                        size = len(blob) if blob is not None else 0
                elif not uri.startswith("data:"):
                    target = path.parent / unquote(uri)
                    if not target.is_file():  # exact case matters on iOS
                        errors.append(f"missing {uri}")
                        continue
                    if target.name not in os.listdir(target.parent):
                        errors.append(f"wrong letter case: {uri}")
                    size = target.stat().st_size
                    if size == 0:
                        errors.append(f"empty {uri}")
                if kind == "buffers" and size is not None and size < item["byteLength"]:
                    errors.append(f"buffer {i} truncated ({size} < {item['byteLength']})")
        for i, view in enumerate(doc.get("bufferViews", [])):
            if view.get("byteOffset", 0) + view["byteLength"] > buffers[view["buffer"]]["byteLength"]:
                errors.append(f"bufferView {i} out of range")
        acc = doc.get("accessors", [])
        skins = doc.get("skins", [])
        info["skins"] = len(skins)
        info["joints"] = len({j for s in skins for j in s["joints"]})
        if skins:
            good = sum("inverseBindMatrices" in s and
                       acc[s["inverseBindMatrices"]]["count"] >= len(s["joints"]) for s in skins)
            info["ibm"] = f"{good}/{len(skins)}"
        for n, a in enumerate(doc.get("animations", [])):
            times = [acc[s["input"]] for s in a["samplers"]]
            info["anims"].append({
                "name": a.get("name", f"clip_{n}"),
                "seconds": round(max((t.get("max", [0])[0] for t in times), default=0), 3),
                "channels": len(a["channels"]),
                "paths": sorted({c["target"]["path"] for c in a["channels"]})})
        info["extensions"] = doc.get("extensionsRequired", [])
    except Exception as e:
        errors.append(f"unreadable: {e}")
    return info

def main():
    OUT.mkdir(exist_ok=True)
    jobs, results, used = [], [], set()
    loose = [p for p in find(ROOT, {".glb", ".gltf"}) if not skipped(p)]
    for z in [p for p in find(ROOT, {".zip"}) if not skipped(p)]:
        dest = EXTRACT / z.stem
        try:
            unzip(z, dest)
            found = find(dest, {".glb", ".gltf"})
            found = [p for p in found if "__MACOSX" not in p.parts and not p.name.startswith("._")]
            if not found:
                raise ValueError("no .glb or .gltf inside")
            jobs += [(z.stem, dest, p) for p in found]
        except Exception as e:
            results.append({"file": z.name, "errors": [str(e)], "joints": 0,
                            "skins": 0, "ibm": "-", "anims": []})
    jobs += [(p.stem, None, p) for p in loose]
    for name, base, path in jobs:
        info = inspect(path)
        results.append(info)
        if info["errors"]:
            continue
        slug, n = name, 2
        while slug.lower() in used or slug == "extracted":
            slug, n = f"{name}_{n}", n + 1
        used.add(slug.lower())
        dest = OUT / slug
        if dest.exists() and not (dest / MARK).exists():
            dest = OUT / f"{slug}_ready"
        shutil.rmtree(dest, ignore_errors=True)
        if base:
            shutil.copytree(base, dest)
            info["ready"] = str((dest / path.relative_to(base)).relative_to(ROOT))
        else:  # loose file: copy it with its referenced companions
            doc = load(path, [])[0]
            uris = [unquote(x["uri"]) for k in ("buffers", "images") for x in doc.get(k, [])
                    if x.get("uri") and not x["uri"].startswith("data:")]
            for rel in [path.name] + uris:
                target = dest / rel
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(path.parent / rel, target)
            info["ready"] = str((dest / path.name).relative_to(ROOT))
        (dest / MARK).touch()

    lines = ["| Model | Status | Skins | Joints | Bind matrices | Animations (s, channels) |",
             "|---|---|---|---|---|---|"]
    for r in results:
        status = "; ".join(r["errors"]) or "OK"
        if r.get("extensions"):
            status += " (requires " + ", ".join(r["extensions"]) + ")"
        clips = ", ".join(f"{a['name']} ({a['seconds']}, {a['channels']})" for a in r["anims"]) or "none"
        cells = [r["file"], status, r["skins"], r["joints"], r["ibm"], clips]
        lines.append("| " + " | ".join(str(c).replace("|", "/") for c in cells) + " |")
    report = "\n".join(lines) + "\n"
    print(report)
    (OUT / "report.md").write_text(report)
    (OUT / "report.json").write_text(json.dumps(results, indent=2))
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
            f.write(report)
    if not results:
        sys.exit("No models or zips found")
    if any(r["errors"] for r in results):
        sys.exit("Some models are broken, see the table")

if __name__ == "__main__":
    main()
