"""Blender 4.5. Meter-scale review kit. Reuses the shipped UV, skinning and LOD pipeline."""
import hashlib
import json
import math
import sys
from pathlib import Path

import bpy
import bmesh

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).parent))
import asset_toolkit as kit
import monster
from continent_weapon import WeaponBuilder, add_grip

SPEC = json.loads((ROOT / "production/art/atelier/kit.json").read_text(encoding="utf-8"))
OUTPUT = ROOT / "apps/client/addons/art_atelier/generated"
TEXTURES = ROOT / "build/phase2-assets/textures"


def halberd():
    # The guard overlaps the shaft at z=.87, both hooked cheeks overlap the central diamond.
    names = ["VigilSteel", "VigilWrap"]
    w = WeaponBuilder({"materials": names, "palette": SPEC["palette"]})
    add_grip(w, {"shaft_below_grip_m": .60, "shaft_above_grip_m": .94,
                 "shaft_radius_m": .033, "grip_radius_m": .039})
    w.taper(0, "iron", [(0,0,.14), (0,0,.67), (0,0,1.14)], [.034,.032,.062])
    for z in [.21,.26,.60,.65,.78,.86]:
        w.loft(0, "trim", [(0,0,z,.047,.047),(0,0,z+.026,.046,.046)], sides=8)
    w.octa(0, "bronze", (0,0,1.1), .085,.42,.15)
    w.octa(0, "edge", (0,0,1.43), .046,.51,.103)
    for side in [-1,1]:
        # Curved crescent profile, inset brass band and obsidian negative space.
        profile = [(.03,1.22),(.19,1.28),(.31,1.5),(.35,1.34),(.32,1.15),
                   (.24,.99),(.10,.84),(.145,1.05),(.035,1.0)]
        w.prism_yz(0,"steel",[(side*y,z) for y,z in profile],0,.05)
        points = [(0,side*y,z) for y,z in profile[2:7]]
        w.taper(0,"edge",points,[.007,.031,.034,.028,.005],6,False)
        for face in [-1,1]:
            points = [(face*.031,side*y,z) for y,z in [(.03,1.14),(.19,1.18),(.29,1.35)]]
            w.taper(0,"trim",points,[.024,.023,.006],5,False)
            w.octa(1,"glow",(face*.035,.215*side,1.12),.018,.068,.031)
        w.octa(0,"trim",(side*.066,0,1.12),.04,.24,.11)
        w.octa(1,"glow",(side*.095,0,1.12),.036,.156,.07)
        w.taper(0,"trim",[(side*.058,0,.86),(side*.085,0,1.08),(side*.028,0,1.69)],
                [.01,.026,.004],5,False)
    return w.builder, names, ["magma_heart_axe_magmaheartmetal","magma_heart_axe_magmaheartwrap"], []


def frostbrand():
    names = ["HoarfrostSteel","HoarfrostWrap"]
    w = WeaponBuilder({"materials":names,"palette":dict(SPEC["palette"],trim="d6bf84",
        ice="7ad6ef",steel="445e90",edge="edfeff",glow="3feaff")})
    add_grip(w, {"shaft_below_grip_m":.58, "shaft_above_grip_m":.30,
                 "shaft_radius_m":.036, "grip_radius_m":.047})
    w.taper(0,"iron",[(0,0,.13),(0,0,.32)], [.043,.063])
    # Chamfered frozen steel, inlaid fuller and two swept feather quillons.
    rings = [(.26,.09),(.52,.18),(.64,.14),(1.31,.145),(1.49,.178),(1.85,.004)]
    w.strip(0,"steel",[(z,0,r,.032) for z,r in rings])
    for s in [-1,1]:
        w.taper(0,"edge",[(0,s*r,z) for z,r in rings],[.021,.043,.032,.034,.042,.003],6,False)
        for i in range(3):
            span = .38-.055*i
            z = .27+.071*i
            w.taper(0,["trim","ice","edge"][i],[(0,0,z),(0,s*span*.7,z+.03),(0,s*span,z+.18)],
                    [.069,.042,.002],5,False)
        w.octa(0,"iron",(s*.04,0,.79),.048,.54,.10)
        w.octa(1,"ice",(s*.074,0,.86),.029,.46,.047)
        for i in range(3):
            w.octa(1,"glow",(s*.041,0,1.39+.09*i),.016,.035,.025)
        w.octa(0,"trim",(s*.078,0,.37),.053,.19,.135)
        w.octa(1,"glow",(s*.119,0,.38),.035,.114,.064)
        w.taper(0,"trim",[(s*.041,0,.73),(s*.046,0,1.37),(s*.034,0,1.79)],
                [.017,.014,.001],5,False)
    return w.builder,names,["glacier_greatsword_glaciermetal","glacier_greatsword_glacierwrap"],[]


