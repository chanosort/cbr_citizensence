import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../models/models.dart';

extension PriorityUi on Priority {
  String get label => switch (this) {
        Priority.low => 'Low',
        Priority.medium => 'Medium',
        Priority.high => 'High',
        Priority.critical => 'Critical',
      };

  Color get color => switch (this) {
        Priority.low => AppColors.forest,
        Priority.medium => const Color(0xFFC99A0B),
        Priority.high => const Color(0xFFEF7D1A),
        Priority.critical => AppColors.star,
      };

  Color adaptiveColor(bool isDark) => switch (this) {
        Priority.low => isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
        Priority.medium => isDark ? const Color(0xFFFACC15) : const Color(0xFF9A6700),
        Priority.high => isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C),
        Priority.critical => isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
      };

  int get level => index + 1;

  String get blurb => switch (this) {
        Priority.low => 'Routine concern. It will be handled in the regular queue.',
        Priority.medium => 'Needs attention soon. Staff will review it after urgent cases.',
        Priority.high => 'Urgent. This is moved up the staff queue.',
        Priority.critical =>
          'Possible emergency. For life-threatening situations, also call 911.',
      };
}

class PriorityChip extends StatelessWidget {
  const PriorityChip(this.priority, {super.key});
  final Priority priority;

  @override
  Widget build(BuildContext context) {
    final c = priority.adaptiveColor(context.isDark);
    return Tooltip(
      message: '${priority.label} priority: ${priority.blurb}',
      triggerMode: TooltipTriggerMode.tap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: c.withValues(alpha: context.isDark ? 0.16 : 0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.withValues(alpha: 0.5)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              priority.label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Four-step bar: Low / Medium / High / Critical.
class PriorityMeter extends StatelessWidget {
  const PriorityMeter({super.key, this.priority});
  final Priority? priority;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final level = priority?.level ?? 0;
    final color = priority?.adaptiveColor(isDark) ?? context.borderCol;
    return Column(children: [
      Row(
        children: List.generate(4, (i) {
          return Expanded(
            child: Container(
              height: 10,
              margin: EdgeInsets.only(right: i == 3 ? 0 : 4),
              decoration: BoxDecoration(
                color: i < level ? color : context.borderCol,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          );
        }),
      ),
      const SizedBox(height: 6),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in Priority.values)
            Expanded(
              child: Text(
                p.label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: p == priority
                      ? p.adaptiveColor(isDark)
                      : context.mutedCol,
                  fontWeight: p == priority ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    ]);
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key, this.staffView = false});
  final ComplaintStatus status;
  final bool staffView;

  String get _tooltip => staffView && status == ComplaintStatus.reviewed
      ? 'The office has recorded an update for this complaint.'
      : staffView && status == ComplaintStatus.flagged
          ? 'This complaint is temporarily on hold.'
          : staffView && status == ComplaintStatus.needsReview
              ? 'This complaint is waiting for routing.'
              : switch (status) {
        ComplaintStatus.submitted => 'Submitted: Your complaint has been filed and is awaiting office receipt.',
        ComplaintStatus.received => 'Received: The assigned city office has received your complaint.',
        ComplaintStatus.reviewed => 'Reviewed: Staff has reviewed the details of your complaint.',
        ComplaintStatus.inProgress => 'In Progress: Action is currently underway to address this issue.',
        ComplaintStatus.resolved => 'Resolved: The office has completed action on this complaint.',
        ComplaintStatus.closed => 'Closed: This complaint case has been finalized.',
        ComplaintStatus.flagged => 'Flagged: Marked by the system or staff for further verification.',
        ComplaintStatus.needsReview => 'Needs Review: Pending manual review by city administrators.',
      };

  String get _label => staffView
      ? switch (status) {
          ComplaintStatus.reviewed => 'Office updated',
          ComplaintStatus.flagged => 'On hold',
          ComplaintStatus.needsReview => 'Pending routing',
          _ => status.label,
        }
      : status.label;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final Color c;
    final bool filled;
    switch (status) {
      case ComplaintStatus.submitted:
      case ComplaintStatus.received:
        c = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1);
        filled = false;
      case ComplaintStatus.reviewed:
        c = isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8);
        filled = false;
      case ComplaintStatus.inProgress:
        c = isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C);
        filled = false;
      case ComplaintStatus.resolved:
      case ComplaintStatus.closed:
        c = const Color(0xFF15803D);
        filled = true;
      case ComplaintStatus.flagged:
        c = const Color(0xFFC62828);
        filled = true;
      case ComplaintStatus.needsReview:
        c = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
        filled = false;
    }
    return Tooltip(
      message: _tooltip,
      triggerMode: TooltipTriggerMode.tap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: filled ? c : c.withValues(alpha: isDark ? 0.14 : 0.06),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c, width: 1.2),
        ),
        child: Text(_label,
            style: TextStyle(
                color: filled ? Colors.white : c,
                fontWeight: FontWeight.w700,
                fontSize: 11.5)),
      ),
    );
  }
}

/// Horizontal bars for report breakdowns.
class BarList extends StatelessWidget {
  const BarList({super.key, required this.items, this.color});
  final List<(String, int, Color?)> items;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text('No data for these filters.', style: TextStyle(color: context.mutedCol)),
      );
    }
    final peak = items.map((e) => e.$2).fold<int>(1, (a, b) => b > a ? b : a);
    final barFallback = color ?? context.accentCol;
    return Column(children: [
      for (final it in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(children: [
            Row(children: [
              Expanded(child: Text(it.$1, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
              Text('${it.$2}', style: TextStyle(color: context.mutedCol, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: it.$2 / peak,
                minHeight: 8,
                backgroundColor: context.borderCol,
                color: it.$3 ?? barFallback,
              ),
            ),
          ]),
        ),
    ]);
  }
}
