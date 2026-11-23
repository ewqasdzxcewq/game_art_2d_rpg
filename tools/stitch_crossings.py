#!/usr/bin/env python3
"""
Rewrite Road / woodland path / Desert Mountain tile_data in world.tscn so
bridges and mesa cut-throughs sit on the preferred pilgrimage spine.
"""
import re
import shutil
from collections import deque
from pathlib import Path

WORLD = Path("levels/campaign/world.tscn")
CARDINALS = [(1, 0), (-1, 0), (0, 1), (0, -1)]
ROAD_TILE = 0
ROAD_COORD = 1  # Vector2(1, 0) packed as autotile coord in Godot = y<<16|x = 1
# Actually Godot stores atlas coords as: int(x) | int(y) << 16 for format 1
# Vector2(1, 0) => 1
MESA_CUT = 2


def encode_cell(x: int, y: int) -> int:
    return (y & 0xFFFF) << 16 | (x & 0xFFFF)


def decode_cell(key: int):
    if key < 0:
        key += 1 << 32
    x = key & 0xFFFF
    y = (key >> 16) & 0xFFFF
    if x >= 0x8000:
        x -= 0x10000
    if y >= 0x8000:
        y -= 0x10000
    return x, y


def parse_pool(text: str):
    m = re.search(r"PoolIntArray\((.*)\)", text, re.S)
    if not m:
        return [], None
    body = m.group(1)
    nums = [int(x.strip()) for x in body.split(",") if x.strip()]
    return nums, m


def cells_from_nums(nums):
    cells = {}
    for i in range(0, len(nums) - 2, 3):
        cells[decode_cell(nums[i])] = (nums[i + 1], nums[i + 2])
    return cells


def nums_from_cells(cells):
    # Stable-ish order: y then x
    out = []
    for (x, y) in sorted(cells.keys(), key=lambda c: (c[1], c[0])):
        tid, coord = cells[(x, y)]
        key = encode_cell(x, y)
        # Keep signed representation if needed — Godot accepts unsigned wrap in text? Use signed.
        if key >= 0x80000000:
            key -= 1 << 32
        out.extend([key, tid, coord])
    return out


def extract_node(src: str, header: str):
    idx = src.find(header)
    if idx < 0:
        raise SystemExit(f"missing {header}")
    rest = src[idx:]
    nxt = re.search(r"\n\[node name=", rest[1:])
    end = len(rest) if not nxt else nxt.start() + 1
    return idx, idx + end, rest[:end]


def components(cell_set):
    remaining = set(cell_set)
    comps = []
    while remaining:
        start = remaining.pop()
        q = deque([start])
        comp = {start}
        while q:
            x, y = q.popleft()
            for dx, dy in CARDINALS:
                n = (x + dx, y + dy)
                if n in remaining:
                    remaining.remove(n)
                    comp.add(n)
                    q.append(n)
        comps.append(comp)
    return comps


def bresenham(a, b):
    x0, y0 = a
    x1, y1 = b
    cells = []
    dx = abs(x1 - x0)
    dy = -abs(y1 - y0)
    sx = 1 if x0 < x1 else -1
    sy = 1 if y0 < y1 else -1
    err = dx + dy
    while True:
        cells.append((x0, y0))
        if x0 == x1 and y0 == y1:
            break
        e2 = 2 * err
        if e2 >= dy:
            err += dy
            x0 += sx
        if e2 <= dx:
            err += dx
            y0 += sy
    return cells


def nearest(src, dst_set):
    best = None
    best_d = None
    for s in src:
        for d in dst_set:
            dist = abs(s[0] - d[0]) + abs(s[1] - d[1])
            if dist == 0:
                continue
            if best_d is None or dist < best_d:
                best_d = dist
                best = (s, d, best_d)
    return best


def bfs_nearest(seeds, goals, blocked, max_depth=250):
    goals = set(goals)
    q = deque()
    came = {}
    depth = {}
    for s in seeds:
        q.append(s)
        came[s] = s
        depth[s] = 0
    while q:
        cur = q.popleft()
        if cur in goals and depth[cur] > 0:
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


def replace_tile_data(src: str, header: str, cells: dict) -> str:
    start, end, block = extract_node(src, header)
    nums, m = parse_pool(block)
    if m is None:
        raise SystemExit(f"no PoolIntArray in {header}")
    new_nums = nums_from_cells(cells)
    new_body = ", ".join(str(n) for n in new_nums)
    new_block = block[: m.start(1)] + new_body + block[m.end(1) :]
    # Keep tile_data on fewer giant lines — wrap every 24 ints for readability
    return src[:start] + new_block + src[end:]


