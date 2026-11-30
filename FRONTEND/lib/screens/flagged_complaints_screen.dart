import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/constants.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../widgets/app_shell.dart';
import '../widgets/auth_layout.dart' show MessageBanner;
import '../widgets/chips.dart';

/// Admin-only moderation screen for flagged & needs_review complaints.
class FlaggedComplaintsScreen extends StatefulWidget {
  const FlaggedComplaintsScreen({super.key});

  @override
  State<FlaggedComplaintsScreen> createState() => _FlaggedComplaintsScreenState();
}

class _FlaggedComplaintsScreenState extends State<FlaggedComplaintsScreen> {
  List<FlaggedComplaint> _items = const [];
  bool _loading = true;
  String? _error;
  String? _banner;
  final Set<int> _busyIds = <int>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool quiet = false}) async {
    final api = context.read<ApiService>();
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final list = await api.listFlaggedComplaints();
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.displayMessage;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load flagged complaints. Please try again.';
        _loading = false;
      });
    }
  }

  Future<void> _approveFlag(FlaggedComplaint item) async {
    final noteCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Approve flag & close?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Complaint #${item.id} ("${item.title}") will be marked closed as invalid.'),
            const SizedBox(height: 12),
            TextField(
              controller: noteCtrl,
              maxLength: 500,
              minLines: 2,
              maxLines: 3,
              autofillHints: const [],
              decoration: const InputDecoration(
                labelText: 'Admin note (optional)',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm close'),
          ),
        ],
      ),
    );
    final note = noteCtrl.text.trim();
    noteCtrl.dispose();
    if (confirmed != true || !mounted) return;

    await _runReview(
      id: item.id,
      action: 'approve',
      note: note.isEmpty ? null : note,
      successMsg: 'Complaint #${item.id} flag approved and closed.',
    );
  }

  Future<void> _rejectFlag(FlaggedComplaint item) async {
    int selectedCategory = item.categoryId > 0 ? item.categoryId : kCategories.first.id;
    int primaryOffice = item.officeId > 0 ? item.officeId : categoryById(selectedCategory).officeId;
    final Set<int> coOffices = item.assignedOffices
        .map((a) => a.officeId)
        .where((id) => id != primaryOffice)
        .toSet();

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: ctx.cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Reject flag & route to offices', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Choose the category and offices for complaint #${item.id}.'),
                const SizedBox(height: 14),
                DropdownButtonFormField<int>(
                  initialValue: selectedCategory,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: kCategories
                      .map((cat) => DropdownMenuItem(value: cat.id, child: Text(cat.name, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setDialogState(() {
                      selectedCategory = v;
                      primaryOffice = categoryById(v).officeId;
                      coOffices.remove(primaryOffice);
                    });
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: primaryOffice,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Primary office'),
                  items: kOffices
                      .map((o) => DropdownMenuItem(value: o.id, child: Text(o.name, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setDialogState(() {
                      primaryOffice = v;
                      coOffices.remove(primaryOffice);
                    });
                  },
                ),
                const SizedBox(height: 12),
                const Text('Co-assigned offices (optional)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.muted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final o in kOffices)
                      if (o.id != primaryOffice)
                        FilterChip(
                          label: Text(o.shortName, style: const TextStyle(fontSize: 12)),
                          selected: coOffices.contains(o.id),
                          onSelected: (sel) {
                            setDialogState(() {
                              if (sel) {
                                coOffices.add(o.id);
                              } else {
                                coOffices.remove(o.id);
                              }
                            });
                          },
                        ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop({
                'category_id': selectedCategory,
                'office_ids': <int>[primaryOffice, ...coOffices],
              }),
              child: const Text('Route complaint'),
            ),
          ],
        ),
      ),
    );

    if (result == null || !mounted) return;
    await _runReview(
      id: item.id,
      action: 'reject',
      categoryId: result['category_id'] as int,
      officeIds: (result['office_ids'] as List).cast<int>(),
      successMsg: 'Flag rejected on #${item.id}; complaint routed to selected offices.',
    );
  }

  Future<void> _runReview({
    required int id,
    required String action,
    int? categoryId,
    List<int>? officeIds,
    String? note,
    required String successMsg,
  }) async {
    final api = context.read<ApiService>();
    setState(() {
      _busyIds.add(id);
      _error = null;
      _banner = null;
    });
    try {
      await api.reviewFlaggedComplaint(
        id: id,
        action: action,
        categoryId: categoryId,
        officeIds: officeIds,
        note: note,
      );
      if (!mounted) return;
      setState(() {
        _busyIds.remove(id);
        _banner = successMsg;
      });
      await _load(quiet: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busyIds.remove(id);
        _error = e.displayMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busyIds.remove(id);
        _error = 'Action failed. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && _items.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.error_outline_rounded, size: 42, color: context.mutedCol),
            const SizedBox(height: 10),
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry'),
            ),
          ]),
        ),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Row(children: [
            const Expanded(
              child: Text(
                'Flagged & Pending-Review Complaints',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
          ]),
          const SizedBox(height: 6),
          Text(
            'Review complaints flagged as prohibited/spam or low-confidence before routing them to offices.',
            style: TextStyle(color: context.mutedCol, fontSize: 13.5),
          ),
          if (_banner != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.forest.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.forest.withValues(alpha: 0.35)),
              ),
              child: Row(children: [
                const Icon(Icons.check_circle_rounded, color: AppColors.forest, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text(_banner!, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
              ]),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            MessageBanner(message: _error!),
          ],
          const SizedBox(height: 16),
          if (_items.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: context.cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: context.borderCol),
              ),
              child: Column(children: [
                const Icon(Icons.verified_outlined, size: 42, color: AppColors.forest),
                const SizedBox(height: 10),
                const Text('No flagged or pending-review complaints', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 4),
                Text('All incoming complaints are currently cleared or routed.', style: TextStyle(color: context.mutedCol)),
              ]),
            )
          else
            for (final item in _items) ...[
              _FlaggedCard(
                item: item,
                busy: _busyIds.contains(item.id),
                onOpen: () => context.go('/complaints/${item.id}'),
                onApprove: () => _approveFlag(item),
                onReject: () => _rejectFlag(item),
              ),
              const SizedBox(height: 14),
            ],
        ],
      );
    }

    return AppShell(title: 'Flagged / Review', activeLabel: 'Flagged / Review', child: body);
  }
}

