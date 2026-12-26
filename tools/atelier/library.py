"""Build the editor-only search index from production sources and actual runtime files."""
import hashlib
import json
import re
import struct
import sys
from collections import defaultdict, Counter
from functools import lru_cache
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/asset_pipeline"))
from catalog import json_bytes, load_registry, load_schema, read_json, write_atomic

CLIENT = ROOT / "apps/client"
OUT = ROOT / "build/atelier"
SOURCE = ROOT / "production/art/atelier"
CATEGORIES = {"equipment": "武器", "gear": "防具", "environment": "建筑", "feedback": "掉落",
              "character": "角色", "monster": "怪物"}


@lru_cache(None)
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify(path, expected):
    if digest(path) != expected:
        raise ValueError(f"stale or corrupted asset: {path}")


def gltf(path):
    with path.open("rb") as stream:
        header = stream.read(20)
        if len(header) != 20:
            raise ValueError(f"bad GLB: {path}")
        magic, version, length, size, tag = struct.unpack("<4sIII4s", header)
        if (magic, version, length, tag) != (b"glTF", 2, path.stat().st_size, b"JSON"):
            raise ValueError(f"bad GLB: {path}")
        if size > length - len(header):
            raise ValueError(f"bad GLB: {path}")
        data = json.loads(stream.read(size))
        if not isinstance(data, dict) or not data.get("meshes"):
            raise ValueError(f"missing GLB mesh: {path}")
        return data


def validate(rows, looks):
    load_schema(ROOT / "shared/schemas/art-look.schema.json").validate(looks)
    for key, row in rows.items():
        for dep in row["deps"]:
            if dep not in rows:
                raise ValueError(f"{key}: missing {dep}")
    names = set()
    for look in looks:
        if look["name"] in names:
            raise ValueError("duplicate look")
        names.add(look["name"])
        for field, kinds in {"actor": ["角色"], "weapon": ["武器"], "monster": ["怪物", "首领"],
                             "fx": ["技能"], "sound": ["音效"], "map": ["地图"]}.items():
            if rows.get(look[field], {}).get("kind") not in kinds:
                raise ValueError(f"incompatible {field}: {look[field]}")
        if "icon" in look and rows.get(look["icon"],{}).get("kind") not in ("图标","物品"):
            raise ValueError("invalid icon")
        if look["action"] not in rows[look["actor"]]["actions"]:
            raise ValueError("unknown action")
        slots = set()
        for key in look["gear"]:
            row = rows.get(key, {})
            if row.get("kind") != "防具" or row["slot"] in slots:
                raise ValueError(f"invalid gear: {key}")
            slots.add(row["slot"])


def reference_lines():
    refs = defaultdict(set)
    paths = list((ROOT / "content").glob("**/*.json"))
    for directory in ["combat", "world", "map", "bootstrap"]:
        paths.extend((CLIENT / directory).glob("*.gd"))
    for path in sorted(paths):
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            for token in re.findall(r'"([\w./:-]+)"', line):
                if token != "asset." + path.stem or path.parent.name != "assets":
                    refs[token].add(f"{path.relative_to(ROOT).as_posix()}:{n}")
    return refs


