# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the map and the script for the capture of id's world renderer (Reference/id/assets_world.c, assets_view.c).

The map is written here by hand, with nothing from the game's files: lightmapped and vertex-lit faces, patches that
meet with different subdivisions so that they are stitched, a patch that is never drawn, triangles, a flare, a fog,
three lightmaps, a light grid, visibility over clusters and areas, and a door. The script carries it whole in a
`loose` step with its shaders and images, so the trace holds everything the Swift test needs. `retail_steps` are
the steps for the owner's maps, whose trace is summarised (idcapture.capture_retail_world).
"""
import math
import random
import struct
import zipfile

import collision

# Name, surface flags and contents of each material of the map.
MATERIALS = [('r/wall', 0, 1), ('r/vertex', 0, 1), ('r/sky', 0x4, 1), ('r/fog', 0, 0x40), ('r/curve', 0, 1),
             ('r/nodraw', 0x80, 1), ('r/soup', 0, 1), ('r/flare', 0, 0), ('r/glass', 0, 1), ('r/missing', 0, 1),
             ('r/twosided', 0, 1), ('r/old', 0, 1), ('r/offset', 0, 1)]
WALL, VERTEX, SKY, FOG, CURVE, NODRAW, SOUP, FLARE, GLASS, MISSING, TWOSIDED, OLD, OFFSET = range(len(MATERIALS))
PIXEL = b'\x00\x00\x02\x00\x00\x00\x00\x00\x00\x00\x00\x00\x01\x00\x01\x00\x18\x00\xf5\x8d\x92'
SHADERS = '''r/wall
{
	{
		map $lightmap
		rgbGen identity
	}
	{
		map i/a.tga
		blendFunc filter
		rgbGen identity
	}
}
r/sky
{
	skyparms - 512 -
	surfaceparm sky
	surfaceparm noimpact
}
r/fog
{
	surfaceparm fog
	surfaceparm trans
	fogparms ( 0.5 0.25 0 ) 256
}
r/curve
{
	{
		map i/b.tga
		rgbGen vertex
	}
}
r/glass
{
	{
		map i/a.tga
		blendFunc blend
	}
}
r/twosided
{
	cull none
	{
		map i/b.tga
	}
}
r/new
{
	{
		map i/a.tga
		blendFunc add
	}
}
r/offset
{
	polygonOffset
	{
		map i/b.tga
		blendFunc filter
	}
}
r/sprite
{
	{
		map i/a.tga
		blendFunc add
	}
}
r/model
{
	{
		map i/b.tga
		rgbGen lightingDiffuse
	}
}
r/additive
{
	sort additive
	{
		map i/b.tga
		blendFunc add
	}
}
'''


def vertex(position, st=(0, 0), lightmap=(0, 0), normal=(0, 0, 1), colour=(128, 128, 128, 255)):
    return struct.pack('<10f4B', *position, *st, *lightmap, *normal, *colour)


class RenderMapWriter(collision.MapWriter):
    """collision.py's writer, with every kind of drawn surface and the lumps only the renderer reads."""

    def __init__(self, low, high):
        super().__init__(low, high)
        self.records, self.drawn, self.indexes, self.fogs = [], [], [], []

    def add(self, material, kind, vertices, indexes=(), lightmap=-1, fog=-1, vectors=((0, 0, 0),) * 3, origin=(0, 0, 0),
            size=(0, 0)):
        """A surface: its record, its vertices (position first) and indexes; `self.surfaces` lists its points for the
        tree."""
        first, first_index = len(self.drawn), len(self.indexes)
        self.drawn += [vertex(*entry) for entry in vertices]
        self.indexes += list(indexes)
        self.records.append(struct.pack('<12i12f2i', material, fog, kind, first, len(vertices), first_index,
                                        len(indexes), lightmap, 0, 0, 0, 0, *origin, *[part for vector in vectors
                                                                                      for part in vector], *size))
        self.surfaces.append((material, first, 0, 0, [entry[0] for entry in vertices]))

    def quad(self, material, corners, normal, lightmap=-1, fog=-1, colour=(128, 128, 128, 255)):
        """A flat face of four corners, wound as q3map writes them."""
        vertices = [(corner, (index & 1, index >> 1), (0.25 + 0.5 * (index & 1), 0.25 + 0.5 * (index >> 1)), normal,
                     colour) for index, corner in enumerate(corners)]
        self.add(material, 1, vertices, (0, 1, 2, 2, 1, 3), lightmap, fog, ((0, 0, 0), (0, 0, 0), normal))

    def curved(self, material, width, height, point, group, lightmap=-1):
        """A patch whose control point (column, row) is `point(column, row)`; `group` is the box its level of detail
        is shared over."""
        vertices = [(point(column, row), (column / (width - 1), row / (height - 1)), (0.5, 0.5), (0, 0, 1),
                     (40 * column % 256, 30 * row % 256, 200, 255))
                    for row in range(height) for column in range(width)]
        self.add(material, 2, vertices, lightmap=lightmap, vectors=(group[0], group[1], (0, 0, 0)), size=(width, height))

    def fog(self, low, high, visible_side):
        self.brush(low, high, FOG)
        self.fogs.append(struct.pack('<64s2i', b'r/fog', len(self.brushes) - 1, visible_side))

    def contents(self, visibility=b'', entities=b'', lightmaps=b'', grid=b''):
        numbers = lambda rows: b''.join(struct.pack(f'<{len(row)}i', *row) for row in rows)
        lumps = [entities,
                 b''.join(struct.pack('<64s2I', name.encode(), flags, contents) for name, flags, contents in MATERIALS),
                 b''.join(self.planes), numbers(self.nodes), numbers(self.leafs),
                 numbers([self.leaf_surfaces]), numbers([self.leaf_brushes]), b''.join(self.model_records()),
                 numbers([brush[:3] for brush in self.brushes]), numbers(self.sides), b''.join(self.drawn),
                 numbers([self.indexes]) if self.indexes else b'', b''.join(self.fogs), b''.join(self.records),
                 lightmaps, grid, visibility]
        header, position = b'IBSP' + struct.pack('<i', 46), 8 + 17 * 8
        for lump in lumps:
            header += struct.pack('<2i', position, len(lump))
            position += len(lump)
        return header + b''.join(lumps)


