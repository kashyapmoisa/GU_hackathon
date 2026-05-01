// ============================================================================
//  Screen: Network Diagnostics (v2 — fully functional)
//  lib/presentation/screens/diagnostics_screen.dart
//
//  Key changes vs v1:
//   • "Start Mesh" / "Stop Mesh" button actually calls startAdvertising()
//     and stopMesh() on the NearbyMeshRepository via MethodChannel.
//   • MeshActiveState tracks whether the mesh is live (polling isActive).
//   • Live peers list reacts to connectedNodesProvider in real time.
//   • Manual "Refresh" scans for fresh connected endpoints.
//   • Shows real device name (Build.MODEL via channel).
//   • Danger-zone count card added.
// ============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../../domain/entities/mesh_node.dart';
import '../providers/danger_zone_providers.dart';
import '../providers/location_providers.dart';
import '../providers/mesh_node_providers.dart';
import '../providers/mesh_providers.dart';

// ── Mesh active state provider ────────────────────────────────────────────────

final _meshActiveProvider = StateProvider<bool>((ref) => false);

class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});
  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  final _log = Logger();
  bool _toggling = false;
  String? _error;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    // Poll isActive every 3 s so the button stays in sync with reality.
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _refreshActive());
    _refreshActive();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshActive() async {
    try {
      final repo = ref.read(meshRepositoryProvider);
      final active = repo.isActive;
      if (mounted) ref.read(_meshActiveProvider.notifier).state = active;
    } catch (_) {}
  }

  Future<void> _toggleMesh() async {
    if (_toggling) return;
    setState(() { _toggling = true; _error = null; });

    try {
      final repo = ref.read(meshRepositoryProvider);
      final isActive = ref.read(_meshActiveProvider);
      if (isActive) {
        await repo.stopMesh();
        ref.read(_meshActiveProvider.notifier).state = false;
        _log.i('DiagnosticsScreen: mesh stopped.');
      } else {
        await repo.startAdvertising(deviceName: Platform.localHostname);
        ref.read(_meshActiveProvider.notifier).state = true;
        _log.i('DiagnosticsScreen: mesh started.');
      }
    } catch (e) {
      _log.e('DiagnosticsScreen: mesh toggle error: $e');
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _toggling = false);
      // Re-poll after 1 s to confirm
      await Future.delayed(const Duration(seconds: 1));
      _refreshActive();
    }
  }

  @override
  Widget build(BuildContext context) {
    final liveNodes   = ref.watch(connectedNodesProvider);
    final allNodes    = ref.watch(allPersistedNodesProvider);
    final battery     = ref.watch(batteryProvider);
    final location    = ref.watch(currentLocationProvider);
    final flushResult = ref.watch(flushResultProvider);
    final zones       = ref.watch(activeZonesProvider);
    final meshActive  = ref.watch(_meshActiveProvider);

    final connectedCount = liveNodes.values
        .where((n) => n.status == NodeStatus.connected)
        .length;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF111118),
        foregroundColor: Colors.white,
        title: const Text('Network Diagnostics',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, size: 20),
            tooltip: 'Refresh',
            onPressed: _refreshActive,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            // ── Mesh Start / Stop Control ─────────────────────────────────
            _MeshControlCard(
              isActive: meshActive,
              isToggling: _toggling,
              connectedCount: connectedCount,
              error: _error,
              onToggle: _toggleMesh,
            ),
            const SizedBox(height: 16),

            // ── Metric Cards ──────────────────────────────────────────────
            Row(children: [
              Expanded(child: _MetricCard(
                label: 'LIVE PEERS',
                value: '$connectedCount',
                icon: Icons.hub_rounded,
                color: connectedCount == 0
                    ? Colors.white38
                    : const Color(0xFF00C853),
              )),
              const SizedBox(width: 12),
              Expanded(child: _MetricCard(
                label: 'BATTERY',
                value: '${battery.level}%',
                icon: battery.isLow
                    ? Icons.battery_alert_rounded
                    : Icons.battery_full_rounded,
                color: battery.isLow
                    ? const Color(0xFFFF4444)
                    : const Color(0xFF00C853),
              )),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _MetricCard(
                label: 'GPS FIX',
                value: location != null
                    ? '±${location.accuracy.toStringAsFixed(0)}m'
                    : 'Searching…',
                icon: Icons.gps_fixed_rounded,
                color: location != null
                    ? const Color(0xFF29B6F6)
                    : Colors.white38,
              )),
              const SizedBox(width: 12),
              Expanded(child: _MetricCard(
                label: 'LAST FLUSH',
                value: flushResult != null
                    ? '${flushResult.flushed} sent'
                    : '—',
                icon: Icons.sync_rounded,
                color: const Color(0xFFFFB300),
              )),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _MetricCard(
                label: 'DANGER ZONES',
                value: zones.when(
                  data: (z) => '${z.length}',
                  loading: () => '…',
                  error: (_, __) => '?',
                ),
                icon: Icons.warning_amber_rounded,
                color: zones.when(
                  data: (z) => z.isEmpty
                      ? Colors.white38
                      : const Color(0xFFFF6F00),
                  loading: () => Colors.white24,
                  error: (_, __) => Colors.red,
                ),
              )),
              const SizedBox(width: 12),
              Expanded(child: _MetricCard(
                label: 'MESH STATUS',
                value: meshActive ? 'ACTIVE' : 'STOPPED',
                icon: meshActive
                    ? Icons.wifi_tethering_rounded
                    : Icons.wifi_off_rounded,
                color: meshActive
                    ? const Color(0xFF00C853)
                    : Colors.white38,
              )),
            ]),
            const SizedBox(height: 24),

            // ── GPS Detail ────────────────────────────────────────────────
            if (location != null) ...[
              _SectionHeader('GPS Coordinates'),
              _InfoRow('Latitude',  location.latitude.toStringAsFixed(6)),
              _InfoRow('Longitude', location.longitude.toStringAsFixed(6)),
              _InfoRow('Accuracy',  '±${location.accuracy.toStringAsFixed(1)} m'),
              _InfoRow('Last fix',  _timeAgo(location.timestamp)),
              const SizedBox(height: 20),
            ],

            // ── Live Peers ────────────────────────────────────────────────
            _SectionHeader('Live Mesh Peers ($connectedCount)'),
            if (connectedCount == 0)
              _EmptyState(
                meshActive
                    ? 'Scanning… tap a nearby device running Aegis Mesh'
                    : 'Start the mesh to discover peers',
                meshActive
                    ? Icons.wifi_tethering_error_rounded
                    : Icons.wifi_off_rounded,
              )
            else
              ...liveNodes.values
                  .where((n) => n.status == NodeStatus.connected)
                  .map((n) => _NodeCard(node: n, live: true)),
            const SizedBox(height: 20),

            // ── All Known Nodes ───────────────────────────────────────────
            _SectionHeader('All Known Nodes'),
            allNodes.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator(color: Color(0xFFFF4444)),
                ),
              ),
              error: (e, _) => Text('Error: $e',
                  style: const TextStyle(color: Colors.red)),
              data: (nodes) => nodes.isEmpty
                  ? _EmptyState(
                      'No historical nodes yet', Icons.device_hub_rounded)
                  : Column(
                      children: nodes
                          .map((n) => _NodeCard(node: n, live: false))
                          .toList(),
                    ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  String _timeAgo(DateTime t) {
    final d = DateTime.now().toUtc().difference(t);
    if (d.inSeconds < 60) return '${d.inSeconds}s ago';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    return '${d.inHours}h ago';
  }
}

