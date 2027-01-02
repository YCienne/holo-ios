"""Turns an Avaturn GLB into the USDZ that the app shows.

Check the GLB with check-character.py first. Then run this in Blender 4.5:

  blender --background --factory-startup --python-exit-code 1 \
    --python scripts/convert-character.py -- "path/to/character.glb"

It writes Sources/Holo/Character/character.usdz, which Git ignores. A second
path after the GLB writes it somewhere else.
"""

import os
import pathlib
import shutil
import sys
import tempfile

import bpy
import numpy as np
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdSkel, UsdUtils

OUTPUT = pathlib.Path(__file__).resolve().parent.parent / "Sources/Holo/Character/character.usdz"

# Avaturn adds these to the 52 ARKit shapes. Calls never use them, and each one
# costs memory on the phone.
UNUSED_SHAPES = {"eyesClosed", "eyesLookUp", "eyesLookDown", "mouthSmile", "mouthOpen"}


def coordinates(points):
    values = np.empty(len(points) * 3, dtype=np.float32)
    points.foreach_get("co", values)
    return values.reshape(-1, 3)


def remove_unused_shapes(mesh):
    for key in list(mesh.data.shape_keys.key_blocks) if mesh.data.shape_keys else []:
        if key.name in UNUSED_SHAPES or key.name.startswith("viseme_"):
            mesh.shape_key_remove(key)


def bake_pose(mesh, armature):
    """Moves every point, in every face shape, to where the posed bones put it.

    Avaturn makes the upper body smaller by scaling bones. USD keeps only the
    bones' rest positions, so without this the head and arms come out too big.
    """
    to_armature = np.array(armature.matrix_world.inverted() @ mesh.matrix_world)
    moves = {
        bone.name: np.array(bone.matrix @ bone.bone.matrix_local.inverted()) @ to_armature
        for bone in armature.pose.bones
    }
    points = np.zeros((len(mesh.data.vertices), 4, 4))
    groups = {group.index: group.name for group in mesh.vertex_groups}
    for vertex in mesh.data.vertices:
        weights = [(groups[g.group], g.weight) for g in vertex.groups if groups[g.group] in moves and g.weight > 0]
        total = sum(weight for _, weight in weights)
        if total == 0:
            sys.exit(f"{mesh.name} has a point that no bone moves")
        points[vertex.index] = sum(moves[name] * (weight / total) for name, weight in weights)
    points = np.linalg.inv(to_armature) @ points

    def moved(values):
        return np.einsum("nij,nj->ni", points, np.c_[values, np.ones(len(values))])[:, :3].astype(np.float32).ravel()

    keys = mesh.data.shape_keys.key_blocks if mesh.data.shape_keys else []
    baked = [(key.data, moved(coordinates(key.data))) for key in keys]
    base = moved(coordinates(mesh.data.vertices))
    mesh.data.vertices.foreach_set("co", base)
    for data, values in baked:
        data.foreach_set("co", values)
    mesh.data.update()


def restore_shape_names(stage):
    """Gives each face shape its ARKit name again, on every part of the face.

    Blender numbers the copies, so a blink is called eyeBlinkLeft on one part
    and eyeBlinkLeft2 on the next. No ARKit name ends in a number.
    """
    names = set()
    for prim in stage.Traverse():
        if prim.IsA(UsdGeom.Mesh):
            shapes = UsdSkel.BindingAPI(prim).GetBlendShapesAttr()
            if shapes.Get():
                plain = [name.rstrip("0123456789") for name in shapes.Get()]
                shapes.Set(plain)
                names.update(plain)
    for prim in stage.Traverse():
        if prim.IsA(UsdSkel.Animation):
            animation = UsdSkel.Animation(prim)
            animation.GetBlendShapesAttr().Set(sorted(names))
            animation.GetBlendShapeWeightsAttr().Clear()
            animation.GetBlendShapeWeightsAttr().Set([0.0] * len(names))


def make_solid(stage):
    """Makes materials opaque when their picture can't be see-through anyway.

    A JPEG has no transparency, and drawing see-through skin costs more.
    """
    for prim in stage.Traverse():
        shader = UsdShade.Shader(prim)
        if not shader or shader.GetIdAttr().Get() != "UsdPreviewSurface":
            continue
        opacity = shader.GetInput("opacity")
        if not opacity or not opacity.HasConnectedSource():
            continue
        picture = UsdShade.Shader(opacity.GetConnectedSource()[0].GetPrim()).GetInput("file").Get()
        if pathlib.Path(picture.path).suffix.lower() in (".jpg", ".jpeg"):
            opacity.ClearSources()
            opacity.Set(1.0)
            if shader.GetInput("opacityThreshold"):
                shader.GetInput("opacityThreshold").Set(0.0)


