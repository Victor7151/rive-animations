"""Rig data for desert-ranger: joint positions, bones, layer cut regions.

Coordinates are pixels of source/character (1024x1536), which is also artboard
space for the character (the character Node sits at 0,0).

Side naming follows the character: "R" is the character's right arm/leg, which
is on the viewer's LEFT.
"""
import math

J = {
    "hipsC": (512, 600), "hipsTip": (512, 620),
    "spineTop": (512, 450), "chestTop": (512, 300),
    "neckTop": (512, 212), "headTop": (512, 40),
    # character right = viewer left
    "shR": (378, 362), "elR": (265, 505), "wrR": (172, 640), "hdR": (88, 765),
    "shL": (645, 362), "elL": (745, 505), "wrL": (848, 642), "hdL": (935, 768),
    "hipR": (445, 645), "knR": (390, 1003), "anR": (338, 1420), "toR": (318, 1495),
    "hipL": (580, 645), "knL": (640, 1003), "anL": (692, 1420), "toL": (712, 1495),
    "capeR": (285, 418), "capeL": (738, 420),
}

# name, id, parent, start joint, end joint
BONES = [
    ("Hips", "0:100", None, "hipsC", "hipsTip"),
    ("Spine", "0:101", "Hips", "hipsTip", "spineTop"),
    ("Chest", "0:102", "Spine", "spineTop", "chestTop"),
    ("Neck", "0:103", "Chest", "chestTop", "neckTop"),
    ("Head", "0:104", "Neck", "neckTop", "headTop"),
    ("Clavicle R", "0:105", "Chest", "chestTop", "shR"),
    ("Upper Arm R", "0:106", "Clavicle R", "shR", "elR"),
    ("Forearm R", "0:107", "Upper Arm R", "elR", "wrR"),
    ("Hand R", "0:108", "Forearm R", "wrR", "hdR"),
    ("Clavicle L", "0:109", "Chest", "chestTop", "shL"),
    ("Upper Arm L", "0:110", "Clavicle L", "shL", "elL"),
    ("Forearm L", "0:111", "Upper Arm L", "elL", "wrL"),
    ("Hand L", "0:112", "Forearm L", "wrL", "hdL"),
    ("Pelvis R", "0:113", "Hips", "hipsTip", "hipR"),
    ("Thigh R", "0:114", "Pelvis R", "hipR", "knR"),
    ("Shin R", "0:115", "Thigh R", "knR", "anR"),
    ("Foot R", "0:116", "Shin R", "anR", "toR"),
    ("Pelvis L", "0:117", "Hips", "hipsTip", "hipL"),
    ("Thigh L", "0:118", "Pelvis L", "hipL", "knL"),
    ("Shin L", "0:119", "Thigh L", "knL", "anL"),
    ("Foot L", "0:120", "Shin L", "anL", "toL"),
    ("Cape R", "0:121", "Chest", "chestTop", "capeR"),
    ("Cape L", "0:122", "Chest", "chestTop", "capeL"),
]
BONE = {b[0]: b for b in BONES}


def bone_world(name):
    """(angle, start, length) of a bone in its rest pose."""
    _, _, _, a, b = BONE[name]
    (x0, y0), (x1, y1) = J[a], J[b]
    return math.atan2(y1 - y0, x1 - x0), (x0, y0), math.hypot(x1 - x0, y1 - y0)


# ---- cut regions (polygons in source pixels) -------------------------------
CAPE_POLY = [(330, 195), (700, 195), (780, 300), (780, 440), (745, 432), (737, 410),
             (715, 385), (680, 360), (640, 330), (600, 305), (552, 293), (512, 292),
             (472, 293), (423, 302), (385, 328), (350, 358), (300, 385), (277, 405),
             (262, 432), (240, 440), (240, 300)]
COLLAR_POLY = [(440, 205), (585, 205), (548, 272), (476, 272)]

FOREARM_R_POLY = [(228, 468), (302, 542), (260, 700), (60, 800), (60, 460)]
FOREARM_L_POLY = [(768, 466), (718, 535), (760, 700), (980, 800), (980, 460)]
UPPERARM_R_POLY = [(200, 380), (372, 330), (404, 340), (409, 380), (414, 420), (416, 452),
                   (380, 472), (345, 490), (302, 542), (228, 468), (200, 460)]
UPPERARM_L_POLY = [(824, 380), (650, 330), (618, 340), (612, 380), (610, 420), (608, 452),
                   (640, 472), (680, 492), (718, 535), (768, 466), (824, 460)]

PANEL_R_POLY = [(360, 585), (412, 585), (406, 700), (398, 712), (318, 748),
                (300, 740), (330, 640)]
PANEL_L_POLY = [(560, 585), (665, 585), (700, 650), (725, 745), (705, 748),
                (615, 705), (605, 690), (575, 640)]
TABARD_POLY = [(463, 585), (562, 585), (560, 865), (512, 910), (465, 862)]
POUCH_R_BOX = (345, 505, 410, 618)
POUCH_L_BOX = (600, 505, 680, 618)
TORSO_MAX_Y = 592
KNEE_CUT_Y = 955

# paint-in silhouettes: regions each layer is filled to where a layer in
# front of it covers it
TORSO_FILL_POLY = [(392, 255), (632, 255), (630, 300), (618, 340), (612, 380), (610, 420),
                   (608, 452), (606, 500), (612, 592), (412, 592), (418, 500), (416, 452),
                   (414, 420), (409, 380), (404, 340), (396, 300)]
THIGH_R_FILL_POLY = [(372, 592), (512, 592), (512, 850), (476, 858), (456, 945),
                     (458, 1012), (330, 1012), (322, 930), (321, 790), (338, 700), (352, 640)]
THIGH_L_FILL_POLY = [(512, 592), (645, 592), (672, 640), (690, 700), (702, 790), (700, 880),
                     (690, 1012), (566, 1012), (568, 940), (550, 858), (512, 850)]
NECK_FILL_POLY = [(474, 190), (550, 190), (552, 275), (472, 275)]

# layers back to front. name, asset file, image id, mesh id, asset id
LAYERS = [
    ("Upper Arm R", "upper_arm_r", "0:203", "0:303", "0:23"),
    ("Forearm R", "forearm_r", "0:204", "0:304", "0:24"),
    ("Upper Arm L", "upper_arm_l", "0:205", "0:305", "0:25"),
    ("Forearm L", "forearm_l", "0:206", "0:306", "0:26"),
    ("Thigh R", "thigh_r", "0:207", "0:307", "0:27"),
    ("Lower Leg R", "lower_leg_r", "0:208", "0:308", "0:28"),
    ("Thigh L", "thigh_l", "0:209", "0:309", "0:29"),
    ("Lower Leg L", "lower_leg_l", "0:210", "0:310", "0:30"),
    ("Head", "head", "0:200", "0:300", "0:20"),
    ("Torso", "torso", "0:201", "0:301", "0:21"),
    ("Cape", "cape", "0:202", "0:302", "0:22"),
]
