#!/usr/bin/env python3
"""Generates the low-poly farm models (field_crop.glb, field_fallow.glb).

Usage: python3 tools/make_field_models.py src/assets/low_poly/buildings
Soil and ridges are cut into short pieces so farm.gd can bend them over bumpy ground.
"""
import json
import math
import random
import struct
import sys

WIDTH, DEPTH = 3.2, 3.6
ROWS, PIECES = 7, 9
COLORS = {"soil": (0.20, 0.11, 0.06), "ridge": (0.29, 0.17, 0.09), "stalk": (0.62, 0.50, 0.13), "ear": (0.86, 0.66, 0.20)}


def face(mesh, *points):
    """Flat-shaded polygon, counter-clockwise from outside."""
    a, b, c = points[:3]
    u = [b[i] - a[i] for i in range(3)]
    v = [c[i] - a[i] for i in range(3)]
    n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
    length = math.sqrt(sum(x * x for x in n)) or 1.0
    n = tuple(x / length for x in n)
    for i in range(1, len(points) - 1):
        for p in (points[0], points[i], points[i + 1]):
            mesh.append((p, n))


def spike(mesh, x, z, bottom, top, radius, lean, turn):
    """Thin four-sided shape, widest a third of the way up."""
    middle = bottom + (top - bottom) * 0.35
    ring = [(x + math.cos(turn + k * math.pi / 2) * radius, middle, z + math.sin(turn + k * math.pi / 2) * radius) for k in range(4)]
    foot, tip = (x, bottom, z), (x + lean[0], top, z + lean[1])
    for k in range(4):
        a, b = ring[k], ring[(k + 1) % 4]
        face(mesh, a, tip, b)
        face(mesh, a, b, foot)


def build(with_crop):
    rng = random.Random(7)
    meshes = {"soil": [], "ridge": [], "stalk": [], "ear": []}
    edge, height = 0.12, 0.05
    xs = [-WIDTH / 2 + WIDTH * i / (ROWS * 2) for i in range(ROWS * 2 + 1)]
    zs = [-DEPTH / 2 + DEPTH * i / PIECES for i in range(PIECES + 1)]
    for x0, x1 in zip(xs, xs[1:]):
        for z0, z1 in zip(zs, zs[1:]):
            face(meshes["soil"], (x0, height, z0), (x0, height, z1), (x1, height, z1), (x1, height, z0))
    for z0, z1 in zip(zs, zs[1:]):
        x = WIDTH / 2
        face(meshes["soil"], (x, height, z1), (x + edge, -0.1, z1), (x + edge, -0.1, z0), (x, height, z0))
        face(meshes["soil"], (-x, height, z0), (-x - edge, -0.1, z0), (-x - edge, -0.1, z1), (-x, height, z1))
    for x0, x1 in zip(xs, xs[1:]):
        z = DEPTH / 2
        face(meshes["soil"], (x0, height, z), (x0, -0.1, z + edge), (x1, -0.1, z + edge), (x1, height, z))
        face(meshes["soil"], (x1, height, -z), (x1, -0.1, -z - edge), (x0, -0.1, -z - edge), (x0, height, -z))
    step = WIDTH / ROWS
    for row in range(ROWS):
        x = -WIDTH / 2 + step * (row + 0.5)
        half, top = step * 0.32, height + 0.09
        inner = [max(-DEPTH / 2 + 0.08, min(DEPTH / 2 - 0.08, z)) for z in zs]
        for z0, z1 in zip(inner, inner[1:]):
            face(meshes["ridge"], (x - half, height, z1), (x, top, z1), (x, top, z0), (x - half, height, z0))
            face(meshes["ridge"], (x, top, z1), (x + half, height, z1), (x + half, height, z0), (x, top, z0))
        face(meshes["ridge"], (x - half, height, inner[-1]), (x + half, height, inner[-1]), (x, top, inner[-1]))
        face(meshes["ridge"], (x + half, height, inner[0]), (x - half, height, inner[0]), (x, top, inner[0]))
        if not with_crop:
            continue
        count = 15
        for i in range(count):
            z = -DEPTH / 2 + 0.16 + (DEPTH - 0.32) * i / (count - 1)
            for _ in range(2):
                px, pz = x + rng.uniform(-0.09, 0.09), z + rng.uniform(-0.09, 0.09)
                lean = (rng.uniform(-0.05, 0.05), rng.uniform(-0.05, 0.05))
                tall = rng.uniform(0.40, 0.56)
                spike(meshes["stalk"], px, pz, height, height + tall, 0.035, lean, rng.uniform(0, 1.5))
                spike(meshes["ear"], px + lean[0] * 0.8, pz + lean[1] * 0.8, height + tall * 0.72, height + tall * 1.18, 0.055, lean, rng.uniform(0, 1.5))
    return {name: mesh for name, mesh in meshes.items() if mesh}


def write(path, meshes):
    blob, views, accessors, primitives, materials = b"", [], [], [], []
    for name, vertices in meshes.items():
        attributes = {}
        for key, index in (("POSITION", 0), ("NORMAL", 1)):
            data = b"".join(struct.pack("<3f", *v[index]) for v in vertices)
            views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data), "target": 34962})
            accessor = {"bufferView": len(views) - 1, "componentType": 5126, "count": len(vertices), "type": "VEC3"}
            if index == 0:
                accessor["min"] = [min(v[0][i] for v in vertices) for i in range(3)]
                accessor["max"] = [max(v[0][i] for v in vertices) for i in range(3)]
            accessors.append(accessor)
            attributes[key] = len(accessors) - 1
            blob += data
        materials.append({"name": name, "pbrMetallicRoughness": {"baseColorFactor": [*COLORS[name], 1.0], "metallicFactor": 0.0, "roughnessFactor": 0.95}})
        primitives.append({"attributes": attributes, "material": len(materials) - 1})
    document = {
        "asset": {"version": "2.0", "generator": "make_field_models.py"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": "Field", "mesh": 0}],
        "meshes": [{"primitives": primitives}], "materials": materials,
        "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": len(blob)}],
    }
    text = json.dumps(document, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(path, "wb") as file:
        file.write(struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(text) + 8 + len(blob)))
        file.write(struct.pack("<I4s", len(text), b"JSON") + text)
        file.write(struct.pack("<I4s", len(blob), b"BIN\0") + blob)
    print(path, sum(len(m) for m in meshes.values()) // 3, "triangles")


if __name__ == "__main__":
    folder = sys.argv[1]
    write(folder + "/field_crop.glb", build(True))
    write(folder + "/field_fallow.glb", build(False))
