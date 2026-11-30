import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Small (?) help icon that shows a tooltip on tap (mobile) and hover (desktop).
class HelpTip extends StatelessWidget {
  const HelpTip({
    super.key,
    required this.message,
    this.size = 16,
  });

  final String message;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.tap,
      preferBelow: false,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      textStyle: const TextStyle(fontSize: 12.5, color: Colors.white, height: 1.35),
      decoration: BoxDecoration(
        color: AppColors.navyDark.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Icon(
          Icons.help_outline_rounded,
          size: size,
          color: context.mutedCol,
        ),
      ),
    );
  }
}