def room():
    """The map: a lit room with a sky, curves, a fog and a door."""
    writer = RenderMapWriter([-528, -528, -80], [528, 528, 272])
    # Floor tiles: three lightmaps, vertex light and one face that's lit fully; the walls; a sky for the ceiling.
    for row in range(4):
        for column in range(4):
            x, y = -512 + 256 * column, -512 + 256 * row
            material = [WALL, WALL, WALL, VERTEX, GLASS, TWOSIDED, MISSING, OFFSET][(row * 4 + column) % 8]
            lightmap = [0, 1, 2, -3, 1, 0, 2, -2][(row * 4 + column) % 8]
            writer.quad(material, [(x, y, 0), (x + 256, y, 0), (x, y + 256, 0), (x + 256, y + 256, 0)], (0, 0, 1),
                        lightmap, colour=(30 * row, 50 * column, 255 - 20 * row, 255))
    for axis, sign in [(0, 1), (0, -1), (1, 1), (1, -1)]:
        at = 512 * sign
        corners = []
        for corner in range(4):
            along, up = (-512 + 1024 * (corner & 1)), 256 * (corner >> 1)
            corners.append((at, along * sign, up) if axis == 0 else (along * -sign, at, up))
        normal = tuple(-sign if index == axis else 0 for index in range(3))
        writer.quad(WALL, corners, normal, (axis + (sign > 0)) % 3)
    writer.quad(SKY, [(-512, -512, 256), (-512, 512, 256), (512, -512, 256), (512, 512, 256)], (0, 0, -1))
    writer.quad(OLD, [(-500, 400, 1), (-400, 400, 1), (-500, 500, 1), (-400, 500, 1)], (0, 0, 1), 0)
    # Two patches that share an edge and a group, the first much more curved: stitching adds its columns to the
    # second. A tall one, one whose material is never drawn, and a lone flat one.
    group = ((-300, -300, 0), (100, 100, 200))
    writer.curved(CURVE, 3, 3, lambda i, j: (-300 + 100 * i, -300 + 100 * j, [0, 60, 0][j] + 150 * (i == 1) * (j == 1)),
                  group, 0)
    writer.curved(CURVE, 5, 3, lambda i, j: (-100 + 50 * i, -300 + 100 * j, 20 * (i % 2) + [0, 60, 0][j]), group, 1)
    writer.curved(CURVE, 3, 7, lambda i, j: (200 + 40 * i, -400 + 60 * j, 80 * (i == 1) + 20 * (j % 2)),
                  ((200, -400, 0), (280, -40, 100)), 2)
    writer.curved(NODRAW, 3, 3, lambda i, j: (300 + 20 * i, 300 + 20 * j, 10 * i * j), ((300, 300, 0), (340, 340, 40)))
    writer.curved(CURVE, 3, 3, lambda i, j: (-400 + 50 * i, 200 + 50 * j, 30), ((-400, 200, 30), (-300, 300, 30)), -3)
    # A pyramid of triangles and a flare.
    apex, base = (100, 300, 120), [(40, 240, 0), (160, 240, 0), (160, 360, 0), (40, 360, 0)]
    soup = [(apex, (0.5, 0), (0, 0), (0, 0, 1), (255, 0, 0, 255))]
    soup += [(corner, (index & 1, 1), (0, 0), (0, 0, 1), (0, 255, 0, 255)) for index, corner in enumerate(base)]
    writer.add(SOUP, 3, soup, [0, 1, 2, 0, 2, 3, 0, 3, 4, 0, 4, 1], lightmap=-3)
    writer.add(FLARE, 4, [((0, 0, 200),)], origin=(0, 0, 200), vectors=((1, 0.5, 0.25), (0, 0, 0), (0, 0, -1)))
    # A fog pool whose surface is its top.
    writer.fog([256, -384, 0], [448, -192, 48], 5)
    writer.quad(FOG, [(256, -384, 48), (448, -384, 48), (256, -192, 48), (448, -192, 48)], (0, 0, 1),
                fog=0)
    # A door.
    writer.start_model()
    writer.brush([-32, -8, 0], [32, 8, 96], WALL)
    writer.quad(WALL, [(-32, -8, 0), (32, -8, 0), (-32, -8, 96), (32, -8, 96)], (0, -1, 0), 0)
    writer.quad(WALL, [(32, 8, 0), (-32, 8, 0), (32, 8, 96), (-32, 8, 96)], (0, 1, 0), 0)
    inside = lambda p: abs(p[0]) < 512 and abs(p[1]) < 512 and -1 < p[2] < 256
    splits = [((1, 0, 0), 512), ((1, 0, 0), -512), ((0, 1, 0), 512), ((0, 1, 0), -512), ((0, 0, 1), 256),
              ((0, 0, 1), 0), ((1, 0, 0), 0), ((0, 1, 0), 0), ((1, 0, 0), 256), ((0, 1, 0), -256)]
    writer.tree(splits, lambda p: (0 if p[0] < 0 else 1) if inside(p) else -1,
                lambda p, index: index if inside(p) else -1)
    clusters = max(leaf[0] for leaf in writer.leafs) + 1
    row_size = (clusters + 63) // 64 * 8
    rows = b''.join(sum(1 << other for other in range(clusters) if (viewer * 5 + other * 3) % 4 < 3 or other == viewer)
                    .to_bytes(row_size, 'little') for viewer in range(clusters))
    entities = b'{\n"classname" "worldspawn"\n"gridsize" "128 128 64"\n"remapshader" "r/old;r/new"\n}\n\0'
    # Three lightmaps of gradients; a grid that has dark points between lit ones.
    # Their texels are printable, so that the script carries them a byte each.
    printable = bytes(byte for byte in range(0x20, 0x7f) if byte != 0x5c)
    lightmaps = b''.join(bytes(printable[((x * (index + 1) + y) if channel == 0 else (y * 2 + index * 40) if channel == 1
                                         else (x + y * 3 + 30 * index)) % len(printable)]
                               for y in range(128) for x in range(128) for channel in range(3)) for index in range(3))
    grid_size = (128, 128, 64)
    counts = [int((size * math.floor(high / size) - size * math.ceil(low / size)) / size) + 1
              for size, low, high in zip(grid_size, writer.low, writer.high)]
    points = counts[0] * counts[1] * counts[2]
    random.seed(10)
    grid = bytes(0 if index % 5 == 0 else random.choice(printable) for _ in range(points) for index in range(8))
    return writer.contents(struct.pack('<2i', clusters, row_size) + rows, entities, lightmaps, grid)


