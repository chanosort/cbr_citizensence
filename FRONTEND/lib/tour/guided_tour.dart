import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';

import '../core/constants.dart';
import 'tour_steps.dart';

/// Holds a tour step's copy together with the widget GlobalKey to highlight.
class TourTargetSpec {
  const TourTargetSpec({
    required this.step,
    required this.key,
    this.align = ContentAlign.bottom,
  });

  final TourStepText step;
  final GlobalKey key;
  final ContentAlign align;
}

class GuidedTourController {
  GuidedTourController._();

  static const Color _navy = Color(0xFF0A3A8C);
  static const Color _gold = Color(0xFFF5B82E);

  static String dashboardFlagKey(int userId, UserRole role) =>
      'tour_seen_${userId}_${role.name}';

  static String submitFormFlagKey(int userId) =>
      'tour_seen_submit_$userId';

  static Future<bool> hasSeen(String flagKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(flagKey) == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markSeen(String flagKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(flagKey, true);
    } catch (_) {}
  }

  static Future<void> resetAllForUser(int userId, UserRole role) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(dashboardFlagKey(userId, role));
      await prefs.remove(submitFormFlagKey(userId));
    } catch (_) {}
  }

  /// Starts a tour if [flagKey] has not been seen yet (or if [force] is true).
  /// Skips any step whose target [GlobalKey] is not currently mounted.
  static Future<void> startIfNeeded(
    BuildContext context, {
    required String flagKey,
    required List<TourTargetSpec> specs,
    bool force = false,
  }) async {
    if (!force && await hasSeen(flagKey)) return;
    if (!context.mounted) return;

    // Keep only targets whose widget is currently mounted with a render box.
    final mountedSpecs = specs.where((s) {
      final ctx = s.key.currentContext;
      if (ctx == null || !ctx.mounted) return false;
      final ro = ctx.findRenderObject();
      return ro is RenderBox && ro.hasSize;
    }).toList();

    if (mountedSpecs.isEmpty) return;

    // Ensure the first target is visible before starting.
    await _ensureVisible(mountedSpecs.first.key);
    if (!context.mounted) return;

    final total = mountedSpecs.length;
    final targets = <TargetFocus>[];

    for (var i = 0; i < total; i++) {
      final spec = mountedSpecs[i];
      final stepNumber = i + 1;
      final isLast = i == total - 1;
      final nextKey = isLast ? null : mountedSpecs[i + 1].key;

      targets.add(
        TargetFocus(
          identify: spec.step.id,
          keyTarget: spec.key,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          paddingFocus: 8,
          enableOverlayTab: false,
          enableTargetTab: false,
          contents: [
            TargetContent(
              align: spec.align,
              builder: (ctx, controller) => _TourBubble(
                title: spec.step.title,
                description: spec.step.description,
                stepCounter: '$stepNumber of $total',
                primaryLabel: isLast ? TourCopy.lastButton : TourCopy.okayButton,
                onPrimary: () async {
                  if (nextKey != null) {
                    await _ensureVisible(nextKey);
                  }
                  controller.next();
                },
                onSkip: () => controller.skip(),
              ),
            ),
          ],
        ),
      );
    }

    final coach = TutorialCoachMark(
      targets: targets,
      colorShadow: _navy,
      opacityShadow: 0.84,
      hideSkip: true,
      paddingFocus: 8,
      onFinish: () => markSeen(flagKey),
      onSkip: () {
        markSeen(flagKey);
        return true;
      },
    );

    coach.show(context: context);
  }

  static Future<void> _ensureVisible(GlobalKey key) async {
    final ctx = key.currentContext;
    if (ctx == null || !ctx.mounted) return;
    try {
      await Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeInOut,
        alignment: 0.35,
      );
    } catch (_) {
      // Target may not be inside a Scrollable; ignore safely.
    }
  }
}

class _TourBubble extends StatelessWidget {
  const _TourBubble({
    required this.title,
    required this.description,
    required this.stepCounter,
    required this.primaryLabel,
    required this.onPrimary,
    required this.onSkip,
  });

  final String title;
  final String description;
  final String stepCounter;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: GuidedTourController._gold, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: GuidedTourController._navy.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    stepCounter,
                    style: const TextStyle(
                      color: GuidedTourController._navy,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onSkip,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF475569),
                    minimumSize: const Size(56, 36),
                  ),
                  child: const Text(
                    TourCopy.skipButton,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              description,
              style: const TextStyle(
                color: Color(0xFF334155),
                fontSize: 14.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: onPrimary,
                style: ElevatedButton.styleFrom(
                  backgroundColor: GuidedTourController._navy,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  primaryLabel,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
