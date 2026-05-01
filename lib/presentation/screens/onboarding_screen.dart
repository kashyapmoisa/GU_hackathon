// ============================================================================
//  Screen: Onboarding / Permissions  (v2 — step-by-step, fully responsive)
//  lib/presentation/screens/onboarding_screen.dart
//
//  Key fixes vs v1:
//   • Each permission group has its OWN grant button — no frozen bulk request.
//   • locationAlways is requested separately AFTER locationWhenInUse is granted
//     (required on Android 10+; batch requests silently fail on Android 14+).
//   • Uses Material InkWell buttons, not GestureDetector — reliable hit-testing.
//   • Writes shared_preferences onboarding_done flag before navigating.
//   • Skips permission steps already granted (e.g. on re-launch).
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sos_dashboard_screen.dart';

// ── Permission step model ────────────────────────────────────────────────────

class _PermStep {
  final IconData icon;
  final String title;
  final String description;
  final String buttonLabel;
  final List<Permission> permissions; // requested together
  final bool isOptional;

  const _PermStep({
    required this.icon,
    required this.title,
    required this.description,
    required this.buttonLabel,
    required this.permissions,
    this.isOptional = false,
  });
}

// All permission steps in order. locationAlways is its own step so Android
// can properly ask the user after locationWhenInUse is already granted.
const _steps = [
  _PermStep(
    icon: Icons.bluetooth_searching_rounded,
    title: 'Bluetooth & Nearby',
    description:
        'Required to discover and connect to other Aegis Mesh nodes over '
        'BLE and Wi-Fi Direct without an internet connection.',
    buttonLabel: 'Allow Bluetooth',
    permissions: [
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.bluetoothAdvertise,
    ],
  ),
  _PermStep(
    icon: Icons.gps_fixed_rounded,
    title: 'Location (While Using)',
    description:
        'Needed to attach your GPS coordinates to SOS broadcasts '
        'and to scan for nearby Wi-Fi Direct peers.',
    buttonLabel: 'Allow Location',
    permissions: [Permission.locationWhenInUse],
  ),
  _PermStep(
    icon: Icons.my_location_rounded,
    title: 'Location (Always)',
    description:
        'Allows the background service to keep tracking your location '
        'and trigger danger-zone alerts even when the screen is off.',
    buttonLabel: 'Allow Background Location',
    permissions: [Permission.locationAlways],
  ),
  _PermStep(
    icon: Icons.wifi_tethering_rounded,
    title: 'Nearby Wi-Fi Devices',
    description:
        'Android 13+ requires this to use Wi-Fi Direct for high-bandwidth '
        'mesh relaying between rescue nodes.',
    buttonLabel: 'Allow Wi-Fi Direct',
    permissions: [Permission.nearbyWifiDevices],
    isOptional: true,
  ),
  _PermStep(
    icon: Icons.notifications_active_rounded,
    title: 'Notifications',
    description:
        'Displays a persistent foreground notification and alerts you '
        'when an incoming SOS is received while the app is backgrounded. '
        'You can grant this later in Settings.',
    buttonLabel: 'Allow Notifications',
    permissions: [Permission.notification],
    isOptional: true, // Never hard-block entry — user can grant later
  ),
];

