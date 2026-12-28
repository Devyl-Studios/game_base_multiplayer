# Turns a detailed Poly Haven tree (CC0, up to millions of polygons) into a light game model.
#
# The trunk is simplified. Leaves and twigs are split into clumps; each clump is photographed
# from three sides into one texture, and flat cards showing those pictures take its place.
#
#   blender -b --factory-startup --disable-autoexec --python tools/make_trees.py -- \
#       <tree.blend> <object> <out.gltf> <height in metres> [clumps=60] [trunk_tris=1200] [atlas=2048] [solid=1] [tint=r,g,b]
#
# solid=1 only simplifies, for things without leaves such as stumps and logs.
import math
import os
import re
import sys

import bpy
import numpy as np

args = sys.argv[sys.argv.index("--") + 1:]
blend_path, source, out_path, height = args[0], args[1], os.path.abspath(args[2]), float(args[3])
options = dict(a.split("=") for a in args[4:])
CLUMPS = int(options.get("clumps", 60))
TRUNK_TRIS = int(options.get("trunk_tris", 1200))
ATLAS = int(options.get("atlas", 2048))
SOLID = options.get("solid") == "1"
TINT = np.array([float(x) for x in options.get("tint", "1,1,1").split(",")], np.float32)
MAX_LEAF_TRIS = 700000
FOLIAGE = re.compile(r"lea(f|ves)|twig|branch|needle", re.I)
rng = np.random.default_rng(7)


def read(obj):
    mesh = obj.data
    mesh.calc_loop_triangles()
    n = len(mesh.loop_triangles)
    co = np.empty(len(mesh.vertices) * 3, np.float32)
    mesh.vertices.foreach_get("co", co)
    corner = np.empty(n * 3, np.int32)
    mesh.loop_triangles.foreach_get("loops", corner)
    vert = np.empty(n * 3, np.int32)
    mesh.loop_triangles.foreach_get("vertices", vert)
    slot = np.empty(n, np.int32)
    mesh.loop_triangles.foreach_get("material_index", slot)
    if mesh.uv_layers:
        uv = np.empty(len(mesh.loops) * 2, np.float32)
        mesh.uv_layers[0].uv.foreach_get("vector", uv)
        uv = uv.reshape(-1, 2)
    else: # trees made with geometry nodes keep them in a plain attribute
        uv = np.empty(len(mesh.loops) * 3, np.float32)
        mesh.attributes["UVMap"].data.foreach_get("vector", uv)
        uv = uv.reshape(-1, 3)[:, :2]
    uv = uv[corner].reshape(-1, 3, 2)
    for i, material in enumerate(s.material for s in obj.material_slots):
        maps = [n for n in material.node_tree.nodes if n.type == "MAPPING"] if material else []
        if len(maps) == 1:
            uv[slot == i] *= np.array(maps[0].inputs["Scale"].default_value[:2], np.float32)
    return co.reshape(-1, 3), vert.reshape(-1, 3), uv, slot


# For every triangle, which connected piece it belongs to.
def find_pieces(vert, co):
    _, same = np.unique(np.round(co, 4), axis=0, return_inverse=True)
    faces = same.reshape(-1)[vert]
    label = np.arange(faces.max() + 1)
    while True:
        lowest = label[faces].min(1)
        before = label.copy()
        for k in range(3):
            np.minimum.at(label, faces[:, k], lowest)
        label = label[label]
        if (label == before).all():
            break
    return label[faces[:, 0]]


def piece_heights(co, vert):
    piece = find_pieces(vert, co)
    low, high = np.full(piece.max() + 1, np.inf), np.full(piece.max() + 1, -np.inf)
    z = co[vert][..., 2]
    np.minimum.at(low, piece, z.min(1))
    np.maximum.at(high, piece, z.max(1))
    return (high - low)[piece]