def mesh(level, version=15, ident=b'IDP3'):
    """A model of four frames for `level` (0 the finest): two surfaces of rings of points round an axis that bend and
    grow from frame to frame, the second with a name id cuts and lowers, each naming two materials, and two tags."""
    rng = random.Random(100 + level)
    rings, around = 6 - 2 * level, 8 - 2 * level
    frames, tags, surfaces = [], [], []
    for frame in range(4):
        low, high = [-30 - 4 * frame, -20, -2], [30, 20 + 3 * frame, 64 + 8 * frame]
        origin = [frame * 1.5, -frame, 20 + frame]
        radius = math.sqrt(sum(max(abs(a), abs(b)) ** 2 for a, b in zip(low, high)))
        frames.append(struct.pack('<10f16s', *low, *high, *origin, radius, f'frame{frame}'.encode()))
        for number, name in enumerate([b'tag_a', b'tag_weapon']):
            angle = 0.3 * frame + number
            axis = [math.cos(angle), math.sin(angle), 0.1 * frame, -math.sin(angle), math.cos(angle), 0, 0, 0.2, 1]
            tags.append(struct.pack('<64s12f', name, 4 * frame + number, 2 - frame, 30 + 5 * number, *axis))
    for number, name in enumerate([b'body', b'Head_1']):
        points = [(ring, step) for ring in range(rings) for step in range(around)]
        triangles = []
        for ring in range(rings - 1):
            for step in range(around):
                a, b = ring * around + step, ring * around + (step + 1) % around
                triangles += [(a, b + around, b), (a, a + around, b + around)]
        st = b''.join(struct.pack('<2f', step / around, ring / (rings - 1)) for ring, step in points)
        xyz = b''
        for frame in range(4):
            for ring, step in points:
                angle = 2 * math.pi * step / around + 0.2 * frame
                width = 20 + 3 * frame - 2 * ring + 6 * number
                position = [width * math.cos(angle), width * math.sin(angle), 10 * ring + frame * ring]
                xyz += struct.pack('<3hH', *[round(part * 64) for part in position], rng.randrange(65536))
        shaders = b''.join(struct.pack('<64si', material, 0) for material in [b'r/model', b'r/nomodel'])
        triangle_bytes = b''.join(struct.pack('<3i', *triangle) for triangle in triangles)
        size = 108
        offsets = [size, size + len(triangle_bytes), 0, 0]
        offsets[2] = offsets[1] + len(shaders)
        offsets[3] = offsets[2] + len(st)
        end = offsets[3] + len(xyz)
        surfaces.append(struct.pack('<4s64s10i', b'IDP3', name, 0, 4, 2, len(points), len(triangles), *offsets, end)
                        + triangle_bytes + shaders + st + xyz)
    frame_bytes, tag_bytes, surface_bytes = b''.join(frames), b''.join(tags), b''.join(surfaces)
    start = 108
    return (ident + struct.pack('<i64s7i', version, b'm/ring.md3', 0, 4, 2, len(surfaces), 0, start,
                                start + len(frame_bytes))
            + struct.pack('<2i', start + len(frame_bytes) + len(tag_bytes),
                          start + len(frame_bytes) + len(tag_bytes) + len(surface_bytes))
            + frame_bytes + tag_bytes + surface_bytes)


