// ============================================================================
//  Screen: SOS Dashboard
//  lib/presentation/screens/sos_dashboard_screen.dart
//
//  Primary screen: big SOS button, live SOS feed, mesh status bar,
//  battery/pending count indicators, and incoming alert banner.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/sos_record.dart';
import '../providers/core_providers.dart';
import '../providers/sos_alert_providers.dart';
import '../providers/location_providers.dart';
import '../providers/mesh_providers.dart';
import 'map_screen.dart';
import 'diagnostics_screen.dart';

class SosDashboardScreen extends ConsumerStatefulWidget {
  const SosDashboardScreen({super.key});
  @override
  ConsumerState<SosDashboardScreen> createState() => _SosDashboardScreenState();
}

class _SosDashboardScreenState extends ConsumerState<SosDashboardScreen>
    with TickerProviderStateMixin {
  late final AnimationController _sosCtrl;
  late final AnimationController _pulseCtrl;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _pulseAnim;
  int _currentTab = 0;

  @override
  void initState() {
    super.initState();
    _sosCtrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 150));
    _scaleAnim = Tween<double>(begin: 1.0, end: 0.92).animate(
      CurvedAnimation(parent: _sosCtrl, curve: Curves.easeInOut));

    _pulseCtrl = AnimationController(
      vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _sosCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  Future<void> _onSosTap() async {
    HapticFeedback.heavyImpact();
    await _sosCtrl.forward();
    await _sosCtrl.reverse();
    ref.read(sosTriggerProvider.notifier).trigger();
  }

  @override
  Widget build(BuildContext context) {
    final sosState  = ref.watch(sosTriggerProvider);
    final alertState = ref.watch(sosAlertProvider);
    final location  = ref.watch(currentLocationProvider);
    final battery   = ref.watch(batteryProvider);
    final nodes     = ref.watch(connectedNodesProvider);
    final sosFeed   = ref.watch(allSosRecordsProvider);
    final pending   = ref.watch(pendingSosCountProvider);
    final geofence  = ref.watch(geofenceAlertProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      body: SafeArea(
        child: Column(children: [
          _TopBar(
            nodeCount: nodes.length,
            battery: battery,
            location: location,
            currentTab: _currentTab,
            onTab: (t) => setState(() => _currentTab = t),
          ),
          // ── Geofence Alert Banner ──────────────────────────────────────
          if (geofence != null) _GeofenceBanner(alert: geofence),
          // ── Incoming SOS Banner ────────────────────────────────────────
          if (!alertState.isAcknowledged && alertState.latestAlert != null)
            _IncomingAlertBanner(
              record: alertState.latestAlert!,
              onDismiss: () => ref.read(sosAlertProvider.notifier).acknowledge(),
            ),
          Expanded(child: _buildBody(sosFeed, sosState, pending)),
        ]),
      ),
      bottomNavigationBar: _BottomNav(
        currentIndex: _currentTab,
        onTap: (i) {
          setState(() => _currentTab = i);
          if (i == 1) Navigator.push(context, MaterialPageRoute(builder: (_) => const MapScreen()));
          if (i == 2) Navigator.push(context, MaterialPageRoute(builder: (_) => const DiagnosticsScreen()));
        },
      ),
    );
  }

  Widget _buildBody(
    AsyncValue<List<SOSRecord>> sosFeed,
    SosTriggerState sosState,
    AsyncValue<int> pending,
  ) {
    return Column(children: [
      const SizedBox(height: 16),
      // ── Big SOS Button ─────────────────────────────────────────────────
      Center(
        child: ScaleTransition(
          scale: _pulseAnim,
          child: ScaleTransition(
            scale: _scaleAnim,
            child: GestureDetector(
              onTap: sosState.isTriggering ? null : _onSosTap,
              child: Container(
                width: 192,
                height: 192,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: sosState.isTriggering
                      ? [const Color(0xFFFF8A00), const Color(0xFFFF4444)]
                      : [const Color(0xFFFF4444), const Color(0xFFB71C1C)],
                    radius: 0.85,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFF4444).withValues(alpha: sosState.isTriggering ? 0.8 : 0.45),
                      blurRadius: sosState.isTriggering ? 80 : 48,
                      spreadRadius: sosState.isTriggering ? 16 : 8,
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      sosState.isTriggering ? Icons.wifi_tethering_rounded : Icons.sos_rounded,
                      color: Colors.white, size: 68),
                    const SizedBox(height: 4),
                    Text(
                      sosState.isTriggering ? 'SENDING…' : 'SOS',
                      style: const TextStyle(
                        color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900,
                        letterSpacing: 5),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      // ── Status Row ──────────────────────────────────────────────────────
      pending.when(
        data: (count) => count > 0
          ? Text('$count message${count == 1 ? '' : 's'} queued for relay',
              style: const TextStyle(color: Color(0xFFFFB300), fontSize: 13))
          : const SizedBox.shrink(),
        loading: () => const SizedBox.shrink(),
        error: (_, __) => const SizedBox.shrink(),
      ),
      if (sosState.lastTriggered != null) ...[
        const SizedBox(height: 8),
        Text('SOS sent · uuid: ${sosState.lastTriggered!.uuid.substring(0, 8)}…',
          style: const TextStyle(color: Color(0xFF00C853), fontSize: 12)),
      ],
      const SizedBox(height: 20),
      // ── SOS Feed ────────────────────────────────────────────────────────
      Expanded(
        child: sosFeed.when(
          loading: () => const Center(child: CircularProgressIndicator(color: Color(0xFFFF4444))),
          error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: Colors.red))),
          data: (records) => records.isEmpty
            ? _EmptyFeed()
            : ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: records.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) => _SosCard(record: records[i]),
              ),
        ),
      ),
    ]);
  }
}