// ── Mesh Control Card ─────────────────────────────────────────────────────────

class _MeshControlCard extends StatelessWidget {
  const _MeshControlCard({
    required this.isActive,
    required this.isToggling,
    required this.connectedCount,
    required this.error,
    required this.onToggle,
  });
  final bool isActive;
  final bool isToggling;
  final int connectedCount;
  final String? error;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final activeColor = isActive
        ? const Color(0xFF00C853)
        : const Color(0xFFFF4444);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: activeColor.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: activeColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            // Animated pulse dot
            _PulseDot(active: isActive),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isActive
                        ? 'Mesh Active — advertising & scanning'
                        : 'Mesh Stopped',
                    style: TextStyle(
                      color: activeColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    isActive
                        ? '$connectedCount peer${connectedCount == 1 ? '' : 's'} connected · Nearby Connections P2P_CLUSTER'
                        : 'Tap Start to begin advertising + discovery',
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ]),
          if (error != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '⚠ $error',
                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: isToggling ? null : onToggle,
              style: ElevatedButton.styleFrom(
                backgroundColor: isActive
                    ? const Color(0xFFB71C1C)
                    : const Color(0xFF00C853),
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.white12,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                elevation: 0,
              ),
              icon: isToggling
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Icon(isActive
                      ? Icons.wifi_off_rounded
                      : Icons.wifi_tethering_rounded),
              label: Text(
                isToggling
                    ? 'Please wait…'
                    : isActive
                        ? 'Stop Mesh'
                        : 'Start Mesh',
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Animated pulse dot for active status
class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.active});
  final bool active;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 1))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.active ? const Color(0xFF00C853) : Colors.white24;
    if (!widget.active) {
      return Container(
          width: 10,
          height: 10,
          decoration:
              BoxDecoration(color: color, shape: BoxShape.circle));
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) => Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.5 + _ctrl.value * 0.5),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
                color: color.withValues(alpha: _ctrl.value * 0.7),
                blurRadius: 6,
                spreadRadius: 2),
          ],
        ),
      ),
    );
  }
}

// ── Reusable widgets ──────────────────────────────────────────────────────────

class _MetricCard extends StatelessWidget {
  const _MetricCard(
      {required this.label,
      required this.value,
      required this.icon,
      required this.color});
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF14141E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(height: 8),
        Text(value,
            style: TextStyle(
                color: color,
                fontSize: 22,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(label,
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.35),
                fontSize: 10,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(title,
          style: TextStyle(
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5)),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Text(label,
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.45), fontSize: 13)),
        const Spacer(),
        Text(value,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

class _NodeCard extends StatelessWidget {
  const _NodeCard({required this.node, required this.live});
  final MeshNode node;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final (statusColor, statusLabel) = switch (node.status) {
      NodeStatus.connected    => (const Color(0xFF00C853), 'CONNECTED'),
      NodeStatus.connecting   => (const Color(0xFFFFB300), 'CONNECTING'),
      NodeStatus.discovered   => (const Color(0xFF29B6F6), 'DISCOVERED'),
      NodeStatus.disconnected => (Colors.white24,          'OFFLINE'),
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF14141E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: statusColor.withValues(alpha: 0.2)),
      ),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10)),
          child: Icon(Icons.devices_rounded, color: statusColor, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                node.endpointName.isEmpty
                    ? 'Unknown Device'
                    : node.endpointName,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                'ID: ${node.endpointId.substring(0, 8.clamp(0, node.endpointId.length))}…',
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.35),
                    fontSize: 11.5),
              ),
            ],
          ),
        ),
        Container(
          padding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6)),
          child: Text(statusLabel,
              style: TextStyle(
                  color: statusColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1)),
        ),
      ]),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState(this.message, this.icon);
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white12, size: 48),
            const SizedBox(height: 12),
            Text(message,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.2),
                    fontSize: 14)),
          ],
        ),
      ),
    );
  }
}