def escaped(data):
    return collision.escaped(data)


def view_steps(seed, count):
    """Views from all over the room, inside and out, with lights and entities that change between them."""
    rng = random.Random(seed)
    steps = []
    for index in range(count):
        origin = [rng.randrange(-560, 560), rng.randrange(-560, 560), rng.randrange(-100, 300)]
        angles = [rng.randrange(-80, 80), rng.randrange(0, 360), rng.choice([0, 0, 15])]
        mask = rng.choice(['00', '00', '01', '02', '03'])
        steps += ['newframe', 'clearscene']
        if index % 3 == 1:
            steps.append('addentity\t0\t*1\t-\t0\t0\t0\t0\t90\t0\t0\t0')
            steps.append(f'light\t{origin[0]}\t{origin[1]}\t{origin[2] - 40}\t200\t1\t0.5\t0.25\t0')
        if index % 4 == 2:
            steps.append('sprites\t40\tr/sprite\t-400\t-400\t64\t20')
            steps.append('poly\tr/additive\t0\t0\t8\t32')
        steps.append(f'renderview\t{origin[0]}\t{origin[1]}\t{origin[2]}\t{angles[0]}\t{angles[1]}\t{angles[2]}\t90\t73.74'
                     f'\t640\t480\t{1000 * index}\t{mask}')
    return steps


