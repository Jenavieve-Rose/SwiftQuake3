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


def script():
    """The text of the capture script."""
    shaders = escaped(SHADERS.encode())
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome',
             f'loose\tdata/baseq3/maps/render.bsp\t={escaped(room())}',
             f'loose\tdata/baseq3/scripts/render.shader\t={shaders}',
             f'loose\tdata/baseq3/i/a.tga\t={escaped(PIXEL)}', f'loose\tdata/baseq3/i/b.tga\t={escaped(PIXEL)}',
             'loose\tdata/baseq3/default.cfg\t=unbindall\\x0a', 'mount', 'initshaders\t0', 'worldinit',
             'loadworld\tmaps/render.bsp']
    # The surfaces that are curves, in the order room() adds them: 16 tiles, 4 walls, the sky and the remapped face come
    # first.
    steps += tessellate_steps([22, 23, 24, 26])
    steps += view_steps(20, 60)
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
        steps += light_steps(len(name), 1000, low, high)
    return steps
