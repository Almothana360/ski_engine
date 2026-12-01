import os
import sys
import bpy

# Parse args after "--"
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if len(argv) < 2:
    raise SystemExit("Usage: blender --background --python convert_models_blender.py -- <art_source> <dst_assets> [--dry-run]")

SRC_ROOT = argv[0]
DST_ASSETS = argv[1]
DRY_RUN = "--dry-run" in argv

# -----------------------------------------------------------------------------
# 3D Model Conversion & Animation Merge Manifest
# -----------------------------------------------------------------------------
KAYKIT_ANIMS_ADV = [
    "kaykit_adventurers/Animations/gltf/Rig_Medium/Rig_Medium_General.glb",
    "kaykit_adventurers/Animations/gltf/Rig_Medium/Rig_Medium_MovementBasic.glb",
]
KAYKIT_ANIMS_SKEL = [
    "kaykit_skeletons/Animations/gltf/Rig_Medium/Rig_Medium_General.glb",
    "kaykit_skeletons/Animations/gltf/Rig_Medium/Rig_Medium_MovementBasic.glb",
]

# Keywords used to pick & order clean locomotion/combat clips from KayKit animation packs
# (order here = anim_index 0, 1, 2, ... in Ski Engine)
HERO_CLIP_FILTERS = ["Idle_A", "Running_A", "Jump_Full_Short", "Death_A"]
RUNNER_CLIP_FILTERS = ["Running_A", "Idle_A", "Death_A"]

MODELS = [
    # Rigged Characters (merged with KayKit animations or Quaternius built-in clips)
    {
        "src": "kaykit_adventurers/Characters/gltf/Ranger.glb",
        "dst": "models/characters/hero_ranger.glb",
        "merge_anims": KAYKIT_ANIMS_ADV,
        "clip_filters": HERO_CLIP_FILTERS,
        "animated": True,
    },
    {
        "src": "kaykit_skeletons/characters/gltf/Skeleton_Minion.glb",
        "dst": "models/characters/enemy_runner.glb",
        "merge_anims": KAYKIT_ANIMS_SKEL,
        "clip_filters": RUNNER_CLIP_FILTERS,
        "animated": True,
    },
    {
        "src": "quaternius_monsters/Blob/glTF/GreenSpikyBlob.gltf",
        "dst": "models/characters/enemy_charger.glb",
        "animated": True,
    },
    {
        "src": "quaternius_monsters/Big/glTF/Orc.gltf",
        "dst": "models/characters/enemy_tank.glb",
        "animated": True,
    },
    {
        "src": "quaternius_monsters/Big/glTF/Demon.gltf",
        "dst": "models/characters/enemy_boss.glb",
        "animated": True,
    },

    # Combat Projectiles, Blades & Pickups (center_origin=True for floating/spinning items)
    { "src": "kaykit_adventurers/Assets/gltf/arrow_crossbow.gltf",        "dst": "models/combat/proj_bolt.glb",           "center_origin": True },
    { "src": "kaykit_adventurers/Assets/gltf/smokebomb.gltf",             "dst": "models/combat/proj_heavy_slug.glb",     "center_origin": True },
    { "src": "kaykit_skeletons/assets/gltf/Skeleton_Blade.gltf",          "dst": "models/combat/weapon_orbit_blade.glb",  "center_origin": True },
    { "src": "kaykit_dungeon/Assets/gltf/coin.gltf",                      "dst": "models/combat/pickup_xp_small.glb",     "center_origin": True },
    { "src": "kaykit_dungeon/Assets/gltf/coin_stack_medium.gltf",         "dst": "models/combat/pickup_xp_large.glb",     "center_origin": True },
    { "src": "kaykit_dungeon/Assets/gltf/bottle_A_labeled_green.gltf",    "dst": "models/combat/pickup_medkit.glb",       "center_origin": True },
    { "src": "kaykit_dungeon/Assets/gltf/chest_gold.gltf",                "dst": "models/combat/pickup_chest.glb",        "center_origin": False },

    # Arena Environment & Cover Props (bottom-pivoted y = 0)
    { "src": "kaykit_dungeon/Assets/gltf/pillar_decorated.gltf",          "dst": "models/env/env_pillar_ruin.glb" },
    { "src": "kaykit_dungeon/Assets/gltf/pillar.gltf",                    "dst": "models/env/env_pillar_broken.glb" },
    { "src": "kaykit_dungeon/Assets/gltf/floor_tile_small_decorated.gltf","dst": "models/env/env_shrine_center.glb" },
    { "src": "kaykit_dungeon/Assets/gltf/rubble_large.gltf",              "dst": "models/env/env_rock_large.glb" },
    { "src": "kaykit_dungeon/Assets/gltf/rubble_half.gltf",               "dst": "models/env/env_rock_cluster.glb" },
    { "src": "quaternius_nature/glTF/MapleTree_1.gltf",                   "dst": "models/env/env_tree_stylized.glb" },
    { "src": "kaykit_dungeon/Assets/gltf/box_small_decorated.gltf",       "dst": "models/env/prop_crate_breakable.glb" },
]


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30


