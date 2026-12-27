"""Offline art bake after make map-scene. Requires Pillow."""
import json
from pathlib import Path

from PIL import Image, ImageDraw
import plan

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def load(path):
    return json.loads((ROOT / path).read_text(encoding="utf8"))


def bake():
    layout = load("content/maps/embermoon_city.json")["layout"]
    layout.update(load("build/phase2-map/embermoon_city-report.cartography.json"))
    npcs = [load(f"content/npcs/{key}.json") for key in [*plan.STATIONS, "wayfinder"]]
    portals = [dict(load(f"content/portals/city_to_{key}.json"), color=color)
               for key, _, color in [*plan.GATES, ("wild", 0, "ffd884")]]
    size=layout["minimap"]["width_px"]
    im=Image.new("RGB",(size,size),"#162731")
    draw=ImageDraw.Draw(im)

    def pt(p):
        x,z=p
        return (size*.5+10*x, size*.5+10*z)
    def dot(p,r,color,edge=None,w=3):
        x,y=pt(p)
        draw.ellipse((x-r,y-r,x+r,y+r),color,edge,w)
    for w,c in [(157,"#456573"),(135,"#1c4556"),(92,"#14384d")]:
        for point in layout["river"]:
            dot(point,w/2,c)
    for x,z in layout["trees"]:
        u,v=pt([x,z])
        draw.polygon([(u-13,v+9),(u,v-15),(u+13,v+9)],"#304945")
    for x,z in layout["houses"]:
        u,v=pt([x,z])
        draw.rectangle((u-26,v-22,u+26,v+22),"#45515e","#8499a0",3)
    for road in layout["roads"][:len(plan.GATES)]:
        for w,c in [(74,"#101d28"),(59,"#8b7e67"),(48,"#cebb90")]:
            draw.line(list(map(pt,road["points_xz"])),c,w,joint="curve")
            for point in road["points_xz"]:
                dot(point,w/2,c)
    safe=list(map(pt,layout["safe_zone"]["polygon_xz"]))
    draw.polygon(safe,"#26434e","#89f8ff",8)
    for radius in [96,170,290,425]:
        dot([0,0],radius,None,"#50666b")
    dot([0,0],41,"#17262c","#ffc777",5)
    dot([0,0],19,"#ffb847")
    for entry in npcs:
        dot(entry["position_xz"],19,"#ffd884","#271f19",5)
    for p in portals:
        dot(p["position_xz"],40,"#0c1424","#"+p["color"],9)
        dot(p["position_xz"],14,"#"+p["color"])
    im.save(HERE / "minimap.png")


if __name__ == "__main__":
    bake()
