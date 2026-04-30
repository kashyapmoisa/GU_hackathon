// ============================================================================
//  Screen: Onboarding / Permissions
//  lib/presentation/screens/onboarding_screen.dart
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'sos_dashboard_screen.dart';

final _requiredPermissions = [
  Permission.bluetooth,
  Permission.bluetoothScan,
  Permission.bluetoothConnect,
  Permission.bluetoothAdvertise,
  Permission.locationWhenInUse,
  Permission.locationAlways,
  Permission.nearbyWifiDevices,
  Permission.notification,
];

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  bool _requesting = false;
  Map<Permission, PermissionStatus> _statuses = {};

  final _steps = const [
    _Step(Icons.bluetooth_searching_rounded, 'Bluetooth', 'Discover nearby rescue nodes'),
    _Step(Icons.gps_fixed_rounded, 'Location Always', 'GPS in SOS + background geofencing'),
    _Step(Icons.wifi_tethering_rounded, 'Wi-Fi Direct', 'High-bandwidth mesh relay'),
    _Step(Icons.notifications_active_rounded, 'Notifications', 'Critical SOS alerts when backgrounded'),
  ];

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: const Duration(seconds: 2))
      ..repeat(reverse: true);
    _checkStatuses();
  }

  Future<void> _checkStatuses() async {
    final r = await Future.wait(_requiredPermissions.map((p) async => MapEntry(p, await p.status)));
    if (mounted) setState(() => _statuses = Map.fromEntries(r));
  }

  bool get _allGranted => _requiredPermissions.every(
    (p) => _statuses[p] == PermissionStatus.granted || _statuses[p] == PermissionStatus.limited);

  Future<void> _requestAll() async {
    setState(() => _requesting = true);
    final r = await _requiredPermissions.request();
    if (mounted) setState(() { _statuses = r.cast(); _requesting = false; });
  }

  void _proceed() => Navigator.of(context).pushReplacement(
    MaterialPageRoute(builder: (_) => const SosDashboardScreen()),
  );

  @override
  void dispose() { _pulse.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ScaleTransition(
                scale: Tween(begin: 0.92, end: 1.0).animate(
                  CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
                child: const Icon(Icons.security_rounded, color: Color(0xFFFF4444), size: 52),
              ),
              const SizedBox(height: 20),
              const Text('Setup Required',
                style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('Aegis Mesh needs these permissions to operate the peer-to-peer rescue network.',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 15, height: 1.5)),
              const SizedBox(height: 36),
              Expanded(
                child: ListView.separated(
                  itemCount: _steps.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, i) {
                    final step = _steps[i];
                    final allPermsForStep = _requiredPermissions
                        .skip(i == 0 ? 0 : i == 1 ? 4 : i == 2 ? 6 : 7)
                        .take(i == 0 ? 4 : i == 1 ? 2 : 1);
                    final granted = allPermsForStep.every(
                      (p) => _statuses[p] == PermissionStatus.granted ||
                             _statuses[p] == PermissionStatus.limited);
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      decoration: BoxDecoration(
                        color: granted
                          ? const Color(0xFF00C853).withValues(alpha: 0.08)
                          : const Color(0xFF1A1A26),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: granted
                            ? const Color(0xFF00C853).withValues(alpha: 0.35)
                            : Colors.white.withValues(alpha: 0.07)),
                      ),
                      padding: const EdgeInsets.all(16),
                      child: Row(children: [
                        Container(
                          width: 48, height: 48,
                          decoration: BoxDecoration(
                            color: (granted ? const Color(0xFF00C853) : const Color(0xFFFF4444))
                                .withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(step.icon,
                            color: granted ? const Color(0xFF00C853) : const Color(0xFFFF4444),
                            size: 24),
                        ),
                        const SizedBox(width: 16),
                        Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(step.title, style: const TextStyle(
                              color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 3),
                            Text(step.subtitle, style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.45), fontSize: 12.5)),
                          ],
                        )),
                        Icon(
                          granted ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                          color: granted ? const Color(0xFF00C853) : Colors.white24, size: 24),
                      ]),
                    );
                  },
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity, height: 56,
                child: ElevatedButton.icon(
                  onPressed: _allGranted ? _proceed : (_requesting ? null : _requestAll),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _allGranted ? const Color(0xFF00C853) : const Color(0xFFFF4444),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  icon: Icon(_allGranted ? Icons.arrow_forward_rounded : Icons.lock_open_rounded),
                  label: Text(
                    _allGranted ? 'Enter Aegis Mesh' : (_requesting ? 'Requesting…' : 'Grant Permissions'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Step {
  final IconData icon;
  final String title;
  final String subtitle;
  const _Step(this.icon, this.title, this.subtitle);
}
