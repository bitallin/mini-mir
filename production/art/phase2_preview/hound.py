"""One shared ash hound mesh, facing Blender -Y. Paws are batched by diagonal pair."""
from scene_parts import loft, taper


def ash_hound():
    group = "Hound"
    loft("Soot pelt", group, "bark", [
        (0,0,.23,.15,.38), (0,0,.51,.28,.55),
        (0,-.12,.73,.23,.46), (0,-.21,.82,.13,.22)], 9)
    loft("Ash mask", group, "ivory", [
        (0,-.68,.41,.11,.19), (0,-.58,.58,.19,.29),
        (0,-.45,.78,.23,.22), (0,-.43,.89,.14,.15)], 8)
    loft("Muzzle", group, "bark", [(0,-.826,.475,.08,.08),
         (0,-.837,.56,.116,.074),(0,-.82,.61,.072,.04)], 7)
    taper("Whip tail", group, "bark", [(0,.39,.55),(.09,.68,.5),
          (.16,.88,.66),(.1,1.11,.87)], [.105,.08,.048,.004], 6)
    for sign in (-1,1):
        taper("Ear", group, "bark", [(sign*.119,-.414,.77),
              (sign*.158,-.358,.898),(sign*.22,-.247,1.105)], [.1,.082,.005],5)
        taper("Eye", group, "ember", [(sign*.069,-.74,.669),
              (sign*.193,-.62,.743)], [.042,.056], 5)
        for n in range(3):
            taper("Cinder ridge", group, "monster_moss", [
                (sign*.11,-.34+.19*n,.62),(sign*.235,-.244+.19*n,.77-.046*n),
                (sign*.28,-.11+.19*n,.91-.047*n)], [.125,.077,.004], 5)
        for end in (-1,1):
            pair = "Hound_A" if sign*end > 0 else "Hound_B"
            x, y = sign*.185, end*.33
            taper("Hock",pair,"bark",[(x,y,.52),(x*1.18,y+.055,.274),
                  (x*1.13,y-.044,.076)], [.14,.09,.06],6)
            loft("Paw",pair,"ivory",[(x*1.13,y-.101,.019,.074,.122),
                 (x*1.13,y-.085,.099,.083,.098)],6)
