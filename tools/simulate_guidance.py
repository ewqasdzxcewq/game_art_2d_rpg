#!/usr/bin/env python3
"""Simulate weighted guidance paths and report bridge/mesa/rim usage."""
from collections import defaultdict, deque
from pathlib import Path
import tools.stitch_crossings as sc

WORLD = Path("levels/campaign/world.tscn")
CARDINALS = [(1, 0), (-1, 0), (0, 1), (0, -1)]
COST_PREFERRED = 1
COST_BRIDGE = 1
COST_MESA = 1
COST_CONNECTOR = 8
COST_RIM = 40
ORIGIN = (1952, 64)
CELL = 16

# Approximate waypoint world positions from explore notes / scene defaults.
# We'll read transforms from tscn where possible.
WAYPOINT_NAMES = [
    ("Player", None),  # filled from player node
    ("CheckpointDesert", "CheckpointDesert"),
    ("Checkpoint", 'name="Checkpoint"'),
    ("CheckpointObject", "CheckpointObject"),
    ("CheckpointObject4", "CheckpointObject4"),
    ("KingDeviling", "KingDeviling"),
]


def world_to_cell(pos):
    x, y = pos
    return (int((x - ORIGIN[0]) // CELL), int((y - ORIGIN[1]) // CELL))


def read_positions(src: str):
    # Very small parser for Node2D position = Vector2(x, y) near node names.
    import re
    positions = {}
    for name in [
        "Player",
        "CheckpointDesert",
        "Checkpoint",
        "CheckpointObject",
        "CheckpointObject4",
        "KingDeviling",
    ]:
        # Prefer exact node name lines
        pattern = rf'\[node name="{name}"[^\]]*\](.*?)(?=\n\[node name=|\Z)'
        m = re.search(pattern, src, re.S)
        if not m:
            continue
        block = m.group(1)
        pm = re.search(r"position = Vector2\(\s*([-\d.]+),\s*([-\d.]+)\)", block)
        if pm:
            positions[name] = (float(pm.group(1)), float(pm.group(2)))
    return positions


def build_graph(src):
    road_h = '[node name="Road" type="TileMap" parent="World/Desert Floor Tile"]'
    wood_h = '[node name="TileMap" type="TileMap" parent="World/Greenland"]'
    bridge_h = '[node name="Bridge" type="TileMap" parent="World"]'
    mesa_h = '[node name="Desert Mountain" type="TileMap" parent="World/Desert Floor Tile"]'
    water_h = '[node name="Water" type="TileMap" parent="World"]'
    desert_h = '[node name="Desert Floor Tile" type="TileMap" parent="World"]'
    green_h = '[node name="Greenland" type="TileMap" parent="World"]'

    def cells(header):
        _, _, block = sc.extract_node(src, header)
        return sc.cells_from_nums(sc.parse_pool(block)[0])

    road = set(cells(road_h))
    wood = set(cells(wood_h))
    bridge = set(cells(bridge_h))
    mesa = cells(mesa_h)
    water = set(cells(water_h))
    desert = set(cells(desert_h))
    green = set(cells(green_h))
    mesa2 = {c for c, (t, _) in mesa.items() if t == 2}
    mesa_block = {c for c, (t, _) in mesa.items() if t in (0, 1) or (t & 0xFFFF) in (0, 1)}
    # Treat flagged mesa 0 as solid too
    mesa_block = {c for c, (t, _) in mesa.items() if (t & 0xFFFF) in (0, 1)}
    mesa_block -= mesa2

    blocked = set(water) | mesa_block
    blocked -= bridge
    blocked -= mesa2

    preferred = set(road) | set(wood) | set(bridge) | set(mesa2)

    def is_ground(c):
        return c in bridge or c in desert or c in green

    # 1-cell connectors
    walkable = set(preferred)
    connectors = set()
    for x, y in list(preferred):
        for dx, dy in CARDINALS:
            n = (x + dx, y + dy)
            if n in walkable or n in blocked or not is_ground(n):
                continue
            far = (n[0] + dx, n[1] + dy)
            if far in preferred:
                connectors.add(n)
    walkable |= connectors

    rim = set()
    for x, y in list(walkable):
        for dx, dy in CARDINALS:
            n = (x + dx, y + dy)
            if n in walkable or n in blocked or not is_ground(n):
                continue
            rim.add(n)
    walkable |= rim

    return preferred, bridge, mesa2, connectors, rim, walkable


def cell_cost(cell, preferred, bridge, mesa2, connectors):
    if cell in bridge:
        return COST_BRIDGE
    if cell in mesa2:
        return COST_MESA
    if cell in preferred:
        return COST_PREFERRED
    if cell in connectors:
        return COST_CONNECTOR
    return COST_RIM


def dijkstra(start, goal, walkable, cost_fn):
    if start == goal:
        return [start]
    buckets = defaultdict(list)
    buckets[0].append(start)
    best = {start: 0}
    came = {}
    min_g = 0
    max_g = 0
    visited = 0
    while visited < 50000:
        while min_g <= max_g and not buckets[min_g]:
            min_g += 1
        if min_g > max_g:
            return []
        cell = buckets[min_g].pop()
        visited += 1
        if best.get(cell, 10**9) < min_g:
            continue
        if cell == goal:
            path = [goal]
            cur = goal
            while cur != start:
                cur = came[cur]
                path.append(cur)
            path.reverse()
            return path
        x, y = cell
        for dx, dy in CARDINALS:
            n = (x + dx, y + dy)
            if n not in walkable:
                continue
            ng = min_g + cost_fn(n)
            if ng >= best.get(n, 10**9):
                continue
            best[n] = ng
            came[n] = cell
            buckets[ng].append(n)
            if ng > max_g:
                max_g = ng
    return []


def snap(cell, walkable, cost_fn, radius=12):
    if cell in walkable and cost_fn(cell) < COST_RIM:
        return cell
    for r in range(1, radius + 1):
        for x in range(-r, r + 1):
            for y in range(-r, r + 1):
                if max(abs(x), abs(y)) != r:
                    continue
                n = (cell[0] + x, cell[1] + y)
                if n in walkable and cost_fn(n) <= COST_CONNECTOR:
                    return n
    return None


def main():
    src = WORLD.read_text(encoding="utf-8", errors="replace")
    preferred, bridge, mesa2, connectors, rim, walkable = build_graph(src)
    print(
        f"graph preferred={len(preferred)} bridge={len(bridge)} mesa2={len(mesa2)} "
        f"connectors={len(connectors)} rim={len(rim)} walkable={len(walkable)}"
    )
    positions = read_positions(src)
    print("positions", {k: world_to_cell(v) for k, v in positions.items()})

    order = [
        "Player",
        "CheckpointDesert",
        "Checkpoint",
        "CheckpointObject",
        "CheckpointObject4",
        "KingDeviling",
    ]
    # Player may be nested; fallback spawn from explore notes
    if "Player" not in positions:
        positions["Player"] = (70, 593)  # already cell? explore said Player (70,593) as cell
        start_cells = {"Player": (70, 593)}
    else:
        start_cells = {k: world_to_cell(v) for k, v in positions.items()}

    def cost_fn(c):
        return cell_cost(c, preferred, bridge, mesa2, connectors)

    for a, b in zip(order, order[1:]):
        if a not in start_cells or b not in start_cells:
            print(f"skip {a}->{b} missing pos")
            continue
        s = snap(start_cells[a], walkable, cost_fn)
        t = snap(start_cells[b], walkable, cost_fn)
        path = dijkstra(s, t, walkable, cost_fn) if s and t else []
        stats = {"road": 0, "bridge": 0, "mesa": 0, "connector": 0, "rim": 0}
        for c in path:
            if c in bridge:
                stats["bridge"] += 1
            elif c in mesa2:
                stats["mesa"] += 1
            else:
                cst = cost_fn(c)
                if cst <= COST_PREFERRED:
                    stats["road"] += 1
                elif cst <= COST_CONNECTOR:
                    stats["connector"] += 1
                else:
                    stats["rim"] += 1
        print(f"{a} -> {b}: len={len(path)} {stats}")


if __name__ == "__main__":
    main()
