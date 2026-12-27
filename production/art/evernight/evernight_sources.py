"""Fetch selected CC0 glTF assets from Poly Haven. Use --lock to refresh manifest."""
import concurrent.futures
import hashlib
import json
from pathlib import Path
import sys
import time
import urllib.request

HERE = Path(__file__).resolve().parent
CACHE = HERE.parents[2]/"build/evernight/sources"
LOCK = HERE/"evernight_sources.json"
NAMES = """gothic_statue stone_fire_pit Lantern_01 rock_moss_set_01 rock_09 coastal_cliff_02
fir_sapling_medium fern_02 wooden_crate_01 wine_barrel_01 treasure_chest large_castle_door
brass_pot_01 wooden_bucket_01 wooden_lantern_01 brass_candleholders wicker_basket_01 wooden_table_02 brass_vase_02 wooden_bowl_01 food_apple_01""".split()


def fetch(url):
    for i in range(3):
        try:
            req = urllib.request.Request(url, headers={"User-Agent":"MiniMir/1.0 (game environment art)"})
            with urllib.request.urlopen(req, timeout=65) as stream:
                return stream.read()
        except OSError:
            if i == 2:
                raise
            time.sleep(2)


SURFACES = ["monastery_stone_floor","roof_slates_02","castle_brick_01","quatrefoil_jacquard_fabric","mossy_cobblestone"]


def source(name):
    data = json.loads(fetch("https://api.polyhaven.com/files/"+name))
    if name in SURFACES:
        return {key+".jpg":[data[key]["2k"]["jpg"][k] for k in ("url","md5")]
                for key in ("Diffuse","nor_gl","arm")}
    item = data["gltf"]["1k"]["gltf"]
    files = {name+".gltf":item, **item["include"]}
    if name in ("fir_sapling_medium","fern_02"):
        files["mask.png"]=data["Alpha" if name=="fern_02" else "twigs_alpha"]["1k"]["png"]
    return {key:[value["url"], value["md5"]] for key,value in files.items()}


def download(job):
    key, (url, checksum) = job
    target = CACHE/key
    if not target.resolve().is_relative_to(CACHE.resolve()):
        raise ValueError(key)
    target.parent.mkdir(parents=True, exist_ok=True)
    data = target.read_bytes() if target.exists() else fetch(url)
    if hashlib.md5(data).hexdigest() != checksum:
        raise ValueError(key)
    if not target.exists():
        target.write_bytes(data)


if __name__ == "__main__":
    with concurrent.futures.ThreadPoolExecutor(5) as pool:
        if "--lock" in sys.argv:
            models=json.loads(fetch("https://api.polyhaven.com/assets?t=models"))
            models.update(json.loads(fetch("https://api.polyhaven.com/assets?t=textures")))
            lock = {n:dict(source="https://polyhaven.com/a/"+n,authors=models[n]["authors"],
                           license="CC0-1.0",files=f) for n,f in zip(NAMES+SURFACES,pool.map(source,NAMES+SURFACES))}
            LOCK.write_text(json.dumps(lock,indent=2,ensure_ascii=False)+"\n",encoding="utf8")
        lock=json.loads(LOCK.read_text(encoding="utf8"))
        jobs=[(name+"/"+k,v) for name,entry in lock.items() for k,v in entry["files"].items()]
        list(pool.map(download,jobs))
        print("Verified",len(jobs),"files for",len(lock),"models")
