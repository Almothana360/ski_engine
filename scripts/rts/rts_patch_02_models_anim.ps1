#Requires -Version 5.1
<#
.SYNOPSIS
  Patch 02 - Fixes floating weapons, merges multi-mesh units into 1 skinned mesh (huge FPS boost),
  fixes Spearman attack clip, and grounds all banners onto wooden flagpoles.
.DESCRIPTION
  Pure ASCII, UTF-8 (no BOM), idempotent. Supports optional CLI path overrides.
#>
param(
    [string] $ArtSrc   = "",
    [string] $RtsSrc   = "",
    [string] $GameRoot = "",
    [string] $Blender  = "",
    [switch] $DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Resolve-OptPath([string]$Val, [string]$DefaultPath) {
    if ([string]::IsNullOrWhiteSpace($Val)) { return $DefaultPath }
    if (Test-Path $Val) { return (Resolve-Path $Val).Path }
    if ([System.IO.Path]::IsPathRooted($Val)) { return $Val }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Val))
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if (-not (Test-Path (Join-Path $RepoRoot "CMakeLists.txt"))) {
    throw "Expected ski_engine repo root at '$RepoRoot'."
}

$ArtSrc   = Resolve-OptPath $ArtSrc   (Join-Path $RepoRoot "art_source")
$RtsSrc   = Resolve-OptPath $RtsSrc   (Join-Path $RepoRoot "art_source_rts")
$GameRoot = Resolve-OptPath $GameRoot (Join-Path $RepoRoot "games\ski_total_war")
$Blender  = Resolve-OptPath $Blender  "C:\Users\ALMOTHANA\Desktop\blender-5.3.0-windows-x64\blender.exe"
$PyScript = Join-Path $PSScriptRoot "rts_convert_blender.py"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

Write-Host "=== Patch 02: Unified Single-Mesh Units, Fixed Weapons, Spearman Clip & Grounded Banners ===" -ForegroundColor Yellow

$PyContent = @'
import math
import os
import sys
import bpy
from mathutils import Euler, Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if len(argv) < 3:
    raise SystemExit(
        "Usage: blender --background --python rts_convert_blender.py -- "
        "<art_source> <art_source_rts> <dst_game_root> [--dry-run]"
    )

ART_SRC = os.path.abspath(argv[0])
RTS_SRC = os.path.abspath(argv[1])
GAME_ROOT = os.path.abspath(argv[2])
DST_ASSETS = os.path.join(GAME_ROOT, "assets")
DRY_RUN = "--dry-run" in argv


def find_dir_by_tokens(roots, tokens):
    lower_tokens = [t.lower() for t in tokens]
    for root in roots:
        if not os.path.isdir(root):
            continue
        for dirpath, dirnames, _ in os.walk(root):
            dirnames[:] = [d for d in dirnames if d != "__MACOSX"]
            norm = dirpath.replace("\\", "/").lower()
            if all(tok in norm for tok in lower_tokens):
                return dirpath
    return None


def find_file(roots, rel_candidates=None, filename_tokens=None, exts=(".glb", ".gltf")):
    if rel_candidates:
        for rel in rel_candidates:
            for r in roots:
                p = os.path.join(r, rel)
                if os.path.isfile(p):
                    return p
    if filename_tokens:
        toks = [t.lower() for t in filename_tokens]
        for r in roots:
            if not os.path.isdir(r):
                continue
            for dirpath, dirnames, filenames in os.walk(r):
                dirnames[:] = [d for d in dirnames if d != "__MACOSX"]
                for fn in sorted(filenames):
                    if fn.startswith("._"):
                        continue
                    low = fn.lower()
                    if not any(low.endswith(e) for e in exts):
                        continue
                    full_low = os.path.join(dirpath, fn).replace("\\", "/").lower()
                    if all(t in full_low for t in toks):
                        return os.path.join(dirpath, fn)
    return None


def pick_rts_building(rts_dir, keyword_groups):
    if not rts_dir or not os.path.isdir(rts_dir):
        return None
    files = sorted(
        f for f in os.listdir(rts_dir)
        if f.lower().endswith((".gltf", ".glb")) and not f.startswith("._")
    )
    for kw_list in keyword_groups:
        kws = [k.lower() for k in kw_list]
        for fn in files:
            low = fn.lower()
            if all(k in low for k in kws):
                return os.path.join(rts_dir, fn)
    return None


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30


def import_gltf(filepath):
    bpy.ops.import_scene.gltf(filepath=filepath)


def find_armature(objs=None):
    pool = objs if objs is not None else bpy.data.objects
    for obj in pool:
        if obj.type == "ARMATURE":
            return obj
    return None


def find_bone(armature, preferred_names):
    bones = armature.data.bones
    for name in preferred_names:
        if name in bones:
            return bones[name]
    for name in preferred_names:
        low = name.lower()
        for b in bones:
            if low in b.name.lower():
                return b
    return bones[0] if len(bones) > 0 else None


