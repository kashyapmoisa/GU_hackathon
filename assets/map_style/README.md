# Aegis Mesh — Map Style Configuration
# This file tells MapLibre to use only local sources.
# Replace tiles URL with the path to the copied .mbtiles file at runtime.
# (The actual style JSON is generated in Dart — this README documents the schema.)

## Style JSON Structure (generated at runtime in map_service.dart):
# {
#   "version": 8,
#   "name": "Aegis Offline",
#   "sprite": "asset://assets/map_style/sprite",
#   "glyphs": "asset://assets/map_style/fonts/{fontstack}/{range}.pbf",
#   "sources": {
#     "offline": {
#       "type": "vector",
#       "url": "mbtiles://{MBTILES_PATH}"
#     }
#   },
#   "layers": [ ... ]
# }