def build():
    digest.cache_clear()
    registry = load_registry(ROOT)
    entries = read_json(CLIENT / "generated/assets.json")["assets"]
    if set(entries) != set(registry):
        raise ValueError("rebuild content before indexing")
    bundle = read_json(CLIENT / "generated/maps.json")
    refs = reference_lines()
    rows = {}
    duplicates = defaultdict(list)

    def add(key, kind, name, path, *, source=None, rights="Mini Legend · internal-original",
            tags=(), deps=(), status="pending", version=1, **extra):
        if key in rows:
            raise ValueError(f"duplicate ID {key}")
        source = source or path
        if not source.is_file():
            raise ValueError(f"missing source {source}")
        uri = "res://" + path.relative_to(CLIENT).as_posix() if path.is_relative_to(CLIENT) else path.relative_to(ROOT).as_posix()
        uses = sorted(refs[key] | refs[uri])
        sha = digest(path)
        if not extra.get("owner") and status != "source":
            duplicates[sha].append(key)
        rows[key] = dict(id=key, kind=kind, name=name, path=uri, bytes=path.stat().st_size,
                         sha=sha, source=source.relative_to(ROOT).as_posix(), rights=rights,
                         tags=list(tags), deps=list(deps), refs=uses, status=status, version=version,
                         quality="已签收" if status == "approved" else "待评审", **extra)
        return rows[key]

    external = ROOT / "production/art/external/quaternius"
    for rel, record in read_json(external / "SOURCE.json")["files"].items():
        verify(external / rel, record["sha256"])
    monsters = {m["asset"]: (k, m) for area in bundle["combat"].values()
                for k, m in area.get("monsters", {}).items()}
    slots = {v["asset"]: v["slot"] for area in bundle["growth"].values()
             for v in area["items"].values() if v.get("asset") and v.get("slot")}
    for key, entry in entries.items():
        reg = registry[key]
        slug = key.split(".")[1]
        path = CLIENT / entry["model"][6:]
        manifest = read_json(ROOT / "build/phase2-assets/manifests" / reg["manifest"])
        verify(path, manifest["sha256"])
        verify(ROOT / reg["source"], manifest["source"]["sha256"])
        data = gltf(path)
        kind = CATEGORIES[reg["category"]]
        if kind == "角色" and not entry.get("attachments"):
            kind = "NPC"
        template, definition = monsters.get(key, ("", {}))
        if definition.get("boss"):
            kind = "首领"
        rights = reg["provenance"]
        common = dict(source=ROOT / reg["source"], rights=rights["author"] + " · " + rights["license"],
                      status=reg["review"]["status"], version=reg["version"])
        actions = entry.get("animations", [])
        item = add(key, kind, reg["display_name"], path, **common, tags=[reg["category"], entry["origin"]],
                   slot=slots.get(key, ""), actions=actions, template=template, lod=entry["lods"],
                   materials=len(data.get("materials", [])), generator=reg["generator"],
                   provenance=rights, deps=[e["asset"] for e in entry.get("attachments", [])])
        for tex in data.get("images", []):
            filename = tex["name"]
            tid = "texture." + filename
            add(tid, "纹理", filename, path.with_name(slug + "_" + filename + ".png"),
                source=ROOT / reg["texture_spec"], rights=common["rights"], tags=[slug,filename.split("_")[-1]])
            item["deps"].append(tid)
        for i, mat in enumerate(data["materials"]):
            add("material." + slug + "." + mat["name"].lower(), "材质", mat["name"], path,
                **common, owner=key, surface=i, deps=[key], tags=[slug])
        for action in actions:
            add(f"clip.{slug}.{action}", "动作", item["name"] + " · " + action, path, **common,
                owner=key, action=action, seconds=entry["action_lengths_s"][action], deps=[key])
        if data.get("skins"):
            add("rig." + slug, "骨骼", item["name"] + " · 骨架", path, **common, owner=key,
                bones=len(data["skins"][0]["joints"]), tags=entry["sockets"], deps=[key])

    kit = read_json(SOURCE/"kit.json")
    kit_path = CLIENT/"addons/art_atelier/generated"
    metrics = read_json(kit_path/"kit.json")
    additions = {}
    for slug, spec in kit["pieces"].items():
        base = spec["base"]
        key = "candidate."+slug
        path = kit_path/(slug+".glb")
        report = metrics[slug]
        verify(path, report["sha256"])
        model = dict(entries[base], display_name=spec["name"], model="res://"+path.relative_to(CLIENT).as_posix(),
                     bounds_m=report["bounds_m"], lods=report["lods"], textures=[])
        data = gltf(path)
        if set(model.get("animations", [])) != {a["name"] for a in data.get("animations", [])}:
            raise ValueError(f"{key}: incompatible clips")
        additions[key] = model
        item = add(key, CATEGORIES[spec["category"]], spec["name"], path, source=SOURCE/"kit.json",
                   status="candidate", version=kit["version"], base=base, template=rows[base]["template"],
                   generator="production/generators/atelier.py", slot=rows[base]["slot"], tags=["巡夜","Blender"],
                   lod=model["lods"], actions=model.get("animations", []), materials=len(data["materials"]), deps=[base])
        for i, mat in enumerate(data["materials"]):
            add(f"material.{slug}."+mat["name"].lower(), "材质", mat["name"], path,
                owner=key, source=SOURCE/"kit.json", status="candidate", version=kit["version"],
                surface=i, deps=[key], tags=[slug])
        for action in model.get("animations", []):
            add(f"clip.{slug}.{action}", "动作", item["name"]+" · "+action, path, owner=key,
                status="candidate", source=SOURCE/"kit.json", action=action, version=kit["version"],
                seconds=model["action_lengths_s"][action], deps=[key])
        for image in data.get("images",[]):
            tid = "texture."+image["name"]
            item["deps"].append(tid)
            model["textures"].append({"name":image["name"]+".png"})
        if data.get("skins"):
            add("rig."+slug,"骨骼",spec["name"]+" · 骨架",path,owner=key,source=SOURCE/"kit.json",
                status="candidate",version=kit["version"],bones=len(data["skins"][0]["joints"]),deps=[key])

    for key, record in bundle["maps"].items():
        if not record.get("scene"):
            continue
        slug = key.split(".")[1]
        path = CLIENT / record["scene"][6:]
        verify(path, record["scene_sha256"])
        spec = ROOT / f"production/art/maps/{slug}.json"
        style = read_json(spec)
        add(key, "地图", record["display_name"], path, source=spec, tags=[style.get("biome", "地图")],
            generator=style["generator"], deps=["lighting." + slug, "image.minimap_" + slug])
        add("lighting." + slug, "光照", record["display_name"], spec, lighting=style.get("lighting", {}), owner=key)
        for mat in gltf(path)["materials"]:
            part = mat["name"]
            group = "植被" if part in ("Pine", "PineTip", "OrchardLeaf", "Root", "Moss") else "地图组件"
            add(f"part.{slug}.{part.lower()}", group, record["display_name"]+" · "+part, path,
                source=spec, owner=key, part=part, deps=[key])
    add("fixture.beacon", "原型", "Phase 0 信标", CLIENT/"assets/generated/phase0_beacon.glb",
        source=ROOT/"production/art/fixtures/beacon.json", status="fixture")
    audio = read_json(ROOT/"production/art/audio/audio.json")
    for clip in read_json(CLIENT/"generated/combat_audio.json")["clips"]:
        path = CLIENT/"assets/combat/audio"/clip["file"]
        verify(path, clip["sha256"])
        verify(ROOT/clip["source"], clip["sha256"])
        kind = {"ambience":"环境音", "music":"音乐"}.get(clip["kind"], "音效")
        add(clip["id"], kind, clip["id"], path, source=ROOT/clip["source"], rights=audio["rights"],
            tags=[clip["kind"]], generator=audio["generator"])
    for path in sorted((CLIENT/"generated").rglob("*.png")):
        add("image."+path.stem, "地图图像", path.stem, path,
            source=ROOT/"tools/content_pipeline"/("minimap.py" if path.stem.startswith("minimap") else "atlas_art.py"))
    for path in [CLIENT/"icon.svg", *sorted((CLIENT/"combat/icons").rglob("*.svg"))]:
        group = path.parent.name
        item = ROOT/f"content/items/{path.stem}.json"
        name = read_json(item)["display_name"] if group == "items" and item.exists() else path.stem
        row = add(f"icon.{group}.{path.stem}", "物品" if group=="items" else "图标", name, path, tags=[group])
        if group == "items" and item.exists():
            row["refs"].append(item.relative_to(ROOT).as_posix())
            if read_json(item).get("asset"):
                row["deps"].append(read_json(item)["asset"])
    for path in sorted((CLIENT/"combat").glob("*.gdshader")):
        add("shader."+path.stem, "Shader", path.stem, path, tags=["VFX"])
    for path in sorted((ROOT/"content/skills").glob("*.json")):
        skill = read_json(path)
        if skill["kind"] == "active":
            add(skill["id"], "技能", skill["display_name"], path, tags=["VFX", skill["element"]],
                deps=["shader.combat_skill_fx"], params=skill)
    for k, name in {"combat_hud":"战斗 HUD","combat_bag":"行囊","character_panel":"角色面板","map_panel":"大地图"}.items():
        add("ui."+k, "界面", name, CLIENT/f"combat/{k}.gd")
    paving = SOURCE/"paving.png"
    ai = read_json(SOURCE/"SOURCE.json")
    verify(paving, ai["sha256"])
    add(ai["id"], "候选", "巡夜 · 旧城石板", paving, source=SOURCE/"SOURCE.json", rights=ai["usage"], tags=["AI","地表"], status="candidate")
    for path in sorted((ROOT/"docs/reports/warrior-rebuild/art").glob("*.png")):
        add("ref."+path.stem,"参考图",path.stem,path,status="reference",tags=["战士","对照"])
    add("font.combat","字体","界面 · 系统字体 500 / 700",CLIENT/"combat/combat_ui.gd",
        rights="SystemFont · 系统提供，不打包字体文件", tags=["Noto Sans CJK SC","PingFang SC","Microsoft YaHei","WenQuanYi"])
    for entry in read_json(external/"SOURCE.json")["assets"]:
        add(entry["id"],"素材源",entry["title"],external/"SOURCE.json",status="source",
            rights=entry["author"]+" · "+entry["license"]+" · "+entry["original_url"],tags=["Quaternius"])
        for key in ["asset.waywatcher","asset.waywatcher_female"]:
            rows[key]["deps"].append(entry["id"])
    schema = load_schema(ROOT/"shared/schemas/art-source.schema.json")
    for file in sorted((SOURCE/"incoming").glob("source.*/*/record.json")):
        meta = read_json(file)
        schema.validate(meta)
        if file.parent.parts[-2:] != (meta["id"],str(meta["version"])):
            raise ValueError(f"{file}: inconsistent source identity")
        if not (file.parent/"LICENSE.txt").read_text().strip():
            raise ValueError("empty license record")
        verify(file.parent/"LICENSE.txt",meta["license_sha256"])
        path = file.parent/meta["file"]
        verify(path,meta["sha256"])
        add(meta["id"]+".v"+str(meta["version"]),meta["kind"],meta["name"],path,
            source=file,version=meta["version"],tags=meta["tags"],status="candidate",
            rights=" · ".join(meta[k] for k in ["author","license","url","usage"]))
    looks = read_json(SOURCE/"looks.json")
    validate(rows, looks)
    showcase = {look[field] for look in looks for field in ("actor","weapon","fx","sound","monster","map")}
    showcase.update(g for look in looks for g in look["gear"])
    showcase.update(("candidate.paving","candidate.vigil_spire"))
    for key, row in rows.items():
        for dep in row["deps"]:
            rows[dep]["refs"].append(key)
        role = "候选" if row["status"]=="candidate" else "运行时"
        if row["status"] in ("source","fixture","reference"):
            role = {"source":"制作源","fixture":"原型","reference":"参考"}[row["status"]]
        row["role"] = role
        tier = "主视觉" if row.get("owner", key) in showcase else "通用"
        if role in ("制作源", "原型", "参考") or key.startswith("source."):
            tier = "参考与研究"
        row["tier"] = tier
        row["tags"].extend([row["quality"], row["status"], role, tier])
        row["thumb"] = rows.get(row.get("owner"),row)["sha"]
    for group in duplicates.values():
        if len(group)>1:
            for key in group:
                rows[key]["same"] = sorted(set(group)-{key})
    return {"schema":1,"additions":additions, "looks":looks, "rows":rows, "counts":dict(Counter(r["kind"] for r in rows.values()))}


if __name__ == "__main__":
    index = build()
    write_atomic(OUT/"library.json", json_bytes(index))
    print(len(index["rows"]), index["counts"])