def main():
    shutil.copy2(WORLD, WORLD.with_suffix(".tscn.bak_stitch"))
    src = WORLD.read_text(encoding="utf-8", errors="replace")

    road_h = '[node name="Road" type="TileMap" parent="World/Desert Floor Tile"]'
    wood_h = '[node name="TileMap" type="TileMap" parent="World/Greenland"]'
    bridge_h = '[node name="Bridge" type="TileMap" parent="World"]'
    mesa_h = '[node name="Desert Mountain" type="TileMap" parent="World/Desert Floor Tile"]'
    water_h = '[node name="Water" type="TileMap" parent="World"]'
    desert_h = '[node name="Desert Floor Tile" type="TileMap" parent="World"]'

    _, _, road_block = extract_node(src, road_h)
    _, _, wood_block = extract_node(src, wood_h)
    _, _, bridge_block = extract_node(src, bridge_h)
    _, _, mesa_block = extract_node(src, mesa_h)
    _, _, water_block = extract_node(src, water_h)

    road = cells_from_nums(parse_pool(road_block)[0])
    woodland = cells_from_nums(parse_pool(wood_block)[0])
    bridge = cells_from_nums(parse_pool(bridge_block)[0])
    mesa = cells_from_nums(parse_pool(mesa_block)[0])
    water = set(cells_from_nums(parse_pool(water_block)[0]).keys())

    preferred = set(road) | set(woodland)
    bridge_cells = set(bridge)
    mesa_solid = {c for c, (tid, _) in mesa.items() if tid in (0, 1)}
    mesa2 = {c for c, (tid, _) in mesa.items() if tid == 2}

    added_road = 0
    added_mesa = 0

    def paint_road(cell):
        nonlocal added_road
        if cell in road or cell in woodland:
            return
        if cell in water and cell not in bridge_cells:
            return
        if cell in mesa_solid and cell not in mesa2:
            return
        road[cell] = (ROAD_TILE, ROAD_COORD)
        preferred.add(cell)
        added_road += 1

    # 1) Paint road on every bridge cell (crossing uses the bridge asset).
    for cell in bridge_cells:
        paint_road(cell)

    # 2) Connect each bridge component to nearest preferred on BOTH sides via BFS
    #    that may travel through open non-water non-mesa cells.
    blocked = set(water) | mesa_solid
    for cell in bridge_cells:
        blocked.discard(cell)
    for cell in mesa2:
        blocked.discard(cell)

    for comp in components(bridge_cells):
        # West and east seeds by x
        xs = [c[0] for c in comp]
        mid = (min(xs) + max(xs)) / 2
        # Connect to closest preferred west of bridge and east of bridge
        west_pref = {c for c in preferred if c[0] <= min(xs) and c not in comp}
        east_pref = {c for c in preferred if c[0] >= max(xs) and c not in comp}
        for goals in (west_pref, east_pref):
            if not goals:
                continue
            path = bfs_nearest(comp, goals, blocked, max_depth=260)
            if not path:
                # fallback straight line to nearest
                hit = nearest(comp, goals)
                if hit is None:
                    continue
                path = bresenham(hit[0], hit[1])
            for cell in path:
                if cell in mesa_solid:
                    mesa[cell] = (MESA_CUT, 0)
                    mesa_solid.discard(cell)
                    mesa2.add(cell)
                    added_mesa += 1
                paint_road(cell)

    # 3) Connect mesa cut-throughs onto preferred.
    for comp in components(mesa2):
        path = bfs_nearest(comp, preferred - comp, blocked - mesa2, max_depth=40)
        if not path:
            hit = nearest(comp, preferred)
            if hit is None:
                continue
            path = bresenham(hit[0], hit[1])
        for cell in path:
            if cell in mesa_solid:
                mesa[cell] = (MESA_CUT, 0)
                mesa_solid.discard(cell)
                mesa2.add(cell)
                added_mesa += 1
            paint_road(cell)
            mesa.setdefault(cell, (MESA_CUT, 0))
            if mesa[cell][0] != MESA_CUT and cell in mesa:
                # leave non-mesa alone
                pass

    # Ensure mesa2 cells themselves are preferred roads.
    for cell in list(mesa2):
        paint_road(cell)
        mesa[cell] = (MESA_CUT, 0)

    src = replace_tile_data(src, road_h, road)
    src = replace_tile_data(src, mesa_h, mesa)
    WORLD.write_text(src, encoding="utf-8")
    print(f"STITCH road+={added_road} mesa_cut+={added_mesa} road_total={len(road)} mesa2={len(mesa2)}")


if __name__ == "__main__":
    main()
