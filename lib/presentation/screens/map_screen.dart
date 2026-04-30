// ============================================================================
//  Screen: Offline Map
//  lib/presentation/screens/map_screen.dart
// ============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/constants/mesh_constants.dart';
import '../providers/core_providers.dart';
import '../providers/danger_zone_providers.dart';
import '../providers/location_providers.dart';

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});
  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  MapLibreMapController? _mapCtrl;
  String? _tilesPath;

  @override
  void initState() {
    super.initState();
    _prepareTiles();
  }

  /// Copies the bundled .mbtiles asset to the documents directory the first
  /// time so MapLibre can access it via a file:// URI.
  Future<void> _prepareTiles() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/${MeshConstants.mbtilesFileName}');
    if (!file.existsSync()) {
      final bytes = await rootBundle.load(MeshConstants.mbtilesAssetPath);
      await file.writeAsBytes(bytes.buffer.asUint8List());
    }
    if (mounted) setState(() => _tilesPath = file.path);
  }

  void _onMapCreated(MapLibreMapController ctrl) {
    _mapCtrl = ctrl;
  }

  void _onStyleLoaded() async {
    _addSosMarkers();
  }

  Future<void> _addSosMarkers() async {
    if (_mapCtrl == null) return;
    final records = await ref.read(allSosRecordsProvider.future);
    for (final r in records) {
      await _mapCtrl!.addCircle(
        CircleOptions(
          geometry: LatLng(r.latitude, r.longitude),
          circleColor: '#FF4444',
          circleRadius: 10,
          circleStrokeWidth: 2,
          circleStrokeColor: '#FFFFFF',
        ),
      );
    }
  }

  void _centerOnMe() {
    final loc = ref.read(currentLocationProvider);
    if (loc == null || _mapCtrl == null) return;
    _mapCtrl!.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(loc.latitude, loc.longitude), 14),
    );
  }

  @override
  Widget build(BuildContext context) {
    final location = ref.watch(currentLocationProvider);
    final zones    = ref.watch(activeZonesProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF111118),
        foregroundColor: Colors.white,
        title: const Text('Offline Map',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            icon: const Icon(Icons.my_location_rounded),
            onPressed: _centerOnMe,
            tooltip: 'Centre on me',
          ),
        ],
      ),
      body: Stack(children: [
        // ── Map ───────────────────────────────────────────────────────────
        if (_tilesPath != null)
          MapLibreMap(
            initialCameraPosition: CameraPosition(
              target: location != null
                ? LatLng(location.latitude, location.longitude)
                : const LatLng(27.7, 85.3),
              zoom: 11,
            ),
            styleString: _buildStyleJson(_tilesPath!),
            onMapCreated: _onMapCreated,
            onStyleLoadedCallback: _onStyleLoaded,
            myLocationEnabled: true,
            myLocationTrackingMode: MyLocationTrackingMode.tracking,
          )
        else
          const Center(child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: Color(0xFFFF4444)),
              SizedBox(height: 16),
              Text('Preparing offline map…',
                style: TextStyle(color: Colors.white54, fontSize: 14)),
            ],
          )),

        // ── Danger zone legend ────────────────────────────────────────────
        zones.when(
          data: (zoneList) => zoneList.isEmpty ? const SizedBox.shrink()
            : Positioned(
                bottom: 24, left: 16,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF111118).withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${zoneList.length} active danger zone${zoneList.length == 1 ? '' : 's'}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ...zoneList.take(3).map((z) => Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.circle, size: 8,
                            color: _levelColor(z.level.index)),
                          const SizedBox(width: 6),
                          Text(z.label,
                            style: const TextStyle(color: Colors.white, fontSize: 12)),
                        ]),
                      )),
                    ],
                  ),
                ),
              ),
          loading: () => const SizedBox.shrink(),
          error: (_, __) => const SizedBox.shrink(),
        ),

        // ── Assets missing notice ─────────────────────────────────────────
        if (_tilesPath == null)
          Positioned(
            top: 12, left: 16, right: 16,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFF6F00).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.4)),
              ),
              child: const Text(
                'Place offline_map.mbtiles in assets/map/ to enable offline map.',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
              ),
            ),
          ),
      ]),
    );
  }

  String _buildStyleJson(String tilesPath) => '''
{
  "version": 8,
  "sources": {
    "offline": {
      "type": "raster",
      "tiles": ["mbtiles://$tilesPath"],
      "tileSize": 256
    }
  },
  "layers": [{
    "id": "background",
    "type": "raster",
    "source": "offline"
  }]
}
''';

  Color _levelColor(int index) {
    switch (index) {
      case 0: return Colors.yellow;
      case 1: return Colors.orange;
      case 2: return Colors.red;
      default: return Colors.purple;
    }
  }
}
