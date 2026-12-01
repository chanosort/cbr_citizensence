import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Small (?) help icon that shows a plain-language tooltip on tap/hover,
/// with Semantics for screen-reader accessibility on mobile and web.
class HelpTip extends StatelessWidget {
  const HelpTip({
    super.key,
    required this.message,
    this.semanticLabel,
    this.size = 16,
  });

  final String message;
  final String? semanticLabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel ?? 'Help: $message',
      button: true,
      child: Tooltip(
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
          padding: const EdgeInsets.all(4),
          child: Icon(
            Icons.help_outline_rounded,
            size: size,
            color: context.mutedCol,
          ),
        ),
      ),
    );
  }
}