class _FlaggedCard extends StatelessWidget {
  const _FlaggedCard({
    required this.item,
    required this.busy,
    required this.onOpen,
    required this.onApprove,
    required this.onReject,
  });

  final FlaggedComplaint item;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final chipStatus = item.flagged
        ? ComplaintStatus.flagged
        : item.needsReview
            ? ComplaintStatus.needsReview
            : statusFrom(item.status);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderCol),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StatusChip(chipStatus),
            Text('#${item.id}', style: TextStyle(color: context.mutedCol, fontWeight: FontWeight.w700, fontSize: 12.5)),
            Text('· ${fmtDate(item.createdAt)}', style: TextStyle(color: context.mutedCol, fontSize: 12.5)),
            if (item.citizenName.isNotEmpty)
              Text('· By ${item.citizenName}', style: TextStyle(color: context.mutedCol, fontSize: 12.5)),
          ],
        ),
        const SizedBox(height: 10),
        InkWell(
          onTap: onOpen,
          child: Text(
            item.title,
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: context.accentCol),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          item.description,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(height: 1.45, fontSize: 13.5),
        ),
        if (item.flagReason != null && item.flagReason!.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFD32F2F).withValues(alpha: context.isDark ? 0.16 : 0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFD32F2F).withValues(alpha: 0.35)),
            ),
            child: Text(
              'Flag reason: ${item.flagReason!.trim()}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: context.isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB71C1C),
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD32F2F)),
              onPressed: busy ? null : onApprove,
              icon: busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.block_rounded, size: 17),
              label: const Text('Approve flag (close as invalid)'),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : onReject,
              icon: const Icon(Icons.route_rounded, size: 17),
              label: const Text('Reject flag (route to offices)'),
            ),
            TextButton(
              onPressed: onOpen,
              child: const Text('View full complaint'),
            ),
          ],
        ),
      ]),
    );
  }
}
