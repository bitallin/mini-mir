"""Author the shared, static Waygate composition and export its review GLB."""
import json
import math
import random
from pathlib import Path

import bpy
from mathutils import Vector

from asset_manifest import build_manifest, load_spec, write_manifest

RNG = random.Random(241)
GROUPS = {}
PALETTE = json.loads((Path(__file__).resolve().parent / "godot" / "nightfall.json").read_text())
# Environment stays multi-material for its own shaders. Characters, equipment
# and monsters share two painted materials: `paint` (vertex colour + metal in
# alpha) and `glow` (emissive embers).
PLAIN_GROUP = "Set"
GLOW_SHADES = ("ember", "flame")
METAL_SHADES = ("steel", "brass")


def material(name):
    if name not in bpy.data.materials:
        mat = bpy.data.materials.new(name)
        mat.diffuse_color = (0.35, 0.35, 0.35, 1)
        if name.startswith(("brass", "steel")):
            mat.metallic = 0.28
        mat.roughness = 0.78
    return bpy.data.materials[name]


# Godot converts mesh vertex colours from sRGB to linear before shading, so
# store the palette's sRGB values; the paint shader then outputs COLOR as ALBEDO.
def palette_color(shade):
    code = PALETTE[shade]
    return tuple(int(code[i:i+2], 16) / 255.0 for i in (0, 2, 4))


def keep(obj, name, group, shade):
    obj.name = name
    if group == PLAIN_GROUP:
        obj.data.materials.append(material(shade))
    else:
        coating = "glow" if shade in GLOW_SHADES else "paint"
        layer = obj.data.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="POINT")
        red, green, blue = palette_color(shade)
        metal = 1.0 if shade in METAL_SHADES else 0.0
        for entry in layer.data:
            entry.color = (red, green, blue, metal)
        obj.data.materials.append(material(coating))
    GROUPS.setdefault(group, []).append(obj)
    return obj


def surface(name, group, shade, vertices, faces, bevel=0):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if bevel:
        edge = obj.modifiers.new("Carved edges", "BEVEL")
        edge.width = bevel
        edge.segments = 2
        normals = obj.modifiers.new("Weighted normals", "WEIGHTED_NORMAL")
        normals.keep_sharp = True
    return keep(obj, name, group, shade)


def block(name, group, shade, center, size, bevel=0.035, turn=0):
    x, y, z = (d * 0.5 for d in size)
    vertices = [(-x,-y,-z), (x,-y,-z), (x,y,-z), (-x,y,-z),
                (-x,-y,z), (x,-y,z), (x,y,z), (-x,y,z)]
    faces = [(3,2,1,0), (4,5,6,7), (0,1,5,4), (1,2,6,5), (2,3,7,6), (3,0,4,7)]
    obj = surface(name, group, shade, vertices, faces, bevel)
    obj.location = center
    obj.rotation_euler.z = turn
    return obj


def loft(name, group, shade, rings, sides=10, phase=0, irregular=0, smooth=False):
    vertices = []
    scale = [RNG.uniform(1-irregular, 1+irregular) for _ in range(sides)]
    for x, y, z, rx, ry in rings:
        for i in range(sides):
            a = phase + math.tau * i / sides
            vertices.append((x+rx*scale[i]*math.cos(a), y+ry*scale[i]*math.sin(a), z))
    top = len(vertices)-sides
    faces = [tuple(reversed(range(sides))), tuple(range(top, top+sides))]
    for row in range(0, top, sides):
        for i in range(sides):
            j = (i+1) % sides
            faces.append((row+i, row+j, row+j+sides, row+i+sides))
    obj = surface(name, group, shade, vertices, faces)
    if smooth:
        for poly in list(obj.data.polygons)[2:]:
            poly.use_smooth = True
    return obj