def find_armature():
    for obj in bpy.data.objects:
        if obj.type == "ARMATURE":
            return obj
    return None


def import_gltf(filepath):
    bpy.ops.import_scene.gltf(filepath=filepath)


def center_static_meshes():
    bpy.ops.object.select_all(action="DESELECT")
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    for m in meshes:
        m.select_set(True)
    if meshes:
        bpy.context.view_layer.objects.active = meshes[0]
        bpy.ops.object.origin_set(type="ORIGIN_GEOMETRY", center="BOUNDS")
        for m in meshes:
            m.location = (0.0, 0.0, 0.0)


def filter_and_order_actions(armature, filters):
    all_actions = list(bpy.data.actions)
    chosen = []
    if filters:
        for pat in filters:
            match = next((a for a in all_actions if pat.lower() in a.name.lower() and a not in chosen), None)
            if match:
                chosen.append(match)
        # Fallback: if no filter matched, keep all imported actions
        if not chosen:
            chosen = all_actions
    else:
        chosen = sorted(all_actions, key=lambda a: a.name)

    # Remove unused actions so the exported anim_index array stays compact & deterministic
    for a in list(bpy.data.actions):
        if a not in chosen:
            bpy.data.actions.remove(a)

    if armature.animation_data is None:
        armature.animation_data_create()
    # Clear pre-existing NLA tracks and push chosen clips in exact order
    for trk in list(armature.animation_data.nla_tracks):
        armature.animation_data.nla_tracks.remove(trk)
    for idx, act in enumerate(chosen):
        act.use_fake_user = True
        trk = armature.animation_data.nla_tracks.new()
        trk.name = f"{idx:02d}_{act.name}"
        start = int(act.frame_range[0])
        trk.strips.new(act.name, start, act)
    if chosen:
        armature.animation_data.action = chosen[0]
    return [a.name for a in chosen]


def export_glb(filepath, animated):
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    supported = set(bpy.ops.export_scene.gltf.get_rna_type().properties.keys())

    raw_opts = {
        "filepath": filepath,
        "export_format": "GLB",
        "export_yup": True,
        "export_apply": not animated,
        "export_texcoords": True,
        "export_normals": True,
        "export_tangents": False,
        "export_materials": "EXPORT",
        "export_image_format": "AUTO",
        "export_draco_mesh_compression_enable": False,
        "export_animations": animated,
        "export_animation_mode": "NLA_TRACKS" if animated else "ACTIONS",
        "export_bake_animation": animated,
        "export_force_sampling": animated,
        "export_frame_step": 1,
        "export_all_influences": False,
    }
    safe_opts = {k: v for k, v in raw_opts.items() if k in supported}
    bpy.ops.export_scene.gltf(**safe_opts)


def main():
    print("\n[Blender Converter] Starting Ski Engine .glb export...")
    for entry in MODELS:
        src_path = os.path.join(SRC_ROOT, entry["src"])
        dst_path = os.path.join(DST_ASSETS, entry["dst"])
        if not os.path.isfile(src_path):
            print(f"  [MISSING] {entry['src']}")
            continue

        if DRY_RUN:
            extra = f" + {len(entry.get('merge_anims', []))} anim packs" if entry.get("merge_anims") else ""
            print(f"  [GLB] {entry['src']}{extra}  ->  {entry['dst']}")
            continue

        clear_scene()
        import_gltf(src_path)

        animated = entry.get("animated", False)
        if entry.get("merge_anims"):
            char_objs = set(bpy.data.objects)
            char_arm = find_armature()
            for rel_anim in entry["merge_anims"]:
                anim_path = os.path.join(SRC_ROOT, rel_anim)
                if os.path.isfile(anim_path):
                    import_gltf(anim_path)
            # Delete temporary armatures/empties brought in by the animation packs
            for obj in list(bpy.data.objects):
                if obj not in char_objs:
                    bpy.data.objects.remove(obj, do_unlink=True)
            if char_arm:
                clip_names = filter_and_order_actions(char_arm, entry.get("clip_filters"))
                print(f"  [OK] {entry['dst']}  clips={list(enumerate(clip_names))}")
        elif animated:
            arm = find_armature()
            if arm:
                clip_names = filter_and_order_actions(arm, entry.get("clip_filters"))
                print(f"  [OK] {entry['dst']}  clips={list(enumerate(clip_names))}")
            else:
                print(f"  [OK] {entry['dst']}  (no armature)")
        else:
            if entry.get("center_origin"):
                center_static_meshes()
            print(f"  [OK] {entry['dst']}")

        export_glb(dst_path, animated)

    print("[Blender Converter] Finished.\n")


if __name__ == "__main__":
    main()