def get_meshes_world_bounds(meshes):
    min_v = Vector((1e9, 1e9, 1e9))
    max_v = Vector((-1e9, -1e9, -1e9))
    for obj in meshes:
        if obj.type != "MESH" or len(obj.data.vertices) == 0:
            continue
        for corner in obj.bound_box:
            wc = obj.matrix_world @ Vector(corner)
            min_v.x = min(min_v.x, wc.x)
            min_v.y = min(min_v.y, wc.y)
            min_v.z = min(min_v.z, wc.z)
            max_v.x = max(max_v.x, wc.x)
            max_v.y = max(max_v.y, wc.y)
            max_v.z = max(max_v.z, wc.z)
    return min_v, max_v


def apply_transform(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def bind_world_meshes_to_armature_bone(meshes, armature, bone_name):
    """Transforms world-space meshes into armature-local space (zero double-transform) and skins rigidly to bone_name."""
    arm_inv = armature.matrix_world.inverted()
    for obj in meshes:
        if obj.type != "MESH":
            continue
        to_arm_local = arm_inv @ obj.matrix_world
        obj.parent = None
        obj.matrix_world = Matrix.Identity(4)
        obj.data.transform(to_arm_local)
        obj.data.update()

        obj.modifiers.clear()
        obj.vertex_groups.clear()
        vg = obj.vertex_groups.new(name=bone_name)
        verts = [v.index for v in obj.data.vertices]
        if verts:
            vg.add(verts, 1.0, "REPLACE")

        obj.parent = armature
        obj.parent_type = "OBJECT"
        obj.matrix_parent_inverse = Matrix.Identity(4)
        obj.location = (0.0, 0.0, 0.0)
        obj.rotation_euler = (0.0, 0.0, 0.0)
        obj.scale = (1.0, 1.0, 1.0)

        mod = obj.modifiers.new(name="Armature", type="ARMATURE")
        mod.object = armature


def import_clean_prop_meshes(prop_path):
    before_objs = set(bpy.data.objects)
    before_acts = set(bpy.data.actions)
    import_gltf(prop_path)

    new_objs = [o for o in bpy.data.objects if o not in before_objs]
    for a in list(bpy.data.actions):
        if a not in before_acts:
            bpy.data.actions.remove(a)

    meshes = [o for o in new_objs if o.type == "MESH"]
    non_meshes = [o for o in new_objs if o.type != "MESH"]
    for m in meshes:
        mw = m.matrix_world.copy()
        m.parent = None
        m.matrix_world = mw
    for o in non_meshes:
        bpy.data.objects.remove(o, do_unlink=True)
    return meshes


def get_unscaled_bone_world_matrix(armature, bone):
    bone_world = armature.matrix_world @ bone.matrix_local
    loc, rot, _ = bone_world.decompose()
    return Matrix.Translation(loc) @ rot.to_matrix().to_4x4()


def attach_prop_to_bone(prop_path, armature, bone_candidates,
                        local_offset=(0.0, 0.0, 0.0),
                        local_rot_deg=(0.0, 0.0, 0.0),
                        local_scale=(1.0, 1.0, 1.0)):
    if not prop_path or not os.path.isfile(prop_path):
        print(f"    [WARN] Prop missing: {prop_path}")
        return []
    bone = find_bone(armature, bone_candidates)
    if bone is None:
        return []

    new_meshes = import_clean_prop_meshes(prop_path)
    if not new_meshes:
        return []

    bone_w = get_unscaled_bone_world_matrix(armature, bone)
    off_m = Matrix.Translation(Vector(local_offset))
    rot_m = Euler([math.radians(a) for a in local_rot_deg], "XYZ").to_matrix().to_4x4()
    scl_m = Matrix.Diagonal((local_scale[0], local_scale[1], local_scale[2], 1.0))
    target_mat = bone_w @ off_m @ rot_m @ scl_m

    for m in new_meshes:
        m.matrix_world = target_mat @ m.matrix_world

    bind_world_meshes_to_armature_bone(new_meshes, armature, bone.name)
    return new_meshes


def kitbash_spear_to_bone(staff_path, blade_path, armature, bone_candidates):
    """Builds a spear along the staff's natural longest axis and drops it cleanly into handslot.r."""
    if not staff_path or not os.path.isfile(staff_path):
        return []
    bone = find_bone(armature, bone_candidates)
    if bone is None:
        return []

    staff_meshes = import_clean_prop_meshes(staff_path)
    if not staff_meshes:
        return []

    s_min, s_max = get_meshes_world_bounds(staff_meshes)
    s_size = s_max - s_min
    # Detect which axis the staff length runs along (0=X, 1=Y, 2=Z)
    axis = 2
    if s_size.y >= s_size.x and s_size.y >= s_size.z:
        axis = 1
    elif s_size.x >= s_size.y and s_size.x >= s_size.z:
        axis = 0

    # Place hand grip 32% along the shaft and stretch shaft 1.18x along its length
    sc = [0.80, 0.80, 0.80]
    sc[axis] = 1.18
    origin_shift = Vector((
        -0.5 * (s_min.x + s_max.x),
        -0.5 * (s_min.y + s_max.y),
        -0.5 * (s_min.z + s_max.z),
    ))
    origin_shift[axis] = -(s_min[axis] + s_size[axis] * 0.32)

    staff_xf = Matrix.Diagonal((sc[0], sc[1], sc[2], 1.0)) @ Matrix.Translation(origin_shift)
    for m in staff_meshes:
        m.matrix_world = staff_xf @ m.matrix_world

    t_min, t_max = get_meshes_world_bounds(staff_meshes)
    combined = list(staff_meshes)

    if blade_path and os.path.isfile(blade_path):
        blade_meshes = import_clean_prop_meshes(blade_path)
        if blade_meshes:
            b_min, b_max = get_meshes_world_bounds(blade_meshes)
            b_size = b_max - b_min
            b_axis = 2
            if b_size.y >= b_size.x and b_size.y >= b_size.z:
                b_axis = 1
            elif b_size.x >= b_size.y and b_size.x >= b_size.z:
                b_axis = 0

            # Center blade hilt at origin
            b_shift = Vector((
                -0.5 * (b_min.x + b_max.x),
                -0.5 * (b_min.y + b_max.y),
                -0.5 * (b_min.z + b_max.z),
            ))
            b_shift[b_axis] = -b_min[b_axis]

            # Rotate blade if its length axis differs from staff's length axis
            align_rot = Matrix.Identity(4)
            if b_axis != axis:
                if b_axis == 2 and axis == 1:
                    align_rot = Euler((math.radians(-90.0), 0.0, 0.0), "XYZ").to_matrix().to_4x4()
                elif b_axis == 1 and axis == 2:
                    align_rot = Euler((math.radians(90.0), 0.0, 0.0), "XYZ").to_matrix().to_4x4()

            tip_pos = Vector((0.0, 0.0, 0.0))
            tip_pos[axis] = t_max[axis] - 0.12
            blade_xf = (
                Matrix.Translation(tip_pos)
                @ align_rot
                @ Matrix.Diagonal((1.08, 1.08, 1.25, 1.0))
                @ Matrix.Translation(b_shift)
            )
            for m in blade_meshes:
                m.matrix_world = blade_xf @ m.matrix_world
            combined.extend(blade_meshes)

    # Drop combined spear directly onto KayKit handslot.r (matching staff's native hand orientation)
    bone_w = get_unscaled_bone_world_matrix(armature, bone)
    for m in combined:
        m.matrix_world = bone_w @ m.matrix_world

    bind_world_meshes_to_armature_bone(combined, armature, bone.name)
    return combined


def mount_knight_on_horse(horse_arm, horse_meshes, knight_path, sword_path, shield_path):
    h_min, h_max = get_meshes_world_bounds(horse_meshes)
    h_height = max(0.5, h_max.z - h_min.z)
    h_center_x = 0.5 * (h_min.x + h_max.x)
    h_center_y = 0.5 * (h_min.y + h_max.y)

    before_objs = set(bpy.data.objects)
    before_acts = set(bpy.data.actions)
    import_gltf(knight_path)

    knight_objs = [o for o in bpy.data.objects if o not in before_objs]
    for a in list(bpy.data.actions):
        if a not in before_acts:
            bpy.data.actions.remove(a)

    knight_arm = find_armature(knight_objs)
    if knight_arm:
        attach_prop_to_bone(sword_path, knight_arm, ["handslot.r", "hand.r"], local_scale=(1.05, 1.15, 1.05))
        attach_prop_to_bone(shield_path, knight_arm, ["handslot.l", "hand.l"], local_scale=(0.95, 0.95, 0.95))

    rider_meshes = [o for o in bpy.data.objects if o not in before_objs and o.type == "MESH"]
    rider_other = [o for o in bpy.data.objects if o not in before_objs and o.type != "MESH"]

    deps = bpy.context.evaluated_depsgraph_get()
    baked_meshes = []
    for m in rider_meshes:
        ev = m.evaluated_get(deps)
        new_mesh = bpy.data.meshes.new_from_object(ev)
        new_obj = bpy.data.objects.new(m.name + "_Rider", new_mesh)
        bpy.context.collection.objects.link(new_obj)
        new_obj.matrix_world = m.matrix_world.copy()
        baked_meshes.append(new_obj)

    for m in rider_meshes:
        bpy.data.objects.remove(m, do_unlink=True)
    for o in rider_other:
        bpy.data.objects.remove(o, do_unlink=True)

    if not baked_meshes:
        return

    k_min, k_max = get_meshes_world_bounds(baked_meshes)
    k_height = max(0.5, k_max.z - k_min.z)
    k_center_x = 0.5 * (k_min.x + k_max.x)
    k_center_y = 0.5 * (k_min.y + k_max.y)

    scale_factor = (h_height * 0.80) / k_height
    saddle_z = h_min.z + h_height * 0.43
    saddle_y = h_center_y + (h_max.y - h_min.y) * 0.03

    shift_to_origin = Matrix.Translation(Vector((-k_center_x, -k_center_y, -k_min.z)))
    scale_mat = Matrix.Diagonal((scale_factor, scale_factor, scale_factor, 1.0))
    place_mat = Matrix.Translation(Vector((h_center_x, saddle_y, saddle_z)))
    xf = place_mat @ scale_mat @ shift_to_origin

    for obj in baked_meshes:
        obj.matrix_world = xf @ obj.matrix_world

    saddle_bone = find_bone(horse_arm, ["Spine2", "Spine1", "Spine", "Body", "Torso", "Chest", "Root"])
    if saddle_bone:
        bind_world_meshes_to_armature_bone(baked_meshes, horse_arm, saddle_bone.name)
        print(f"    [MOUNT] Mounted Knight onto horse bone '{saddle_bone.name}' (scale={scale_factor:.2f})")


def get_material_tex_key(mat):
    if not mat or not mat.use_nodes or not mat.node_tree:
        return None
    for node in mat.node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image is not None:
            raw = node.image.filepath or node.image.name
            base = os.path.basename(raw).lower()
            # Strip Blender numeric suffix like knight_texture.png.001
            if ".png." in base:
                base = base.split(".png.")[0] + ".png"
            elif ".jpg." in base:
                base = base.split(".jpg.")[0] + ".jpg"
            return base
    return None


def deduplicate_materials_by_texture(meshes):
    """Shares a single material whenever character & weapon meshes use the same texture atlas."""
    tex_to_mat = {}
    for m in meshes:
        for slot in m.material_slots:
            mat = slot.material
            if not mat:
                continue
            key = get_material_tex_key(mat)
            if not key:
                continue
            if key in tex_to_mat:
                slot.material = tex_to_mat[key]
            else:
                tex_to_mat[key] = mat


def merge_unit_into_single_skinned_mesh(armature):
    """
    Converts any bone-parented sub-parts (helmets, capes) to rigid skin weights, normalizes UV
    channel names, deduplicates materials, and joins all meshes into 1 single skinned mesh.
    Cuts Raylib draw calls & bone matrix uploads per soldier by 6x-10x!
    """
    if bpy.context.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")

    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if not meshes:
        return 0, 0

    arm_inv = armature.matrix_world.inverted()
    for m in meshes:
        # 1. Convert bone-parented accessories (helmets, shields, capes) into vertex-group skinning
        if m.parent == armature and m.parent_type == "BONE" and m.parent_bone:
            bind_world_meshes_to_armature_bone([m], armature, m.parent_bone)
        else:
            # 2. Normalize existing skinned meshes into clean armature-local space
            rel_mat = arm_inv @ m.matrix_world
            is_ident = all(abs(rel_mat[r][c] - (1.0 if r == c else 0.0)) < 1e-4 for r in range(4) for c in range(4))
            if not is_ident:
                m.parent = None
                m.matrix_world = Matrix.Identity(4)
                m.data.transform(rel_mat)
                m.data.update()
            m.parent = armature
            m.parent_type = "OBJECT"
            m.matrix_parent_inverse = Matrix.Identity(4)
            m.location = (0.0, 0.0, 0.0)
            m.rotation_euler = (0.0, 0.0, 0.0)
            m.scale = (1.0, 1.0, 1.0)
            if not any(mod.type == "ARMATURE" for mod in m.modifiers):
                mod = m.modifiers.new(name="Armature", type="ARMATURE")
                mod.object = armature

        # 3. Ensure consistent UV layer name so joining never splits UVs
        if len(m.data.uv_layers) > 0:
            m.data.uv_layers[0].name = "UVMap"

    deduplicate_materials_by_texture(meshes)

    if len(meshes) > 1:
        bpy.ops.object.select_all(action="DESELECT")
        for m in meshes:
            m.select_set(True)
        bpy.context.view_layer.objects.active = meshes[0]
        bpy.ops.object.join()

    merged = bpy.context.view_layer.objects.active
    if merged and merged.type == "MESH":
        merged.modifiers.clear()
        mod = merged.modifiers.new(name="Armature", type="ARMATURE")
        mod.object = armature
        mat_count = len(merged.data.materials)
        return 1, mat_count
    return len([o for o in bpy.data.objects if o.type == "MESH"]), 0


def center_or_ground_static(center_origin=False, scale_mult=1.0):
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if not meshes:
        return
    for o in meshes:
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mw
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)

    bmin, bmax = get_meshes_world_bounds(meshes)
    cx = 0.5 * (bmin.x + bmax.x)
    cy = 0.5 * (bmin.y + bmax.y)
    cz = 0.5 * (bmin.z + bmax.z) if center_origin else bmin.z

    shift = Matrix.Translation(Vector((-cx, -cy, -cz)))
    scl = Matrix.Diagonal((scale_mult, scale_mult, scale_mult, 1.0))
    xf = scl @ shift

    for m in meshes:
        m.matrix_world = xf @ m.matrix_world
        apply_transform(m)


