"""Build the Nightfall reference, trial or field scene."""
import math
import random
import sys
from math import cos, sin
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from scene_parts import (block, crest, export, gate, landscape, loft, relic, stone,
                         surface, taper, waywatcher)
from asset_staging import staged_artifacts

rng = random.Random(713)


def dead_tree(x, y, scale):
    """Wind-bent trunk, buttress roots and branching dead crown."""
    phase = rng.uniform(0, math.tau)

    def point(a, radius, height):
        return (x+scale*(radius*cos(a)+.113*height), y+scale*radius*sin(a), height*scale)

    trunk = [point(phase+i*2.5, r, h) for i, (r, h) in enumerate(
        [(0, 0), (.1, .74), (.12, 1.6), (.15, 2.45), (.23, 3.15), (.41, 3.69)])]
    taper("Lightning scar", "Set", "wood", trunk, [scale*v for v in (.48,.29,.22,.15,.09,.007)], 9)
    for j in range(7):
        a = phase + j*2.4
        taper("Split root", "Set", "wood", [trunk[1], point(a,.47,.33),point(a+.35,1.25,.08)],
              [.18*scale,.12*scale,.01], 6)
        joint = 2 + j%3
        h = trunk[joint][2]/scale
        length = rng.uniform(.85, 1.34) * (1.33-.13*joint)
        elbow = point(a, .56*length, h+.31)
        fork = point(a+.26, length, h+.54)
        taper("Broken bough", "Set", "pine", [trunk[joint], elbow, fork,
              point(a+.06, length*1.21, h+1.08), point(a+.12,length*1.5,h+1.29)],
              [.14*scale,.094*scale,.062*scale,.032*scale,.004], 6)
        for side, base in [(-1, elbow), (1, fork)]:
            taper("Thorn", "Set", "pine_tip", [base, point(a+.43*side,length*.94,h+.79),
                  point(a+.57*side,length*1.2,h+1.18)], [.055*scale,.035*scale,.003], 5)


def ruins():
    gate()
    for side in (-1, 1):
        x = -5.85+1.42*side
        for z, width in [(2.03,.91),(2.23,.78),(2.42,.68)]:
            block("Cornice", "Set", "stone", (x,1.24,z), (width,width,.18))
        loft("Iron finial", "Set", "rock", [(x,1.24,2.48,.41,.41),
             (x,1.24,2.82,.26,.26),(x+.07*side,1.24,3.7,.012,.012)], 4, math.pi/4)
        for j in range(4):
            px = x+.76*side
            taper("Brazier fire", "Set", "flame", [(px,.74,.95),
                  (px+.15*cos(j*1.6),.74+.11*sin(j*1.6),1.14),
                  (px+.24*cos(j*1.6)+.04,.74+.15*sin(j*1.6),1.4+.12*cos(j))],
                  [.12,.082,.004], 6)

    # The broken outer wall faces the road.
    for j in range(9):
        x = -3.75+j*.73
        for i in range([3, 3, 2, 1, 1, 0, 1, 2, 3][j]):
            block("Ruined course", "Set", ["stone","rock_light","rock"][(j+i)%3],
                  (x,4.65+.095*j,.31+.42*i), (.72,.68,.415), .045, .08)
    for x,y,h in [(-4.85,-3.65,1.43),(-2.7,-4.16,.97),(.3,-4.9,1.48),
                  (1.6,-4.32,.87),(4.1,-3.3,1.25),(6.85,-2.8,1.55),
                  (-3.4,3.5,1.57),(-.32,4,1.26),(1.77,4.18,1.08),(5.8,4.43,1.73)]:
        block("Marker plinth", "Set", "rock_light", (x,y,.28),(.81,.57,.28),.05)
        block("Weathered stele", "Set", "stone", (x,y,.4+h*.41),(.54,.29,h*.82),.067)
        loft("Worn pediment", "Set", "stone_light", [(x,y,.39+h*.82,.47,.28),
             (x,y,.49+h*.82,.45,.27),(x,y,.6+h*.82,.13,.13)],4,math.pi/4)
        crest(x,y-.155,.36+h*.5,.16,"Set","brass")
        for j in range(3):
            stone(x+rng.uniform(-.64,.64),y-.33,.31,.28,.22,shade="rock",base=.08)
    # Candle clusters at waypoints, including one in the cold foreground.
    for x,y,z in [(-4.5,-3.9,.27),(4.7,-3.24,.86),(1.45,4,.2),(-6.36,1.76,.21)]:
        for i in range(5):
            px,py = x+.17*cos(i*2.4),y+.15*sin(i*2.4)
            top = z+rng.uniform(.14,.36)
            loft("Votive wax", "Set", "ivory", [(px,py,z,.045,.045),(px,py,top,.043,.043)],6)
            taper("Wick", "Set", "flame", [(px,py,top),(px+.012,py,top+.12)],[.044,.003],5)


