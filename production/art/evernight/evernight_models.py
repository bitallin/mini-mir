"""Blender batch: centre each licensed model, reduce high-poly sources, preserve PBR maps."""
import bpy
import bmesh
import math
import random
import json
from pathlib import Path
from mathutils import Vector

here=Path(__file__).resolve().parent
out=here.parents[2]/"build/evernight"
dest=out/"models"
dest.mkdir(exist_ok=True)
limits={"fir_sapling_medium":10800,"coastal_cliff_02":5300,"rock_moss_set_01":1000,
        "rock_09":1350,"fern_02":650,"gothic_statue":9600,"large_castle_door":3000,
        "brass_candleholders":10500,"stone_fire_pit":3400,"treasure_chest":6700}
def restore_crown(obj):
    """Keep the scanned branching structure and distribute curved twig cards over it."""
    mesh=obj.data
    twig=next(i for i,m in enumerate(mesh.materials) if "twigs" in m.name)
    bm=bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.delete(bm,geom=[f for f in bm.faces if f.material_index==twig],context="FACES")
    uv=bm.loops.layers.uv.active
    rng=random.Random(941)
    for tier in range(19):
        f=tier/18
        count=int(12-5*f)
        for j in range(count):
            a=math.tau*j/count+tier*2.38+rng.uniform(-.18,.18)
            axis=Vector((math.cos(a),math.sin(a),0))
            side=Vector((-math.sin(a),math.cos(a),0))
            origin=Vector((0,0,1.0+f*7.45+rng.uniform(-.18,.18)))
            length=(2.42-2.06*f)*rng.uniform(.74,1.14)
            for part in [-1,0,1]:
                start=origin+axis*(length*.24 if part else 0)
                direction=(axis+side*part*.65).normalized()
                span=(side-axis*part*.65).normalized()
                reach=length*(.72 if part else 1)
                zdrop=rng.uniform(-.42,-.14)+f*.56
                coords=[]
                for t in [0,.5,1]:
                    mid=start+direction*(reach*t)+Vector((0,0,reach*(t*zdrop+.16*math.sin(t*math.pi))))
                    for u in [-1,0,1]:
                        v=mid+span*(u*reach*.49)+Vector((0,0,-abs(u)*reach*.15))
                        coords.append(bm.verts.new(v))
                for r in [0,1]:
                    for c in [0,1]:
                        ix=r*3+c
                        indices=[ix,ix+3,ix+4,ix+1]
                        face=bm.faces.new([coords[i] for i in indices])
                        face.material_index=twig
                        for loop,i in zip(face.loops,indices):
                            loop[uv].uv=((98+54*(i%3))/320,1-(249-60*(i//3))/320)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


for name,record in json.loads((here/"evernight_sources.json").read_text(encoding="utf8")).items():
    if name+".gltf" not in record["files"]:
        continue
    target=dest/(name+".glb")
    if target.exists():
        continue
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(out/"sources"/name/(name+".gltf")))
    objects=[o for o in bpy.context.scene.objects if o.type=="MESH"]
    if name in ("fir_sapling_medium","rock_moss_set_01","fern_02"):
        objects=[max(objects,key=lambda obj: obj.dimensions.z)]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active=objects[0]
    if len(objects)>1:
        bpy.ops.object.join()
    o=objects[0]
    bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
    bounds=[Vector(v) for v in o.bound_box]
    center=sum(bounds,Vector())/8
    center.z=min(v.z for v in bounds)
    o.location=-center
    bpy.ops.object.transform_apply(location=True,rotation=False,scale=False)
    n=len(o.data.polygons)
    ratio=limits.get(name,2500)/n
    if ratio<1:
        mod=o.modifiers.new("Display LOD","DECIMATE")
        mod.ratio=ratio
        bpy.ops.object.modifier_apply(modifier=mod.name)
    if name=="fir_sapling_medium":
        restore_crown(o)
    print("LOD",name,tuple(round(v,2) for v in o.dimensions),n,len(o.data.polygons),flush=True)
    bpy.ops.export_scene.gltf(filepath=str(target),export_format="GLB",use_selection=True,
        export_animations=False,export_cameras=False,export_lights=False,export_yup=True)