def build_grounded_banner_with_pole():
    """Mounts a KayKit wall-banner onto a grounded wooden flagpole + crossbar (z=0 at ground)."""
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if not meshes:
        return
    for o in meshes:
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mw
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)

    bmin, bmax = get_meshes_world_bounds(meshes)
    cx = 0.5 * (bmin.x + bmax.x)
    cy = 0.5 * (bmin.y + bmax.y)
    banner_h = max(0.5, bmax.z - bmin.z)
    banner_w = max(0.4, max(bmax.x - bmin.x, bmax.y - bmin.y))

    cloth_lift = 1.35
    shift = Matrix.Translation(Vector((-cx, -cy, cloth_lift - bmin.z)))
    for m in meshes:
        m.matrix_world = shift @ m.matrix_world
        apply_transform(m)

    pole_top = cloth_lift + banner_h + 0.25
    wood_mat = bpy.data.materials.new(name="BannerPoleWood")
    wood_mat.use_nodes = True
    bsdf = wood_mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.24, 0.16, 0.09, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.85

    bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.055, depth=pole_top, location=(0.0, 0.0, pole_top * 0.5))
    pole = bpy.context.active_object
    pole.data.materials.append(wood_mat)
    apply_transform(pole)

    bpy.ops.mesh.primitive_cylinder_add(
        vertices=8, radius=0.04, depth=banner_w + 0.30,
        location=(0.0, 0.0, cloth_lift + banner_h - 0.05),
        rotation=(0.0, math.radians(90.0), 0.0),
    )
    bar = bpy.context.active_object
    bar.data.materials.append(wood_mat)
    apply_transform(bar)