def taper(name, group, shade, points, radii, sides=8):
    vertices = []
    for i, point in enumerate(points):
        axis = (Vector(points[min(i+1,len(points)-1)]) - Vector(points[max(i-1,0)])).normalized()
        u = axis.cross(Vector((0,1,0))).normalized()
        v = axis.cross(u)
        for j in range(sides):
            a = j * math.tau / sides
            vertices.append(Vector(point)+radii[i]*(u*math.cos(a)+v*math.sin(a)))
    cap = len(vertices)-sides
    faces = [tuple(reversed(range(sides))), tuple(range(cap, cap+sides))]
    for row in range(0, cap, sides):
        for i in range(sides):
            j = (i+1) % sides
            faces.append((row+i, row+j, row+j+sides, row+i+sides))
    return surface(name, group, shade, vertices, faces)


def stone(x, y, w, d, h, group="Set", shade="stone", base=0):
    return loft("Weathered masonry", group, shade, [
        (x,y,base-.06,w*.38,d*.38), (x,y,base+h*.28,w*.52,d*.52),
        (x+w*.05,y-d*.03,base+h*.86,w*.48,d*.47),
        (x+w*.05,y-d*.05,base+h,w*.38,d*.37),
    ], 8, math.pi/8, .14)


def path_center(x):
    return .2 + .22 * x + .66 * math.sin(x*.34)


def landscape(tree_builder):
    n = 71
    def height(x, y):
        distance = abs(y-path_center(x))
        return min(.7, max(0, distance-2)*.09) * (.66+.20*math.sin(x*1.05+y)+.14*math.cos(y*1.5-x))

    vertices = [(x*.56-19.6,y*.56-19.6,height(x*.56-19.6,y*.56-19.6)-.055)
                for y in range(n) for x in range(n)]
    faces = [(i,i+1,i+n+1,i+n) for i in range(n*n-n) if i % n != n-1]
    ground = surface("Hand-coloured ground", "Set", "ground", vertices, faces)
    colors = ground.data.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="POINT")
    for i, (x,y,z) in enumerate(vertices):
        dist = abs(y-path_center(x))
        path = max(0, min(1, (dist - 1.00 + .36*math.sin(x*1.3+y*.5)) / 1.45))
        fleck = RNG.uniform(.95, 1.0)*(.97+.03*math.cos(1.5*x+y))
        colors.data[i].color = (path, fleck, min(z+0.1, .85), 1)

    for i in range(31):
        x = -13.0 + i*.84
        y = path_center(x)-.2
        for offset in (-.62,.52):
            if RNG.random() > .16:
                stone(x+RNG.uniform(-.24,.24), y+offset+RNG.uniform(-.2,.2),
                      RNG.uniform(.55,.99), RNG.uniform(.57,.93), RNG.uniform(.04,.075),
                      shade=RNG.choice(["paver","paver_light","paver_dark"]), base=-.048)
    # Dense, shallow growth on the verge. Keep the corridor clear.
    for center_x, center_y, extent in [(-7,-4,2.6),(-3.8,-3.9,2.1),(.5,-4.8,1.95),(4.8,-3.8,2.45),
                                      (-6.1,4.2,1.75),(-2.4,4.8,1.6),(2,4.8,2.1),(8.5,1,2.3)]:
        for _ in range(81):
            angle = RNG.uniform(0,math.tau)
            distance = RNG.uniform(0,extent)
            x,y = center_x+math.cos(angle)*distance, center_y+math.sin(angle)*distance
            if abs(y-path_center(x)) < 1.72 or math.hypot(x+5.85,y-1.24) < 2.25:
                continue
            z = height(x,y)-.059
            for j in range(5):
                a = RNG.uniform(0,math.tau)
                reach = RNG.uniform(.1,.29)
                dx,dy = math.cos(a)*reach,math.sin(a)*reach
                surface("Sedge blade", "Set", RNG.choice(["grass","grass_tip"]), [
                    (x-dy*.13,y+dx*.13,z),(x+dy*.13,y-dx*.13,z),
                    (x+dx*.55,y+dy*.55,z+reach*.7),(x+dx,y+dy,z+reach*.91)
                ], [(0,1,2,3),(3,2,1,0)])
            if RNG.random()<.10:
                loft("Seed head","Set","petal",[(x+.1,y,z+.12,.013,.013),(x+.1,y,z+.17,.032,.028),
                                                (x+.1,y,z+.2,.013,.015)],5)
    for x,y in [(-6.8,-2.8),(-5.7,-3.2),(-4.5,-4.4),(-3.1,-4.95),(-2.75,-3.6),(3.35,-3.45),
                (4.8,-4.1),(5.4,-4.8),(-6.7,2.6),(-6.25,3.6),(-2.2,3.2),(.6,4.8),(2.6,4.1)]:
        for _ in range(4):
            stone(x+RNG.uniform(-.7,.7),y+RNG.uniform(-.55,.55),RNG.uniform(.18,.63),
                  RNG.uniform(.18,.53),RNG.uniform(.10,.34),shade=RNG.choice(["rock","rock_light"]),
                  base=height(x,y)-.12)
    for x,y in [(-5.3,-3.9),(-3.35,-3.9),(-6.2,2.8),(-2.75,2.8),(2.4,4.6),(5.3,-4.5),(-2.2,-5.0)]:
        fern(x,y,height(x,y)-.02)
    for j in range(58):
        x = RNG.uniform(-11., 11.)
        y = path_center(x) + RNG.choice([-1,1])*RNG.uniform(.9,1.85)
        stone(x,y,RNG.uniform(.075,.18),RNG.uniform(.08,.20),RNG.uniform(.017,.058),
              shade=RNG.choice(["paver","paver_dark"]),base=height(x,y)-.055)

    for x,y,scale in [(-10.2,3.3,1.4),(-5.7,6.1,1),(-3.8,7.3,1.25),(-1,8,1.3),
                      (2.8,8,1.6),(5.8,6.9,1.2),(8.0,3.6,1),(8.8,-2,1.0),
                      (5.4,-5,.82),(-8,-3.5,.9),(-10,-1,.83),(-7,7,1.07),(10.8,6,1.3)]:
        for _ in range(4):
            stone(x+RNG.uniform(-1.5,1.5),y+RNG.uniform(-1.2,1.2),RNG.uniform(.55,1.8)*scale,
                  RNG.uniform(.5,1.8)*scale,RNG.uniform(.28,1)*scale,shade=RNG.choice(["rock","rock_light"]),base=.1)
        tree_builder(x,y,scale)


