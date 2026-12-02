import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/theme.dart';
import '../models/models.dart';
import 'chips.dart';
import 'help_tip.dart';

/// "ML Classification Result Card" from Activity 6: category, sentiment,
/// priority, confidence, and the office the complaint will go to.
class ClassificationCard extends StatelessWidget {
  const ClassificationCard({
    super.key,
    required this.hasCategory,
    required this.loading,
    this.result,
    this.error,
    this.title = 'Priority check',
  });
  final String title;
  final bool hasCategory;
  final bool loading;
  final Classification? result;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final r = result;
    Widget content;
    if (r != null && (r.isJoke || r.triageStatus == 'REJECTED')) {
      content = _JokeWarning(
        reason: r.jokeReason.isNotEmpty ? r.jokeReason : r.userFeedbackMessage,
        words: r.jokeWords,
      );
    } else if (!hasCategory) {
      content = const _Idle();
    } else if (error != null && r == null) {
      content = const _Notice(
        icon: Icons.cloud_off_rounded,
        text: 'Could not rate the priority right now. You can still submit; the server will classify it.',
      );
    } else if (r == null) {
      content = const _Analyzing();
    } else {
      content = _Result(r: r, loading: loading);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderCol),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: context.panelBg, borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.auto_awesome_rounded, size: 18, color: context.accentCol),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(children: [
              Flexible(
                child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 6),
              const HelpTip(
                message: 'Priority: how urgent your concern is. The system suggests it automatically, so you don\'t need to choose.',
              ),
            ]),
          ),
          if (loading && r != null)
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 16),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: KeyedSubtree(
            key: ValueKey('${hasCategory}_${r?.triageStatus}_${r?.priority.name}_${r == null ? loading : false}'),
            child: content,
          ),
        ),
      ]),
    );
  }
}

class _Idle extends StatelessWidget {
  const _Idle();

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Choose a category and the system rates how urgent your complaint is, right away.',
            style: TextStyle(color: context.mutedCol, height: 1.45)),
        const SizedBox(height: 18),
        const PriorityMeter(),
      ]);
}

class _Analyzing extends StatelessWidget {
  const _Analyzing();

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Analyzing your complaint…', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        LinearProgressIndicator(minHeight: 6, color: context.accentCol, backgroundColor: context.borderCol),
      ]);
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: context.mutedCol, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: context.mutedCol, height: 1.45))),
      ]);
}

class _Result extends StatelessWidget {
  const _Result({required this.r, required this.loading});
  final Classification r;
  final bool loading;

  IconData get _sentimentIcon => switch (r.sentiment) {
        'negative' => Icons.sentiment_dissatisfied_rounded,
        'positive' => Icons.sentiment_satisfied_alt_rounded,
        _ => Icons.sentiment_neutral_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final p = r.priority;
    final office = r.officeId == null ? null : officeById(r.officeId!);
    return Opacity(
      opacity: loading ? 0.55 : 1,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(p.label, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: p.color)),
            Text('priority', style: TextStyle(color: context.mutedCol, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 12),
        PriorityMeter(priority: p),
        const SizedBox(height: 12),
        Text(p.blurb, style: const TextStyle(height: 1.45)),
        const SizedBox(height: 16),
        Divider(color: context.borderCol, height: 1),
        const SizedBox(height: 14),
        _Row(label: 'Category', child: Text(r.category, style: const TextStyle(fontWeight: FontWeight.w700))),
        _Row(
          label: 'Sentiment',
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(_sentimentIcon, size: 18, color: context.accentCol),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                r.sentiment[0].toUpperCase() + r.sentiment.substring(1),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ]),
        ),
        _Row(
          label: 'Confidence',
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: SizedBox(
                width: 70,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: r.confidence,
                    minHeight: 6,
                    color: context.accentCol,
                    backgroundColor: context.borderCol,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('${(r.confidence * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
        ),
        if (office != null)
          _Row(label: 'Suggested office', child: Text(office.shortName, style: const TextStyle(fontWeight: FontWeight.w700))),
        if (r.categoryOnly) ...[
          const SizedBox(height: 10),
          const _Notice(
            icon: Icons.edit_note_rounded,
            text: 'Based on the category only. Describe the problem for a more accurate rating.',
          ),
        ] else if (r.keywords.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Picked up from your description', style: TextStyle(color: context.mutedCol, fontSize: 12)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in r.keywords)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: context.panelBg, borderRadius: BorderRadius.circular(14)),
                child: Text(k, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.accentCol)),
              ),
          ]),
        ],
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: context.mutedCol, fontSize: 13))),
          Flexible(child: Align(alignment: Alignment.centerRight, child: child)),
        ]),
      );
}

class _JokeWarning extends StatelessWidget {
  const _JokeWarning({required this.reason, required this.words});
  final String reason;
  final List<String> words;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final bg = isDark ? const Color(0xFF450A0A) : const Color(0xFFFEF2F2);
    final border = isDark ? const Color(0xFF991B1B) : const Color(0xFFFECACA);
    final chipBg = isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFEE2E2);
    final chipBorder = isDark ? const Color(0xFFB91C1C) : const Color(0xFFFCA5A5);
    final titleCol = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626);
    final bodyCol = isDark ? const Color(0xFFFECACA) : const Color(0xFF991B1B);
    final subCol = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.warning_amber_rounded, color: titleCol, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Invalid Complaint Detected',
              style: TextStyle(
                color: titleCol,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Text(
          reason.isNotEmpty
              ? '$reason Please provide a real city service concern.'
              : words.isNotEmpty
                  ? 'The word/phrase ${words.map((w) => '"$w"').join(', ')} you typed belongs to the Joke / Spam category. Please provide a real description of your concern.'
                  : 'This does not appear to be a legitimate complaint. Please provide a real description of your concern.',
          style: TextStyle(color: bodyCol, fontSize: 13, height: 1.45),
        ),
        if (words.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Words captured:', style: TextStyle(color: subCol, fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final w in words)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: chipBorder),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.flag_rounded, size: 13, color: titleCol),
                  const SizedBox(width: 4),
                  Text(
                    '"$w"',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: titleCol,
                    ),
                  ),
                ]),
              ),
          ]),
        ],
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: chipBg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            Icon(Icons.info_outline_rounded, size: 14, color: subCol),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                reason,
                style: TextStyle(fontSize: 11.5, color: subCol, fontStyle: FontStyle.italic),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Text(
          '⚠ You cannot submit this complaint.',
          style: TextStyle(color: titleCol, fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ]),
    );
  }
}