def convert(source, output):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    # This setting leaves the bones' own axes as they are in the file.
    bpy.ops.import_scene.gltf(filepath=str(source), bone_heuristic="BLENDER")

    armatures = [item for item in bpy.data.objects if item.type == "ARMATURE"]
    if len(armatures) != 1:
        sys.exit(f"Expected one skeleton, and found {len(armatures)}")
    armature = armatures[0]
    for item in list(bpy.data.objects):
        # The importer adds a ball, to draw bones with.
        if item.type == "MESH" and not any(modifier.type == "ARMATURE" for modifier in item.modifiers):
            bpy.data.objects.remove(item)
    meshes = [item for item in bpy.data.objects if item.type == "MESH"]

    armature.animation_data_clear()
    bpy.context.view_layer.update()
    for mesh in meshes:
        remove_unused_shapes(mesh)
        bake_pose(mesh, armature)
    bpy.context.view_layer.objects.active = armature
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    with tempfile.TemporaryDirectory() as folder:
        unpacked = pathlib.Path(folder) / "character.usdc"
        export(unpacked)
        stage = Usd.Stage.Open(str(unpacked))
        restore_shape_names(stage)
        make_solid(stage)
        stage.Save()
        packed = pathlib.Path(folder) / "packed.usdz"
        if not UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(unpacked)), str(packed)):
            sys.exit("Couldn't pack the USDZ")
        # Only a good file replaces the one the app uses.
        report(packed)
        output.parent.mkdir(parents=True, exist_ok=True)
        # Copied beside it first, so that a copy that stops halfway harms nothing.
        copy = output.with_name(f"{output.stem}-{os.getpid()}.usdz")
        try:
            shutil.copyfile(packed, copy)
            os.replace(copy, output)
        finally:
            copy.unlink(missing_ok=True)
    print(f"Wrote {output}, {output.stat().st_size / 1e6:.1f} MB")


def export(path):
    bpy.ops.wm.usd_export(
        filepath=str(path),
        export_animation=False,
        export_armatures=True,
        export_shapekeys=True,
        only_deform_bones=False,
        export_materials=True,
        generate_preview_surface=True,
        export_textures_mode="NEW",
        convert_world_material=False,
        triangulate_meshes=True,
        root_prim_path="/character",
        # RealityKit has y up, and the figure looks along z.
        convert_orientation=True,
        export_global_forward_selection="NEGATIVE_Z",
        export_global_up_selection="Y",
    )


# The bones that CharacterModel.swift looks for.
NEEDED_BONES = {"Spine", "Neck", "Head", "LeftEye", "RightEye"} | {
    side + part
    for side in ("Left", "Right")
    for part in ("Arm", "ForeArm", "Hand", "UpLeg", "Leg", "Foot")
}


def report(output):
    """Reads the file back, because an export can lose things without an error."""
    stage = Usd.Stage.Open(str(output))
    shapes, bones, heights, triangles = set(), set(), [], 0
    for prim in stage.Traverse():
        if prim.IsA(UsdGeom.Mesh):
            place = UsdGeom.Xformable(prim).ComputeLocalToWorldTransform(Usd.TimeCode.Default())
            heights += [place.Transform(Gf.Vec3d(point))[1] for point in UsdGeom.Mesh(prim).GetPointsAttr().Get()]
            triangles += sum(count - 2 for count in UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get())
            shapes.update(UsdSkel.BindingAPI(prim).GetBlendShapesAttr().Get() or [])
        elif prim.IsA(UsdSkel.Skeleton):
            bones.update(UsdSkel.Skeleton(prim).GetJointsAttr().Get())
    print(f"{len(bones)} bones, {len(shapes)} face shapes, {triangles} triangles")
    print(f"From {min(heights):.2f} to {max(heights):.2f} m high")
    if len(shapes) != 52:
        sys.exit("There should be 52 face shapes")
    missing = NEEDED_BONES - {bone.split("/")[-1] for bone in bones}
    if missing:
        sys.exit(f"Missing bones: {', '.join(sorted(missing))}")


arguments = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
if not 1 <= len(arguments) <= 2:
    sys.exit(__doc__)
destination = pathlib.Path(arguments[1]).resolve() if len(arguments) == 2 else OUTPUT
convert(pathlib.Path(arguments[0]).resolve(), destination)
