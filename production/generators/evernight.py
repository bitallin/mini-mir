"""Blender 4.5: build the Evernight mainland, in metres."""
import json
import random
import math
import shutil
import sys
from math import atan2, cos, hypot, pi, radians, sin, sqrt, tau
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import continent_map as cm
import map_scene as base
import embermoon_landmarks as lm

ART = HERE.parent / "art/evernight"
sys.path.insert(0, str(ART))
import plan

sys.path.insert(0, str(HERE.parents[1] / "tools/content_pipeline"))
from sync_map_kits import IMPORT_TEMPLATE

UP = (0., 1., 0.)
source, settings, target, report_path = map(Path, sys.argv[sys.argv.index("--")+1:])
style = json.loads(settings.read_text(encoding="utf8"))
layout = json.loads(source.read_text(encoding="utf8"))["layout"]
N, SIZE, AZ = 256, plan.SIZE, radians(35)
R = plan.RADIUS
rng = random.Random(style["seed"])
b = base.SceneBuilder(style["palette"])
lights, portals, houses = [], [], []
roads = layout["roads"][:len(plan.GATES)]
layout["npcs"] = [dict(plan.station(name), slot=2*i+1) for i, name in enumerate(plan.STATIONS)]
layout.update(lights=lights, portals=portals)


def add_decal_strip(builder, material, inner, outer, y, closed=True):
    """Double-sided flat strip so kit/cull materials read as ground inlays."""
    vertices, faces = [], []
    count = len(inner)
    limit = count if closed else count - 1
    for index in range(limit):
        nxt = (index + 1) % count
        offset = len(vertices)
        vertices.extend([
            (inner[index][0], y, inner[index][1]), (outer[index][0], y, outer[index][1]),
            (outer[nxt][0], y, outer[nxt][1]), (inner[nxt][0], y, inner[nxt][1]),
        ])
        faces.append((offset, offset + 1, offset + 2, offset + 3))
        faces.append((offset + 3, offset + 2, offset + 1, offset))
    if faces:
        builder.add(material, vertices, faces)


def add_decal_ring(builder, material, cx, cz, r0, r1, y, sides=48):
    inner = [(cx + r0 * math.cos(math.tau * i / sides), cz + r0 * math.sin(math.tau * i / sides)) for i in range(sides)]
    outer = [(cx + r1 * math.cos(math.tau * i / sides), cz + r1 * math.sin(math.tau * i / sides)) for i in range(sides)]
    add_decal_strip(builder, material, inner, outer, y, closed=True)


def offset_polyline_open(points, dist):
    result = []
    count = len(points)
    for index in range(count):
        px, pz = points[index]
        if index == 0:
            ax, az = points[0]
            bx, bz = points[1]
            dx, dz = bx - ax, bz - az
            length = math.hypot(dx, dz) or 1.0
            result.append((px + dz / length * dist, pz - dx / length * dist))
        elif index == count - 1:
            ax, az = points[-2]
            bx, bz = points[-1]
            dx, dz = bx - ax, bz - az
            length = math.hypot(dx, dz) or 1.0
            result.append((px + dz / length * dist, pz - dx / length * dist))
        else:
            ax, az = points[index - 1]
            bx, bz = points[index + 1]
            d1x, d1z = px - ax, pz - az
            d2x, d2z = bx - px, bz - pz
            l1 = math.hypot(d1x, d1z) or 1.0
            l2 = math.hypot(d2x, d2z) or 1.0
            n1 = (d1z / l1, -d1x / l1)
            n2 = (d2z / l2, -d2x / l2)
            mx, mz = n1[0] + n2[0], n1[1] + n2[1]
            len_sq = mx * mx + mz * mz
            if len_sq < 1e-8:
                mx, mz, scale = n1[0], n1[1], dist
            else:
                scale = dist * 2.0 / len_sq
            result.append((px + mx * scale, pz + mz * scale))
    return result


def add_decal_polyline(builder, material, points, width, y):
    half = width * 0.5
    left = offset_polyline_open(points, half)
    right = offset_polyline_open(points, -half)
    add_decal_strip(builder, material, left, right, y, closed=False)


def add_vertical_disc(builder, material, cx, cy, cz, radius, yaw, sides=18, phase=0.0):
    """Disc in the plane facing yaw (normal = axis_forward(yaw)); front face counter-clockwise."""
    right = (math.cos(yaw), 0.0, -math.sin(yaw))
    normal = (math.sin(yaw), 0.0, math.cos(yaw))
    vertices = [(cx + normal[0] * 0.01, cy, cz + normal[2] * 0.01)]
    for index in range(sides):
        angle = phase + math.tau * index / sides
        c, s = math.cos(angle), math.sin(angle)
        vertices.append((cx + right[0] * radius * c, cy + radius * s, cz + right[2] * radius * c))
    faces = [(0, 1 + index, 1 + (index + 1) % sides) for index in range(sides)]
    builder.add(material, vertices, faces)


