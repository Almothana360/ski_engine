import math
import os
import sys
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if len(argv) < 1:
    raise SystemExit("Usage: blender --background --python rts_render_portraits.py -- <game_assets_dir>")

ASSETS_DIR = os.path.abspath(argv[0])

PORTRAITS = [
    ("models/units/unit_swordsman.glb", "textures/portraits/raw_swordsman.png", 0.56, 28.0, 10.0, 2.35),
    ("models/units/unit_spearman.glb",  "textures/portraits/raw_spearman.png",  0.56, 26.0, 10.0, 2.40),
    ("models/units/unit_archer.glb",    "textures/portraits/raw_archer.png",    0.56, 30.0, 10.0, 2.35),
    ("models/units/unit_cavalry.glb",   "textures/portraits/raw_cavalry.png",   0.52, 42.0, 12.0, 2.55),
]


def get_bounds(meshes):
    bmin = Vector((1e9, 1e9, 1e9))
    bmax = Vector((-1e9, -1e9, -1e9))
    for obj in meshes:
        for c in obj.bound_box:
            wc = obj.matrix_world @ Vector(c)
            bmin.x, bmin.y, bmin.z = min(bmin.x, wc.x), min(bmin.y, wc.y), min(bmin.z, wc.z)
            bmax.x, bmax.y, bmax.z = max(bmax.x, wc.x), max(bmax.y, wc.y), max(bmax.z, wc.z)
    return bmin, bmax


def render_one(src_rel, dst_rel, focus_h_ratio, yaw_deg, pitch_deg, dist_mult):
    src = os.path.join(ASSETS_DIR, src_rel)
    dst = os.path.join(ASSETS_DIR, dst_rel)
    if not os.path.isfile(src):
        print(f"  [SKIP] Missing model: {src_rel}")
        return

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene

    # Fast Workbench studio renderer with transparent film
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.film_transparent = True
    scene.render.resolution_x = 256
    scene.render.resolution_y = 320
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"

    if hasattr(scene, "display") and hasattr(scene.display, "shading"):
        sh = scene.display.shading
        if hasattr(sh, "light"):
            sh.light = "STUDIO"
        if hasattr(sh, "color_type"):
            sh.color_type = "TEXTURE"
        if hasattr(sh, "show_specular_highlight"):
            sh.show_specular_highlight = True
        if hasattr(sh, "show_cavity"):
            sh.show_cavity = True

    bpy.ops.import_scene.gltf(filepath=src)
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if not meshes:
        return

    bmin, bmax = get_bounds(meshes)
    size = bmax - bmin
    radius = max(size.x, size.y, size.z) * 0.5
    target = Vector((
        0.5 * (bmin.x + bmax.x),
        0.5 * (bmin.y + bmax.y),
        bmin.z + size.z * focus_h_ratio,
    ))

    # Place camera in front of model (-Y in Blender glTF import) rotated by yaw_deg
    yaw = math.radians(yaw_deg)
    pitch = math.radians(pitch_deg)
    dist = max(1.2, radius * dist_mult)
    cam_pos = target + Vector((
        math.sin(yaw) * math.cos(pitch) * dist,
        -math.cos(yaw) * math.cos(pitch) * dist,
        math.sin(pitch) * dist,
    ))

    cam_data = bpy.data.cameras.new("PortraitCam")
    cam_data.lens = 58.0
    cam_obj = bpy.data.objects.new("PortraitCam", cam_data)
    bpy.context.collection.objects.link(cam_obj)
    cam_obj.location = cam_pos
    direction = (target - cam_pos).normalized()
    cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam_obj

    os.makedirs(os.path.dirname(dst), exist_ok=True)
    scene.render.filepath = dst
    bpy.ops.render.render(write_still=True)
    print(f"  [PORTRAIT] Rendered {dst_rel}")


def main():
    print("\n[RTS Portrait Renderer] Rendering 3D unit portraits...")
    for item in PORTRAITS:
        render_one(*item)
    print("[RTS Portrait Renderer] Done.\n")


if __name__ == "__main__":
    main()