def light_steps(seed, count, low, high):
    """Points of the light grid at random places in a box, on a quarter of a unit."""
    rng = random.Random(seed)
    return ['lightpoint\t' + '\t'.join(str(rng.randrange(int(low[axis] * 4), int(high[axis] * 4)) / 4)
                                       for axis in range(3)) for _ in range(count)]


def tessellate_steps(surfaces):
    """Each curve from near, middle and far, and from the side."""
    return [f'tessellate\t{surface}\t{x}\t{y}\t{z}\t{forward}' for surface in surfaces
            for x, y, z, forward in [(0, 0, 50, '1\t0\t0'), (-1500, -100, 100, '1\t0\t0'),
                                     (-9000, 0, 100, '1\t0\t0'), (-100, -2000, 0, '0\t1\t0')]]


SKIN = b'body,r/model\nhead,"r/glass"\ntag_a,\nwaist,r/nothing\n'


def model_steps(seed, count):
    """Views of mesh models near and far, so that every level is chosen, with frames that blend, wrap or don't exist,
    skins, custom materials, skin numbers and render flags; each view's blended points follow it."""
    rng = random.Random(seed)
    steps = []
    for index in range(count):
        origin = [rng.randrange(-400, 400), rng.randrange(-400, 400), rng.randrange(20, 200)]
        yaw = rng.randrange(0, 360)
        steps += ['newframe', 'clearscene']
        if index == count // 2:
            steps.append('force\tr_lodbias\t1')
        if index == count // 2 + 3:
            steps.append('force\tr_lodbias\t0')
        if index == count // 3:
            steps.append('force\tcg_shadows\t2')
        if index == count // 3 + 4:
            steps.append('force\tcg_shadows\t3')
        if index == count // 3 + 8:
            steps.append('force\tcg_shadows\t1')
        for _ in range(rng.randrange(3, 9)):
            distance = rng.choice([30, 80, 200, 600, 1500, 4000])
            place = [origin[0] + distance * math.cos(math.radians(yaw)) + rng.randrange(-40, 40),
                     origin[1] + distance * math.sin(math.radians(yaw)) + rng.randrange(-40, 40), rng.randrange(0, 120)]
            model = rng.choice(['m/ring.md3', 'm/ring.md3', 'm/single.md3', 'm/old.md3', '-'])
            frame, old = rng.randrange(0, 4), rng.randrange(0, 4)
            flags = rng.choice([0, 0, 0, 1, 2, 8, 64, 256, 512, 512 | 8])
            if flags & 512:
                frame, old = frame + 4 * rng.randrange(1, 3), old + 4
            if rng.random() < 0.1:
                frame = rng.choice([-1, 7])
            skin = rng.choice(['-', '-', 'm/ring.skin', 'r/glass', 'm/none.skin'])
            shader = rng.choice(['-'] * 6 + ['r/sprite'])
            backlerp = rng.choice([0, 0.25, 0.5, 0.875, 1])
            steps.append(f'addmodel\t{model}\t{skin}\t{shader}\t{place[0]:.0f}\t{place[1]:.0f}\t{place[2]}'
                         f'\t{rng.randrange(-30, 30)}\t{rng.randrange(360)}\t0\t{frame}\t{old}\t{backlerp}\t{flags}'
                         f'\t{rng.randrange(0, 5)}')
        if index % 5 == 0:
            steps.append(f'light\t{origin[0]}\t{origin[1]}\t{origin[2]}\t300\t1\t0.5\t0.25\t0')
        steps.append(f'renderview\t{origin[0]}\t{origin[1]}\t{origin[2]}\t{rng.randrange(-20, 20)}\t{yaw}\t0\t90'
                     f'\t73.74\t640\t480\t{1000 * index}\t00')
        steps.append('meshpoints')
    return steps