def guardian(articulated):
    waywatcher(articulated=articulated)
    x,y = -1.15,-.62
    group = "Waywatcher"
    for side in (-1,1):
        arm = ("Waywatcher_ArmL" if side < 0 else "Waywatcher_ArmR") if articulated else group
        for i in range(3):
            a = x+side*(.305-.027*i)
            z = 1.07+i*.092
            loft("Blackened pauldron",arm,"plate",[(a,y,z,.17,.18),
                 (a,y,z+.08,.137,.155),(a,y,z+.145,.061,.078)],8)
            loft("Gilt piping",arm,"brass",[(a,y,z-.009,.173,.183),
                 (a,y,z+.021,.166,.178)],8)
        taper("Visor slit",group,"ember",[(x+.014*side,y-.193,1.453),
              (x+.075*side,y-.185,1.474)],[.009,.013],5)
        taper("Hood braid",group,"brass",[(x+.09*side,y-.125,1.31),
              (x+.127*side,y-.127,1.485),(x,y-.11,1.573)], [.016,.016,.018],6)
    loft("Iron half mask",group,"plate",[(x,y-.152,1.314,.071,.047),
         (x,y-.151,1.409,.101,.067),(x,y-.15,1.443,.101,.06)],8)
    crest(x,y-.173,1.066,.112,group,"brass")
    # The broken halo and two tips leave a readable negative space at gameplay scale.
    group = "Legendary"
    taper("Moon spine",group,"brass",[(x+.18,y-.15,.04),(x+.35,y-.17,1.035),
          (x+.72,y-.19,1.82)],[.037,.042,.055])
    for side in (-1,1):
        taper("Crescent",group,"steel",[(x+.67,y-.19,1.71),(x+.8+side*.28,y-.19,1.95),
              (x+.94+side*.29,y-.19,2.23),(x+1.06+side*.10,y-.19,2.49+.14*side)],
              [.055,.116,.074,.002],6)
    crest(x+.858,y-.19,2.081,.152,group,"crystal")


def hollow_stag(articulated):
    x,y = 2.14,1.22
    group = "Barkkin"
    loft("Gaunt chest",group,"bark",[(x,y,.35,.32,.28),(x,y,.81,.7,.47),
         (x,y,1.24,.54,.35),(x,y,1.38,.24,.23)],10,.16,.1)
    head = "Barkkin_Head" if articulated else group
    loft("Skull",head,"ivory",[(x-.23,y-.56,.56,.098,.13),(x-.19,y-.51,.89,.21,.18),
         (x-.13,y-.35,1.15,.3,.28),(x-.1,y-.3,1.33,.21,.2)],8,.21)
    for s in (-1,1):
        for back in (0,1):
            limb = "Barkkin_Front" if articulated and not back else group
            a = x+s*(.57+.22*back)
            b = y-.5+.92*back
            taper("Bent limb",limb,"bark",[(x+s*.42,y+.28*back,1.02),(a,b+.21,.57),
                  (a-.14,b,.17),(a-.22,b-.08,.09)],[.29,.21,.119,.12],8)
            for j in range(3):
                taper("Talons",limb,"ivory",[(a-.21+j*.067,b-.1,.15),
                      (a-.31+j*.067,b-.31,.023)], [.063,.005],5)
        for j in range(3):
            taper("Rib",group,"monster_moss",[(x+s*.09,y-.42,.56+j*.16),
                  (x+s*.48,y-.33,.68+j*.16),(x+s*.59,y,.84+j*.16)],
                  [.024,.074,.046],6)
        taper("Blazing eye",head,"ember",[(x-.19+s*.07,y-.66,.96),
              (x-.19+s*.19,y-.58,1.04)],[.044,.06])
        root = (x-.12+s*.17,y-.28,1.24)
        elbow = (x-.07+s*.64,y-.24,1.54)
        tip = (x+.04+s*.9,y+.04,1.89+.15*s)
        taper("Antler",head,"ivory",[root,elbow,tip,(x+s*.88,y+.33,2.16+.19*s)],
              [.129,.096,.052,.003],7)
        for j in range(2):
            taper("Horn fork",head,"ivory",[elbow,(x+s*(.58+j*.25),y-.28,1.87),
                  (x+s*(.41+j*.56),y-.39,2.15+.12*j)],[.068,.04,.003],6)
        for j in range(3):
            taper("Dorsal spine",group,"monster_moss",[(x+s*.25,y+.1*j,1.14),
                  (x+s*(.37+j*.099),y+.3+j*.14,1.89-.22*j)],[.15,.003],6)


if __name__ == "__main__":
    target = Path(sys.argv[sys.argv.index("--")+1]).resolve()
    trial = "--trial" in sys.argv
    field = "--field" in sys.argv
    mode = "field" if field else ("trial" if trial else "nightfall")
    args = (["--trial"] if trial else []) + (["--field"] if field else [])
    with staged_artifacts(target, ("waygate.blend", "waygate.glb", "meshes.json", "waygate.asset.json")) as output:
        bpy.ops.object.select_all(action="SELECT")
        bpy.ops.object.delete(use_global=False)
        landscape(dead_tree)
        ruins()
        guardian(trial)
        hollow_stag(trial)
        relic()
        if field:
            from hound import ash_hound
            ash_hound()
        export(output, mode, args)