def build(name, tris, uvs, materials, slots, normals=None, colors=None):
    n = len(tris)
    mesh = bpy.data.meshes.new(name)
    mesh.vertices.add(n * 3)
    mesh.vertices.foreach_set("co", tris.astype(np.float32).ravel())
    mesh.loops.add(n * 3)
    mesh.loops.foreach_set("vertex_index", np.arange(n * 3, dtype=np.int32))
    mesh.polygons.add(n)
    mesh.polygons.foreach_set("loop_start", np.arange(0, n * 3, 3, dtype=np.int32))
    for material in materials:
        mesh.materials.append(material)
    mesh.polygons.foreach_set("material_index", slots.astype(np.int32))
    mesh.uv_layers.new(name="UVMap").uv.foreach_set("vector", uvs.astype(np.float32).ravel())
    mesh.update(calc_edges=True)
    if colors is not None:
        layer = mesh.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
        layer.data.foreach_set("color", colors.astype(np.float32).ravel())
        mesh.color_attributes.active_color = layer
    if normals is not None:
        mesh.normals_split_custom_set_from_vertices(normals.reshape(-1, 3).tolist())
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def images_of(material):
    found = {}
    images = [n.image for n in material.node_tree.nodes if n.type == "TEX_IMAGE" and n.image]
    images.sort(key=lambda image: image.name.startswith(material.name)) # its own ones win
    for image in images:
        for key in ["diff", "alpha", "nor_gl"]:
            if key in image.name:
                found[key] = image
    return found


# Shows the texture without any lighting; crevices between the leaves are darkened.
def photo_material(original):
    images = images_of(original)
    material = bpy.data.materials.new("photo")
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    nodes.clear()
    color = nodes.new("ShaderNodeTexImage")
    color.image = images["diff"]
    shade = nodes.new("ShaderNodeAmbientOcclusion")
    shade.samples = 4
    shade.inputs["Distance"].default_value = 0.03
    ramp = nodes.new("ShaderNodeMapRange")
    ramp.inputs["To Min"].default_value = 0.45
    links.new(shade.outputs["AO"], ramp.inputs["Value"])
    glow = nodes.new("ShaderNodeEmission")
    links.new(color.outputs["Color"], glow.inputs["Color"])
    links.new(ramp.outputs["Result"], glow.inputs["Strength"])
    result = glow.outputs[0]
    if "alpha" in images:
        mask = nodes.new("ShaderNodeTexImage")
        mask.image = images["alpha"]
        clear = nodes.new("ShaderNodeBsdfTransparent")
        mix = nodes.new("ShaderNodeMixShader")
        links.new(mask.outputs["Color"], mix.inputs[0])
        links.new(clear.outputs[0], mix.inputs[1])
        links.new(result, mix.inputs[2])
        result = mix.outputs[0]
    links.new(result, nodes.new("ShaderNodeOutputMaterial").inputs["Surface"])
    return material


def find_clumps(points):
    sample = points[rng.choice(len(points), min(len(points), 12000), replace=False)]
    centers = sample[:CLUMPS].copy()
    for _ in range(20):
        owner = np.argmin(((sample[:, None] - centers[None]) ** 2).sum(2), 1)
        for i in range(len(centers)):
            if (owner == i).any():
                centers[i] = sample[owner == i].mean(0)
    owner = np.empty(len(points), np.int32)
    for start in range(0, len(points), 50000):
        part = points[start:start + 50000]
        owner[start:start + 50000] = np.argmin(((part[:, None] - centers[None]) ** 2).sum(2), 1)
    return owner


# Spreads leaf colour into the empty parts, so no dark rims show up around the leaves.
def fill_gaps(pixels):
    color, known = pixels[..., :3].copy(), pixels[..., 3] > 0.35
    average = color[known].mean(0)
    for _ in range(12):
        total, count = np.zeros_like(color), np.zeros(known.shape)
        for axis, step in [(0, 1), (0, -1), (1, 1), (1, -1)]:
            near = np.roll(known, step, axis)
            total += np.roll(color, step, axis) * near[..., None]
            count += near
        grow = ~known & (count > 0)
        color[grow] = total[grow] / count[grow][:, None]
        known |= grow
    color[~known] = average
    pixels[..., :3] = color
    return pixels


