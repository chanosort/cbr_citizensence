import 'dart:async';
import 'dart:math' as math;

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

  static String newAccountFlagKey(int userId, UserRole role) =>
      'tour_new_account_${userId}_${role.name}';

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
  /// Returns whether the tour opened and calls [onClosed] after it is dismissed.
  /// Skips any step whose target [GlobalKey] is not currently mounted.
  static Future<bool> startIfNeeded(
    BuildContext context, {
    required String flagKey,
    required List<TourTargetSpec> specs,
    String? newAccountFlagKey,
    bool force = false,
    VoidCallback? onClosed,
  }) async {
    if (!force && await hasSeen(flagKey)) return false;
    if (!force && newAccountFlagKey != null && !await hasSeen(newAccountFlagKey)) {
      return false;
    }
    if (!context.mounted) return false;

    // Keep only targets whose widget is currently mounted with a render box.
    final mountedSpecs = specs.where((s) {
      final ctx = s.key.currentContext;
      if (ctx == null || !ctx.mounted) return false;
      final ro = ctx.findRenderObject();
      return ro is RenderBox && ro.hasSize;
    }).toList();

    if (mountedSpecs.isEmpty) return false;

    // Scroll the first target into view (alignment ~0.25 leaves room below).
    await _ensureVisible(mountedSpecs.first.key);
    if (!context.mounted) return false;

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
              align: ContentAlign.custom,
              padding: EdgeInsets.zero,
              customPosition: CustomTargetContentPosition(
                top: 0,
                bottom: 0,
                left: 0,
                right: 0,
              ),
              builder: (ctx, controller) => _PositionedTourBubble(
                targetKey: spec.key,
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

    void completeTour() {
      markSeen(flagKey);
      // The coach removes its overlay right after this callback returns.
      if (onClosed != null) scheduleMicrotask(onClosed);
    }

    final coach = TutorialCoachMark(
      targets: targets,
      colorShadow: _navy,
      opacityShadow: 0.84,
      hideSkip: true,
      paddingFocus: 8,
      onFinish: completeTour,
      onSkip: () {
        completeTour();
        return true;
      },
    );

    // Treat the automatic tour as seen once it opens. If the user logs out or
    // closes the app before finishing, don't launch it automatically again.
    // The help icon can still replay it with force: true.
    await markSeen(flagKey);
    if (!context.mounted) return false;
    coach.show(context: context);
    return true;
  }

  static Future<void> _ensureVisible(GlobalKey key) async {
    final ctx = key.currentContext;
    if (ctx == null || !ctx.mounted) return;
    try {
      await Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeInOut,
        alignment: 0.25,
      );
    } catch (_) {
      // Target may not be inside a Scrollable; ignore safely.
    }
  }
}

/// Computes responsive horizontal/vertical placement inside SafeArea on every
/// build (including window resize and orientation change).
class _PositionedTourBubble extends StatelessWidget {
  const _PositionedTourBubble({
    required this.targetKey,
    required this.title,
    required this.description,
    required this.stepCounter,
    required this.primaryLabel,
    required this.onPrimary,
    required this.onSkip,
  });

  final GlobalKey targetKey;
  final String title;
  final String description;
  final String stepCounter;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final screenW = mq.size.width;
    final screenH = mq.size.height;
    final safeTop = mq.padding.top + 12.0;
    final safeBottom = math.max(mq.padding.bottom, mq.viewInsets.bottom) + 16.0;
    final safeH = math.max(140.0, screenH - safeTop - safeBottom);

    final bubbleW = math.min(screenW - 32.0, 360.0).clamp(180.0, 360.0);
    final textScale = mq.textScaler.scale(1.0).clamp(1.0, 1.3);
    final maxAllowedH = math.min(safeH, math.max(200.0, screenH * 0.60));
    final estimatedBubbleH = math.min(230.0 * textScale, maxAllowedH);

    Rect? targetRect;
    final ctx = targetKey.currentContext;
    if (ctx != null && ctx.mounted) {
      final ro = ctx.findRenderObject();
      if (ro is RenderBox && ro.hasSize) {
        final topLeft = ro.localToGlobal(Offset.zero);
        targetRect = topLeft & ro.size;
      }
    }

    // Horizontal alignment: near target on desktop, centered on phones, clamped to >= 16px margin.
    final double rawLeft = (screenW >= 720 && targetRect != null)
        ? targetRect.left
        : (screenW - bubbleW) / 2.0;
    final maxLeft = math.max(16.0, screenW - bubbleW - 16.0);
    final left = rawLeft.clamp(16.0, maxLeft);

    // Vertical placement: default below target (+12px gap); else above; else pin to bottom SafeArea.
    double? topPos;
    double? bottomPos;
    double bubbleMaxH = maxAllowedH;

    if (targetRect != null) {
      final belowTop = targetRect.bottom + 12.0;
      final spaceBelow = (screenH - safeBottom) - belowTop;
      final spaceAbove = (targetRect.top - 12.0) - safeTop;

      if (spaceBelow >= estimatedBubbleH) {
        topPos = belowTop.clamp(safeTop, math.max(safeTop, screenH - safeBottom - 120.0));
        bubbleMaxH = math.min(spaceBelow, maxAllowedH);
      } else if (spaceAbove >= estimatedBubbleH) {
        bottomPos = (screenH - (targetRect.top - 12.0)).clamp(safeBottom, screenH - safeTop - 120.0);
        bubbleMaxH = math.min(spaceAbove, maxAllowedH);
      } else {
        bottomPos = safeBottom;
        bubbleMaxH = maxAllowedH;
      }
    } else {
      bottomPos = safeBottom;
    }

    return SizedBox(
      width: screenW,
      height: screenH,
      child: Stack(
        children: [
          Positioned(
            left: left,
            top: topPos,
            bottom: bottomPos,
            width: bubbleW,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 360,
                maxHeight: math.max(120.0, bubbleMaxH),
              ),
              child: _TourBubble(
                title: title,
                description: description,
                stepCounter: stepCounter,
                primaryLabel: primaryLabel,
                onPrimary: onPrimary,
                onSkip: onSkip,
              ),
            ),
          ),
        ],
      ),
    );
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
    return Material(
      color: Colors.transparent,
      child: Container(
        key: const ValueKey('tour_bubble_card'),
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
            const SizedBox(height: 6),
            Flexible(
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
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
