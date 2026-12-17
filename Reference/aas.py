# SPDX-License-Identifier: GPL-2.0-or-later
"""Makes the small AAS files and the script for the capture of id's area awareness system (idcapture.py,
bots_navigation.c), and the steps and summary of the retail one.

The made-up AAS file is a room as big as collision.py's, cut into three areas: one where x is below 0, and two
beyond it split at y = 0, the second of them only for crouching and full of water. It has ground faces under each
area, the faces between them, two reachabilities, one cluster and the two boxes of aasfile.h. Damaged copies try
every way be_aas_file.c refuses a file or reads one oddly. The script carries every file whole in `loose` and
`pak` steps, so the trace holds everything the Swift test needs.
"""
import struct

import collision

AAS_IDENT = b'EAAS'
HEADER_SIZE = 12 + 14 * 8
CHECKSUM = 12345
# The maps the retail queries run on, and how many of each query.
RETAIL_MAPS = ['q3dm1', 'q3dm17', 'q3tourney2']
ENTITY_TEXT = (b'{\n"classname" "worldspawn"\n"message" "made-up room"\n}\n'
               b'// a comment between entities\n'
               b'{\n"classname" "info_player_deathmatch"\n"origin" "-256 128 24"\n"angle" "90"\n}\n'
               b'{\n"classname" "func_door"\n"model" "*1"\n"spawnflags" "4"\n"angle" "-1"\n'
               b'"origin" "12.5 -3e1 .25 7"\n}\n'
               b'{\n"classname" "first"\n"classname" "target_location"\n"message" "' + b'x' * 150 + b'"\n'
               b'"origin" "1 2"\n"spawnflags" "12abc"\n}\n'
               b'{\n"classname" "light"\n"origin" "  -8   +16\t32 "\n"angle" "4.5e-1x"\n}\n\0')


def plane_pairs():
    """The planes, each followed by its opposite: x = 512, x = -512, y = 512, y = -512, z = 256, z = 0, x = 0, y = 0."""
    planes = []
    for axis, distance in [(0, 512), (0, -512), (1, 512), (1, -512), (2, 256), (2, 0), (0, 0), (1, 0)]:
        normal = [0.0, 0.0, 0.0]
        normal[axis] = 1.0
        planes.append(struct.pack('<4fi', *normal, distance, axis))
        planes.append(struct.pack('<4fi', *[-part for part in normal], -distance, axis))
    return planes


class Faces:
    """Collects vertexes, edges and faces, giving an edge a negative index where it runs backwards."""

    def __init__(self):
        self.vertexes, self.edges, self.edge_index, self.faces = [(0, 0, 0)], [(0, 0)], [], [b'\0' * 24]

    def vertex(self, point):
        if point not in self.vertexes:
            self.vertexes.append(point)
        return self.vertexes.index(point)

    def edge(self, first, second):
        if (second, first) in self.edges:
            return -self.edges.index((second, first))
        if (first, second) not in self.edges:
            self.edges.append((first, second))
        return self.edges.index((first, second))

    def face(self, plane, flags, points, front, back):
        corners = [self.vertex(point) for point in points]
        first = len(self.edge_index)
        self.edge_index += [self.edge(corners[index], corners[(index + 1) % len(corners)]) for index in range(len(corners))]
        self.faces.append(struct.pack('<6i', plane, flags, len(corners), first, front, back))
        return len(self.faces) - 1