def fern(x,y,z):
    for a in [0.1,1.3,2.6,3.8,5.1]:
        a += RNG.uniform(-.25,.25)
        spread = RNG.uniform(.48,.7)
        axis = Vector((math.cos(a),math.sin(a),0))
        cross = Vector((-axis.y,axis.x,0))
        root = Vector((x,y,z))
        def stem(t):
            return root + axis*(t*spread) + Vector((0,0,.34*math.sin(t*2.1)))
        taper("Fern midrib","Set","grass_tip",[stem(t) for t in (0,.3,.6,.9,1)],[.015,.013,.009,.006,.002],5)
        for i in range(1,6):
            t=i/6
            for side in (-1,1):
                base=stem(t-.08)
                tip=stem(t+.17)+cross*side*(.186*(1-t))
                peak=stem(t+.065)+cross*side*(.093*(1-t))+Vector((0,0,.023))
                heel=stem(t+.1)
                surface("Fern leaflet","Set","grass", [base,peak,tip,heel],[(0,1,2,3),(3,2,1,0)])



def gate():
    x,y=-5.85,1.24
    for j in range(8):
        px = x + (j-3.5)*.52
        block("Gate riser","Set","stone",(px,y,.065),(.515,2.36,.16),.038)
        for k in range(3):
            block("Gate flooring","Set",["paver","stone","rock_light"][(j+k*2)%3],
                  (px,y+(k-1)*.63,.158),(.512,.621,.11),.022)
    for sign in (-1,1):
        post=x+1.42*sign
        block("Carved foot","Set","rock_light",(post,y,.28),(1.15,1.14,.32),.05)
        for i in range(5):
            block("Gate ashlar","Set",["stone","stone_light","rock_light"][i%3],
                  (post+.021*sign*(i%2),y,.5+i*.3),(.78+.04*(i%2),.8,.294),.043)
        block("Impost band","Set","stone_light",(post,y,1.88),(1.02,.98,.16),.04)
        block("Banner rod","Set","brass",(post,y-.53,1.61),(.72,.07,.058),.015)
        points=[(post-.27,y-.51,1.61),(post+.27,y-.51,1.61),(post+.25,y-.59,.93),
                (post,y-.63,.75),(post-.25,y-.58,.93)]
        surface("Split swallowtail pennant","Set","banner",points,[(0,4,3,2,1),(0,1,2,3,4)])
        crest(post,y-.625,1.22,.13,"Set","brass")
        lantern_x=post+.76*sign
        stone(lantern_x,y-.5,.55,.55,.67,shade="rock_light")
        loft("Copper lantern","Set","brass",[(lantern_x,y-.5,.63,.24,.24),(lantern_x,y-.5,.76,.33,.33),
             (lantern_x,y-.5,.88,.32,.32),(lantern_x,y-.5,.92,.37,.37)],10)
        loft("Amber flame glass","Set","flame",[(lantern_x,y-.5,.89,.19,.19),(lantern_x,y-.5,1.02,.15,.15),
             (lantern_x+.03,y-.5,1.16,.015,.016)],7)

    for i in range(13):
        start,end=(i*math.pi/13+.013,(i+1)*math.pi/13-.013)
        if 2 <= i <= 8:
            continue
        section=[(x+radius*math.cos(a),1.95+radius*math.sin(a)*.85)
                 for a,radius in [(start,1.05),(start,1.83),(end,1.83),(end,1.05)]]
        verts=[(px, y+depth, z) for depth in (-.39,.38) for px,z in section]
        surface("Radiating voussoir","Set",["stone","stone_light","rock_light"][i%3],verts,
                [(0,1,2,3),(7,6,5,4),(0,4,5,1),(1,5,6,2),(2,6,7,3),(3,7,4,0)],.041)
    # Fallen boundary courses on the near verge break the open foreground.
    for j,(px,py) in enumerate([(-4.7,-3.5),(-4.23,-3.67),(-3.74,-3.87),(-3.23,-4.02),
                                (-2.75,-4.09),(-2.22,-4.23),(-1.72,-4.41)]):
        stone(px,py,.58,.62,.25+(.07 if j%3==0 else 0),shade="rock_light",base=.10)
        if j<4:
            block("Fallen wall cap","Set","stone",(px,py,.46),(.503,.44,.13),.042,-.29)
    stone(-4.91,-3.55,.71,.70,.75,shade="rock",base=.09)
    crest(-4.91,-3.88,.67,.13,"Set","brass")
    for j in range(10):
        px, py=4.6+j*.55, -3.24+j*.11
        for row in range(2):
            block("Terrace retaining stone","Set","rock_light" if row==0 else "stone",
                  (px,py,.22+row*.33),(.545,.49,.32),.038,.19)
        block("Dressed coping","Set","stone_light",(px,py,.78),(.55,.61,.16),.037,.19)