// ── Screen ───────────────────────────────────────────────────────────────────

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  // Granted status per step index
  final Map<int, bool> _granted = {};
  final Map<int, bool> _requesting = {};
  bool _navigating = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _checkAll();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  // ── Permission helpers ───────────────────────────────────────────────────

  /// Returns true if every non-optional permission in the step is granted.
  Future<bool> _isStepGranted(int i) async {
    final step = _steps[i];
    for (final p in step.permissions) {
      final s = await p.status;
      if (!s.isGranted && !s.isLimited) return false;
    }
    return true;
  }

  Future<void> _checkAll() async {
    for (var i = 0; i < _steps.length; i++) {
      final ok = await _isStepGranted(i);
      if (mounted) setState(() => _granted[i] = ok);
    }
  }

  Future<void> _requestStep(int i) async {
    if (_requesting[i] == true) return;
    setState(() => _requesting[i] = true);

    final step = _steps[i];
    bool allOk = true;

    for (final p in step.permissions) {
      final current = await p.status;
      if (current.isGranted || current.isLimited) continue;

      if (current.isPermanentlyDenied) {
        // Already permanently denied — open Settings so user can unblock it.
        // Only do this for non-optional steps; optional ones just show "denied".
        if (!step.isOptional) {
          await openAppSettings();
          await Future.delayed(const Duration(seconds: 1));
        }
        final after = await p.status;
        if (!after.isGranted && !after.isLimited) allOk = false;
        continue;
      }

      // Show the system permission dialog.
      final result = await p.request();
      if (!result.isGranted && !result.isLimited) allOk = false;
    }

    if (mounted) {
      setState(() {
        _granted[i] = allOk;
        _requesting[i] = false;
      });
    }
  }

  bool get _requiredDone {
    for (var i = 0; i < _steps.length; i++) {
      if (_steps[i].isOptional) continue;
      if (_granted[i] != true) return false;
    }
    return true;
  }

  /// True if a step was denied and is optional — show skip hint.
  bool _isDeniedOptional(int i) =>
      _steps[i].isOptional && _granted[i] == false && _requesting[i] != true;

  Future<void> _proceed() async {
    if (_navigating) return;
    setState(() => _navigating = true);

    // Persist onboarding completion so splash skips this screen on re-launch.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_done', true);

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const SosDashboardScreen()),
    );
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      body: SafeArea(
        child: Column(
          children: [
            // ── Header ─────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
              child: Row(
                children: [
                  ScaleTransition(
                    scale: Tween(begin: 0.9, end: 1.0).animate(
                      CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
                    ),
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFFF4444).withValues(alpha: 0.15),
                        border: Border.all(
                          color: const Color(0xFFFF4444).withValues(alpha: 0.4),
                        ),
                      ),
                      child: const Icon(
                        Icons.security_rounded,
                        color: Color(0xFFFF4444),
                        size: 28,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Setup Required',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Grant each permission to enable the P2P rescue network.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.5),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // ── Permission steps list ───────────────────────────────────────
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _steps.length,
                itemBuilder: (_, i) => _StepCard(
                  step: _steps[i],
                  isGranted: _granted[i] ?? false,
                  isRequesting: _requesting[i] ?? false,
                  isDeniedOptional: _isDeniedOptional(i),
                  onGrant: () => _requestStep(i),
                ),
              ),
            ),

            // ── Bottom CTA ─────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: Column(
                children: [
                  if (!_requiredDone)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Grant the required permissions above to continue.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.4),
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _requiredDone && !_navigating ? _proceed : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _requiredDone
                            ? const Color(0xFF00C853)
                            : const Color(0xFF2A2A3A),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xFF1A1A26),
                        disabledForegroundColor: Colors.white24,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        elevation: 0,
                      ),
                      icon: Icon(
                        _navigating
                            ? Icons.hourglass_top_rounded
                            : _requiredDone
                                ? Icons.arrow_forward_rounded
                                : Icons.lock_outline_rounded,
                      ),
                      label: Text(
                        _navigating
                            ? 'Opening…'
                            : _requiredDone
                                ? 'Enter Aegis Mesh'
                                : 'Permissions Required',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Step Card Widget ─────────────────────────────────────────────────────────

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.step,
    required this.isGranted,
    required this.isRequesting,
    required this.isDeniedOptional,
    required this.onGrant,
  });

  final _PermStep step;
  final bool isGranted;
  final bool isRequesting;
  final bool isDeniedOptional; // optional AND was denied
  final VoidCallback onGrant;

  @override
  Widget build(BuildContext context) {
    Color accentColor;
    if (isGranted) {
      accentColor = const Color(0xFF00C853);
    } else if (isDeniedOptional) {
      accentColor = Colors.white38;
    } else {
      accentColor = const Color(0xFFFF4444);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isGranted
            ? const Color(0xFF00C853).withValues(alpha: 0.06)
            : isDeniedOptional
                ? Colors.white.withValues(alpha: 0.03)
                : const Color(0xFF141420),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isGranted
              ? const Color(0xFF00C853).withValues(alpha: 0.3)
              : isDeniedOptional
                  ? Colors.white.withValues(alpha: 0.05)
                  : Colors.white.withValues(alpha: 0.07),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Icon badge
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(step.icon, color: accentColor, size: 24),
            ),
            const SizedBox(width: 14),

            // Text + button
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          step.title,
                          style: TextStyle(
                            color: isDeniedOptional
                                ? Colors.white54
                                : Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (step.isOptional)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.07),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'OPTIONAL',
                            style: TextStyle(
                              color: Colors.white38,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    step.description,
                    style: TextStyle(
                      color: Colors.white.withValues(
                          alpha: isDeniedOptional ? 0.3 : 0.45),
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Status row
                  if (isGranted)
                    Row(children: [
                      const Icon(Icons.check_circle_rounded,
                          color: Color(0xFF00C853), size: 18),
                      const SizedBox(width: 6),
                      Text(
                        'Granted',
                        style: TextStyle(
                          color: const Color(0xFF00C853).withValues(alpha: 0.9),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ])
                  else if (isDeniedOptional)
                    // Optional + denied — show a muted "Skipped" with settings link
                    Row(children: [
                      Icon(Icons.info_outline_rounded,
                          color: Colors.white38, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        'Skipped — ',
                        style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 12,
                            fontWeight: FontWeight.w500),
                      ),
                      GestureDetector(
                        onTap: onGrant,
                        child: const Text(
                          'Grant in Settings',
                          style: TextStyle(
                            color: Color(0xFF64B5F6),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                            decorationColor: Color(0xFF64B5F6),
                          ),
                        ),
                      ),
                    ])
                  else
                    // Main grant button
                    SizedBox(
                      height: 38,
                      child: ElevatedButton(
                        onPressed: isRequesting ? null : onGrant,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFF4444),
                          foregroundColor: Colors.white,
                          disabledBackgroundColor:
                              const Color(0xFFFF4444).withValues(alpha: 0.4),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding:
                              const EdgeInsets.symmetric(horizontal: 16),
                          elevation: 0,
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: isRequesting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(step.buttonLabel),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


