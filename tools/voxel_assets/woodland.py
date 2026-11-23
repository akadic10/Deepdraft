"""Woodland food (doc 316): the wild crops that come up near old trees, in Hearthblock. Whole
1:16 cells, as the field crops are drawn (crops.py). The owner picked these looks from
tmp/wild_food_20261121/woodland_looks.png on 2026-11-21: penny buns in a clump, morels in the
same clump, wild garlic as a carpet.

A plant is one tile: cells x and z in [-8, 8), the ground at y 0. Each is one model with no
seasons and no picked state: a picked plant is gone. The mushrooms stand on a small moss
cushion that comes and goes with them. The carpet reaches past its tile on purpose, three cells
at its low edges and four at its high ones (a tuft is five cells wide about its middle); it has
no collision. Colours are `woodland.palette` in voxel_plants.json."""
from common import Voxels,Part,linear,read_json
from plants import block,notched,_occlusion

PROFILE='tools/art_data/voxel_plants.json'
C={role:linear(value) for role,value in read_json(PROFILE)['woodland']['palette'].items()}


def put(vox, color, *points):
    for point in points: vox.cells[point] = color


def moss(vox):
    """The mushrooms' ground: a low moss cushion with two lumps and a twig."""
    notched(vox, (-7, 0, -6), (14, 1, 11), C['moss_dark'], 2)
    notched(vox, (-6, 0, -5), (12, 1, 9), C['moss'], 2)
    block(vox, (-5, 1, -4), (4, 1, 3), C['moss'])
    block(vox, (2, 1, -1), (3, 1, 3), C['moss'])
    put(vox, C['moss_light'], (-4, 1, -3), (-3, 1, -3), (3, 1, 0), (-1, 0, 2), (0, 0, 2), (4, 0, -4), (-5, 0, 1))
    block(vox, (-2, 0, 4), (5, 1, 1), C['twig'])
    put(vox, C['twig'], (3, 0, 3))
    put(vox, C['litter'], (5, 0, 2), (-6, 0, -1), (1, 0, -5))


def cep(vox, x, z, cap):
    """A penny bun: a fat pale stem under a brown dome. (x, z) is the cap's low corner, `cap` its width."""
    if cap == 8:                                        # 8 cells tall
        notched(vox, (x + 2, 0, z + 2), (4, 4, 4), C['stem'], 1)
        notched(vox, (x + 2, 0, z + 2), (4, 2, 4), C['stem_shade'], 1)
        notched(vox, (x, 4, z), (8, 1, 8), C['pore'], 2)
        notched(vox, (x, 5, z), (8, 1, 8), C['cap_dark'], 2)
        notched(vox, (x, 6, z), (8, 1, 8), C['cap'], 2)
        notched(vox, (x + 1, 7, z + 1), (6, 1, 6), C['cap'], 1)
        block(vox, (x + 3, 7, z + 2), (2, 1, 3), C['cap_light'])
    elif cap == 6:                                      # 6 cells tall
        notched(vox, (x + 1, 0, z + 1), (4, 3, 4), C['stem'], 1)
        notched(vox, (x + 1, 0, z + 1), (4, 1, 4), C['stem_shade'], 1)
        notched(vox, (x, 3, z), (6, 1, 6), C['pore'], 1)
        notched(vox, (x, 4, z), (6, 1, 6), C['cap_dark'], 1)
        block(vox, (x + 1, 5, z + 1), (4, 1, 4), C['cap'])
        block(vox, (x + 2, 5, z + 1), (2, 1, 2), C['cap_light'])
    elif cap == 4:                                      # 4 cells tall
        block(vox, (x + 1, 0, z + 1), (2, 2, 2), C['stem'])
        notched(vox, (x, 2, z), (4, 1, 4), C['cap_dark'], 1)
        block(vox, (x + 1, 3, z + 1), (2, 1, 2), C['cap'])
        put(vox, C['cap_light'], (x + 1, 3, z + 1))
    else:                                               # a button, 3 cells tall
        put(vox, C['stem'], (x + 1, 0, z + 1))
        block(vox, (x, 1, z), (3, 1, 3), C['cap_dark'])
        put(vox, C['cap'], (x + 1, 2, z + 1))


def penny_buns(vox):
    """Autumn: a clump of penny buns that fills its tile."""
    moss(vox)
    cep(vox, -8, -8, 8)
    cep(vox, 1, -6, 6)
    cep(vox, -5, 2, 4)
    cep(vox, 3, 3, 3)


def _cone(vox, x, z, wide, y0, layers):
    """Layers of a morel's cap, `wide` cells square with the corners off, pitted on its faces."""
    for layer in range(layers):
        y = y0 + layer
        for dx in range(wide):
            for dz in range(wide):
                corner = dx in (0, wide - 1) and dz in (0, wide - 1)
                if corner and wide > 2: continue
                edge = dx in (0, wide - 1) or dz in (0, wide - 1)
                pit = edge and y % 2 == 0 and (dx + dz) % 2 == 0
                put(vox, C['morel_pit'] if pit else C['morel'], (x + dx, y, z + dz))


