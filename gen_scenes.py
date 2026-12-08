"""Generate one .tscn per tank type (run after make_assets.py).

Scene layout follows the reference-project convention:
  root CharacterBody2D (script tank.gd, exported stats)
    -> CollisionShape2D (hull box, used by the shell raycast hit test)
    -> Barrel (Sprite2D, rotated in code)
    -> Body (AnimatedSprite2D: idle/walk/shoot/hit)
    -> MuzzleFlash (Sprite2D, hidden)

Adding a new tank type:
  1. add a team to make_assets.make_animations() + make_tanks() and run it
  2. add a row to TEAMS below and run this script
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SCENES_DIR = os.path.join(HERE, "scenes")
os.makedirs(SCENES_DIR, exist_ok=True)

# key, scene, root node, display name, team, max hp, facing, start angle,
# hull_w, hull_h, pivot_off (x, y), barrel_len  -- geometry from make_assets_v5.py
TEAMS = [
    # selectable player tanks (campaign picker): 120 HP, new display names
    ("player", "tank_player", "TankPlayer", "Abram Green", 0, 120, 1, 0.0,
     72.0, 37.0, (10.5, -8.0), 34.0),
    ("enemy", "tank_enemy", "TankEnemy", "Abram Red", 1, 120, -1, 0.0,
     72.0, 37.0, (10.5, -8.0), 34.0),
    ("enemy2", "tank_enemy2", "TankEnemy2", "Abram Blue", 1, 120, -1, 0.0,
     72.0, 37.0, (10.5, -8.0), 34.0),
    ("enemy3", "tank_enemy3", "TankEnemy3", "Challenger", 1, 120, -1, 0.0,
     72.0, 55.0, (11.5, -8.31), 33.0),
    # extra selectable tanks built from reference footage (make_new_tanks.py)
    ("bronze", "tank_bronze", "TankBronze", "Bronze Fang", 0, 120, 1, 0.0,
     72.0, 42.0, (10.5, -10.5), 34.0),
    ("violet", "tank_violet", "TankViolet", "Violet Titan", 0, 120, 1, 0.0,
     72.0, 39.0, (8.5, -10), 34.0),
    ("teal", "tank_teal", "TankTeal", "Teal Hover", 0, 120, 1, 0.0,
     72.0, 36.0, (9.5, -10.5), 34.0),
    # dedicated campaign enemies: same art (key), HP stays 60-80
    ("enemy", "tank_foe1", "TankFoe1", "Abram Red", 1, 60, -1, 0.0,
     72.0, 37.0, (10.5, -8.0), 34.0),
    ("enemy2", "tank_foe2", "TankFoe2", "Abram Blue", 1, 70, -1, 0.0,
     72.0, 37.0, (10.5, -8.0), 34.0),
    ("enemy3", "tank_foe3", "TankFoe3", "Challenger", 1, 80, -1, 0.0,
     72.0, 55.0, (11.5, -8.31), 33.0),
]

# animation, frame count, fps, loop
ANIMS = [
    ("idle", 4, 4.0, True),
    ("walk", 8, 12.0, True),
    ("shoot", 5, 16.0, False),
    ("hit", 4, 16.0, False),
]


def gen(key, scene, root, dname, team, hp, facing, angle,
        hull_w, hull_h, pivot, barrel_len):
    ext = []  # [id, res:// path]

    def add(path):
        eid = "e%d" % (len(ext) + 1)
        ext.append([eid, path])
        return eid

    id_script = add("res://scripts/tank.gd")
    id_barrel = add("res://assets/barrel_%s.png" % key)
    id_flash = add("res://assets/muzzle_flash.png")
    frames = {}
    for anim, n, _fps, _loop in ANIMS:
        for i in range(n):
            frames[(anim, i)] = add("res://assets/%s_%s_%d.png" % (anim, key, i))

    sf_id = "SpriteFrames_%s" % key
    shape_id = "RectangleShape2D_hull"
    out = []
    out.append("[gd_scene load_steps=%d format=3]" % (len(ext) + 3))
    out.append("")
    for i, (eid, path) in enumerate(ext):
        rtype = "Script" if i == 0 else "Texture2D"
        out.append('[ext_resource type="%s" path="%s" id="%s"]' % (rtype, path, eid))
    out.append("")
    out.append('[sub_resource type="SpriteFrames" id="%s"]' % sf_id)
    out.append("animations = [")
    for ai, (anim, n, fps, loop) in enumerate(ANIMS):
        out.append("{")
        out.append('"frames": [')
        for i in range(n):
            out.append("{")
            out.append('"duration": 1.0,')
            out.append('"texture": ExtResource("%s")' % frames[(anim, i)])
            out.append("}%s" % ("," if i < n - 1 else ""))
        out.append("],")
        out.append('"loop": %d,' % (1 if loop else 0))
        out.append('"name": &"%s",' % anim)
        out.append('"speed": %s' % fps)
        out.append("}%s" % ("," if ai < len(ANIMS) - 1 else ""))
    out.append("]")
    out.append("")
    out.append('[sub_resource type="RectangleShape2D" id="%s"]' % shape_id)
    out.append("size = Vector2(%g, %g)" % (hull_w, hull_h))
    out.append("")
    out.append('[node name="%s" type="CharacterBody2D"]' % root)
    out.append('script = ExtResource("%s")' % id_script)
    out.append('display_name = "%s"' % dname)
    out.append("team = %d" % team)
    out.append("max_hp = %.1f" % hp)
    out.append("facing = %d" % facing)
    out.append("angle_deg = %.1f" % angle)
    out.append("hull_w = %.1f" % hull_w)
    out.append("hull_h = %.1f" % hull_h)
    out.append("pivot_off = Vector2(%g, %g)" % pivot)
    out.append("barrel_len = %.1f" % barrel_len)
    out.append("")
    out.append('[node name="CollisionShape2D" type="CollisionShape2D" parent="."]')
    out.append('shape = SubResource("%s")' % shape_id)
    out.append("")
    out.append('[node name="Barrel" type="Sprite2D" parent="."]')
    out.append('texture = ExtResource("%s")' % id_barrel)
    out.append("centered = false")
    out.append("")
    out.append('[node name="Body" type="AnimatedSprite2D" parent="."]')
    out.append('sprite_frames = SubResource("%s")' % sf_id)
    out.append('animation = &"idle"')
    out.append('autoplay = "idle"')
    out.append("")
    out.append('[node name="MuzzleFlash" type="Sprite2D" parent="."]')
    out.append('texture = ExtResource("%s")' % id_flash)
    out.append("visible = false")
    out.append("")

    path = os.path.join(SCENES_DIR, scene + ".tscn")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    print("%s.tscn  (%d ext resources)" % (scene, len(ext)))


if __name__ == "__main__":
    for row in TEAMS:
        gen(*row)
    print("scenes generated.")