def mesh_steps():
    """Models and skins registered, found again, broken or missing; tags and bounds."""
    steps = [f'registermodel\t{name}' for name in ['m/ring.md3', 'm/single.md3', 'm/old.md3', 'm/four.md3',
                                                     'm/missing.md3', 'm/ring.md3', '*1', '']]
    steps += [f'registerskin\t{name}' for name in ['m/ring.skin', 'r/glass', 'm/none.skin', 'M/RING.SKIN']]
    steps += [f'lerptag\tm/ring.md3\t{start}\t{end}\t{fraction}\t{tag}'
              for start, end, fraction, tag in [(0, 1, 0.25, 'tag_a'), (2, 3, 0.5, 'tag_weapon'), (0, 9, 0.5, 'tag_a'),
                                                (3, 3, 0, 'tag_weapon'), (1, 2, 0.75, 'tag_none'), (1, 0, 1, 'tag_a')]]
    steps += ['lerptag\tm/single.md3\t0\t1\t0.5\ttag_a', 'lerptag\tm/missing.md3\t0\t1\t0.5\ttag_a']
    steps += [f'modelbounds\t{name}' for name in ['m/ring.md3', 'm/single.md3', '*1', '-']]
    return steps


def script():
    """The text of the capture script."""
    shaders = escaped(SHADERS.encode())
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome',
             f'loose\tdata/baseq3/maps/render.bsp\t={escaped(room())}',
             f'loose\tdata/baseq3/scripts/render.shader\t={shaders}',
             f'loose\tdata/baseq3/i/a.tga\t={escaped(PIXEL)}', f'loose\tdata/baseq3/i/b.tga\t={escaped(PIXEL)}',
             'loose\tdata/baseq3/default.cfg\t=unbindall\\x0a',
             f'loose\tdata/baseq3/m/ring.md3\t={escaped(mesh(0))}', f'loose\tdata/baseq3/m/ring_1.md3\t={escaped(mesh(1))}',
             f'loose\tdata/baseq3/m/ring_2.md3\t={escaped(mesh(2))}', f'loose\tdata/baseq3/m/single.md3\t={escaped(mesh(1))}',
             f'loose\tdata/baseq3/m/old.md3\t={escaped(mesh(0, version=14))}',
             f'loose\tdata/baseq3/m/four.md3\t={escaped(mesh(0, ident=b"IDP4"))}',
             f'loose\tdata/baseq3/m/ring.skin\t={escaped(SKIN)}', 'mount', 'initshaders\t0', 'worldinit',
             'loadworld\tmaps/render.bsp']
    # The surfaces that are curves, in the order room() adds them: 16 tiles, 4 walls, the sky and the remapped face come
    # first.
    steps += tessellate_steps([22, 23, 24, 26])
    steps += view_steps(20, 60)
    steps += mesh_steps()
    steps += model_steps(40, 40)
    # The limits: 33 lights, of which a scene keeps 32, and 1,030 sprites, of which it keeps 1,022.
    steps += ['newframe', 'clearscene', 'lights\t33\t-480\t-480\t40\t64\t300',
              'sprites\t1030\tr/sprite\t-500\t-500\t32\t30',
              'renderview\t0\t0\t128\t20\t45\t0\t90\t73.74\t640\t480\t5000\t00',
              'entitylight\t0\t0\t64\t0\t30\t0', 'entitylight\t-450\t-450\t40\t0\t0\t0']
    steps += light_steps(30, 200, (-600, -600, -100), (600, 600, 300))
    # Lit by vertices, a second load gives every surface vertex lighting and no lightmaps.
    steps += ['force\tr_vertexLight\t1', 'force\tr_subdivisions\t8', 'initshaders\t0', 'worldinit',
              'loadworld\tmaps/render.bsp', 'force\tr_vertexLight\t0', 'force\tr_subdivisions\t4']
    return '\n'.join(steps) + '\n'


RETAIL_MAPS = ['maps/q3dm1.bsp', 'maps/q3dm6.bsp', 'maps/q3dm17.bsp']