def add_vertical_ring(builder, material, cx, cy, cz, radius, tube, depth, yaw, sides=16):
    right = lm.axis_right(yaw)
    forward = lm.axis_forward(yaw)
    chord = 2.0 * radius * math.sin(math.pi / sides) * 1.12
    for index in range(sides):
        angle = math.pi * 0.5 + math.tau * index / sides
        c, s = math.cos(angle), math.sin(angle)
        center = (cx + right[0] * radius * c, cy + radius * s, cz + right[2] * radius * c)
        radial = (right[0] * c, s, right[2] * c)
        tangent = (-right[0] * s, c, -right[2] * s)
        lm.add_oriented_box(builder, material, center, chord * 0.5, tube * 0.5, depth * 0.5, tangent, radial, forward)


def add_vertical_gate_membrane(builder, x, y, z, rx, ry, yaw, material, sides=16):
    right = lm.axis_right(yaw)
    forward = lm.axis_forward(yaw)
    vertices = [(x - forward[0] * 0.02, y, z - forward[2] * 0.02)]
    for index in range(sides):
        angle = math.tau * index / sides
        vertices.append((x + right[0] * rx * math.cos(angle), y + ry * math.sin(angle), z + right[2] * rx * math.cos(angle)))
    faces = [(0, 1 + index, 1 + (index + 1) % sides) for index in range(sides)]
    builder.add(material, vertices, faces)


def add_reed_clump(builder, x, z, height, rng, count=6):
    for i in range(count):
        ang = i * 1.3 + rng.uniform(-0.2, 0.2)
        r = rng.uniform(0.15, 0.6)
        px, pz = x + math.cos(ang) * r, z + math.sin(ang) * r
        h = height * rng.uniform(0.65, 1.1)
        base.add_taper(builder, "Reed", [
            (px, 0.0, pz), (px + rng.uniform(-0.2, 0.2), h * 0.5, pz + rng.uniform(-0.2, 0.2)),
            (px + rng.uniform(-0.4, 0.4), h, pz + rng.uniform(-0.4, 0.4)),
        ], [0.06, 0.04, 0.015], 4)


layout["fabrics"]={k:style["palette"][k] for k in ["burgundy","indigo","violet","linen"]}
props = layout["props"] = []


def prop(name,x,y,z,scale,yaw=0):
    if name in ("fern_02","fir_sapling_medium"):
        u,v=screen(x,-z)
        if u>28 and hypot(x,z)>63 and (v<-15 or (v>14 and name=="fern_02")):
            return
    props.append([name,round(x,3),round(y,3),round(z,3),round(scale,4),round(yaw,4)])


def polar(r, a):
    return [r*cos(a), r*sin(a)]


def screen(u, v):
    return [u*cos(AZ)+v*sin(AZ), v*cos(AZ)-u*sin(AZ)]


def light(x, z, h=2, color="ff982e", energy=4, reach=6):
    lights.append([x, h, z, color, energy, reach])


def shaft(mat, x, z, rings, n=12, phase=0):
    base.add_loft(b, mat, [(x, y, z, r, r) for y, r in rings], n, phase)


def ring(mat, r, w, y=.039):
    add_decal_ring(b, mat, 0, 0, r-w/2, r+w/2, y, N if r>16 else 96)


def line(mat, pts, w, y=.044):
    add_decal_polyline(b, mat, pts, w, y)


def box(mat, x, y, z, w, h, d, yaw=0):
    base.add_box(b, mat, (x,y,z), (w,h,d), yaw)


for road, (name, deg, color) in zip(roads, plan.GATES):
    assert road["id"] == "road." + name
    portals.append(dict(position_xz=road["points_xz"][-1], color=color,
                        front_xz=screen(-.36*cos(radians(deg)), 1)))


def waterline(a):
    return 60+1.8*sin(7*a)+1.2*cos(11*a)