def select_semantic_actions(armature, semantic_specs):
    all_actions = list(bpy.data.actions)
    chosen = []
    clip_map = {}

    for slot_name, patterns in semantic_specs:
        match = None
        for pat in patterns:
            p_low = pat.lower()
            match = next((a for a in all_actions if a.name.lower() == p_low and a not in chosen), None)
            if match is None:
                match = next((a for a in all_actions if p_low in a.name.lower() and a not in chosen), None)
            if match is not None:
                break
        if match is not None:
            idx = len(chosen)
            chosen.append(match)
            f0, f1 = match.frame_range
            frame_count = max(1, int(round(f1 - f0)) + 1)
            clip_map[slot_name] = {"index": idx, "frames": frame_count, "source": match.name}

    if not chosen and all_actions:
        for idx, act in enumerate(sorted(all_actions, key=lambda a: a.name)[:6]):
            chosen.append(act)
            f0, f1 = act.frame_range
            clip_map[f"clip_{idx}"] = {"index": idx, "frames": max(1, int(round(f1 - f0)) + 1), "source": act.name}

    for a in list(bpy.data.actions):
        if a not in chosen:
            bpy.data.actions.remove(a)

    if armature.animation_data is None:
        armature.animation_data_create()
    for trk in list(armature.animation_data.nla_tracks):
        armature.animation_data.nla_tracks.remove(trk)

    for idx, act in enumerate(chosen):
        act.use_fake_user = True
        trk = armature.animation_data.nla_tracks.new()
        trk.name = f"{idx:02d}_{act.name}"
        start = int(round(act.frame_range[0]))
        trk.strips.new(act.name, start, act)

    if chosen:
        armature.animation_data.action = chosen[0]

    if "idle" in clip_map:
        for fallback_slot in ("walk", "run", "attack", "block", "hit", "death"):
            if fallback_slot not in clip_map:
                if fallback_slot == "walk" and "run" in clip_map:
                    clip_map["walk"] = dict(clip_map["run"])
                elif fallback_slot == "run" and "walk" in clip_map:
                    clip_map["run"] = dict(clip_map["walk"])
                else:
                    clip_map[fallback_slot] = dict(clip_map["idle"])

    return clip_map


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


