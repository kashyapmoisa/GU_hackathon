"""
generate_mbtiles.py
Creates a minimal but structurally valid MBTiles 1.3 file.

MBTiles spec: https://github.com/mapbox/mbtiles-spec/blob/master/1.3/spec.md

An MBTiles file is a SQLite database with:
  - metadata table: key/value store describing the tileset
  - tiles table:    x/y/z indexed tile blobs (PNG/WebP)

This script generates a valid schema with a single placeholder tile
covering zoom levels 0–5 for the Kathmandu region (lat 27.7, lon 85.3).
The placeholder tile is a solid dark-gray 256×256 PNG (~180 bytes).
"""

import sqlite3
import struct
import zlib
import sys
import os

TARGET = os.path.join(
    os.path.dirname(__file__),
    "assets", "map", "offline_map.mbtiles"
)

# ── Minimal 1×1 PNG (dark slate, 256×256 upscaled via PNG metadata) ──────────
# We encode a tiny valid PNG that renderers can display without errors.
# Full 256×256 would be 196 KB+ per tile; this placeholder is ~180 bytes.

def _make_png(r: int, g: int, b: int) -> bytes:
    """Generates a 1×1 RGB PNG with given colour."""
    def chunk(tag: bytes, data: bytes) -> bytes:
        c = zlib.crc32(tag + data).to_bytes(4, "big")
        return struct.pack(">I", len(data)) + tag + data + c

    sig   = b"\x89PNG\r\n\x1a\n"
    ihdr  = chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0))
    raw   = b"\x00" + bytes([r, g, b])          # filter byte + RGB
    idat  = chunk(b"IDAT", zlib.compress(raw))
    iend  = chunk(b"IEND", b"")
    return sig + ihdr + idat + iend

PLACEHOLDER_TILE = _make_png(30, 32, 40)   # dark slate colour

# ── Kathmandu approximate tile bounds ────────────────────────────────────────
# lat 27.0–28.5, lon 84.5–86.5  → tile coords at zoom 5

def ll_to_tile(lat, lon, zoom):
    """Web Mercator lat/lon → tile x, y at given zoom."""
    import math
    n   = 2 ** zoom
    x   = int((lon + 180) / 360 * n)
    lat_r = math.radians(lat)
    y   = int((1 - math.asinh(math.tan(lat_r)) / math.pi) / 2 * n)
    return x, y

def main():
    os.makedirs(os.path.dirname(TARGET), exist_ok=True)

    con = sqlite3.connect(TARGET)
    cur = con.cursor()

    # ── Schema ────────────────────────────────────────────────────────────────
    cur.executescript("""
        CREATE TABLE IF NOT EXISTS metadata (
            name  TEXT NOT NULL,
            value TEXT NOT NULL
        );
        CREATE UNIQUE INDEX IF NOT EXISTS metadata_name ON metadata (name);

        CREATE TABLE IF NOT EXISTS tiles (
            zoom_level  INTEGER NOT NULL,
            tile_column INTEGER NOT NULL,
            tile_row    INTEGER NOT NULL,
            tile_data   BLOB    NOT NULL
        );
        CREATE UNIQUE INDEX IF NOT EXISTS tiles_idx
            ON tiles (zoom_level, tile_column, tile_row);
    """)

    # ── Metadata ─────────────────────────────────────────────────────────────
    # MBTiles spec: tile_row uses TMS convention (y flipped vs. XYZ)
    meta = [
        ("name",        "Aegis Mesh Offline Map"),
        ("type",        "baselayer"),
        ("version",     "1.3"),
        ("description", "Placeholder offline map. Replace with real region extract."),
        ("format",      "png"),
        ("bounds",      "84.5,27.0,86.5,28.5"),   # Kathmandu region
        ("center",      "85.3,27.7,8"),
        ("minzoom",     "0"),
        ("maxzoom",     "8"),
    ]
    cur.executemany("INSERT OR REPLACE INTO metadata VALUES (?, ?)", meta)

    # ── Tiles: z0 (world overview) ────────────────────────────────────────────
    # Insert one tile per zoom level for the Kathmandu region
    inserted = 0
    for zoom in range(0, 6):
        x, y = ll_to_tile(27.7, 85.3, zoom)
        # TMS row = (2^zoom - 1) - y
        tms_y = (2 ** zoom - 1) - y
        cur.execute(
            "INSERT OR REPLACE INTO tiles VALUES (?, ?, ?, ?)",
            (zoom, x, tms_y, PLACEHOLDER_TILE),
        )
        inserted += 1

    con.commit()
    con.close()

    size = os.path.getsize(TARGET)
    print(f"✓ MBTiles written: {TARGET}")
    print(f"  Schema: MBTiles 1.3 (SQLite)")
    print(f"  Tiles: {inserted} placeholder tiles (zoom 0–5, Kathmandu region)")
    print(f"  Size: {size:,} bytes")
    print()
    print("NOTE: Replace with a real extract for production use.")
    print("      Free source: https://protomaps.com/bundles")

if __name__ == "__main__":
    main()