def eclipse():
    names = ["EclipseSteel","EclipseWrap"]
    w = WeaponBuilder({"materials":names,"palette":dict(SPEC["palette"],trim="e6bb87",
        shadow="503a71",edge="d0bfff",glow="be67ff")})
    add_grip(w, {"shaft_below_grip_m":.67, "shaft_above_grip_m":1.26,
                 "shaft_radius_m":.033, "grip_radius_m":.042})
    w.taper(0,"iron",[(0,0,.15),(0,0,.76),(0,0,1.36)],[.038,.032,.055])
    for z in [-.53,-.45,.27,.54,.61,1.02,1.13,1.22]:
        w.loft(0,"trim",[(0,0,z,.046,.046),(0,0,z+.021,.046,.046)],sides=8)
    # Each face has its own gold fillet following the curved spine of the crescent.
    spine = [(-.24,1.53),(-.07,1.50),(.18,1.54),(.48,1.51),(.77,1.39),(.99,1.16),(1.16,.79)]
    edge = [(-.24,1.53),(-.08,1.27),(.18,1.13),(.51,1.18),(.78,1.16),(1.0,1.04),(1.16,.79)]
    w.prism_yz(0,"shadow",spine+edge[-2:0:-1],0,.056)
    w.taper(0,"edge",[(0,y,z) for y,z in edge],[.001,.036,.045,.039,.031,.024,.002],6,False)
    w.taper(0,"iron",[(0,y,z) for y,z in spine],[.005,.085,.073,.060,.051,.035,.002],6,False)
    for s in [-1,1]:
        w.taper(0,"trim",[(s*.037,y,z-.085) for y,z in spine[1:-1]],[.018,.026,.022,.016,.003],5,False)
        for i in range(4):
            w.octa(1,"glow",(s*.031,.26+i*.122,1.30-.009*i),.018,.054-.009*i,.031)
        w.octa(0,"trim",(s*.059,.015,1.35),.046,.226,.136)
        w.octa(1,"glow",(s*.096,.015,1.35),.038,.137,.076)
        w.taper(0,"trim",[(0,.02,1.28),(0,s*.154,1.47),(0,s*.187,1.75)],
                [.055,.046,.003],6,False)
    return w.builder,names,["morgen_moonscythe_morgenmetal","morgen_moonscythe_morgenwrap"],[]


def spire():
    # Stepped octagonal base, buttresses and pierced brass crown surrounding a coal crystal.
    names = ["VigilMasonry","VigilGold","VigilBanner"]
    w = WeaponBuilder({"materials":names,"palette":SPEC["palette"]})
    def turn(color, rings, material=0, sides=8):
        w.loft(material,color,[(0,0,z,r,r) for z,r in rings],sides,math.pi/8,False)
    turn("iron",[(0,.94),(.13,.94),(.19,.84),(.28,.84),(.38,.72)])
    turn("stone",[(.34,.78),(.44,.77),(.52,.60),(1.62,.52),(1.86,.66),(1.98,.61)])
    turn("ash",[(1.95,.63),(2.06,.73),(2.14,.73),(2.20,.55),(2.45,.43)])
    for z,r in [(.20,.86),(.51,.69),(1.74,.63),(2.08,.75),(2.38,.51)]:
        turn("bronze",[(z-.03,r),(z+.03,r)],1)
    for i in range(8):
        a = i*math.pi/4
        def point(d,z):
            return math.cos(a)*d,math.sin(a)*d,z
        w.taper(0,"iron",[point(.69,.29),point(.59,.85),point(.51,1.76)],[.16,.13,.085],5,False)
        w.octa(1,"trim",point(.61,1.48),.08,.19,.08)
        w.taper(1,"bronze",[point(.38,2.27),point(.58,2.66),point(.47,3.12)],[.10,.075,.008],6,False)
        w.octa(1,"trim",point(.58,2.69),.094,.12,.094)
    turn("glow",[(2.32,.24),(2.65,.36),(2.97,.19),(3.43,.015)],1,7)
    for sign in [-1,1]:
        contour = [(-.23,1.78),(.23,1.78),(.22,.75),(.10,.87),(-.04,.59),(-.2,.79)]
        w.add(*kit.prism_geometry(contour,.62*sign,.032),2,"velvet")
        w.octa(1,"trim",(0,.65*sign,1.26),.14,.34,.036)
        w.octa(2,"iron",(0,.687*sign,1.26),.065,.22,.022)
    return w.builder,names,["waygate_arch_stone","waygate_arch_metal","waygate_arch_cloth"],[]