def lumps():
    """The fourteen lumps of the made-up file, in aasfile.h's order."""
    ground, solid = 4, 1
    faces = Faces()
    # Seen from above, each floor goes round clockwise, so that its inside is where AAS_PointInsideFace says.
    floor_one = faces.face(10, ground | solid, [(-512, -512, 0), (-512, 512, 0), (0, 512, 0), (0, -512, 0)], 1, 0)
    floor_two = faces.face(10, ground | solid, [(0, 0, 0), (0, 512, 0), (512, 512, 0), (512, 0, 0)], 2, 0)
    floor_three = faces.face(10, ground | solid, [(0, -512, 0), (0, 0, 0), (512, 0, 0), (512, -512, 0)], 3, 0)
    wall_two = faces.face(12, 0, [(0, 0, 0), (0, 0, 256), (0, 512, 256), (0, 512, 0)], 2, 1)
    wall_three = faces.face(12, 0, [(0, -512, 0), (0, -512, 256), (0, 0, 256), (0, 0, 0)], 3, 1)
    water = faces.face(14, 16, [(0, 0, 0), (512, 0, 0), (512, 0, 256), (0, 0, 256)], 2, 3)
    face_index = [floor_one, -wall_two, -wall_three, floor_two, wall_two, water, floor_three, wall_three, -water]
    areas = [struct.pack('<3i9f', 0, 0, 0, *[0.0] * 9),
             struct.pack('<3i9f', 1, 3, 0, -512, -512, 0, 0, 512, 256, -256, 0, 128),
             struct.pack('<3i9f', 2, 3, 3, 0, 0, 0, 512, 512, 256, 256, 256, 128),
             struct.pack('<3i9f', 3, 3, 6, 0, -512, 0, 512, 0, 256, 256, -256, 128)]
    # Contents, flags, presence, cluster, number in the cluster, reachabilities and the first of them.
    settings = [struct.pack('<7i', 0, 0, 0, 0, 0, 0, 0), struct.pack('<7i', 0, 1, 6, 1, 0, 1, 0),
                struct.pack('<7i', 0, 1, 6, 1, 1, 1, 1), struct.pack('<7i', 1, 4, 4, 1, 2, 0, 2)]
    reachabilities = [struct.pack('<3i6fiH2x', 2, wall_two, 1, -8, 256, 0, 8, 256, 0, 2, 100),
                      struct.pack('<3i6fiH2x', 1, wall_two, 1, 8, 256, 0, -8, 256, 0, 2, 120)]
    # Each node: a plane and its children, an area as a negative number and 0 for a solid leaf.
    nodes = [(0, 0, 0), (0, 0, 2), (2, 3, 0), (4, 0, 4), (6, 5, 0), (8, 0, 6), (10, 7, 0), (12, 8, -1), (14, -2, -3)]
    boxes = [struct.pack('<2i6f', 2, 0, -15, -15, -24, 15, 15, 32), struct.pack('<2i6f', 4, 0, -15, -15, -24, 15, 15, 8)]
    numbers = lambda values: b''.join(struct.pack('<i', value) for value in values)
    return [b''.join(boxes), b''.join(struct.pack('<3f', *point) for point in faces.vertexes), b''.join(plane_pairs()),
            b''.join(struct.pack('<2i', *edge) for edge in faces.edges), numbers(faces.edge_index),
            b''.join(faces.faces), numbers(face_index), b''.join(areas), b''.join(settings), b''.join(reachabilities),
            b''.join(struct.pack('<3i', *node) for node in nodes), struct.pack('<5i', 0, 0, 0, 0, 0), b'',
            struct.pack('<4i', 0, 0, 0, 0) + struct.pack('<4i', 3, 3, 0, 0)]


def scramble(header):
    """AAS_DData: every byte after the first eight of a version 5 header, changed by its place."""
    return header[:8] + bytes(byte ^ ((index * 119) & 0xff) for index, byte in enumerate(header[8:]))


def aas_file(version=5, checksum=CHECKSUM, ident=AAS_IDENT, order=None, change=None):
    """A whole file: the header, then the lumps in `order` (their own order when none), after `change` if given."""
    parts = lumps()
    if change:
        change(parts)
    order = order or list(range(len(parts)))
    offsets, position = [0] * len(parts), HEADER_SIZE
    for lump in order:
        offsets[lump] = position
        position += len(parts[lump])
    header = ident + struct.pack('<2i', version, checksum)
    header += b''.join(struct.pack('<2i', offsets[lump], len(parts[lump])) for lump in range(len(parts)))
    return (scramble(header) if version == 5 else header) + b''.join(parts[lump] for lump in order)


def with_entities(bsp, text):
    """A map file with another entity lump, its other lumps moved after it."""
    count = 17
    directory = [struct.unpack_from('<2i', bsp, 8 + 8 * lump) for lump in range(count)]
    contents = [bsp[offset:offset + length] for offset, length in directory]
    contents[0] = text
    header, position = bsp[:8], 8 + 8 * count
    for lump in contents:
        header += struct.pack('<2i', position, len(lump))
        position += len(lump)
    return header + b''.join(contents)