def terrain():
    # A sunken river bed, with flat landings under the five bridge decks.
    vertices, faces, colors = [], [], []
    side = SIZE+1
    for z in range(-88,89):
        for x in range(-88,89):
            r, a = hypot(x,z), atan2(z,x)
            d = abs(r-waterline(a))
            y = -min(6,max(0,6.9-d)*2.7)
            road = min(abs((a+AZ-radians(deg)+pi)%tau-pi)*r for _,deg,_ in plan.GATES)
            if r>69 and road>7:
                y += min(1,(r-69)/7)*min(1,(road-7)/9)*(1+sin(x*.24)*cos(z*.21))*2.5
            vertices.append((x,y,z))
            colors.append((max(0,min(1,5-road)),rng.uniform(.91,1),max(0,min(1,R+1-r)),1))
            if x<88 and z<88:
                k=len(vertices)-1
                faces.append((k,k+side,k+side+1,k+1))
    b.add("Ground",vertices,faces)
    b.ground_colors=colors
    box("Water",0,-3.65,0,175,.2,175)
    for i in range(410):
        a=rng.random()*tau
        r=waterline(a)+rng.choice([-1,1])*rng.uniform(5,6.6)
        x,z=polar(r,a)
        if any(hypot(x-u,z-v)<5.6 for road in roads for u,v in road["points_xz"]):
            continue
        prop("rock_moss_set_01",x,-4.3,z,rng.uniform(2.12,2.61),a)
        if i%3==0:
            prop("fern_02",x,.04,z,1.7,a)
            dx,dz=polar(2.55 if r>waterline(a) else -2.55,a)
            if not any(hypot(x+dx-u,z+dz-v)<5.8 for road in roads for u,v in road["points_xz"]):
                prop("fir_sapling_medium",x+dx,-.4,z+dz,.62+.36*sin(a*7)**2,a*13)
                prop("fern_02",x+dx,-.06,z+dz,2.1,a)
    for road in roads:
        pts=road["points_xz"]
        pts[1]=polar(R+.58,atan2(pts[1][1],pts[1][0]))
        for i,((x,z),(u,v)) in enumerate(zip(pts,pts[1:])):
            yaw=atan2(u-x,v-z)
            d=hypot(u-x,v-z)
            mx,mz=(x+u)/2,(z+v)/2
            if i>0:
                box("Stone",mx,-.56,mz,7.16,1.04,d+.75,yaw)
            # Clip the fan of cobbles to the curved outer edge instead of overlapping the ring.
            def row(t):
                angle=atan2(z+(v-z)*t,x+(u-x)*t)
                rr=max(R+.56,hypot(x+(u-x)*t,z+(v-z)*t))
                return [polar(rr,angle+(k/12-.5)*6.24/rr) for k in range(13)]
            if i:
                a0,a1=row(0),row(1)
                verts=[(xx,.038,zz) for xx,zz in a0+a1]
                b.add("Paving",verts,[(j,j+1,j+14,j+13) for j in range(12)])
                for edge in [0,-1]:
                    line("Brass",[a0[edge],a1[edge]],.056,.053)
                if i==1:
                    line("Brass",a0,.093,.057)
            for s in (-1,1):
                px,pz=mx+s*3.43*cos(yaw),mz-s*3.43*sin(yaw)
                if 4<=i<=12:
                    box("Stone",px,.32,pz,.64,.67,d+.27,yaw)
                    box("DarkStone",px,.61,pz,.71,.09,d+.25,yaw)
                    for k in [-1,0,1]:
                        deck=k*d/3
                        box("StoneLight",px+deck*sin(yaw),.74,pz+deck*cos(yaw),.79,.16,d/3-.014,yaw)
                    if i%2==0:
                        shaft("DarkStone",px,pz,[(0,.55),(.87,.48),(1.03,.53)],8,yaw)
                        shaft("Brass",px,pz,[(.93,.51),(.98,.52)],8,yaw)

                if i in (4,8,12):
                    shaft("Stone",px,pz,[(-4.8,1.18),(.9,.65)],8)
                    shaft("DarkStone",px,pz,[(.89,.54),(1.21,.48),(1.32,.59)],12)
                    prop("wooden_lantern_01",px,1.32,pz,1.65,yaw)
                    shaft("Flame",px,pz,[(1.5,.09),(1.92,.08)],12)
                    if i in (4,12):
                        gx,gz=px+1.48*s*cos(yaw),pz-1.48*s*sin(yaw)
                        shaft("Stone",gx,gz,[(-4.6,1.36),(.76,1.04),(.95,1.18)],12)
                        prop("gothic_statue",gx,.95,gz,1.28,AZ)

                    light(px,pz,2,"ff912e",4.5,7)
                    if i==4:
                        tx,tz=px+.88*sin(yaw),pz+.88*cos(yaw)
                        shaft("Brass",tx,tz,[(.65,.088),(4.62,.041)],10)
                        lm.add_octahedron(b,"Brass",(tx,4.72,tz),.12,.28)
                        lm.add_hanging_banner(b,tx,4.43,tz,.71,1.98,yaw+.24)