def crest(x,y,z,s,group,shade):
    contour=[(x,y,z+s),(x+s*.62,y,z),(x,y,z-s),(x-s*.62,y,z)]
    taper("Inlaid diamond",group,shade,contour+contour[:1],[s*.12]*5,5)


def waywatcher(articulated=False):
    x,y=-1.15,-.62
    group = "Waywatcher"
    def body(name, shade, levels, sides=12):
        return loft(name,group,shade,[(x+a,y+b,z,w,d) for a,b,z,w,d in levels],sides,.18,0,True)

    for sign in (-1,1):
        if articulated:
            group = "Waywatcher_LegL" if sign < 0 else "Waywatcher_LegR"
        leg=sign*.135
        body("Folded leather boot","leather",[(leg,-.075,.025,.096,.18),(leg,-.075,.09,.096,.18),
             (leg,0,.19,.081,.098),(leg*.94,.03,.42,.093,.094)])
        body("Riveted greave","steel",[(leg,-.047,.21,.075,.074),(leg,-.046,.39,.082,.088),
             (leg*.88,-.039,.48,.065,.07)])
        body("Trouser","deep",[(leg,.014,.32,.088,.087),(leg*.90,.02,.68,.118,.103),
             (leg*.70,.015,.84,.122,.13)])
    group = "Waywatcher"
    body("Ivory split tabard","ivory",[(0,-.125,.50,.16,.054),(0,-.12,.66,.145,.087),(0,0,.86,.21,.17)])
    body("Tailored quilted cuirass","indigo",[(0,0,.64,.175,.138),(0,0,.82,.181,.149),
         (0,0,1.03,.265,.155),(0,.015,1.19,.248,.148),(0,.015,1.31,.128,.13)])
    body("Leather waist harness","leather",[(0,0,.775,.197,.163),(0,0,.84,.20,.163)])
    crest(x,y-.172,.811,.063,"Waywatcher","brass")
    for sign in (-1,1):
        if articulated:
            group = "Waywatcher_ArmL" if sign < 0 else "Waywatcher_ArmR"
        shoulder=x+sign*.237
        taper("Bent arm under cloth",group,"deep",[(shoulder,y,1.14),(x+sign*.30,y-.013,.93),
              (x+sign*.337,y-.13,1.02 if sign==1 else .82)],[.106,.078,.054])
        body("Overlapping shoulder plates","brass",[(sign*.247,0,1.07,.092,.124),(sign*.242,0,1.15,.144,.142),
             (sign*.215,0,1.235,.10,.118)])
        body("Hammered shoulder inset","steel",[(sign*.228,-.02,1.16,.132,.123),(sign*.212,-.01,1.232,.123,.11),
             (sign*.187,0,1.268,.072,.087)])
        body("Leather glove","leather",[(sign*.338,-.12,.98 if sign==1 else .78,.065,.064),
             (sign*.346,-.14,1.065 if sign==1 else .876,.06,.062)])
    group = "Waywatcher"
    body("Linen scarf collar","ivory",[(0,.008,1.185,.169,.146),(0,.01,1.29,.161,.147)])
    body("Ivory hood","ivory",[(0,.035,1.29,.141,.137),(0,.035,1.40,.168,.153),
         (0,.036,1.54,.147,.14),(-.015,.052,1.635,.08,.087),(-.027,.065,1.657,.025,.032)])
    body("Hood recess","deep",[(0,-.091,1.337,.096,.048),(0,-.108,1.44,.116,.055),(0,-.082,1.557,.081,.06)])
    body("Face","skin",[(0,-.128,1.361,.054,.04),(0,-.135,1.438,.084,.056),(0,-.117,1.515,.078,.053)])
    for sign in (-1,1):
        block("Eye","Waywatcher","deep",(x+.035*sign,y-.181,1.464),(.039,.021,.016),.004)
    rows=[(1.227,.166,.101),(1.065,.246,.22),(.768,.305,.335),(.408,.394,.39),(.225,.435,.42)]
    vs=[(x+w*a-(1.23-z)*.13,y+d+.037*math.cos(a*8)+.045*a,z+.03*a)
        for z,w,d in rows for a in (-1,-.66,-.33,0,.33,.66,1)]
    quads=[(i,i+1,i+8,i+7) for i in range(28) if i%7!=6]
    cape=surface("Pleated split-blue mantle","Waywatcher","indigo",vs,quads)
    cape.modifiers.new("Woven thickness","SOLIDIFY").thickness=.012
    for indices in ((0,7,14,21,28),(6,13,20,27,34),tuple(range(28,35))):
        taper("Stitched bronze edge","Waywatcher","brass",[vs[i] for i in indices],[.011]*len(indices),5)
    gear = "Common"
    spear=[(x+.33,y-.15,.025),(x+.35,y-.17,1.035),(x+.49,y-.19,1.7)]
    taper("Ash spear haft",gear,"wood",spear,[.027,.031,.029])
    leaf(x+.49,y-.19,1.68,gear)
    for a in (-1,1):
        taper("Spear split socket",gear,"brass",[(x+.49,y-.19,1.68),(x+.49+a*.12,y-.19,1.76),
              (x+.49+a*.14,y-.19,1.86)],[.045,.027,.007],6)