def wolf():
    spec = json.loads((ROOT/"production/art/assets/ash_hound.json").read_text(encoding="utf-8"))
    spec["materials"] = ["CinderFur","CinderBone"]
    spec["palette"].update(SPEC["palette"], hide="242338", moss="54303c", eye="ff951f")
    spec["features"].update(back_plates=5,side_antler_branches=2,forelimb_scale=1.23,shoulder_hump=.15)
    data = monster.layout(spec)
    builder = monster.build_monster(spec,data)
    # Scapular armour follows the chest. Paired hooked spines sweep back toward the hips.
    for s in [-1,1]:
        for i in range(4):
            y = .48-.20*i
            x = s*(.29-.025*i)
            z = .86-.027*i
            builder.add(*kit.octahedron_geometry((x,y,z),.165,.255,.22),
                        "CinderBone","steel" if i%2 else "iron",{"chest":.7,"spine":.3})
            builder.add(*kit.taper_geometry([(x,y,z+.06),(x*1.35,y-.09,z+.23),(x*1.57,y-.26,z+.34)],
                                             [.105,.069,.006],6),"CinderBone","bone",{"chest":.7,"spine":.3})
            builder.add(*kit.octahedron_geometry((x+s*.13,y,z),.045,.114,.061),
                        "CinderBone","glow",{"chest":.7,"spine":.3})
    # Keep the eye slit on the outside of the muzzle and bind the teeth to the jaw.
    y, z = data["head_y"], data["head_z"]

    def facet(point, size, tint, bone):
        builder.add(*kit.octahedron_geometry(point,*size), "CinderBone", tint, {bone:1.0})

    def spur(points, widths, tint, bone):
        builder.add(*kit.taper_geometry(points,widths,5), "CinderBone", tint, {bone:1.0})

    facet((0,y+.15,z+.16),(.18,.12,.23),"iron","head")
    facet((0,y+.24,z+.22),(.068,.075,.176),"bronze","head")
    facet((0,y+.26,z+.265),(.031,.043,.085),"glow","head")
    facet((0,y+.411,z-.01),(.135,.09,.096),"deep","head")
    for side, sign in [(".l",-1),(".r",1)]:
        def local(x, forward, up):
            return sign*x, y+forward, z+up

        facet(local(.18,.235,.054),(.054,.039,.092),"eye","head")
        spur([local(.222,.092,.137),local(.195,.242,.10),local(.11,.408,.024)],
             [.076,.046,.01],"bone","head")
        spur([local(.20,.156,.0),local(.24,.035,-.05),local(.276,-.165,-.126)],
             [.071,.068,.004],"bronze","head")
        spur([local(.136,.322,-.048),local(.151,.361,-.142),local(.12,.382,-.227)],
             [.048,.033,.002],"bone","jaw")
        for i in range(3):
            depth = .026-.11*i
            spur([local(.126,depth,.11),local(.239,depth-.12,.173),local(.29,depth-.20,.299-i*.032)],
                 [.108,.086,.004],"steel" if i==0 else "iron","neck")
        # Short segmented bracers and toes follow the existing fore/hind chains.
        for prefix, foot in [("fore","fore_paw"),("hind","hind_foot")]:
            hip,knee,ankle,toe = data["legs"][prefix+side]
            x,ly,lz = knee
            facet((x+sign*.042,ly,lz+.114),(.134,.227,.133),"iron",prefix+"_upper"+side)
            facet((x+sign*.145,ly,lz+.136),(.05,.139,.087),"bronze",prefix+"_upper"+side)
            facet((x+sign*.174,ly,lz+.16),(.039,.07,.044),"glow",prefix+"_upper"+side)
            for i in range(2):
                cz = .165+i*.105
                spur([(x,ly+.034,cz),(x,ly+.029,cz+.04)],[.103,.12],"bronze" if i else "steel",prefix+"_lower"+side)
            for offset in [-.068,0,.068]:
                tx,ty,tz = toe
                spur([(tx+offset,ty,.082),(tx+offset,ty+.104,.064),(tx+offset,ty+.17,.009)],
                     [.055,.033,.002],"bone",foot+side)
    for i in range(3):
        facet((0,-.37-i*.178,.886-i*.055),(.18-i*.033,.21-i*.033,.23),
              "iron" if i%2 else "bronze","hips" if i<2 else "tail_1")
    builder.vertices = [(x,y,max(0,z)) for x,y,z in builder.vertices]
    return builder,spec["materials"],["ash_hound_alpha_ashalphahide","ash_hound_alpha_ashalphabone"],monster.build_skeleton(spec,data)


