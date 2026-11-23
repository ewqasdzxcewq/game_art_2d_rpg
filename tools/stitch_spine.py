#!/usr/bin/env python3
"""
Connect the pilgrimage spine through bridges and mesa cuts:
  Player → Desert → Checkpoint → Object → Object4 → King
Uses existing Bridge tiles and Desert Mountain tile-2 cut-throughs.
"""
import shutil
from collections import deque
from pathlib import Path
import stitch_crossings as sc

ROOT = Path(__file__).resolve().parents[1]
WORLD = ROOT / "levels/campaign/world.tscn"
CARDINALS = [(1, 0), (-1, 0), (0, 1), (0, -1)]
ROAD_TILE = 0
ROAD_COORD = 1
MESA_CUT = 2
ORIGIN = (1952, 64)
CELL = 16

WAYPOINTS = {
    "Player": (70, 593),
    "CheckpointDesert": (605, 1453),
    "Checkpoint": (2279, 2428),
    "CheckpointObject": (3190, 1229),
    "CheckpointObject4": (4964, 1140),
    "KingDeviling": (5518, 452),
}


def world_to_cell(pos):
    return (int((pos[0] - ORIGIN[0]) // CELL), int((pos[1] - ORIGIN[1]) // CELL))


def bfs_path(start, goal, blocked, max_depth=4000):
    if start == goal:
        return [start]
    q = deque([start])
    came = {start: start}
    depth = {start: 0}
    while q:
        cur = q.popleft()
        if cur == goal:
            path = []
            c = cur
            while True:
                path.append(c)
                if came[c] == c:
                    break
                c = came[c]
            path.reverse()
            return path
        if depth[cur] >= max_depth:
            continue
        for dx, dy in CARDINALS:
            n = (cur[0] + dx, cur[1] + dy)
            if n in came or n in blocked:
                continue
            came[n] = cur
            depth[n] = depth[cur] + 1
            q.append(n)
    return None


def nearest_in(origin, cells, limit=80):
    best = None
    best_d = None
    ox, oy = origin
    for x, y in cells:
        d = abs(x - ox) + abs(y - oy)
        if d == 0:
            continue
        if best_d is None or d < best_d:
            best_d = d
            best = (x, y)
            if best_d == 1:
                break
    return best, best_d


def main():
    bak = WORLD.with_suffix(".tscn.bak_spine")
    if not bak.exists():
        shutil.copy2(WORLD, bak)

    src = WORLD.read_text(encoding="utf-8", errors="replace")
    road_h = '[node name="Road" type="TileMap" parent="World/Desert Floor Tile"]'
    wood_h = '[node name="TileMap" type="TileMap" parent="World/Greenland"]'
    bridge_h = '[node name="Bridge" type="TileMap" parent="World"]'
    mesa_h = '[node name="Desert Mountain" type="TileMap" parent="World/Desert Floor Tile"]'
    water_h = '[node name="Water" type="TileMap" parent="World"]'
    desert_h = '[node name="Desert Floor Tile" type="TileMap" parent="World"]'
    green_h = '[node name="Greenland" type="TileMap" parent="World"]'

    def load(header):
        _, _, block = sc.extract_node(src, header)
        return sc.cells_from_nums(sc.parse_pool(block)[0])

    road = load(road_h)
    woodland = load(wood_h)
    bridge = set(load(bridge_h))
    mesa = load(mesa_h)
    water = set(load(water_h))
    desert = set(load(desert_h))
    green = set(load(green_h))

    preferred = set(road) | set(woodland) | set(bridge)
    mesa2 = {c for c, (t, _) in mesa.items() if t == 2}
    mesa_solid = {c for c, (t, _) in mesa.items() if (t & 0xFFFF) in (0, 1)} - mesa2

    added_road = 0
    added_wood = 0
    added_mesa = 0

    def paint_preferred(cell):
        nonlocal added_road, added_wood
        if cell in road or cell in woodland:
            preferred.add(cell)
            return
        if cell in water and cell not in bridge:
            return
        if cell in desert or cell in bridge or cell in mesa2:
            road[cell] = (ROAD_TILE, ROAD_COORD)
            preferred.add(cell)
            added_road += 1
        elif cell in green:
            woodland[cell] = (0, 0)
            preferred.add(cell)
            added_wood += 1

    def punch_mesa(cell):
        nonlocal added_mesa
        if cell in mesa_solid or (cell in mesa and (mesa[cell][0] & 0xFFFF) in (0, 1)):
            mesa[cell] = (MESA_CUT, 0)
            mesa_solid.discard(cell)
            mesa2.add(cell)
            added_mesa += 1
        elif cell not in mesa and cell in desert:
            # Open a visible cut marker on desert under mesa voids.
            mesa[cell] = (MESA_CUT, 0)
            mesa2.add(cell)
            added_mesa += 1

    # Soft blocked: water (except bridges). Mesa solid is walkable only after punch.
    soft_blocked = set(water) - bridge

    cells = {name: world_to_cell(pos) for name, pos in WAYPOINTS.items()}
    order = [
        "Player",
        "CheckpointDesert",
        "Checkpoint",
        "CheckpointObject",
        "CheckpointObject4",
        "KingDeviling",
    ]

    # Snap each waypoint onto nearest preferred (or ground) seed.
    seeds = {}
    for name, cell in cells.items():
        hit, dist = nearest_in(cell, preferred, 120)
        if hit is None:
            # any ground
            ground = desert | green | bridge
            hit, dist = nearest_in(cell, ground, 120)
        seeds[name] = hit if hit is not None else cell
        print(f"seed {name} cell={cell} seed={seeds[name]} dist={dist}")

    for a, b in zip(order, order[1:]):
        start = seeds[a]
        goal = seeds[b]
        # Allow path through mesa solid; we punch those cells afterward.
        blocked = set(soft_blocked)
        path = bfs_path(start, goal, blocked, max_depth=8000)
        if not path:
            print(f"FAIL {a}->{b}")
            continue
        punched = 0
        for cell in path:
            if cell in mesa_solid or (cell in mesa and (mesa[cell][0] & 0xFFFF) in (0, 1) and cell not in mesa2):
                punch_mesa(cell)
                punched += 1
            paint_preferred(cell)
        print(f"link {a}->{b} len={len(path)} mesa_punched={punched}")

    # Keep every bridge cell preferred.
    for cell in bridge:
        paint_preferred(cell)

    src = sc.replace_tile_data(src, road_h, road)
    src = sc.replace_tile_data(src, wood_h, woodland)
    src = sc.replace_tile_data(src, mesa_h, mesa)
    WORLD.write_bytes(src.encode("utf-8"))
    print(
        f"SPINE road+={added_road} wood+={added_wood} mesa_cut+={added_mesa} "
        f"road={len(road)} wood={len(woodland)} mesa2={len(mesa2)}"
    )


if __name__ == "__main__":
    main()