// ── Top Bar ──────────────────────────────────────────────────────────────────

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.nodeCount,
    required this.battery,
    required this.location,
    required this.currentTab,
    required this.onTab,
  });
  final int nodeCount;
  final BatteryState battery;
  final LocationState? location;
  final int currentTab;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF111118),
        border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
      ),
      child: Row(children: [
        const Icon(Icons.security_rounded, color: Color(0xFFFF4444), size: 22),
        const SizedBox(width: 8),
        const Text('AEGIS MESH',
          style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 2)),
        const Spacer(),
        // Node count
        _Chip(
          icon: Icons.hub_rounded,
          label: '$nodeCount',
          color: nodeCount > 0 ? const Color(0xFF00C853) : Colors.white30,
        ),
        const SizedBox(width: 8),
        // Battery
        _Chip(
          icon: battery.isLow ? Icons.battery_alert_rounded : Icons.battery_full_rounded,
          label: '${battery.level}%',
          color: battery.isLow ? const Color(0xFFFF4444) : Colors.white54,
        ),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label, required this.color});
  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

// ── Alert Banners ─────────────────────────────────────────────────────────────

class _IncomingAlertBanner extends StatelessWidget {
  const _IncomingAlertBanner({required this.record, required this.onDismiss});
  final SOSRecord record;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFB71C1C), Color(0xFFFF4444)]),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        const Icon(Icons.warning_amber_rounded, color: Colors.white),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('INCOMING SOS', style: TextStyle(
            color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13, letterSpacing: 1.5)),
          Text('From ${record.senderDeviceId.substring(0, 8)}… · hop ${record.hopCount}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12)),
        ])),
        IconButton(
          icon: const Icon(Icons.close, color: Colors.white, size: 20),
          onPressed: onDismiss,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      ]),
    );
  }
}

class _GeofenceBanner extends StatelessWidget {
  const _GeofenceBanner({required this.alert});
  final GeofenceAlert alert;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFF6F00).withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFFB300).withValues(alpha: 0.5)),
      ),
      child: Row(children: [
        const Icon(Icons.warning_rounded, color: Color(0xFFFFB300), size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(
          '⚠ DANGER ZONE: ${alert.zoneLabel} (${alert.level.name.toUpperCase()})',
          style: const TextStyle(color: Color(0xFFFFB300), fontSize: 13, fontWeight: FontWeight.w700))),
      ]),
    );
  }
}

// ── SOS Card ──────────────────────────────────────────────────────────────────

class _SosCard extends StatelessWidget {
  const _SosCard({required this.record});
  final SOSRecord record;

  @override
  Widget build(BuildContext context) {
    final isMine = record.status == SOSStatus.synced || record.status == SOSStatus.pending;
    final isNew  = DateTime.now().toUtc().difference(record.timestamp).inMinutes < 5;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF14141E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isNew
            ? const Color(0xFFFF4444).withValues(alpha: 0.35)
            : Colors.white.withValues(alpha: 0.06)),
      ),
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Container(
          width: 40, height: 40,
          decoration: BoxDecoration(
            color: (isMine ? const Color(0xFF1565C0) : const Color(0xFFFF4444))
                .withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            isMine ? Icons.person_rounded : Icons.warning_rounded,
            color: isMine ? const Color(0xFF64B5F6) : const Color(0xFFFF6B6B),
            size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(isMine ? 'MY SOS' : 'PEER SOS',
              style: TextStyle(
                color: isMine ? const Color(0xFF64B5F6) : const Color(0xFFFF6B6B),
                fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
            const SizedBox(width: 8),
            _StatusPill(record.status),
          ]),
          const SizedBox(height: 4),
          Text('${record.latitude.toStringAsFixed(4)}, ${record.longitude.toStringAsFixed(4)}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 13)),
          const SizedBox(height: 2),
          Text('Hop ${record.hopCount} · ${_timeAgo(record.timestamp)}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.35), fontSize: 11.5)),
        ])),
      ]),
    );
  }

  String _timeAgo(DateTime t) {
    final diff = DateTime.now().toUtc().difference(t);
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status);
  final SOSStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      SOSStatus.pending  => ('QUEUED', const Color(0xFFFFB300)),
      SOSStatus.synced   => ('SENT',   const Color(0xFF00C853)),
      SOSStatus.resolved => ('DONE',   Colors.white38),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4)),
      child: Text(label,
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1)),
    );
  }
}

class _EmptyFeed extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.cell_tower_rounded, color: Colors.white.withValues(alpha: 0.12), size: 64),
        const SizedBox(height: 16),
        Text('No SOS records yet', style: TextStyle(
          color: Colors.white.withValues(alpha: 0.25), fontSize: 16)),
        const SizedBox(height: 8),
        Text('Tap the red button to broadcast your location',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.15), fontSize: 13)),
      ]),
    );
  }
}

// ── Bottom Navigation ─────────────────────────────────────────────────────────

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.currentIndex, required this.onTap});
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111118),
        border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
      ),
      child: BottomNavigationBar(
        currentIndex: currentIndex,
        onTap: onTap,
        backgroundColor: Colors.transparent,
        elevation: 0,
        selectedItemColor: const Color(0xFFFF4444),
        unselectedItemColor: Colors.white38,
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.sos_rounded), label: 'SOS'),
          BottomNavigationBarItem(icon: Icon(Icons.map_rounded), label: 'Map'),
          BottomNavigationBarItem(icon: Icon(Icons.hub_rounded), label: 'Network'),
        ],
      ),
    );
  }
}