def leaf(x,y,z,group):
    verts=[(x,y,z),(x-.115,y,z+.21),(x+.04,y,z+.47),(x+.135,y,z+.23),
           (x+.013,y-.062,z+.22),(x+.013,y+.034,z+.22)]
    surface("Folded leaf blade",group,"steel",verts,
            [(0,4,1),(1,4,2),(2,4,3),(3,4,0),(1,5,0),(2,5,1),(3,5,2),(0,5,3)])


def relic():
    x,y=1.34,-.94
    loft("Relic bronze filigree","Relic","brass",[(x,y,.01,.23,.20),(x,y,.09,.27,.25),
         (x,y,.16,.24,.23)],6,.24)
    loft("Relic crystal","Relic","crystal",[(x,y,.12,.19,.16),(x,y,.22,.22,.18),
         (x+.045,y+.03,.42,.095,.082),(x+.072,y+.05,.48,.012,.012)],6,.24)


def export(output, mode, args):
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    for group, objects in GROUPS.items():
        collection = bpy.data.collections.new(group)
        scene.collection.children.link(collection)
        for obj in objects:
            for current in list(obj.users_collection):
                current.objects.unlink(obj)
            collection.objects.link(obj)
        bpy.context.view_layer.update()

    bpy.ops.wm.save_as_mainfile(filepath=str(output/"waygate.blend"))
    # Batch opaque meshes per material after saving the editable source.
    ground = bpy.data.objects["Hand-coloured ground"]
    for group, objects in GROUPS.items():
        batches = {}
        for obj in objects:
            if obj != ground:
                batches.setdefault(obj.data.materials[0].name, []).append(obj)
        for coating, parts in batches.items():
            bpy.ops.object.select_all(action="DESELECT")
            for obj in parts:
                obj.select_set(True)
                bpy.context.view_layer.objects.active=obj
                for modifier in list(obj.modifiers):
                    bpy.ops.object.modifier_apply(modifier=modifier.name)
            if len(parts) > 1:
                bpy.ops.object.join()
            bpy.context.object.name=f"{group}_{coating}"

    bpy.ops.export_scene.gltf(filepath=str(output/"waygate.glb"),export_format="GLB",
                             export_yup=True, export_vertex_color="ACTIVE",
                             export_cameras=False, export_lights=False)
    info = {}
    groups = {}
    for group in GROUPS:
        meshes = [obj for obj in bpy.data.collections[group].objects if obj.type == "MESH"]
        for obj in meshes:
            obj.data.calc_loop_triangles()
        materials = sorted({slot.name for obj in meshes for slot in obj.data.materials if slot is not None})
        if not meshes or not materials:
            raise ValueError(f"group {group} has no meshes or materials")
        triangles = sum(len(obj.data.loop_triangles) for obj in meshes)
        info[group] = {"meshes": len(meshes), "triangles": triangles}
        groups[group] = {"meshes": len(meshes), "triangles": triangles, "materials": materials}
    (output/"meshes.json").write_text(json.dumps(info,indent=2)+"\n")
    folder = Path(__file__).resolve().parent
    spec = load_spec(folder / "assets.json")
    manifest = build_manifest(spec, mode, args, "Blender " + bpy.app.version_string,
                              folder.parents[2], groups, output / "waygate.glb")
    write_manifest(output / "waygate.asset.json", manifest)