def ragged(parts):
    """Vertexes that end in the middle of one."""
    parts[1] = parts[1][:25]


def script():
    """The text of the capture script of the made-up files."""
    escaped = collision.escaped
    good = aas_file()
    config = escaped(b'// made up\n')
    files = {'room': good, 'old': aas_file(version=4), 'future': aas_file(version=3), 'ident': aas_file(ident=b'IBSP'),
             'stale': aas_file(checksum=CHECKSUM + 1), 'short': good[:HEADER_SIZE + 200],
             'order': aas_file(order=list(range(13, -1, -1))), 'ragged': aas_file(change=ragged)}
    steps = ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome',
             f'loose\tdata/baseq3/maps/room.bsp\t={escaped(with_entities(collision.room(), ENTITY_TEXT))}']
    steps += [f'loose\tdata/baseq3/maps/{name}.aas\t={escaped(data)}' for name, data in files.items()]
    steps += [f'pak\tdata/baseq3/pak0.pk3\tdefault.cfg\t={config}\tmaps/packed.aas\t='
              f'{escaped(aas_file(order=list(range(13, -1, -1))))}\tmaps/zipped.aas\t={escaped(good)}', 'mount',
              'botvar\tmax_aaslinks\t40', 'aaspoints\t1\t4', 'aassetup', 'aasentity\t1', 'loadmap\tmaps/room.bsp',
              'aaspoints\t2\t4', 'aasentities\t3\t2\t4']
    for name in ['missing', 'future', 'ident', 'stale', 'short', 'ragged', 'order', 'packed', 'old', 'zipped']:
        steps += [f'aasload\t{name}\t{CHECKSUM}', 'aaslumps']
    steps += [f'aasload\troom\t{CHECKSUM}', 'aaslumps', *[f'aasdump\t{lump}' for lump in range(14)], 'aasepairs',
              'aasframe\t0.05', *query_steps(10, 200), 'aasentities\t20\t300\t24', 'aasentity\t5', 'aasentity\t1023',
              'aasframe\t0.1', 'aasentities\t21\t40\t24', 'aasentity\t5', 'aasframe\t0.15', 'aasentity\t5',
              'aasentities\t22\t1\t1', f'aasload\troom\t{CHECKSUM}', 'aasentities\t23\t30\t8', 'aasshutdown',
              'aaspoints\t24\t2', 'aasentities\t25\t1\t1']
    return '\n'.join(steps) + '\n'


def query_steps(seed, count):
    """Every query of the loaded file, each with a seed of its own."""
    return [f'aaspoints\t{seed}\t{count}', f'aastraces\t{seed + 1}\t{count}\t2\t-1',
            f'aastraces\t{seed + 2}\t{count}\t4\t-1', f'aastraces\t{seed + 3}\t{count // 4}\t2\t0',
            f'aasareas\t{seed + 4}\t{count}\t64', f'aasareas\t{seed + 5}\t{count // 4}\t2',
            f'aasboxes\t{seed + 6}\t{count}', f'aasinfo\t{seed + 7}\t{count // 4}', f'aasfaces\t{seed + 8}\t{count}']


def retail_steps():
    """The steps for the retail maps: each loaded, its lumps summed up, its entities read and 5,000 of each query.

    Each map has a system of its own, set up after the map loads and shut down after its last step, because id keeps
    entities from one map to the next: a test can then compare one map alone.
    """
    steps = ['botvar\tmax_aaslinks\t6144']
    for index, name in enumerate(RETAIL_MAPS):
        steps += [f'loadmap\tmaps/{name}.bsp', 'aassetup', f'aasload\t{name}', 'aaslumps', 'aasepairs',
                  f'aasframe\t{index + 1}', *query_steps(100 * (index + 1), 5000),
                  f'aasentities\t{100 * index + 50}\t2000\t64', 'aasentity\t7', f'aasframe\t{index + 1.5}',
                  f'aasentities\t{100 * index + 51}\t200\t64', 'aasshutdown']
    return steps
