#!/usr/bin/env python3
"""Parse world.tscn tile layers and report bridge / mesa-cut connectivity to Road."""
import re
from collections import deque
from pathlib import Path

WORLD = Path("levels/campaign/world.tscn")
CARDINALS = [(1, 0), (-1, 0), (0, 1), (0, -1)]


def decode_cell(key: int):
    """Godot TileMap PoolIntArray key -> (x, y)."""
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
    # Returns list of ints from first PoolIntArray(...) occurrence in text
    m = re.search(r"PoolIntArray\((.*)\)", text, re.S)
    if not m:
        return []
    body = m.group(1)
    return [int(x.strip()) for x in body.split(",") if x.strip()]


def extract_node(src: str, node_header: str):
    idx = src.find(node_header)
    if idx < 0:
        raise SystemExit(f"missing {node_header}")
    rest = src[idx:]
    # next node or EOF
    nxt = re.search(r"\n\[node name=", rest[1:])
    block = rest if not nxt else rest[: nxt.start() + 1]
    return block


def cells_from_tile_data(block: str):
    # tile_data triples: key, tile_id, autotile_coord_or_flags
    nums = parse_pool(block)
    cells = {}
    for i in range(0, len(nums) - 2, 3):
        x, y = decode_cell(nums[i])
        cells[(x, y)] = nums[i + 1]
    return cells


def components(cells):
    remaining = set(cells)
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


def nearest_dist(src_cells, dst_cells, limit=40):
    dst = set(dst_cells)
    best = None
    for sx, sy in src_cells:
        for dx, dy in dst:
            d = abs(sx - dx) + abs(sy - dy)
            if d == 0:
                continue
            if best is None or d < best:
                best = d
            if best == 1:
                return best
    return best


def main():
    src = WORLD.read_text(encoding="utf-8", errors="replace")
    road = cells_from_tile_data(extract_node(src, '[node name="Road" type="TileMap" parent="World/Desert Floor Tile"]'))
    woodland = cells_from_tile_data(extract_node(src, '[node name="TileMap" type="TileMap" parent="World/Greenland"]'))
    bridge = cells_from_tile_data(extract_node(src, '[node name="Bridge" type="TileMap" parent="World"]'))
    mesa_block = extract_node(src, '[node name="Desert Mountain" type="TileMap" parent="World/Desert Floor Tile"]')
    mesa = cells_from_tile_data(mesa_block)
    mesa2 = {c for c, tid in mesa.items() if tid == 2}

    preferred = set(road) | set(woodland)
    print(f"road={len(road)} woodland={len(woodland)} preferred={len(preferred)}")
    print(f"bridge={len(bridge)} comps={len(components(bridge))}")
    print(f"mesa2={len(mesa2)} comps={len(components(mesa2))}")
    print(f"bridge∩preferred={len(set(bridge)&preferred)}")
    print(f"mesa2∩preferred={len(mesa2&preferred)}")

    for i, comp in enumerate(components(bridge)):
        xs = [c[0] for c in comp]
        ys = [c[1] for c in comp]
        d = nearest_dist(comp, preferred)
        east = {(x, y) for x, y in preferred if x >= max(xs)}
        west = {(x, y) for x, y in preferred if x <= min(xs)}
        de = nearest_dist(comp, east) if east else None
        dw = nearest_dist(comp, west) if west else None
        print(f"bridge#{i} size={len(comp)} bbox=({min(xs)}..{max(xs)},{min(ys)}..{max(ys)}) nearest_pref={d} west={dw} east={de}")

    for i, comp in enumerate(components(mesa2)):
        xs = [c[0] for c in comp]
        ys = [c[1] for c in comp]
        d = nearest_dist(comp, preferred)
        print(f"mesa2#{i} size={len(comp)} bbox=({min(xs)}..{max(xs)},{min(ys)}..{max(ys)}) nearest_pref={d}")


if __name__ == "__main__":
    main()