def map_facts(archives, name):
    """The world's box and the entity origins of a map in the owner's archives (the last archive wins)."""
    data = None
    for archive in archives:
        with zipfile.ZipFile(archive) as contents:
            if name in {entry.filename.lower() for entry in contents.infolist()}:
                data = contents.read(next(entry for entry in contents.infolist() if entry.filename.lower() == name))
    offset, length = struct.unpack_from('<2i', data, 8 + 8 * 7)
    box = struct.unpack_from('<6f', data, offset)
    offset, length = struct.unpack_from('<2i', data, 8)
    text = data[offset:offset + length].decode('latin-1')
    origins = []
    for line in text.splitlines():
        parts = line.strip().split('"')
        if len(parts) >= 4 and parts[1] == 'origin':
            origins.append([int(float(part)) for part in parts[3].split()])
    return box[:3], box[3:], origins


def retail_steps(archives):
    """For each retail map: its load, 50 views from the places its entities stand, and 1,000 points of light."""
    steps = ['force\tr_noportals\t1', 'initshaders\t0']
    for name in RETAIL_MAPS:
        low, high, origins = map_facts(archives, name)
        steps += ['worldinit', f'loadworld\t{name}']
        for index in range(50):
            x, y, z = origins[index % len(origins)]
            pitch, yaw = (index * 13) % 60 - 30, (index * 47 + 90 * (index // len(origins))) % 360
            steps += ['newframe', 'clearscene', f'renderview\t{x}\t{y}\t{z + 24}\t{pitch}\t{yaw}\t0\t90\t73.74\t640\t480'
                                                f'\t{index * 100}\t00']
        steps += retail_model_steps(len(name), origins)
        steps += light_steps(len(name), 1000, low, high)
        steps += mark_steps(archives, name, len(name) + index_of(name), MARK_COUNTS[index_of(name)])
    return steps


# T11.2's 500 impacts, split between the retail maps.
MARK_COUNTS = [167, 167, 166]


def index_of(name):
    """The position of a map in RETAIL_MAPS."""
    return RETAIL_MAPS.index(name)


def map_surface_points(archives, name):
    """Points on a map's planar faces and curves' control points, each with its normal: what a shot can hit."""
    data = None
    for archive in archives:
        with zipfile.ZipFile(archive) as contents:
            for entry in contents.infolist():
                if entry.filename.lower() == name:
                    data = contents.read(entry)
    offset, length = struct.unpack_from('<2i', data, 8 + 8 * 13)
    faces = [data[offset + start:offset + start + 104] for start in range(0, length, 104)]
    vertex_offset, _ = struct.unpack_from('<2i', data, 8 + 8 * 10)
    found = []
    for face in faces:
        kind, first, count = struct.unpack_from('<3i', face, 8)
        vertices = [struct.unpack_from('<3f4x4x4x4x3f', data, vertex_offset + 44 * (first + index))
                    for index in range(count)]
        if kind == 1 and count >= 3:
            found.append(('face', [vertex[:3] for vertex in vertices], struct.unpack_from('<3f', face, 84)))
        elif kind == 2:
            found += [('curve', [vertex[:3]], vertex[3:]) for vertex in vertices]
    return found


def impact(origin, direction, radius, orientation, limits=(384, 128)):
    """A `markfragments` step for a mark as `CG_ImpactMark` (cg_marks.c) makes one: a square `radius` from its
    centre each way, turned `orientation` degrees about the surface's normal, pressed 20 units into it."""
    length = math.sqrt(sum(a * a for a in direction))
    forward = [a / length for a in direction]
    side = [a for a in perpendicular(forward)]
    angle = math.radians(orientation)
    # RotatePointAroundVector of `side` about `forward`, then the third axis completes the frame.
    along = sum(a * b for a, b in zip(forward, side))
    across = cross(forward, side)
    up = [side[i] * math.cos(angle) + across[i] * math.sin(angle) + forward[i] * along * (1 - math.cos(angle))
          for i in range(3)]
    side = cross(forward, up)
    corners = [[origin[i] - radius * side[i] - radius * up[i] for i in range(3)],
               [origin[i] + radius * side[i] - radius * up[i] for i in range(3)],
               [origin[i] + radius * side[i] + radius * up[i] for i in range(3)],
               [origin[i] - radius * side[i] + radius * up[i] for i in range(3)]]
    numbers = [value for corner in corners for value in corner] + [a * -20 for a in direction]
    return 'markfragments\t4\t' + '\t'.join(f'{value:.9g}' for value in numbers) + f'\t{limits[0]}\t{limits[1]}'


def perpendicular(vector):
    """PerpendicularVector (q_math.c) of a unit vector."""
    position = min(range(3), key=lambda index: abs(vector[index]))
    axis = [1.0 if index == position else 0.0 for index in range(3)]
    scale = sum(a * b for a, b in zip(axis, vector))
    projected = [a - scale * b for a, b in zip(axis, vector)]
    length = math.sqrt(sum(a * a for a in projected))
    return [a / length for a in projected]


def cross(a, b):
    """The cross product of two vectors."""
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


def mark_steps(archives, name, seed, count):
    """Seeded impacts on a map's faces and curves: most as weapons make them, some huge or with small limits so
    the 64-surface, point and fragment limits are reached, and some in the air, which find nothing."""
    rng = random.Random(seed)
    surfaces = map_surface_points(archives, name)
    steps = []
    for index in range(count):
        kind, points, normal = rng.choice(surfaces)
        weights = [rng.random() for _ in points]
        total = sum(weights)
        origin = [sum(weight * point[axis] for weight, point in zip(weights, points)) / total for axis in range(3)]
        # Weapons put the mark one unit off the wall (CG_MissileHitWall's trace end, cg_weapons.c).
        origin = [origin[axis] + normal[axis] * rng.choice([0, 1, 2]) for axis in range(3)]
        radius = rng.choice([4, 8, 16, 24, 32, 64])
        limits = (384, 128)
        if index % 25 == 7:
            radius = rng.choice([200, 400])
        if index % 25 == 13:
            limits = (rng.choice([3, 10, 20]), rng.choice([1, 2, 5]))
        if index % 50 == 21:
            origin = [origin[axis] + normal[axis] * 200 for axis in range(3)]
        steps.append(impact(origin, normal, radius, rng.uniform(0, 360), limits))
    return steps


RETAIL_MODELS = [('models/players/sarge/lower.md3', 'models/players/sarge/lower_default.skin'),
                 ('models/players/sarge/upper.md3', 'models/players/sarge/upper_default.skin'),
                 ('models/players/sarge/head.md3', 'models/players/sarge/head_default.skin'),
                 ('models/players/klesk/upper.md3', 'models/players/klesk/upper_red.skin'),
                 ('models/weapons2/rocketl/rocketl.md3', '-'), ('models/weapons2/railgun/railgun.md3', '-'),
                 ('models/powerups/armor/armor_red.md3', '-'), ('models/powerups/health/large_cross.md3', '-'),
                 ('models/mapobjects/teleporter/teleporter.md3', '-'), ('models/flags/r_flag.md3', '-')]


def retail_model_steps(seed, origins):
    """Retail player, weapon and item models in 20 views of a map, near and far, with their tags and blended
    points."""
    rng = random.Random(seed)
    steps = [f'lerptag\t{RETAIL_MODELS[model][0]}\t{start}\t{start + 1}\t{fraction}\t{tag}'
             for model, start, fraction, tag in [(0, 0, 0.5, 'tag_torso'), (0, 150, 0.25, 'tag_torso'),
                                                 (1, 30, 0.5, 'tag_head'), (1, 100, 0.75, 'tag_weapon'),
                                                 (4, 0, 0, 'tag_flash'), (1, 5, 0.5, 'tag_none')]]
    for index in range(20):
        x, y, z = origins[(index * 7) % len(origins)]
        yaw = (index * 71) % 360
        steps += ['newframe', 'clearscene']
        for _ in range(rng.randrange(2, 7)):
            model, skin = rng.choice(RETAIL_MODELS)
            distance = rng.choice([40, 120, 400, 1200])
            place = (x + distance * math.cos(math.radians(yaw)), y + distance * math.sin(math.radians(yaw)), z)
            frame, old = rng.randrange(0, 40), rng.randrange(0, 40)
            steps.append(f'addmodel\t{model}\t{skin}\t-\t{place[0]:.0f}\t{place[1]:.0f}\t{place[2] + 16}\t0'
                         f'\t{rng.randrange(360)}\t0\t{frame}\t{old}\t{rng.choice([0, 0.5, 0.75])}\t512\t0')
        steps += [f'renderview\t{x}\t{y}\t{z + 24}\t0\t{yaw}\t0\t90\t73.74\t640\t480\t{index * 100}\t00',
                  'meshpoints']
    return steps
