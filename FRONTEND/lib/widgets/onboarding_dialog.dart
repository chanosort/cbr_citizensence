import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme.dart';

const _kOnboardingKey = 'citizensense_onboarding_seen';

/// Shows a first-time onboarding guide dialog for citizens if they haven't seen it yet.
Future<void> showCitizenOnboardingIfNeeded(BuildContext context) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_kOnboardingKey) == true) return;
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => const _OnboardingDialog(),
    );
    await prefs.setBool(_kOnboardingKey, true);
  } catch (_) {
    // Ignore SharedPreferences failures gracefully.
  }
}

class _OnboardingDialog extends StatelessWidget {
  const _OnboardingDialog();

  @override
  Widget build(BuildContext context) {
    final steps = [
      (
        icon: Icons.edit_document,
        color: context.accentCol,
        title: '1. Submit a Complaint',
        desc: 'Describe your concern and our AI will suggest the right category, priority, and city office.',
      ),
      (
        icon: Icons.track_changes_rounded,
        color: AppColors.forest,
        title: '2. Track Your Complaints',
        desc: 'Follow real-time status updates from Submitted through In Progress to Resolved.',
      ),
      (
        icon: Icons.notifications_active_outlined,
        color: const Color(0xFFEF9F1A),
        title: '3. Check Notifications',
        desc: 'Open Settings → Notifications anytime to see replies, follow-ups, and city announcements.',
      ),
      (
        icon: Icons.tune_rounded,
        color: AppColors.seal,
        title: '4. Adjust Settings',
        desc: 'Update your email, change your password, or toggle Dark Mode in Settings.',
      ),
    ];

    return AlertDialog(
      backgroundColor: context.cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: context.panelBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.waving_hand_rounded, color: context.accentCol, size: 22),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Welcome to CitizenSense',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Here is a quick guide to get started:',
                style: TextStyle(color: context.mutedCol, fontSize: 13.5),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < steps.length; i++) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.panelBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.borderCol),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: steps[i].color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(steps[i].icon, color: steps[i].color, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              steps[i].title,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              steps[i].desc,
                              style: TextStyle(color: context.mutedCol, fontSize: 12.5, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < steps.length - 1) const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Got it, let\'s start'),
          ),
        ),
      ],
    );
  }
}