def plaza():
    # The carved moonstone is part of the ground shader, no stacked coplanar decals.
    for r in [9.14,9.29,26.8,R-1.5,R+.82]:
        ring("DarkStone",r,.15)
        ring("Brass",r,.038,.054)
    for shift in [-.38,.38]:
        ring("Rune",R+shift,.037,.074)
    for i in range(160):
        a=tau*i/160
        x,z=polar(R,a)
        if i%4==0:
            lm.add_crescent_flat(b,"Rune",x,.087,z,.29,pi/2-a,.06,.034,3.9,16,.7)
        else:
            for side in [-1,1]:
                line("Rune",[polar(R+v,a+side*u/R) for u,v in
                     [(0,-.28),(.19,.03),(.41,.16),(.53,.03),(.43,-.09)]],.047,.072)
            line("Rune",[polar(R-.26,a),polar(R+.28,a)],.041,.073)
        x,z=polar(R+rng.uniform(-.45,.45),a+.01)
        lm.add_octahedron(b,"Rune",(x,rng.uniform(.13,.5),z),.018,.051)
    for i,mat in enumerate(["Stone","DarkStone","StoneLight","DarkStone"]):
        shaft(mat,0,0,[(.15*i,2.8-i*.21),(.15*i+.15,2.8-i*.21)],32)
    for i in range(6):
        a=tau*i/6-AZ
        x,z=polar(1.88,a)
        shaft("DarkStone",x,z,[(.6,.35),(.72,.36),(.87,.26),(1.1,.19),(2.8,.16),
                                  (3.05,.27),(3.22,.22),(3.33,.19),(4.12,.02)],16)
        for h,w in [(.66,.37),(.79,.32),(1.1,.22),(1.22,.21),(2.78,.19),(2.87,.22),(3.15,.26),(3.35,.18)]:
            shaft("Brass",x,z,[(h,w),(h+.04,w+.018),(h+.085,w)],20)
        for k in range(8):
            dx,dz=polar(.17,k*pi/4)
            shaft("Brass",x+dx,z+dz,[(1.18,.025),(2.83,.018)],6)
        lm.add_octahedron(b,"Gold",(x,4.15,z),.068,.2)
        # Carved lancet tracery under the arcade.
        for sign in [-1,1]:
            path=[]
            for j in range(17):
                t=j/16
                dx,dz=polar(1.87-.22*t,a+sign*pi/6*(t**1.8))
                path.append((dx,2.32+1.67*t+.16*sin(t*pi*2),dz))
            base.add_taper(b,"Brass",path,[.042]*17,8)
        # Curved stone ribs with continuous bronze filigree and tracery.
        for side in [-1,1]:
            for offset,mat,w in [(0,"DarkStone",.095),(.10,"Brass",.032),(-.1,"Brass",.032)]:
                path=[]
                for j in range(13):
                    t=j/12
                    u,v=polar(1.88+offset-.22*sin(pi*t/2),a+side*t*t*pi/6)
                    path.append((u,2.8+1.42*t,v))
                base.add_taper(b,mat,path,[w]*len(path),10)
        u,v=polar(1.63,a+pi/6)
        add_vertical_ring(b,"Brass",u,3.76,v,.225,.036,.052,pi/2-a-pi/6,24)
        # Open lantern crown. Ribs turn inward above the fire; the front remains clear.
        for j in range(5):
            t=j/4
            shaft("Brass",x,z,[(3.33+t*.57,.19-.115*t),(3.39+t*.57,.155-.115*t)],12)
        path=[]
        for j in range(17):
            t=j/16
            radius=1.88*(1-t**1.68)
            path.append((radius*cos(a),3.32+2.21*t,radius*sin(a)))
        base.add_taper(b,"DarkStone",path,[.12-.06*j/16 for j in range(17)],12)
        for side in [-1,1]:
            wire=[(px+.096*side*sin(a),h+.06,pz-.096*side*cos(a)) for px,h,pz in path]
            base.add_taper(b,"Brass",wire,[.037]*17,8)
        for stage_h in (2.47,3.23):
            lm.add_band(b,"Brass",x,z,.204,stage_h,.044,.047,16)
        prop("brass_candleholders",x*1.22,.39,z*1.22,.68,pi/2-a)
    shaft("Brass",0,0,[(5.25,.22),(5.45,.32),(5.61,.08),(5.85,.06)],16)
    lm.add_octahedron(b,"Flame",(0,6.59,0),.11,.26)
    shaft("Brass",0,0,[(.61,.98),(.85,.68),(1.17,1.05)],24)
    lm.add_crescent(b,"Brass",(0,6.64,0),.94,AZ,.134,.07,4.63,48,.98)
    prop("stone_fire_pit",0,1.02,0,1.48)
    for k in range(6):
        u,v=polar(2.52,k*tau/6-AZ)
        prop("Lantern_01",u,.265,v,1.8,AZ)
    for k in range(96):
        u,v=polar(2.67,k*tau/96)
        box("Brass",u,.17,v,.036,.025,.2,pi/2-k*tau/96)
    for i in range(118):
        a=rng.random()*tau
        x,z=polar(rng.uniform(.15,.88),a)
        lm.add_octahedron(b,"Flame",(x,rng.uniform(1.5,4.1),z),.022,.055)
    light(0,0,2.2,"ff8b24",8,10)
    for a in [pi/4,3*pi/4,5*pi/4,7*pi/4]:
        x,z=polar(2.95,a-AZ)
        light(x,z,1.05,"ff9238",1.25,4)
    for p in layout["npcs"]:
        x,z=p["position_xz"]
        fx,fz=p["facing_xz"]
        yaw=atan2(fx,fz)
        def local(u,v):
            return x+fz*u+fx*v,z-fx*u+fz*v
        # Draped awning with a curved ridge, stitched gilt hem and scalloped edge.
        for side in (-1,1):
            for v in (-3,-.58):
                u,w=local(1.87*side,v)
                shaft("Wood",u,w,[(0,.075),(2.47,.062)],10)
                shaft("Brass",u,w,[(2.44,.104),(2.75,.02)],10)
            u,w=local(side*1.86,-.5)
            prop("wooden_lantern_01",u,1.41,w,1.32,yaw)
            light(u,w,1.65,"ff912e",1.6,3.3)
        fabric=["Burgundy","Indigo","Violet","Linen"][p["slot"]//2]
        for j in range(12):
            verts=[]
            for k in range(25):
                v=-3.14+k*.115
                for t in range(7):
                    dx=-2+(j+t/6)/3
                    u,w=local(dx,v)
                    verts.append((u,2.39+.82*(1-abs(k/12-1))**2+.07*sin(t*pi/6)+.11*(dx/2)**2,w))
            faces=[(m,m+7,m+8,m+1) for m in range(168) if m%7!=6]
            b.add(fabric,verts,faces)
            for k in [0,24]:
                top=verts[7*k:7*k+7]
                hem=[(u,y-.16-.16*sin(t*pi/6),w) for t,(u,y,w) in enumerate(top)]
                b.add(fabric,top+hem,[(m,m+1,m+8,m+7) for m in range(6)])
                base.add_taper(b,"Brass",hem,[.022]*7,6)
            base.add_taper(b,"Brass",verts[::7],[.014]*25,5)
        for name,dx,dz,scale in [
            ("wine_barrel_01",-2.32,-1.9,1.28),("wine_barrel_01",-2.56,-.94,1.02),
            ("wooden_crate_01",2.47,-1.7,1.35),("wooden_crate_01",2.48,-1.03,1),
            ("treasure_chest",1.12,.04,1.18),("wooden_bucket_01",-1.48,.13,1.1),
            ("brass_pot_01",-1.03,.35,1.26)]:
            u,w=local(dx,dz)
            prop(name,u,.035,w,scale,yaw)
        u,w=local(-2.32,-1.9)
        prop("Lantern_01",u,1.12,w,1.63,yaw)
        for r,mat in [(0,fabric),(.098,"Brass"),(.132,fabric)]:
            u,w=local(.05,-.32)
            box(mat,u,.013+r*.13,w,4.31-2*r,.012,3.44-2*r,yaw)
        for j in range(23):
            u,w=local(-2.02+j*.19,1.49)
            box("Brass",u,.023,w,.04,.015,.19,yaw)
        # Market display with stacked produce, lit candles and handwoven baskets.
        u,w=local(-1.2,.68)
        prop("wooden_table_02",u,.012,w,1.08,yaw)
        for name,dx,dz,h,scale in [("brass_vase_02",-1.63,.56,.878,.87),
                    ("wooden_bowl_01",-1.15,.73,.878,1.19),("brass_pot_01",-.8,.54,.878,.78),
                    ("wicker_basket_01",1.33,.82,.03,2.06),("wicker_basket_01",2.19,.47,.03,1.61),
                    ("brass_candleholders",2.45,-1.68,.51,.75)]:
            u,w=local(dx,dz)
            prop(name,u,h,w,scale,yaw)
        for dx,dz,h,n in [(1.33,.82,.233,4),(2.19,.47,.19,3),(-1.15,.73,.972,2)]:
            for k in range(n*n):
                u,w=local(dx+(k%n-(n-1)/2)*.128,dz+(k//n-(n-1)/2)*.12)
                prop("food_apple_01",u,h+.021*sin(k),w,1.25,k*1.4)
        light(x,z,2.4,"ffb149",4,7)
        for side in [-1,1]:
            u,w=local(side*3.12,-2.62)
            prop("fern_02",u,.012,w,1.22,side)
            prop("wooden_lantern_01",u,.026,w,1.33,yaw)



def house(x,z,scale):
    """Stone guildhall with radial frontage, traceried glass and copper-ribbed turrets."""
    houses.append([x,z])
    yaw=atan2(-x,-z)
    def point(u,v):
        return x+u*cos(yaw)+v*sin(yaw),z-u*sin(yaw)+v*cos(yaw)
    def block(m,u,y,v,w,h,d):
        px,pz=point(u,v)
        box(m,px,y,pz,w,h,d,yaw)
    def rib(mat,coords,r):
        path=[]
        for u,y,v in coords:
            px,pz=point(u,v)
            path.append((px,y,pz))
        base.add_taper(b,mat,path,[r]*len(path),8)
    def glass(u,v,y,w,h):
        block("Ink",u,y,v,w+.19,h+.17,.17)
        for j in [-1,1]:
            block("Glass",u+j*w*.237,y,v+.095,w*.39,h,.048)
            rib("StoneLight",[(u+j*(w*.56+.04),y-h/2,v+.12),(u+j*(w*.56+.04),y+h/2,v+.12),
                              (u+j*w*.38,y+h/2+w*.36,v+.12),(u,y+h/2+w*.71,v+.12)],.07)
        for j in [-1,0,1]:
            block("Ink",u,y+j*h*.27,v+.145,w,.032,.055)
        block("StoneLight",u,y-h/2-.08,v+.11,w+.39,.14,.35)
    H=4.28*scale
    block("Masonry",0,H/2,0,6.88,H,5.74)
    for y,d in [(.34,.42),(.76,.17),(H-.22,.21),(H,.16)]:
        block("Stone",0,y,0,7.12,d,5.99)
    for side in (-1,1):
        for j in (-1,0,1):
            block("Stone",side*3.49,H*.47,j*2.56,.44,H,.48)
            block("StoneLight",side*3.49,1.14,j*2.56,.58,.19,.69)
            block("DarkStone",side*3.49,.47,j*2.56,.74,.95,.8)
        for v in [-1.53,1.42]:
            for k in [-1,0,1]:
                block("Glass",side*3.45,2.42,v+k*.245,.065,1.84-.35*abs(k),.16)
        glass(side*2.09,2.94,2.33,.88,1.8)
        u,v=point(side*1.3,3.26)
        prop("wooden_lantern_01",u,1.62,v,1.32,yaw)
        light(u,v,1.95,"ff902f",2.7,4.9)
        u,v=point(side*2.77,3.71)
        prop("wine_barrel_01",u,.02,v,1.2,yaw)
        prop("fern_02",u+.38,.01,v+.32,1.48,side)
    u,v=point(0,2.98)
    prop("large_castle_door",u,.08,v,1.14,yaw)
    for j in range(3):
        block("StoneLight",0,.045+j*.07,3.34-j*.19,2.94,.095,1.12-j*.22)
    # Segmented twin pitched roof, raised stone gable and rose window.
    ridge=H+4.75
    if int(abs(yaw)*10)%2==0:
        # Bell chamber, paired lancets, slate steeple, finial.
        u,v=point(0,-1.16)
        h=ridge+1.25
        shaft("Masonry",u,v,[(H,1.77),(h,1.67)],8,yaw)
        for y in [h-1.33,h-.17,h+2.15]:
            shaft("StoneLight",u,v,[(y,1.76),(y+.17,1.82)],8,yaw)
        for j in range(8):
            a=j*pi/4+yaw
            px,pz=u+1.45*cos(a),v+1.45*sin(a)
            shaft("Stone",px,pz,[(h,.24),(h+2.31,.18)],10)
            shaft("Brass",px,pz,[(h+1.92,.23),(h+2,.23)],10)
        shaft("Glass",u,v,[(h+.37,.73),(h+1.28,.7),(h+1.75,.25)],12)
        shaft("Shingle",u,v,[(h+2.3,2),(h+2.95,1.54),(h+6,.46),(h+8.5,.018)],8,yaw)
        for j in range(8):
            a=j*pi/4+yaw
            path=[(u+r*cos(a),h+yy,v+r*sin(a)) for yy,r in [(2.34,2.02),(2.97,1.56),(6,.48),(8.52,.025)]]
            base.add_taper(b,"Patina",path,[.07,.063,.048,.02],8)
        shaft("Brass",u,v,[(h+8,.091),(h+9.28,.015)],8)
        lm.add_crescent(b,"Brass",(u,h+9.45,v),.5,AZ,.09,.07,4.34,24,.87)
    else:
        for side in [-1,1]:
            block("Masonry",side*1.57,H+2.03,-1.42,.74,3.92,.69)
            block("Stone",side*1.57,H+4,-1.42,.93,.26,.93)

    for side in [-1,1]:
        for i in range(14):
            strip=[]
            for k in [i,i+1.12]:
                t=k/14
                for v in [-3.29,3.29]:
                    u,zp=point(side*3.96*(1-t),v)
                    strip.append((u,H+4.75*t-.53*sin(t*pi)+(.065 if k==i else 0),zp))
            b.add("Shingle",strip,[(0,1,3,2)])
        triangle=[]
        for u,y in [(-3.45,H),(0,ridge),(3.45,H)]:
            px,pz=point(u,side*2.92)
            triangle.append((px,y,pz))
        b.add("Masonry",triangle,[(0,1,2)])
        rib("Stone",[(side*3.86*(1-k/16),H+4.75*k/16-.5*sin(k*pi/16),3.28)
                     for k in range(17)],.155)
    block("DarkStone",0,ridge,0,.24,.26,6.87)
    u,v=point(0,3.03)
    add_vertical_disc(b,"Glass",u,H+1.36,v,1.0,yaw,36)
    u,v=point(0,3.13)
    for radius,w,mat in [(1.05,.14,"StoneLight"),(.86,.06,"Ink"),(.26,.067,"Ink")]:
        add_vertical_ring(b,mat,u,H+1.36,v,radius,w,.19,yaw,36)
    for j in range(12):
        a=j*tau/12
        rib("Ink",[(r*cos(a),H+1.36+r*sin(a),3.2) for r in [.18,.91]],.041)
    for k in range(6):
        a=k*pi/3
        u,v=point(.57*cos(a),3.21)
        add_vertical_ring(b,"Ink",u,H+1.36+.57*sin(a),v,.246,.033,.052,yaw,16)
    for side in [-1,1]:
        u,v=point(side*3.22,2.36)
        h=H+(1.55 if side==-1 else .92)
        shaft("Masonry",u,v,[(0,.8),(h,.69)],10)
        for hh in [.48,1.08,h-1.6,h-.18,h+.05]:
            shaft("Stone",u,v,[(hh,.79),(hh+.13,.85)],10)
        for k in range(10):
            a=(k+.5)*tau/10
            shaft("Glass",u+.692*cos(a),v+.692*sin(a),[(h-1.36,.09),(h-.41,.07)],5)
        shaft("Shingle",u,v,[(h+.18,1.09),(h+.61,.86),(h+1.72,.52),(h+4.17,.025)],12)
        for k in range(8):
            a=k*pi/4
            path=[(u+r*cos(a),h+y,v+r*sin(a)) for y,r in [(.2,1.08),(.62,.87),(1.73,.54),(4.2,.04)]]
            base.add_taper(b,"Patina",path,[.042,.04,.034,.018],6)
        shaft("Brass",u,v,[(h+3.95,.07),(h+4.97,.008)],8)
        lm.add_octahedron(b,"Brass",(u,h+4.32,v),.12,.18)
    u,v=point(0,3.93)
    light(u,v,2.6,"ff9944",3.2,6)


def wilds():
    for deg in [-165,-130,-118,-100,-80,-65,-52,-11,1,14,70,104,166,179]:
        house(*polar(50.45,radians(deg)-AZ),rng.uniform(.92,1.32))
    # The north bridge is the focal route. Cairns and cascades frame the approach.
    for side in (-1,1):
        for k in range(7):
            u,v=screen(side*(7.5+k*1.59),-66.7-.18*k)
            prop("rock_moss_set_01",u,-3.94,v,3.08+.25*sin(k),k)
            prop("fir_sapling_medium",u,1.01,v,.63+.42*(k%3),k)
        for j in range(9):
            u,v=screen(side*(6.46+4.44*(j%2)+.22*sin(j*8)), -65.76+j*.48)
            prop("rock_moss_set_01",u,-4.19,v,2.73-j*.21,j)
        for k in range(3):
            x,z=screen(side*(7.25+k*1.4),-65.86)
            top=1.02+.24*sin(k)
            vertices=[]
            for j in range(18):
                t=j/17
                for u in [-.704,.704]:
                    a,c=screen(u,t*4.45)
                    vertices.append((x+a,top-(top+3.64)*t*t,z+c))
            b.add("Cascade",vertices,[(j,j+1,j+3,j+2) for j in range(0,34,2)])
    for i,p in enumerate(portals):
        x,z=p["position_xz"]
        yaw=atan2(*p["front_xz"])
        for j,mat in enumerate(["DarkStone","Stone","DarkStone"]):
            radius=3.35-j*.28
            shaft(mat,x,z,[(.105*j,radius),(.105*j+.115,radius-.035)],40)
            lm.add_flat_ring(b,"Brass",x,z,radius-.14,radius-.085,.105*j+.126,48)
        add_vertical_gate_membrane(b,x,3.04,z,1.69,2.74,yaw,"Veil"+str(i),64)
        for radius,depth,mat,thickness in [(1.83,0,"DarkStone",.25),(1.7,.23,"Brass",.065),
                                          (1.96,.2,"Brass",.04),(2.12,.03,"Stone",.09)]:
            path=[]
            for k in range(65):
                a=k*tau/64
                u=radius*cos(a)
                path.append((x+u*cos(yaw)+depth*sin(yaw),3.04+radius*1.58*sin(a),
                             z-u*sin(yaw)+depth*cos(yaw)))
            base.add_taper(b,mat,path,[thickness]*65,12)
        for j in range(24):
            a=j*tau/24
            u=1.84*cos(a)
            lm.add_octahedron(b,"Brass",(x+u*cos(yaw)+.25*sin(yaw),3.04+2.91*sin(a),
                                         z-u*sin(yaw)+.25*cos(yaw)),.075,.14)
        lm.add_crescent(b,"Brass",(x,6.89,z),.77,yaw,.1,.11,4.4,28,.93)
        for side in (-1,1):
            u,v=x+side*2.38*cos(yaw),z-side*2.38*sin(yaw)
            shaft("Stone",u,v,[(.1,.86),(.8,.68),(1.21,.48),(3.8,.39),(4.15,.74)],16)
            for h,w in [(.64,.76),(1.16,.58),(3.64,.51),(4.12,.8)]:
                shaft("Brass",u,v,[(h,w),(h+.1,w)],16)
            prop("gothic_statue",u,4.2,v,1.02,yaw-side*.26)
            prop("wooden_lantern_01",u+.54*sin(yaw),1.24,v+.54*cos(yaw),1.5,yaw)
            for j in range(4):
                du,dv=screen((4.9+j*.62)*side,-2.4-j*.63)
                if min(hypot(x+du-px,z+dv-pz) for px,pz in roads[i]["points_xz"])>5.4:
                    prop("rock_moss_set_01",x+du,-.87,z+dv,1.7,j)
        for side in (-1,1):
            dx,dz=screen(5.8*side,-3.7)
            if min(hypot(x+dx-px,z+dz-pz) for px,pz in roads[i]["points_xz"])>5:
                prop("fir_sapling_medium",x+dx,-.25,z+dz,1.05,side)
                prop("fern_02",x+dx,-.05,z+dz,2,side)
            for j in range(5):
                u,v=screen(side*(5.7+j*.72),.95+sin(j*2)*1.6)
                if min(hypot(x+u-px,z+v-pz) for px,pz in roads[i]["points_xz"])>5:
                    prop("fern_02",x+u,-.06,z+v,1.8,side*j)
        # Keep the final approach open and frame each threshold with its biome.
        for j in range(16):
            u,v=screen(rng.choice([-1,1])*rng.uniform(4.2,10.8),rng.uniform(-6,5))
            px,pz=x+u,z+v
            if min(hypot(px-qx,pz-qz) for qx,qz in roads[i]["points_xz"])<4.65:
                continue
            if abs(waterline(atan2(pz,px))-hypot(px,pz))<6.8:
                continue
            if i==0:
                lm.add_tombstone(b,px,pz,rng,AZ+rng.uniform(-.5,.5))
            elif i==1:
                add_reed_clump(b,px,pz,rng.uniform(.7,1.45),rng,13)
            elif i==2:
                prop("rock_09",px,-.34,pz,rng.uniform(14,26),j)
            elif i==4:
                shaft("DarkStone",px,pz,[(0,.58),(.44,.6),(.63,.39),(2+j*.17,.29)],12)
                shaft("Brass",px,pz,[(1.9+j*.17,.33),(2+j*.17,.32)],12)
                prop("Lantern_01",px,2+j*.17,pz,1.35,AZ)
        light(x,z,3,p["color"],3.5,9)
        for s in (-1,1):
            light(x+s*2.38*cos(yaw)+.8*sin(yaw),z-s*2.38*sin(yaw)+.8*cos(yaw),1.7,"ff9f42",1.8,4)
    for i in range(2180):
        x,z=rng.uniform(-87,87),rng.uniform(-87,87)
        r,a=hypot(x,z),atan2(z,x)
        if r<47 or abs(r-waterline(a))<6.9:
            continue
        if any(hypot(x-u,z-v)<5 for u,v in houses):
            continue
        if any(hypot(x-u,z-v)<6 for road in roads for u,v in road["points_xz"]):
            continue
        u,v=screen(x,-z)
        forge=u>24 and v<-18
        h=rng.uniform(2.2,7.6)
        if i%2 or forge:
            h*=.3 if r<70 else .85
            w=rng.uniform(.6,2.4)
            prop("rock_moss_set_01",x,-.61,z,w*.93,a)
            if i%3==0:
                prop("rock_09",x+w*.56,-.12,z+w*.38,10*w,a)
            if forge and i%5==0:
                light(x,z,.7,"ff560c",1.8,3.5)
        else:
            prop("fir_sapling_medium",x,-.18,z,h/6.3,a*8)
            prop("fern_02",x+.66,.0,z+.47,rng.uniform(1.3,2.3),a)
    # Distant cliffs conceal the square boundary at the five approaches.
    for side in range(4):
        for k in range(8):
            a=side*pi/2
            x,z=polar(92,a)
            x+=sin(a)*(k-3.5)*25
            z-=cos(a)*(k-3.5)*25
            prop("coastal_cliff_02",x,-2,z,rng.uniform(.86,1.24),-pi/2-a)
    for i in range(60):
        a=rng.random()*tau
        x,z=polar(waterline(a),a)
        if any(hypot(x-u,z-v)<7 for road in roads for u,v in road["points_xz"]):
            continue
        prop("rock_moss_set_01",x,-4.4,z,1.38,a)


terrain()
plaza()
wilds()
def permitted(row):
    name,x,y,z,scale,yaw=row
    if name not in ("fir_sapling_medium","rock_moss_set_01","fern_02"):
        return True
    clearance={"fir_sapling_medium":6.7,"rock_moss_set_01":5.2,"fern_02":3.75}[name]
    if any(hypot(x-u,z-v)<clearance for u,v in houses):
        return False
    u,v=screen(x,-z)
    if 5.9<abs(u)<11.5 and 57<v<66.2 and name!="fern_02" and y> -4.18:
        return False
    return True


props[:]=[row for row in props if permitted(row)]
cm.export_scene(b, style, target, report_path)
runtime = target.parents[1] / "evernight"
shutil.copytree(ART / "runtime", runtime, dirs_exist_ok=True)
for texture in (ART / "runtime").rglob("*"):
    if texture.suffix not in (".jpg", ".png"):
        continue
    limit = 2048 if texture.name == "moonstone.png" else 1024
    settings_path = runtime / (str(texture.relative_to(ART / "runtime")) + ".import")
    previous = settings_path.read_text(encoding="utf8") if settings_path.exists() else ""
    if "mipmaps/generate=true" not in previous or f"process/size_limit={limit}" not in previous:
        settings_path.write_text(IMPORT_TEMPLATE.format(mode=2, normal_map=0, size_limit=limit), encoding="utf8")
data = {key: layout[key] for key in ("props", "lights", "fabrics", "portals")}
(runtime / "scene.json").write_text(json.dumps(data, separators=(",", ":")), encoding="utf8")
# Offline cartography data, outside the exported project.
cartography = dict(houses=houses, trees=[p[1:4:2] for p in props if p[0] == "fir_sapling_medium"],
                   river=[polar(waterline(i*tau/N), i*tau/N) for i in range(N+1)])
report_path.with_suffix(".cartography.json").write_text(json.dumps(cartography), encoding="utf8")
