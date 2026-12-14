# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the small maps and the script for the capture of id's collision code (idcapture.py).

The maps are written here by hand, with nothing from the game's files. The script carries each whole map in a
`loose` step, so the trace holds everything the Swift test needs.
"""
import math
import struct

SOLID, WATER, PLAYER_CLIP = 0x1, 0x20, 0x10000
# Name, surface flags and contents.
MATERIALS = [('test/wall', 0x10, SOLID), ('test/slick', 0x2, SOLID), ('test/water', 0, WATER),
             ('test/clip', 0x80, PLAYER_CLIP), ('test/curve', 0x1000, SOLID), ('test/wave', 0x20, WATER)]
WALL, SLICK, POOL, CLIP, CURVE, WAVE = range(6)


class MapWriter:
    """Collects brushes, patches and models, and writes them as a map file with a tree over them."""

    def __init__(self, low, high):
        self.low, self.high = low, high
        self.planes, self.brushes, self.sides, self.surfaces, self.vertices = [], [], [], [], []
        self.models = []
        self.start_model()

    def start_model(self):
        """Everything added from here on belongs to a new model."""
        self.models.append((len(self.surfaces), len(self.brushes)))

    def plane(self, normal, distance):
        entry = struct.pack('<4f', *normal, distance)
        if entry not in self.planes:
            self.planes.append(entry)
        return self.planes.index(entry)

    def brush(self, low, high, material, slants=()):
        """A box, cut by any number of slanted planes, each a direction (made unit length) and a distance."""
        first = len(self.sides)
        for axis in range(3):
            for sign, corner in ((-1, low), (1, high)):
                normal = [0.0, 0.0, 0.0]
                normal[axis] = sign
                self.sides.append((self.plane(normal, sign * corner[axis]), material))
        for direction, distance in slants:
            length = math.sqrt(sum(part * part for part in direction))
            self.sides.append((self.plane([part / length for part in direction], distance), SLICK))
        self.brushes.append((first, len(self.sides) - first, material, low, high))

    def patch(self, width, height, point, material=CURVE):
        """A curved surface whose control point (column, row) is `point(column, row)`."""
        points = [point(column, row) for row in range(height) for column in range(width)]
        self.surfaces.append((material, len(self.vertices), width, height, points))
        self.vertices += points

    def tree(self, splits, area_of, clusters_of):
        """Divides the world by planes, one after the other, into leafs that list what may touch them."""
        self.nodes, self.leafs, self.leaf_surfaces, self.leaf_brushes = [], [], [], []
        self.area_of, self.clusters_of = area_of, clusters_of
        self.divide(self.low, self.high, splits)

    def divide(self, low, high, splits):
        if not splits:
            return -1 - self.leaf(low, high)
        (normal, distance), rest = splits[0], splits[1:]
        index = len(self.nodes)
        self.nodes.append(None)
        front_low, back_high = list(low), list(high)
        if 1 in normal:
            axis = normal.index(1)
            if not low[axis] < distance < high[axis]:
                self.nodes.pop()
                return self.divide(low, high, rest)
            front_low[axis] = back_high[axis] = distance
        children = self.divide(front_low, high, rest), self.divide(low, back_high, rest)
        self.nodes[index] = (self.plane(normal, distance), *children, *map(int, (*low, *high)))
        return index

    def leaf(self, low, high):
        def touches(other_low, other_high):
            return all(other_low[axis] <= high[axis] + 1 and other_high[axis] >= low[axis] - 1 for axis in range(3))
        last_surface, last_brush = self.models[1] if len(self.models) > 1 else (len(self.surfaces), len(self.brushes))
        surfaces = [index for index, (_, _, _, _, points) in enumerate(self.surfaces[:last_surface])
                    if touches([min(p[a] for p in points) for a in range(3)], [max(p[a] for p in points) for a in range(3)])]
        brushes = [index for index, brush in enumerate(self.brushes[:last_brush]) if touches(brush[3], brush[4])]
        centre = [(low[axis] + high[axis]) / 2 for axis in range(3)]
        self.leafs.append((self.clusters_of(centre, len(self.leafs)), self.area_of(centre), *map(int, (*low, *high)),
                           len(self.leaf_surfaces), len(surfaces), len(self.leaf_brushes), len(brushes)))
        self.leaf_surfaces += surfaces
        self.leaf_brushes += brushes
        return len(self.leafs) - 1

    def model_records(self):
        ends = self.models[1:] + [(len(self.surfaces), len(self.brushes))]
        for index, ((surface, brush), (surface_end, brush_end)) in enumerate(zip(self.models, ends)):
            corners = [corner for entry in self.brushes[brush:brush_end] for corner in entry[3:5]]
            corners += [point for entry in self.surfaces[surface:surface_end] for point in entry[4]]
            low = self.low if index == 0 else [min(corner[axis] for corner in corners) for axis in range(3)]
            high = self.high if index == 0 else [max(corner[axis] for corner in corners) for axis in range(3)]
            yield struct.pack('<6f4i', *low, *high, surface, surface_end - surface, brush, brush_end - brush)

    def contents(self, visibility=b''):
        """The whole file. The records are those of qfiles.h, in the order of its lumps."""
        numbers = lambda rows: b''.join(struct.pack(f'<{len(row)}i', *row) for row in rows)
        surfaces = b''.join(
            struct.pack('<12i12f2i', material, -1, 2, first, width * height, 0, 0, -1, 0, 0, 0, 0, *[0.0] * 12, width, height)
            for material, first, width, height, _ in self.surfaces)
        lumps = [b'{\n"classname" "worldspawn"\n}\n\0',
                 b''.join(struct.pack('<64s2I', name.encode(), surface, contents) for name, surface, contents in MATERIALS),
                 b''.join(self.planes), numbers(self.nodes), numbers(self.leafs),
                 numbers([self.leaf_surfaces]), numbers([self.leaf_brushes]), b''.join(self.model_records()),
                 numbers([brush[:3] for brush in self.brushes]), numbers(self.sides),
                 b''.join(struct.pack('<10f4x', *point, *[0.0] * 7) for point in self.vertices),
                 b'', b'', surfaces, b'', b'', visibility]
        header, position = b'IBSP' + struct.pack('<i', 46), 8 + 17 * 8
        for lump in lumps:
            header += struct.pack('<2i', position, len(lump))
            position += len(lump)
        return header + b''.join(lumps)


def room():
    """A room with a ramp, a pillar, a pool, a clip brush and curves, and three models of its own."""
    writer = MapWriter([-528, -528, -80], [528, 528, 272])
    for axis in range(3):
        for low_side in (True, False):
            low, high = list(writer.low), list(writer.high)
            if low_side:
                high[axis] = [-512, -512, 0][axis]
            else:
                low[axis] = [512, 512, 256][axis]
            writer.brush(low, high, WALL)
    diagonal = math.sqrt(0.5)
    writer.brush([160, 60, 0], [240, 140, 256], WALL,
                 [((x, y, 0), (200 * x + 100 * y) * diagonal + 48) for x in (-1, 1) for y in (-1, 1)])
    writer.brush([-256, -256, 0], [-64, -128, 96], WALL, [((-1, 0, 2), 64 * 2 / math.sqrt(5) + 64 / math.sqrt(5))])
    writer.brush([256, -384, 0], [448, -192, 48], POOL)
    writer.brush([-448, 128, 0], [-320, 256, 128], CLIP)
    # A quarter pipe, a hill, a column whose ends meet, a fan whose last row is one point and a twisted sheet.
    writer.patch(3, 3, lambda i, j: ([-512, -512, -384][i], 300 + 96 * j, [0, 128, 128][i]))
    writer.patch(5, 5, lambda i, j: (-96 + 48 * i, 192 + 48 * j, 90 if (i, j) == (2, 2) else 30 * (i % 4 > 0) * (j % 4 > 0)))
    ring = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1), (1, 0)]
    writer.patch(9, 3, lambda i, j: (0 + 40 * ring[i][0], -320 + 40 * ring[i][1], 128 * j))
    writer.patch(3, 3, lambda i, j: (320 + 64 * (i - 1) * (2 - j), 320 + 32 * j, 16 + 24 * j + (40 * (i == 1) * (2 - j))))
    writer.patch(3, 3, lambda i, j: (-400 + 90 * i, -400 + 70 * j, 40 + 25 * (i - 1) * (j - 1) + 7 * i))
    # A flat one, a wave of water, and three that collapse: to one point, to a line and to almost nothing.
    writer.patch(3, 3, lambda i, j: (64 + 32 * i, -64, 32 + 32 * j))
    writer.patch(3, 5, lambda i, j: (256 + 96 * i, -384 + 48 * j, 56 + 20 * (j % 2)), WAVE)
    writer.patch(3, 3, lambda i, j: (400, 400, 64))
    writer.patch(3, 3, lambda i, j: (400 + 16 * i, 440, 64))
    writer.patch(3, 3, lambda i, j: (420 + 0.04 * i, 460 + 0.04 * j, 64))
    # A crumpled sheet, where a neighbour's plane can cut through the piece it is to bound.
    writer.patch(5, 5, lambda i, j: (-480 + 40 * i, -120 + 40 * j, 150 + ((i * 7 + j * 11) % 5) * 23))
    # A flat arrowhead, whose edges continue through it.
    tips = [(0, 0), (100, 0), (0, 100), (30, 30)]
    blend = lambda i, j, axis: sum(weight * tips[tip][axis] for tip, weight in enumerate(
        [(2 - i) * (2 - j) / 4, i * (2 - j) / 4, (2 - i) * j / 4, i * j / 4]))
    writer.patch(3, 3, lambda i, j: (-300 + blend(i, j, 0), -300 + blend(i, j, 1), 200))
    # A door, a wedge with a curve on it, and a water block.
    writer.start_model()
    writer.brush([-32, -8, 0], [32, 8, 96], WALL)
    writer.start_model()
    writer.brush([300, 100, 100], [364, 164, 164], WALL, [((1, 1, 1), (364 + 164 + 132) / math.sqrt(3))])
    writer.patch(3, 3, lambda i, j: (300 + 32 * i, 100 + 32 * j, 164 + 40 * (i == 1)))
    writer.start_model()
    writer.brush([-100, -100, 10], [-40, -20, 70], POOL)
    inside = lambda p: abs(p[0]) < 512 and abs(p[1]) < 512 and 0 < p[2] < 256
    splits = [((1, 0, 0), 512), ((1, 0, 0), -512), ((0, 1, 0), 512), ((0, 1, 0), -512), ((0, 0, 1), 256), ((0, 0, 1), 0),
              ((1, 0, 0), 0), ((0, 1, 0), 0), ((diagonal, diagonal, 0), 40), ((0, 0, 1), 128)]
    writer.tree(splits, lambda p: 0 if inside(p) else -1, lambda p, index: index if inside(p) else -1)
    clusters = max(leaf[0] for leaf in writer.leafs) + 1
    row_size = (clusters + 63) // 64 * 8
    rows = b''.join(sum(1 << other for other in range(clusters) if (viewer * 7 + other * 3) % 5 < 3 or other == viewer)
                    .to_bytes(row_size, 'little') for viewer in range(clusters))
    return writer.contents(struct.pack('<2i', clusters, row_size) + rows)


def halls():
    """Ten areas in a row, without visibility, so that areas and the missing lump can be told apart."""
    writer = MapWriter([0, 0, 0], [1280, 128, 128])
    writer.brush([0, 0, -16], [1280, 128, 0], WALL)
    writer.tree([((1, 0, 0), 128 * index) for index in range(1, 10)], lambda p: int(p[0] // 128), lambda p, index: index)
    return writer.contents()


def escaped(data):
    return ''.join(chr(byte) if 0x20 <= byte <= 0x7e and byte != 0x5c else f'\\x{byte:02x}' for byte in data)


def query_steps(seed, count):
    """Steps that try everything that moves against everything it can hit, each with a seed of its own."""
    steps = [f'points\t{seed}\t{count}', f'leafs\t{seed + 1}\t{count}\t64', f'leafs\t{seed + 2}\t{count}\t2']
    for mover in ('box', 'capsule'):
        for target in ('world', 'submodel', 'box', 'capsule'):
            seed += 3
            steps.append(f'traces\t{seed}\t{count}\t{mover}\t{target}')
    return steps


def script():
    """The text of the capture script."""
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome',
             f'loose\tdata/baseq3/maps/room.bsp\t={escaped(room())}', f'loose\tdata/baseq3/maps/halls.bsp\t={escaped(halls())}',
             'pak\tdata/baseq3/pak0.pk3\tdefault.cfg\t=', 'mount',
             'loadmap\tmaps/room.bsp', 'models', 'patches', 'visibility', *query_steps(100, 250)]
    for variable in ('cm_noCurves', 'cm_playerCurveClip'):
        value = int(variable == 'cm_noCurves')
        steps += [f'force\t{variable}\t{value}', 'traces\t200\t150\tbox\tworld', f'force\t{variable}\t{1 - value}']
    steps += ['loadmap\tmaps/halls.bsp', 'visibility', 'areas']
    # Opened twice, a portal must be closed twice. The last steps are mistakes.
    for first, second, is_open in [(0, 1, 1), (1, 2, 1), (8, 9, 1), (1, 2, 1), (1, 2, 0), (2, 0, 1), (0, 1, 0), (5, 5, 1),
                                   (-1, 3, 1), (1, 2, 0), (2, 0, 0), (9, 3, 1), (3, 4, 1), (8, 9, 0)]:
        steps += [f'portal\t{first}\t{second}\t{is_open}', 'areas']
    steps += ['force\tcm_noAreas\t1', 'areas', 'force\tcm_noAreas\t0', 'portal\t10\t0\t1', 'portal\t6\t7\t0']
    return '\n'.join(steps) + '\n'


TRACED_MAPS = ['maps/q3dm1.bsp', 'maps/q3dm6.bsp', 'maps/q3dm17.bsp']


def retail_steps(maps):
    """The steps for the player's own maps: each one's checksum, curves and visibility, and 10,000 traces on three."""
    steps = []
    for name in maps:
        steps += [f'loadmap\t{name}', 'models', 'patches', 'visibility', 'points\t1\t1000', 'leafs\t2\t1000\t128']
        if name in TRACED_MAPS:
            steps += [f'traces\t{seed}\t1000\t{mover}\tworld' for mover in ('box', 'capsule') for seed in range(10, 20)]
            if name != 'maps/q3dm1.bsp':  # the one traced map with no doors or platforms
                steps += [f'traces\t{seed}\t1000\t{mover}\tsubmodel'
                          for mover in ('box', 'capsule') for seed in range(20, 22)]
        else:
            steps += [f'traces\t3\t500\t{mover}\tworld' for mover in ('box', 'capsule')]
    return steps