def blade_uv(mesh):
    # Twisted quads at the feather bends need a separate projection per triangle.
    bm = bmesh.new()
    try:
        bm.from_mesh(mesh)
        bmesh.ops.triangulate(bm, faces=list(bm.faces))
        bm.normal_update()
        uv = bm.loops.layers.uv.active
        for face in bm.faces:
            axis = max(range(3), key=lambda i: abs(face.normal[i]))
            for loop in face.loops:
                loop[uv].uv = tuple(loop.vert.co[i] for i in range(3) if i != axis)
        bm.to_mesh(mesh)
    finally:
        bm.free()
    mesh.update()


def build(slug, factory):
    kit.fresh_scene()
    record = SPEC["pieces"][slug]
    builder,names,patterns,bones = factory()
    materials = {name:{kind:TEXTURES/f"{prefix}_{kind}.png" for kind in ("albedo","orm")}
                 for name,prefix in zip(names,patterns,strict=True)}
    obj = kit.build_mesh_object(builder,slug,slug,materials)
    lod = kit.duplicate_lod_object(obj,slug+"_LOD1",.55)
    if slug in ("frostbrand","eclipse","cinder_wolf"):
        blade_uv(obj.data)
        blade_uv(lod.data)
    armature = None
    if bones:
        armature = kit.create_armature("Armature",bones)
        for part in [obj,lod]:
            kit.bind_mesh_to_armature(part,armature,[b[0] for b in bones])
        for name,(_,_,keys) in sorted(monster.MONSTER_ACTIONS.items()):
            kit.create_action(armature,name,monster._action_tracks(name,keys))
    bpy.context.view_layer.update()
    budget = {"triangles":record["budget"],"materials":len(names)}
    metrics = [dict(level=i,**kit.validate_mesh(part,budget)) for i,part in enumerate([obj,lod])]
    if metrics[1]["triangles"] > .7*metrics[0]["triangles"]:
        raise ValueError("insufficient LOD reduction")
    kit.validate_object_weights(obj,[b[0] for b in bones] if bones else None)
    bpy.ops.object.select_all(action="SELECT")
    bpy.context.view_layer.objects.active = armature or obj
    path = OUTPUT/(slug+".glb")
    result = bpy.ops.export_scene.gltf(filepath=str(path),export_format="GLB",export_yup=True,
        export_vertex_color="ACTIVE",export_cameras=False,export_lights=False,
        export_animations=bool(bones),export_animation_mode="ACTIONS",export_nla_strips=False,
        export_optimize_animation_size=False,export_force_sampling=True,export_skins=bool(bones),
        export_def_bones=False,export_rest_position_armature=True,export_anim_single_armature=True)
    if result != {"FINISHED"}:
        raise ValueError("GLB export failed")
    return dict(bounds_m=kit.godot_bounds(obj),lods=metrics,sha256=hashlib.sha256(path.read_bytes()).hexdigest())


OUTPUT.mkdir(parents=True,exist_ok=True)
results = {name:build(name,fn) for name,fn in [("vigil_halberd",halberd),("frostbrand",frostbrand),("eclipse",eclipse),("vigil_spire",spire),("cinder_wolf",wolf)]}
(OUTPUT/"kit.json").write_text(json.dumps(results,indent=2)+"\n")
print(results)
