#!/usr/bin/env python3
"""Checks an Avaturn GLB before it's converted: bones, face shapes, size, textures.

Usage: python3 scripts/check-character.py "path/to/character.glb"
Needs nothing but Python. Exits with 1 if an ARKit face shape is missing.
"""

import json
import struct
import sys

ARKIT_SHAPES = """
browDownLeft browDownRight browInnerUp browOuterUpLeft browOuterUpRight cheekPuff
cheekSquintLeft cheekSquintRight eyeBlinkLeft eyeBlinkRight eyeLookDownLeft eyeLookDownRight
eyeLookInLeft eyeLookInRight eyeLookOutLeft eyeLookOutRight eyeLookUpLeft eyeLookUpRight
eyeSquintLeft eyeSquintRight eyeWideLeft eyeWideRight jawForward jawLeft jawOpen jawRight
mouthClose mouthDimpleLeft mouthDimpleRight mouthFrownLeft mouthFrownRight mouthFunnel mouthLeft
mouthLowerDownLeft mouthLowerDownRight mouthPressLeft mouthPressRight mouthPucker mouthRight
mouthRollLower mouthRollUpper mouthShrugLower mouthShrugUpper mouthSmileLeft mouthSmileRight
mouthStretchLeft mouthStretchRight mouthUpperUpLeft mouthUpperUpRight noseSneerLeft
noseSneerRight tongueOut
""".split()

# The bones that movement from a call turns.
BONES = """
Hips Spine Neck Head LeftArm LeftForeArm LeftHand RightArm RightForeArm RightHand
LeftUpLeg LeftLeg LeftFoot RightUpLeg RightLeg RightFoot
""".split()


def read_glb(path):
    with open(path, "rb") as file:
        data = file.read()
    if data[:4] != b"glTF":
        sys.exit(f"{path} isn't a GLB file")
    chunks = {}
    offset = 12
    while offset < len(data):
        length, kind = struct.unpack("<I4s", data[offset : offset + 8])
        chunks[kind] = data[offset + 8 : offset + 8 + length]
        offset += 8 + length
    return json.loads(chunks[b"JSON"]), chunks.get(b"BIN\0", b"")


def image_size(data):
    if data.startswith(b"\x89PNG"):
        return struct.unpack(">II", data[16:24])
    if data.startswith(b"\xff\xd8"):
        at = 2
        while at + 9 < len(data):
            marker, length = data[at + 1], struct.unpack(">H", data[at + 2 : at + 4])[0]
            if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
                height, width = struct.unpack(">HH", data[at + 5 : at + 9])
                return width, height
            at += 2 + length
    return None


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    gltf, binary = read_glb(sys.argv[1])
    nodes, accessors = gltf["nodes"], gltf["accessors"]

    bones = [nodes[joint].get("name") for skin in gltf.get("skins", []) for joint in skin["joints"]]
    missing_bones = [bone for bone in BONES if bone not in bones]
    print(f"Bones: {len(bones)}, missing: {', '.join(missing_bones) or 'none'}")

    triangles, heights, moving = 0, [], set()
    for mesh in gltf["meshes"]:
        names = mesh.get("extras", {}).get("targetNames", [])
        for primitive in mesh["primitives"]:
            position = accessors[primitive["attributes"]["POSITION"]]
            corners = accessors[primitive["indices"]] if "indices" in primitive else position
            triangles += corners["count"] // 3
            heights += [position["min"][1], position["max"][1]]
            for name, target in zip(names, primitive.get("targets", [])):
                change = accessors[target["POSITION"]]
                # A shape can be there and still do nothing.
                if any(abs(value) > 1e-5 for value in change.get("min", []) + change.get("max", [])):
                    moving.add(name)
    print(f"Triangles: {triangles}")
    print(f"Height, before the bones scale it: {max(heights) - min(heights):.2f} m")

    for index, image in enumerate(gltf.get("images", [])):
        view = gltf["bufferViews"][image["bufferView"]]
        start = view.get("byteOffset", 0)
        size = image_size(binary[start : start + view["byteLength"]])
        print(f"Texture {index}: {'%d x %d' % size if size else 'unknown size'}, {view['byteLength'] // 1024} KB")

    missing = [shape for shape in ARKIT_SHAPES if shape not in moving]
    print(f"ARKit face shapes: {len(ARKIT_SHAPES) - len(missing)} of {len(ARKIT_SHAPES)}")
    if missing:
        print("Missing:", ", ".join(missing))
        print("At Avaturn, choose the T2 type before you export: T1 faces can't move.")
    return 1 if missing or missing_bones else 0


if __name__ == "__main__":
    sys.exit(main())