def morel(vox, x, z, cap):
    """A morel: a pale stem under a tall pitted cone. (x, z) is the cap's low corner, `cap` its width."""
    if cap == 6:                                        # 12 cells tall
        notched(vox, (x + 1, 0, z + 1), (4, 4, 4), C['stem'], 1)
        notched(vox, (x + 1, 0, z + 1), (4, 1, 4), C['stem_shade'], 1)
        _cone(vox, x, z, 6, 4, 5)
        _cone(vox, x + 1, z + 1, 4, 9, 2)
        _cone(vox, x + 2, z + 2, 2, 11, 1)
        put(vox, C['morel_ridge'], (x + 2, 11, z + 2), (x + 3, 11, z + 3), (x + 2, 8, z), (x + 3, 8, z), (x, 8, z + 2), (x + 5, 8, z + 3))
    elif cap == 4:                                      # 9 cells tall
        block(vox, (x + 1, 0, z + 1), (2, 3, 2), C['stem'])
        block(vox, (x + 1, 0, z + 1), (2, 1, 2), C['stem_shade'])
        _cone(vox, x, z, 4, 3, 4)
        _cone(vox, x + 1, z + 1, 2, 7, 2)
        put(vox, C['morel_ridge'], (x + 1, 8, z + 1), (x + 2, 8, z + 2))
    else:                                               # a young one, 5 cells tall
        block(vox, (x, 0, z), (2, 2, 2), C['stem'])
        _cone(vox, x, z, 2, 2, 3)
        put(vox, C['morel_ridge'], (x, 4, z))


def morels(vox):
    """Spring: morels on the same moss."""
    moss(vox)
    morel(vox, -7, -7, 6)
    morel(vox, 1, -5, 4)
    morel(vox, -4, 1, 4)
    morel(vox, 4, 2, 2)
    morel(vox, -7, 5, 2)


def tuft(vox, x, z, high):
    """A tuft of wild garlic: broad leaves standing off a dark foot, their tips lighter. (x, z) is its middle."""
    notched(vox, (x - 2, 0, z - 2), (5, 1, 5), C['leaf_dark'], 1)
    block(vox, (x - 1, 1, z - 1), (3, high - 1, 3), C['leaf'])
    for dx, dz in ((-2, 0), (2, 0), (0, -2), (0, 2)):   # four blades lean out
        put(vox, C['leaf'], (x + dx, 1, z + dz))
        put(vox, C['leaf_light'], (x + dx, 2, z + dz))
    put(vox, C['leaf_light'], (x, high, z), (x - 1, high, z + 1), (x + 1, high, z - 1))


def flower(vox, x, z, high):
    """A white head of stars on a thin stalk."""
    block(vox, (x, 0, z), (1, high, 1), C['stalk'])
    put(vox, C['flower_shade'], (x - 1, high, z), (x + 1, high, z), (x, high, z - 1), (x, high, z + 1))
    put(vox, C['flower'], (x, high, z), (x, high + 1, z))
    put(vox, C['flower'], (x - 1, high + 1, z), (x + 1, high + 1, z), (x, high + 1, z - 1), (x, high + 1, z + 1))


CARPET = ((-8, -8, 3), (-2, -9, 2), (5, -8, 3), (9, -3, 2), (-9, -2, 2), (-3, -3, 3), (3, -2, 2),
          (-7, 4, 3), (-1, 3, 2), (5, 4, 3), (9, 8, 2), (-4, 9, 2), (2, 9, 3))
STARS = ((-5, -6, 6), (1, -6, 5), (7, -5, 6), (-6, 1, 5), (0, 0, 6), (6, 1, 5), (-3, 6, 6), (3, 6, 5), (8, 5, 5), (-9, 7, 5))


def garlic_carpet(vox):
    """Spring: a carpet of wild garlic a little wider than its tile, white with flower heads."""
    for x, z, high in CARPET: tuft(vox, x, z, high)
    for x, z, high in STARS: flower(vox, x, z, high)


# The model's name on disk -> its builder. data/flora/woodland_plants.json names the paths.
PLANTS={'morels':morels,'penny_buns':penny_buns,'wild_garlic':garlic_carpet}
REACH=4    # cells the carpet stands past its tile's high edges (three past the low ones)


def plant(name):
    vox=Voxels(); PLANTS[name](vox)
    return vox


def assets(only=None):
    """The three plants, at the paths the game's own data names."""
    paths={definition['model'].removeprefix('res://') for key,definition in read_json('data/flora/woodland_plants.json').items() if key.startswith('base:flora:')}
    for name in PLANTS:
        path=f'assets/models/flora/woodland/{name}.glb'
        assert path in paths,path+' is not named by woodland_plants.json'
        if only and only not in path: continue
        vox=plant(name)
        assert min(p[1] for p in vox.cells)==0,path+' grounding'
        assert all(-8-REACH<p[0]<8+REACH and -8-REACH<p[2]<8+REACH for p in vox.cells),path+' reach'
        yield path,{'main':Part(vox,occlusion=_occlusion())},dict(species='woodland',plant=name)
    assert len(paths)==len(PLANTS),'woodland_plants.json names a model with no builder'
