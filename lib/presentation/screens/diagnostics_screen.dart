// ============================================================================
//  Screen: Network Diagnostics
//  lib/presentation/screens/diagnostics_screen.dart
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/mesh_node.dart';
import '../providers/location_providers.dart';
import '../providers/mesh_node_providers.dart';
import '../providers/mesh_providers.dart';

class DiagnosticsScreen extends ConsumerWidget {
  const DiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liveNodes   = ref.watch(connectedNodesProvider);
    final allNodes    = ref.watch(allPersistedNodesProvider);
    final battery     = ref.watch(batteryProvider);
    final location    = ref.watch(currentLocationProvider);
    final flushResult = ref.watch(flushResultProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF111118),
        foregroundColor: Colors.white,
        title: const Text('Network Diagnostics',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // ── Status Cards ───────────────────────────────────────────────
          Row(children: [
            Expanded(child: _MetricCard(
              label: 'LIVE PEERS',
              value: '${liveNodes.length}',
              icon: Icons.hub_rounded,
              color: liveNodes.isEmpty ? Colors.white38 : const Color(0xFF00C853),
            )),
            const SizedBox(width: 12),
            Expanded(child: _MetricCard(
              label: 'BATTERY',
              value: '${battery.level}%',
              icon: battery.isLow ? Icons.battery_alert_rounded : Icons.battery_full_rounded,
              color: battery.isLow ? const Color(0xFFFF4444) : const Color(0xFF00C853),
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
              color: location != null ? const Color(0xFF29B6F6) : Colors.white38,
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
          const SizedBox(height: 24),

          // ── Location Detail ────────────────────────────────────────────
          if (location != null) ...[
            _SectionHeader('GPS Coordinates'),
            _InfoRow('Latitude',  location.latitude.toStringAsFixed(6)),
            _InfoRow('Longitude', location.longitude.toStringAsFixed(6)),
            _InfoRow('Accuracy',  '±${location.accuracy.toStringAsFixed(1)} m'),
            _InfoRow('Last fix',  _timeAgo(location.timestamp)),
            const SizedBox(height: 20),
          ],

          // ── Live Peers ─────────────────────────────────────────────────
          _SectionHeader('Live Mesh Peers (${liveNodes.length})'),
          if (liveNodes.isEmpty)
            _EmptyState('No peers connected', Icons.wifi_off_rounded)
          else
            ...liveNodes.values.map((n) => _NodeCard(node: n, live: true)),
          const SizedBox(height: 20),

          // ── Historical Nodes ───────────────────────────────────────────
          _SectionHeader('All Known Nodes'),
          allNodes.when(
            loading: () => const Center(child: Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(color: Color(0xFFFF4444)))),
            error: (e, _) => Text('Error: $e',
              style: const TextStyle(color: Colors.red)),
            data: (nodes) => nodes.isEmpty
              ? _EmptyState('No historical nodes', Icons.device_hub_rounded)
              : Column(children: nodes.map((n) => _NodeCard(node: n, live: false)).toList()),
          ),
          const SizedBox(height: 24),
        ]),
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

// ── Widgets ───────────────────────────────────────────────────────────────────

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value,
    required this.icon, required this.color});
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF14141E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(height: 10),
        Text(value, style: TextStyle(
          color: color, fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(
          color: Colors.white.withValues(alpha: 0.35), fontSize: 11,
          letterSpacing: 1.2, fontWeight: FontWeight.w600)),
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
      child: Text(title, style: TextStyle(
        color: Colors.white.withValues(alpha: 0.5),
        fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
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
        Text(label, style: TextStyle(
          color: Colors.white.withValues(alpha: 0.45), fontSize: 13)),
        const Spacer(),
        Text(value, style: const TextStyle(
          color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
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
          width: 40, height: 40,
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.devices_rounded, color: statusColor, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(node.endpointName.isEmpty ? 'Unknown Device' : node.endpointName,
            style: const TextStyle(
              color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text('ID: ${node.endpointId.substring(0, 8.clamp(0, node.endpointId.length))}…',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.35), fontSize: 11.5)),
        ])),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(6)),
          child: Text(statusLabel,
            style: TextStyle(
              color: statusColor, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1)),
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
      child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: Colors.white12, size: 48),
        const SizedBox(height: 12),
        Text(message, style: TextStyle(
          color: Colors.white.withValues(alpha: 0.2), fontSize: 14)),
      ])),
    );
  }
}