def make_foliage(tris, uvs, slots, materials):
    owner = find_clumps(tris.mean(1))
    clumps = [i for i in range(CLUMPS) if (owner == i).sum() > 20]
    grid = math.ceil(math.sqrt(len(clumps) * 3))
    pad = 3.0 / ATLAS
    photo_tris, photo_uvs, photo_slots = [], [], []
    card_tris, card_uvs = [], []
    tile = 0
    for i in clumps:
        chosen = owner == i
        points, points_uv, points_slot = tris[chosen], uvs[chosen], slots[chosen]
        yaw = rng.uniform(0, math.pi)
        side = np.array([math.cos(yaw), math.sin(yaw), 0.0])
        front = np.array([-side[1], side[0], 0.0])
        up = np.array([0.0, 0.0, 1.0])
        for right, top in [(side, up), (front, up), (side, front)]:
            away = np.cross(right, top)
            x, y, z = points @ right, points @ top, points @ away
            low = np.array([np.percentile(x, 0.5), np.percentile(y, 0.5)])
            high = np.array([np.percentile(x, 99.5), np.percentile(y, 99.5)])
            size = np.maximum(high - low, 0.001)
            corner = np.array([tile % grid, tile // grid]) / grid
            u = (x - low[0]) / size[0]
            v = (y - low[1]) / size[1]
            inside = ((u >= 0) & (u <= 1) & (v >= 0) & (v <= 1)).all(1)
            inner = 1.0 / grid - 2 * pad
            depth = (z - z.min()) * inner / size.max()
            photo_tris.append(np.stack([corner[0] + pad + u * inner, corner[1] + pad + v * inner, depth], 2)[inside])
            photo_uvs.append(points_uv[inside])
            photo_slots.append(points_slot[inside])

            middle = away * np.median(z)
            quad = [middle + right * a + top * b for a, b in
                [(low[0], low[1]), (high[0], low[1]), (high[0], high[1]), (low[0], high[1])]]
            quad_uv = [corner + pad + np.array(p) * inner for p in [(0, 0), (1, 0), (1, 1), (0, 1)]]
            for face in [(0, 1, 2), (0, 2, 3)]:
                card_tris.append([quad[k] for k in face])
                card_uvs.append([quad_uv[k] for k in face])
            tile += 1

    scene = bpy.context.scene
    for obj in list(scene.collection.all_objects):
        obj.hide_render = True
    photo = build("photo", np.concatenate(photo_tris), np.concatenate(photo_uvs),
        [photo_material(m) for m in materials], np.concatenate(photo_slots))
    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = 1.0
    camera.location = (0.5, 0.5, 5.0)
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 12
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.use_denoising = False
    scene.cycles.transparent_max_bounces = 48
    scene.render.film_transparent = True
    scene.render.use_compositing = False
    scene.render.use_sequencer = False
    scene.render.resolution_x = scene.render.resolution_y = ATLAS
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0
    scene.view_settings.gamma = 1
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filepath = os.path.splitext(out_path)[0] + "_leaves.png"
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(photo)

    image = bpy.data.images.load(scene.render.filepath)
    pixels = np.empty(ATLAS * ATLAS * 4, np.float32)
    image.pixels.foreach_get(pixels)
    pixels = fill_gaps(pixels.reshape(ATLAS, ATLAS, 4))
    pixels[..., :3] = np.clip(pixels[..., :3] * TINT, 0, 1)
    image.pixels.foreach_set(pixels.ravel())
    image.save()
    image.pack()
    os.remove(scene.render.filepath)

    # Light the crown as one round shape instead of as separate cards.
    cards = np.array(card_tris)
    flat = cards.reshape(-1, 3)
    low, high = flat.min(0), flat.max(0)
    center = (low + high) * 0.5
    center[2] = low[2] + (high[2] - low[2]) * 0.35
    out = (flat - center) / np.maximum((high - low) * 0.5, 0.01)
    reach = np.linalg.norm(out, axis=1)
    normals = out / np.maximum(reach, 0.01)[:, None] + np.array([0, 0, 0.45])
    normals /= np.linalg.norm(normals, axis=1)[:, None]
    lightness = np.clip(0.5 + 0.5 * reach, 0.5, 1.0)
    # Red: how deep inside the crown. Green: how far it sways in the wind.
    sway = np.clip((flat[:, 2] - low[2]) / (high[2] - low[2]), 0, 1) * 0.6 + 0.4 * np.clip(reach, 0, 1)
    colors = np.stack([lightness, sway, np.zeros(len(flat)), np.ones(len(flat))], 1)

    material = bpy.data.materials.new("foliage")
    material.use_nodes = True
    material.use_backface_culling = False
    nodes, links = material.node_tree.nodes, material.node_tree.links
    shader = nodes["Principled BSDF"]
    shader.inputs["Roughness"].default_value = 0.9
    texture = nodes.new("ShaderNodeTexImage")
    texture.image = image
    cutout = nodes.new("ShaderNodeMath")
    cutout.operation = "ROUND"
    links.new(texture.outputs["Color"], shader.inputs["Base Color"])
    links.new(texture.outputs["Alpha"], cutout.inputs[0])
    links.new(cutout.outputs[0], shader.inputs["Alpha"])
    return build("foliage", cards, np.array(card_uvs), [material], np.zeros(len(cards)), normals, colors)


def make_wood(tris, uvs, slots, materials):
    simple = []
    for material in materials:
        images = images_of(material)
        for image in images.values():
            if image.size[0] > 512:
                image.scale(512, 512)
        made = bpy.data.materials.new("bark")
        made.use_nodes = True
        nodes, links = made.node_tree.nodes, made.node_tree.links
        nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.95
        color = nodes.new("ShaderNodeTexImage")
        color.image = images["diff"]
        links.new(color.outputs["Color"], nodes["Principled BSDF"].inputs["Base Color"])
        if "nor_gl" in images:
            bump = nodes.new("ShaderNodeTexImage")
            bump.image = images["nor_gl"]
            bump.image.colorspace_settings.name = "Non-Color"
            convert = nodes.new("ShaderNodeNormalMap")
            links.new(bump.outputs["Color"], convert.inputs["Color"])
            links.new(convert.outputs["Normal"], nodes["Principled BSDF"].inputs["Normal"])
        simple.append(made)
    wood = build("wood", tris, uvs, simple, slots)
    bpy.context.view_layer.objects.active = wood
    wood.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0005)
    bpy.ops.object.mode_set(mode="OBJECT")
    if len(wood.data.polygons) > TRUNK_TRIS:
        shrink = wood.modifiers.new("shrink", "DECIMATE")
        shrink.ratio = TRUNK_TRIS / len(wood.data.polygons)
        bpy.ops.object.modifier_apply(modifier="shrink")
    bpy.ops.object.shade_smooth()
    return wood


# Only this one object: opening a whole tree file can take 5 GB of memory.
bpy.ops.wm.read_factory_settings(use_empty=True)
with bpy.data.libraries.load(os.path.abspath(blend_path), link=False) as (_, wanted):
    wanted.objects = [source]
original = bpy.data.objects[source]
co, vert, uv, slot = read(original)
used = [i for i, s in enumerate(original.material_slots) if s.material and (slot == i).any()]
materials = [original.material_slots[i].material for i in used]
slot = np.searchsorted(used, slot)
is_foliage = np.array([bool(FOLIAGE.search(m.name)) and not SOLID for m in materials])
if not SOLID and is_foliage.all(): # some files call the trunk a branch
    is_foliage = np.array(["branch" not in m.name or "dead" in m.name for m in materials])
leafy = is_foliage[slot]
if not SOLID: # small loose branches are too fiddly to simplify, so they go on the cards as well
    wooden = np.flatnonzero(~leafy)
    tall = np.ptp(co[:, 2]) * 0.3
    leafy[wooden[piece_heights(co, vert[wooden]) < tall]] = True

# A few trees have more leaves than fit in memory; dropping some whole ones does not show.
if leafy.sum() > MAX_LEAF_TRIS:
    leaves = np.flatnonzero(leafy)
    piece = find_pieces(vert[leaves], co)
    dropped = leaves[rng.random(piece.max() + 1)[piece] > MAX_LEAF_TRIS / len(leaves)]
    keep = np.ones(len(vert), bool)
    keep[dropped] = False
    vert, uv, slot, leafy = vert[keep], uv[keep], slot[keep], leafy[keep]

# Stand the trunk on the origin and bring the tree to the height it has in the game.
trunk = co[vert[~leafy]].reshape(-1, 3)
base = trunk[trunk[:, 2] < trunk[:, 2].min() + (co[:, 2].max() - co[:, 2].min()) * 0.06]
origin = np.array([*((base[:, :2].min(0) + base[:, :2].max(0)) * 0.5), trunk[:, 2].min()])
scale = height / (co[:, 2].max() - origin[2])
tris = ((co - origin) * scale)[vert]
bpy.data.meshes.remove(original.data) # no longer needed, and large

made = [make_wood(tris[~leafy], uv[~leafy], slot[~leafy], materials)]
if leafy.any():
    made.append(make_foliage(tris[leafy], uv[leafy], slot[leafy], materials))

bpy.ops.object.select_all(action="DESELECT")
for obj in made:
    obj.hide_render = False
    obj.select_set(True)
os.makedirs(os.path.dirname(out_path), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=out_path, export_format="GLTF_SEPARATE", use_selection=True,
    export_image_format="WEBP", export_image_quality=88, export_vertex_color="ACTIVE",
    export_all_vertex_colors=False, export_animations=False)
print("MADE", os.path.basename(out_path), [(o.name, len(o.data.polygons)) for o in made],
    round(os.path.getsize(out_path) / 1e6, 2), "MB")