def write_anim_clips_lua(anim_registry):
    out_path = os.path.join(GAME_ROOT, "shared", "anim_clips.lua")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    lines = [
        "-- Auto-generated by scripts/rts/rts_convert_blender.py",
        "-- Maps unit archetypes to exact Raylib anim_index values and frame counts.",
        "local M = {}",
        "",
    ]
    for unit_key, info in sorted(anim_registry.items()):
        lines.append(f"M.{unit_key} = {{")
        lines.append(f'    model = "{info["model"]}",')
        lines.append("    fps = 30,")
        clips = info["clips"]
        for slot in ("idle", "walk", "run", "attack", "block", "hit", "death"):
            if slot in clips:
                c = clips[slot]
                lines.append(f'    {slot:<6} = {c["index"]}, -- {c["source"]} ({c["frames"]} frames)')
        lines.append("    frames = {")
        for slot in ("idle", "walk", "run", "attack", "block", "hit", "death"):
            if slot in clips:
                lines.append(f'        {slot:<6} = {clips[slot]["frames"]},')
        lines.append("    },")
        lines.append("}")
        lines.append("")
    lines.append("return M")
    lines.append("")
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))
    print(f"  [WRITE] shared/anim_clips.lua ({len(anim_registry)} archetypes)")


def main():
    roots = [RTS_SRC, ART_SRC]
    print("\n[RTS Blender Converter] Resolving source asset packs...")

    kaykit_anim_dir = find_dir_by_tokens(roots, ["kaykit_character_animations", "gltf", "rig_medium"])
    if not kaykit_anim_dir:
        kaykit_anim_dir = find_dir_by_tokens(roots, ["kaykit_adventurers", "animations", "gltf", "rig_medium"])

    kaykit_anims = []
    if kaykit_anim_dir:
        for fn in (
            "Rig_Medium_General.glb",
            "Rig_Medium_MovementBasic.glb",
            "Rig_Medium_MovementAdvanced.glb",
            "Rig_Medium_CombatMelee.glb",
            "Rig_Medium_CombatRanged.glb",
        ):
            p = os.path.join(kaykit_anim_dir, fn)
            if os.path.isfile(p):
                kaykit_anims.append(p)

    knight_glb    = find_file(roots, ["kaykit_adventurers/Characters/gltf/Knight.glb"], ["characters", "knight.glb"])
    barbarian_glb = find_file(roots, ["kaykit_adventurers/Characters/gltf/Barbarian.glb"], ["characters", "barbarian.glb"])
    ranger_glb    = find_file(roots, ["kaykit_adventurers/Characters/gltf/Ranger.glb"], ["characters", "ranger.glb"])

    sword_1h    = find_file(roots, ["kaykit_adventurers/Assets/gltf/sword_1handed.gltf"], ["sword_1handed.gltf"])
    sword_2h    = find_file(roots, ["kaykit_adventurers/Assets/gltf/sword_2handed_color.gltf"], ["sword_2handed_color.gltf"])
    shield_sq   = find_file(roots, ["kaykit_adventurers/Assets/gltf/shield_badge_color.gltf"], ["shield_badge_color.gltf"])
    shield_rd   = find_file(roots, ["kaykit_adventurers/Assets/gltf/shield_round_color.gltf"], ["shield_round_color.gltf"])
    staff_gltf  = find_file(roots, ["kaykit_adventurers/Assets/gltf/staff.gltf"], ["kaykit_adventurers", "staff.gltf"])
    dagger_gltf = find_file(roots, ["kaykit_adventurers/Assets/gltf/dagger.gltf"], ["kaykit_adventurers", "dagger.gltf"])
    bow_gltf    = find_file(roots, ["kaykit_adventurers/Assets/gltf/bow_withString.gltf"], ["bow_withstring.gltf"])
    quiver_gltf = find_file(roots, ["kaykit_adventurers/Assets/gltf/quiver.gltf"], ["kaykit_adventurers", "quiver.gltf"])
    arrow_gltf  = find_file(roots, ["kaykit_adventurers/Assets/gltf/arrow_bow.gltf"], ["arrow_bow.gltf"])

    horse_gltf       = find_file(roots, filename_tokens=["ultimate animated animal pack", "gltf", "horse.gltf"])
    horse_white_gltf = find_file(roots, filename_tokens=["ultimate animated animal pack", "gltf", "horse_white.gltf"])

    MELEE_1H_CLIPS = [
        ("idle",   ["Idle_A", "Idle_B", "Idle"]),
        ("walk",   ["Walking_A", "Walking_B", "Walk"]),
        ("run",    ["Running_A", "Running_B", "Run"]),
        ("attack", ["Melee_1H_Attack_Chop", "Melee_1H_Attack_Slice_Diagonal", "Melee_1H_Attack_Slice_Horizontal", "Melee_1H_Attack"]),
        ("block",  ["Melee_Blocking", "Blocking", "Block"]),
        ("hit",    ["Hit_A", "Hit_B"]),
        ("death",  ["Death_A", "Death_B", "Death"]),
    ]
    SPEAR_CLIPS = [
        ("idle",   ["Idle_A", "Idle_B", "Idle"]),
        ("walk",   ["Walking_A", "Walking_B", "Walk"]),
        ("run",    ["Running_A", "Running_B", "Run"]),
        ("attack", ["Melee_1H_Attack_Stab", "Melee_2H_Attack_Chop", "Melee_2H_Attack_Slice", "Melee_1H_Attack_Chop"]),
        ("block",  ["Melee_Blocking", "Blocking", "Block"]),
        ("hit",    ["Hit_A", "Hit_B"]),
        ("death",  ["Death_A", "Death_B", "Death"]),
    ]
    ARCHER_CLIPS = [
        ("idle",   ["Idle_A", "Idle_B", "Idle"]),
        ("walk",   ["Walking_A", "Walking_B", "Walk"]),
        ("run",    ["Running_A", "Running_B", "Run"]),
        ("attack", ["Ranged_Bow_Release", "Ranged_Bow_Draw_Up", "Ranged_Bow_Draw", "Throw"]),
        ("block",  ["Ranged_Bow_Aiming_Idle", "Idle_B"]),
        ("hit",    ["Hit_A", "Hit_B"]),
        ("death",  ["Death_A", "Death_B", "Death"]),
    ]
    HORSE_CLIPS = [
        ("idle",   ["Idle", "Idle_2", "Eating"]),
        ("walk",   ["Walk", "Trot"]),
        ("run",    ["Gallop", "Canter", "Run"]),
        ("attack", ["Attack_Headbutt", "Attack_Kick", "Gallop_Jump", "Attack"]),
        ("block",  ["Idle_2", "Idle"]),
        ("hit",    ["Idle_HitReact", "Hit"]),
        ("death",  ["Death"]),
    ]

    rts_dir = find_dir_by_tokens(roots, ["ultimate fantasy rts", "gltf"])
    cap_src  = pick_rts_building(rts_dir, [["towncenter", "secondage", "level3"], ["towncenter", "level3"], ["castle"], ["barracks", "secondage", "level3"]])
    fort_src = pick_rts_building(rts_dir, [["watchtower", "secondage", "level3"], ["tower", "secondage", "level3"], ["tower"], ["barracks", "secondage", "level2"]])
    town_src = pick_rts_building(rts_dir, [["market", "secondage", "level3"], ["houses_secondage_1_level3"], ["houses", "secondage"]])
    vill_src = pick_rts_building(rts_dir, [["houses_firstage_1_level2"], ["houses_firstage_1_level1"], ["farm_firstage_level2"]])

    mtn_lg   = pick_rts_building(rts_dir, [["mountainlarge_single"], ["mountain_single"]])
    mtn_grp  = pick_rts_building(rts_dir, [["mountain_group_1"], ["mountain_group_2"]])
    pine_grp = pick_rts_building(rts_dir, [["resource_pinetree_group.gltf"], ["resource_tree_group.gltf"]])

    nature_dir = find_dir_by_tokens(roots, ["stylized nature megakit", "gltf"])
    qnat_dir   = find_dir_by_tokens(roots, ["quaternius_nature", "gltf"])
    dung_dir   = find_dir_by_tokens(roots, ["kaykit_dungeon", "assets", "gltf"])

    def nat(name):
        if nature_dir and os.path.isfile(os.path.join(nature_dir, name)):
            return os.path.join(nature_dir, name)
        if qnat_dir and os.path.isfile(os.path.join(qnat_dir, name)):
            return os.path.join(qnat_dir, name)
        return None

    def dung(name):
        if dung_dir and os.path.isfile(os.path.join(dung_dir, name)):
            return os.path.join(dung_dir, name)
        return None

    # A. Animated Units (single merged skinned mesh per archetype!)
    anim_registry = {}
    UNIT_JOBS = [
        {"key": "swordsman", "src": knight_glb,    "dst": "models/units/unit_swordsman.glb", "merge_anims": kaykit_anims, "clips": MELEE_1H_CLIPS, "gear": "swordsman"},
        {"key": "spearman",  "src": barbarian_glb, "dst": "models/units/unit_spearman.glb",  "merge_anims": kaykit_anims, "clips": SPEAR_CLIPS,    "gear": "spearman"},
        {"key": "archer",    "src": ranger_glb,    "dst": "models/units/unit_archer.glb",    "merge_anims": kaykit_anims, "clips": ARCHER_CLIPS,   "gear": "archer"},
        {"key": "cavalry",   "src": horse_gltf,    "dst": "models/units/unit_cavalry.glb",   "merge_anims": [],           "clips": HORSE_CLIPS,    "gear": "cavalry"},
    ]
    if horse_white_gltf:
        UNIT_JOBS.append({"key": "cavalry_white", "src": horse_white_gltf, "dst": "models/units/unit_cavalry_white.glb", "merge_anims": [], "clips": HORSE_CLIPS, "gear": "cavalry"})

    for job in UNIT_JOBS:
        src = job["src"]
        dst_rel = job["dst"]
        dst_abs = os.path.join(DST_ASSETS, dst_rel)
        if not src or not os.path.isfile(src):
            print(f"  [MISSING UNIT] {job['key']}")
            continue
        if DRY_RUN:
            print(f"  [DRY-RUN UNIT] {job['key']} -> {dst_rel}")
            continue

        clear_scene()
        import_gltf(src)
        arm = find_armature()
        base_meshes = [o for o in bpy.data.objects if o.type == "MESH"]
        orig_mesh_count = len(base_meshes)
        c_min, c_max = get_meshes_world_bounds(base_meshes)

        if job["merge_anims"] and arm:
            char_objs = set(bpy.data.objects)
            for anim_path in job["merge_anims"]:
                import_gltf(anim_path)
            for obj in list(bpy.data.objects):
                if obj not in char_objs:
                    bpy.data.objects.remove(obj, do_unlink=True)

        if arm:
            gear = job["gear"]
            if gear == "swordsman":
                attach_prop_to_bone(sword_1h, arm, ["handslot.r", "hand.r"])
                attach_prop_to_bone(shield_sq, arm, ["handslot.l", "hand.l"])
            elif gear == "spearman":
                kitbash_spear_to_bone(staff_gltf, dagger_gltf, arm, ["handslot.r", "hand.r"])
                attach_prop_to_bone(shield_rd, arm, ["handslot.l", "hand.l"])
            elif gear == "archer":
                attach_prop_to_bone(bow_gltf, arm, ["handslot.l", "hand.l"])
                attach_prop_to_bone(
                    quiver_gltf, arm, ["chest", "spine.002", "spine"],
                    local_offset=(0.08, 0.05, -0.22),
                    local_rot_deg=(0.0, 0.0, 16.0),
                    local_scale=(0.88, 0.88, 0.88),
                )
            elif gear == "cavalry" and knight_glb:
                mount_knight_on_horse(arm, base_meshes, knight_glb, sword_2h or sword_1h, shield_sq)

            m_cnt, mat_cnt = merge_unit_into_single_skinned_mesh(arm)
            all_now = [o for o in bpy.data.objects if o.type == "MESH"]
            f_min, f_max = get_meshes_world_bounds(all_now)

            clip_map = select_semantic_actions(arm, job["clips"])
            anim_registry[job["key"]] = {"model": "assets/" + dst_rel, "clips": clip_map}
            summary = ", ".join(f"{k}={v['index']}({v['source']})" for k, v in clip_map.items())
            print(
                f"  [OK UNIT] {dst_rel}  meshes:{orig_mesh_count}->{m_cnt} mats:{mat_cnt}  "
                f"boundsZ=[{f_min.z:.2f},{f_max.z:.2f}] baseZ=[{c_min.z:.2f},{c_max.z:.2f}]  [{summary}]"
            )

        export_glb(dst_abs, animated=True)

    # B. Grounded Banners (mounted on wooden flagpoles)
    BANNER_JOBS = [
        (dung("banner_blue.gltf"),          "models/banners/banner_blue.glb"),
        (dung("banner_red.gltf"),           "models/banners/banner_red.glb"),
        (dung("banner_yellow.gltf"),        "models/banners/banner_gold.glb"),
        (dung("banner_green.gltf"),         "models/banners/banner_green.glb"),
        (dung("banner_white.gltf"),         "models/banners/banner_white.glb"),
        (dung("banner_patternA_blue.gltf"), "models/banners/regiment_blue.glb"),
        (dung("banner_patternA_red.gltf"),  "models/banners/regiment_red.glb"),
    ]
    for src, dst_rel in BANNER_JOBS:
        if not src or not os.path.isfile(src) or DRY_RUN:
            continue
        clear_scene()
        import_gltf(src)
        build_grounded_banner_with_pole()
        export_glb(os.path.join(DST_ASSETS, dst_rel), animated=False)
        print(f"  [OK BANNER] {dst_rel} (with grounded pole)")

    # C. Static Combat, Nature & Settlement Props
    STATIC_JOBS = [
        (arrow_gltf,                 "models/combat/arrow.glb",                    True,  1.0),
        (nat("CommonTree_1.gltf"),   "models/env/tree_oak_1.glb",                  False, 1.0),
        (nat("CommonTree_3.gltf"),   "models/env/tree_oak_2.glb",                  False, 1.0),
        (nat("Pine_1.gltf"),         "models/env/tree_pine_1.glb",                 False, 1.0),
        (nat("Pine_3.gltf"),         "models/env/tree_pine_2.glb",                 False, 1.0),
        (nat("Bush_Common.gltf"),    "models/env/bush_1.glb",                      False, 1.0),
        (nat("Rock_Medium_1.gltf"),  "models/env/rock_1.glb",                      False, 1.0),
        (nat("Rock_Medium_2.gltf"),  "models/env/rock_2.glb",                      False, 1.0),
        (cap_src,                    "models/settlements/settlement_capital.glb",  False, 1.0),
        (fort_src,                   "models/settlements/settlement_fort.glb",     False, 1.0),
        (town_src,                   "models/settlements/settlement_town.glb",     False, 1.0),
        (vill_src,                   "models/settlements/settlement_village.glb",  False, 1.0),
        (mtn_lg,                     "models/settlements/map_mountain.glb",        False, 1.0),
        (mtn_grp,                    "models/settlements/map_mountain_group.glb",  False, 1.0),
        (pine_grp,                   "models/settlements/map_forest_group.glb",    False, 1.0),
    ]
    for src, dst_rel, center_origin, scale_mult in STATIC_JOBS:
        if not src or not os.path.isfile(src) or DRY_RUN:
            continue
        clear_scene()
        import_gltf(src)
        center_or_ground_static(center_origin=center_origin, scale_mult=scale_mult)
        export_glb(os.path.join(DST_ASSETS, dst_rel), animated=False)
        print(f"  [OK STATIC] {dst_rel}")

    if not DRY_RUN and anim_registry:
        write_anim_clips_lua(anim_registry)

    print("[RTS Blender Converter] Done.\n")


if __name__ == "__main__":
    main()
'@

[System.IO.File]::WriteAllText($PyScript, (($PyContent -replace "`r`n", "`n").TrimStart("`n")), $Utf8NoBom)
Write-Host "  [WRITE] scripts/rts/rts_convert_blender.py" -ForegroundColor Cyan

if (-not (Test-Path $Blender)) {
    throw "Blender CLI not found at: $Blender"
}

Write-Host "`nRunning Blender 5.3.0 CLI to re-export merged .glb units & banners..." -ForegroundColor Yellow
$bArgs = @("--background", "--python", $PyScript, "--", $ArtSrc, $RtsSrc, $GameRoot)
if ($DryRun) { $bArgs += "--dry-run" }
& $Blender @bArgs
if ($LASTEXITCODE -ne 0) {
    throw "Blender conversion failed with exit code $LASTEXITCODE"
}

Write-Host "`nPatch 02 complete! Launch T01 to check weapons, banner poles, and the new FPS jump." -ForegroundColor Green