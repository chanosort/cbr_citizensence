import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/constants.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../providers/dashboard_provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../widgets/app_shell.dart';
import '../widgets/auth_layout.dart' show MessageBanner, showCenterPromptDialog;
import '../widgets/chips.dart';
import '../widgets/classification_card.dart';
import '../widgets/help_tip.dart';

/// Complaint details + status timeline + staff responses.
/// Office staff of the assigned office also get the status-update form (EP-07).
class ComplaintDetailScreen extends StatefulWidget {
  const ComplaintDetailScreen({super.key, required this.id});
  final int id;

  @override
  State<ComplaintDetailScreen> createState() => _ComplaintDetailScreenState();
}

class _ComplaintDetailScreenState extends State<ComplaintDetailScreen> {
  ComplaintDetail? _d;
  String? _error;
  bool _loading = true;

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
      final d = await api.getComplaint(widget.id);
      if (!mounted) return;
      setState(() {
        _d = d;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load this complaint. Please try again.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final role = user?.role ?? UserRole.citizen;

    Widget body;
    if (_loading && _d == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && _d == null) {
      body = Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.search_off_rounded, size: 40, color: context.mutedCol),
          const SizedBox(height: 10),
          Text(_error!, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: () => context.go(role.listRoute),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('Back to ${role.listLabel}'),
            ),
          ),
        ]),
      );
    } else {
      final d = _d!;
      final canUpdate = role == UserRole.admin ||
          (role == UserRole.staff &&
              (user?.officeId == d.complaint.officeId ||
                  d.complaint.coOfficeIds.contains(user?.officeId) ||
                  d.assignedOffices.any((a) => a.officeId == user?.officeId)));
      body = LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 980;
        final main = _Main(
          d: d,
          showCitizen: role != UserRole.citizen,
          role: role,
          myOfficeId: user?.officeId,
        );
        final side = Column(children: [
          ClassificationCard(
            title: 'ML classification',
            hasCategory: true,
            loading: false,
            result: Classification(
              category: categoryById(d.complaint.categoryId).name,
              sentiment: d.complaint.sentiment,
              priority: d.complaint.priority,
              confidence: d.confidence,
              officeId: d.complaint.officeId,
              coOfficeIds: d.complaint.coOfficeIds,
              keywords: d.keywords,
            ),
          ),
          if (canUpdate && !d.complaint.flagged) ...[
            const SizedBox(height: 18),
            _OfficeRespondCard(
              d: d,
              role: role,
              myOfficeId: user?.officeId,
              onDone: () => _load(quiet: true),
            ),
            const SizedBox(height: 18),
            _ReclassifyCard(
              d: d,
              onDone: () => _load(quiet: true),
            ),
            const SizedBox(height: 18),
            _UpdateCard(d: d, role: role, onDone: () => _load(quiet: true)),
          ],
          if (role == UserRole.citizen || d.complaint.rating != null) ...[
            const SizedBox(height: 18),
            _FeedbackCard(
              complaint: d.complaint,
              canRate: role == UserRole.citizen,
              onDone: () => _load(quiet: true),
            ),
          ],
        ]);
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.go(role.listRoute),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: Text('Back to ${role.listLabel}'),
              ),
            ),
            const SizedBox(height: 6),
            if (wide)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 6, child: main),
                const SizedBox(width: 20),
                Expanded(flex: 4, child: side),
              ])
            else ...[main, const SizedBox(height: 18), side],
          ],
        );
      });
    }
    final isCitizen = user?.role == UserRole.citizen;
    return AppShell(
      title: isCitizen ? 'Complaint Details' : 'Complaint #${widget.id}',
      activeLabel: role.listLabel,
      child: body,
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: context.cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.borderCol),
        ),
        child: child,
      );
}

class _Main extends StatelessWidget {
  const _Main({
    required this.d,
    required this.showCitizen,
    required this.role,
    this.myOfficeId,
  });
  final ComplaintDetail d;
  final bool showCitizen;
  final UserRole role;
  final int? myOfficeId;

  List<AssignedOffice> _effectiveOffices() {
    if (d.assignedOffices.isNotEmpty) return d.assignedOffices;
    final c = d.complaint;
    if (c.flagged || c.needsReview) return const [];
    final ids = <int>[
      c.officeId,
      ...c.coOfficeIds.where((id) => id != c.officeId)
    ];
    return ids
        .map((id) => AssignedOffice(officeId: id, status: c.status.apiName))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = d.complaint;
    final offices = _effectiveOffices();
    final visibleOffices = role == UserRole.staff && myOfficeId != null
        ? offices.where((o) => o.officeId == myOfficeId).toList()
        : offices;
    final otherOffices = role == UserRole.staff && myOfficeId != null
        ? offices.where((o) => o.officeId != myOfficeId).toList()
        : const <AssignedOffice>[];

    Widget kv(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 110,
                child: Text(k,
                    style: TextStyle(color: context.mutedCol, fontSize: 13))),
            Expanded(
                child: Text(v,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13.5))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (c.flagged || c.needsReview) ...[
        _ReviewNoticeBanner(c: c, role: role),
        const SizedBox(height: 16),
      ],
      _Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PriorityChip(c.priority),
              StatusChip(c.status, staffView: role == UserRole.staff),
              const HelpTip(
                message:
                    'Priority shows urgency; Status shows where your complaint is from Submitted to Resolved.',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(c.title,
              style: const TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w800, height: 1.25)),
          const SizedBox(height: 16),
          kv('Category', categoryById(c.categoryId).name),
          kv(
            'Sent to',
            c.flagged && offices.isEmpty
                ? 'Unassigned / Pending review'
                : offices.map((o) => officeById(o.officeId).name).join(', '),
          ),
          kv('Location', d.locationName.isEmpty ? '—' : d.locationName),
          kv('Submitted', fmtDate(c.createdAt)),
          if (showCitizen && c.citizenName.isNotEmpty)
            kv('Filed by', c.citizenName),
          Divider(color: context.borderCol, height: 28),
          const Text('Description',
              style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
              c.description.isEmpty
                  ? 'No description provided.'
                  : c.description,
              style: const TextStyle(height: 1.5)),
          if (c.hasAttachment) ...[
            Divider(color: context.borderCol, height: 28),
            _VerificationPhotoCard(c: c),
          ],
        ]),
      ),
      if (!c.flagged && offices.isNotEmpty) ...[
        const SizedBox(height: 18),
        _Box(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    role == UserRole.staff
                        ? 'Your office assignment & responses'
                        : 'Assigned offices & responses',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                if (offices.length > 1)
                  Text(
                    '${offices.where((o) => o.status == 'resolved').length}/${offices.length} resolved',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: context.mutedCol),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            for (final ao in visibleOffices) ...[
              _OfficeResponseBlock(
                office: ao,
                responses: d.responses
                    .where((r) =>
                        r.officeId == ao.officeId ||
                        (r.officeId == null && ao.officeId == c.officeId))
                    .toList(),
              ),
              const SizedBox(height: 10),
            ],
            if (otherOffices.isNotEmpty) ...[
              Divider(color: context.borderCol, height: 20),
              Text('Other assigned offices',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: context.mutedCol)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final other in otherOffices)
                    _OfficeStatusPill(
                        officeId: other.officeId, status: other.status),
                ],
              ),
            ],
          ]),
        ),
      ] else if (!c.flagged) ...[
        const SizedBox(height: 18),
        _Box(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Responses from the office',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            if (d.responses.isEmpty)
              Text(
                  'No response yet. You will be notified when the office replies.',
                  style: TextStyle(color: context.mutedCol))
            else
              for (final r in d.responses.reversed)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: context.panelBg,
                      borderRadius: BorderRadius.circular(14)),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.message, style: const TextStyle(height: 1.45)),
                        const SizedBox(height: 6),
                        Text('${r.staffName} · ${fmtDate(r.createdAt)}',
                            style: TextStyle(
                                color: context.mutedCol, fontSize: 12)),
                      ]),
                ),
          ]),
        ),
      ],
      const SizedBox(height: 18),
      _Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Text('Status history',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            SizedBox(width: 6),
            HelpTip(
              message:
                  'Shows every step your complaint has gone through, from filing to resolution.',
            ),
          ]),
          const SizedBox(height: 14),
          _Timeline(items: d.history.reversed.toList()),
        ]),
      ),
    ]);
  }
}

class _ReviewNoticeBanner extends StatelessWidget {
  const _ReviewNoticeBanner({required this.c, required this.role});
  final Complaint c;
  final UserRole role;

  @override
  Widget build(BuildContext context) {
    final isAdmin = role == UserRole.admin;
    final Color accent =
        c.flagged ? const Color(0xFFD32F2F) : const Color(0xFFEF6C00);
    final IconData icon =
        c.flagged ? Icons.flag_outlined : Icons.hourglass_top_rounded;

    final String title;
    final String body;
    if (role == UserRole.citizen) {
      // Citizens must NEVER see flag_reason or internal classifier details.
      title = c.flagged ? 'Under review' : 'Pending verification';
      body =
          'Your complaint is currently being reviewed by our team. We will notify you once it is processed.';
    } else if (isAdmin) {
      title = c.flagged ? 'Flagged complaint' : 'Needs admin review';
      body = (c.flagReason != null && c.flagReason!.trim().isNotEmpty)
          ? 'Reason: ${c.flagReason!.trim()}'
          : 'This complaint requires administrator review before routing.';
    } else {
      title = 'Pending review';
      body = 'This complaint has been queued for administrator review.';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: accent, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 14, color: accent)),
            const SizedBox(height: 4),
            Text(body, style: const TextStyle(fontSize: 13, height: 1.4)),
          ]),
        ),
      ]),
    );
  }
}

class _OfficeStatusPill extends StatelessWidget {
  const _OfficeStatusPill({required this.officeId, required this.status});
  final int officeId;
  final String status;

  @override
  Widget build(BuildContext context) {
    final resolved = status == 'resolved';
    final reviewed = status == 'reviewed';
    final inProgress = status == 'in_progress';
    final Color c = resolved
        ? AppColors.forest
        : reviewed
            ? const Color(0xFF1976D2)
            : inProgress
                ? const Color(0xFFEF7D1A)
                : AppColors.seal;
    final String label = resolved
        ? 'Resolved'
        : reviewed
            ? 'Reviewed'
            : inProgress
                ? 'In Progress'
                : 'Pending';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(
          resolved ? Icons.check_circle_rounded : Icons.schedule_rounded,
          size: 14,
          color: c,
        ),
        const SizedBox(width: 6),
        Text(
          '${officeById(officeId).shortName}: $label',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c),
        ),
      ]),
    );
  }
}

class _OfficeResponseBlock extends StatelessWidget {
  const _OfficeResponseBlock({required this.office, required this.responses});
  final AssignedOffice office;
  final List<ResponseEntry> responses;

  @override
  Widget build(BuildContext context) {
    final resolved = office.status == 'resolved';
    final reviewed = office.status == 'reviewed';
    final inProgress = office.status == 'in_progress';
    final Color badgeColor = resolved
        ? AppColors.forest
        : reviewed
            ? const Color(0xFF1976D2)
            : inProgress
                ? const Color(0xFFEF7D1A)
                : AppColors.seal;
    final String statusLabel = resolved
        ? 'Resolved'
        : reviewed
            ? 'Reviewed'
            : inProgress
                ? 'In Progress'
                : 'Pending';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.panelBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderCol),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
              officeById(office.officeId).name,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
            ),
            child: Text(
              statusLabel,
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: badgeColor),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        if (responses.isEmpty)
          Text(
            'No progress update from this office yet.',
            style: TextStyle(color: context.mutedCol, fontSize: 13),
          )
        else
          for (var i = 0; i < responses.length; i++) ...[
            if (i > 0) Divider(color: context.borderCol, height: 18),
            Text(responses[i].message, style: const TextStyle(height: 1.45)),
            const SizedBox(height: 4),
            Text(
              '${responses[i].staffName} · ${fmtDate(responses[i].createdAt)}',
              style: TextStyle(color: context.mutedCol, fontSize: 12),
            ),
          ],
      ]),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.items});
  final List<HistoryEntry> items;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      for (var i = 0; i < items.length; i++)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 22,
              child: Column(children: [
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(
                    color: i == 0 ? context.accentCol : context.cardBg,
                    shape: BoxShape.circle,
                    border: Border.all(color: context.accentCol, width: 2),
                  ),
                ),
                if (i < items.length - 1)
                  Expanded(
                      child: Container(width: 2, color: context.borderCol)),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                          spacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            StatusChip(items[i].status),
                            Text(fmtDate(items[i].at),
                                style: TextStyle(
                                    color: context.mutedCol, fontSize: 12)),
                          ]),
                      if (items[i].note.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(items[i].note,
                            style: const TextStyle(height: 1.4)),
                      ],
                      if (items[i].by.isNotEmpty)
                        Text('by ${items[i].by}',
                            style: TextStyle(
                                color: context.mutedCol, fontSize: 12)),
                    ]),
              ),
            ),
          ]),
        ),
    ]);
  }
}

class _FeedbackCard extends StatefulWidget {
  const _FeedbackCard(
      {required this.complaint, required this.canRate, required this.onDone});
  final Complaint complaint;
  final bool canRate;
  final VoidCallback onDone;

  @override
  State<_FeedbackCard> createState() => _FeedbackCardState();
}

class _FeedbackCardState extends State<_FeedbackCard> {
  final _comment = TextEditingController();
  int _rating = 0;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _rating = widget.complaint.rating ?? 0;
    _comment.text = widget.complaint.feedbackComment ?? '';
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_rating < 1 || _rating > 5) {
      setState(() => _error = 'Please select a star rating (1 to 5).');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<ApiService>().submitComplaintFeedback(
            complaintId: widget.complaint.id,
            rating: _rating,
            comment: _comment.text.trim().isEmpty ? null : _comment.text.trim(),
          );
      if (!mounted) return;
      final dashboard = context.read<DashboardProvider>();
      await dashboard.load(forceClear: true);
      await dashboard.loadCitizenStats(forceClear: true);
      if (!mounted) return;
      setState(() => _saving = false);
      widget.onDone();
      await showCenterPromptDialog(
        context,
        title: 'Feedback Submitted',
        message: 'Thank you for rating this service ($_rating/5 stars).',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.displayMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not submit feedback. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.complaint;
    final isResolved = c.status == ComplaintStatus.resolved ||
        c.status == ComplaintStatus.closed;
    final alreadyRated = c.rating != null;

    return _Box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(children: [
            Icon(Icons.star_rate_rounded, color: AppColors.gold, size: 22),
            SizedBox(width: 6),
            Text('Citizen Feedback & Rating',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 10),
          if (alreadyRated) ...[
            Row(children: [
              for (var i = 1; i <= 5; i++)
                Icon(
                  i <= (c.rating ?? 0)
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  color: AppColors.gold,
                  size: 28,
                ),
              const SizedBox(width: 8),
              Text('${c.rating}/5',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15)),
            ]),
            if ((c.feedbackComment ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: context.panelBg,
                    borderRadius: BorderRadius.circular(12)),
                child: Text(c.feedbackComment!,
                    style: const TextStyle(height: 1.4)),
              ),
            ],
          ] else if (!isResolved) ...[
            Text(
              'You can rate and leave feedback once this complaint is Resolved or Closed.',
              style: TextStyle(color: context.mutedCol, fontSize: 13),
            ),
          ] else if (widget.canRate) ...[
            Text('How satisfied are you with the resolution?',
                style: TextStyle(color: context.mutedCol, fontSize: 13)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i star${i > 1 ? 's' : ''}',
                    onPressed:
                        _saving ? null : () => setState(() => _rating = i),
                    icon: Icon(
                      i <= _rating
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      color: AppColors.gold,
                      size: 32,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _comment,
              minLines: 2,
              maxLines: 4,
              maxLength: 400,
              autofillHints: const [],
              decoration: const InputDecoration(
                labelText: 'Feedback comment (optional)',
                hintText: 'Share your experience with the office response...',
                alignLabelWithHint: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              MessageBanner(message: _error!),
            ],
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: Colors.white))
                  : const Text('Submit Feedback'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Step 3: POST /api/complaints/{id}/respond.
/// Allows an assigned office (or admin) to submit a per-office response.
class _OfficeRespondCard extends StatefulWidget {
  const _OfficeRespondCard({
    required this.d,
    required this.role,
    required this.myOfficeId,
    required this.onDone,
  });
  final ComplaintDetail d;
  final UserRole role;
  final int? myOfficeId;
  final VoidCallback onDone;

  @override
  State<_OfficeRespondCard> createState() => _OfficeRespondCardState();
}

class _OfficeRespondCardState extends State<_OfficeRespondCard> {
  final _form = GlobalKey<FormState>();
  final _msg = TextEditingController();
  bool _resolved = false;
  bool _saving = false;
  String? _error;
  int? _selectedOfficeId;

  List<AssignedOffice> get _offices {
    if (widget.d.assignedOffices.isNotEmpty) return widget.d.assignedOffices;
    final c = widget.d.complaint;
    final ids = <int>[
      c.officeId,
      ...c.coOfficeIds.where((id) => id != c.officeId)
    ];
    return ids
        .map((id) => AssignedOffice(officeId: id, status: c.status.apiName))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _selectedOfficeId = widget.role == UserRole.staff
        ? widget.myOfficeId
        : widget.d.complaint.officeId;
    _resolved = widget.d.assignedOffices
        .any((o) => o.officeId == _selectedOfficeId && o.status == 'resolved');
  }

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final api = context.read<ApiService>();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await api.respondAsOffice(
        complaintId: widget.d.complaint.id,
        message: _msg.text.trim(),
        resolved: _resolved,
        officeId: widget.role == UserRole.admin ? _selectedOfficeId : null,
      );
      if (!mounted) return;
      _msg.clear();
      setState(() => _saving = false);
      widget.onDone();
      final allResolved = (res['all_offices_resolved'] as bool?) ?? false;
      final resolvedCount = (res['resolved_count'] as num?)?.toInt() ?? 1;
      final totalOffices = (res['total_offices'] as num?)?.toInt() ?? 1;
      final serverStatus = statusFrom(res['complaint_status'] as String?);
      if (mounted) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            icon: const Icon(Icons.check_circle_rounded,
                color: Color(0xFF2E7D32), size: 56),
            title: const Text('Office Response Saved',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            content: Text(
              allResolved
                  ? 'All assigned offices have submitted their own updates and marked their work resolved ($resolvedCount/$totalOffices). The complaint is now ${serverStatus.label}.'
                  : _resolved
                      ? 'Your office has marked its part resolved ($resolvedCount/$totalOffices offices resolved). The overall complaint remains ${serverStatus.label} until every assigned office resolves its part.'
                      : 'Your office progress update is saved separately and visible to the citizen. Overall status: ${serverStatus.label}.',
              textAlign: TextAlign.center,
              style: const TextStyle(height: 1.5),
            ),
            actionsAlignment: MainAxisAlignment.center,
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24),
                    child: Text('OK')),
              ),
            ],
          ),
        );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.displayMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Failed to submit office response. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final offices = _offices;
    final targetId = _selectedOfficeId ?? widget.d.complaint.officeId;
    final isClosed = widget.d.complaint.status == ComplaintStatus.closed;

    return _Box(
      child: Form(
        key: _form,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            widget.role == UserRole.staff
                ? 'Respond for ${officeById(targetId).shortName}'
                : 'Submit office response',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          if (isClosed)
            const Text('This complaint is closed.',
                style: TextStyle(color: AppColors.muted))
          else ...[
            if (widget.role == UserRole.admin && offices.length > 1) ...[
              DropdownButtonFormField<int>(
                initialValue: offices.any((o) => o.officeId == targetId)
                    ? targetId
                    : offices.first.officeId,
                isExpanded: true,
                decoration:
                    const InputDecoration(labelText: 'Responding office'),
                items: offices
                    .map((o) => DropdownMenuItem(
                          value: o.officeId,
                          child: Text(officeById(o.officeId).name,
                              overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) => setState(() {
                  _selectedOfficeId = v;
                  _resolved = widget.d.assignedOffices
                      .any((o) => o.officeId == v && o.status == 'resolved');
                }),
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _msg,
              minLines: 3,
              maxLines: 5,
              maxLength: 2000,
              autofillHints: const [],
              decoration: const InputDecoration(
                labelText: 'Progress update *',
                hintText:
                    'What has your office found or done? What happens next?',
                alignLabelWithHint: true,
              ),
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.length < 10) {
                  return 'Please describe the work or next step (at least 10 characters).';
                }
                if (t.length > 2000) {
                  return 'Keep the response under 2000 characters.';
                }
                return null;
              },
            ),
            CheckboxListTile(
              value: _resolved,
              onChanged: (v) => setState(() => _resolved = v ?? true),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text(
                  "Mark only my office's assigned work as resolved",
                  style: TextStyle(fontSize: 13.5)),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              MessageBanner(message: _error!),
            ],
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: Colors.white),
                    )
                  : const Text('Submit office response'),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Step 3: PATCH /api/complaints/{id}/reclassify.
/// Allows admin or assigned staff to correct category and main/co-assigned offices.
class _ReclassifyCard extends StatefulWidget {
  const _ReclassifyCard({required this.d, required this.onDone});
  final ComplaintDetail d;
  final VoidCallback onDone;

  @override
  State<_ReclassifyCard> createState() => _ReclassifyCardState();
}

class _ReclassifyCardState extends State<_ReclassifyCard> {
  late int _categoryId;
  late int _officeId;
  late Set<int> _coOfficeIds;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _syncFromDetail();
  }

  @override
  void didUpdateWidget(covariant _ReclassifyCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.d.complaint.categoryId != widget.d.complaint.categoryId ||
        oldWidget.d.complaint.officeId != widget.d.complaint.officeId) {
      _syncFromDetail();
    }
  }

  void _syncFromDetail() {
    final c = widget.d.complaint;
    _categoryId = c.categoryId;
    _officeId = c.officeId;
    _coOfficeIds = widget.d.assignedOffices.isNotEmpty
        ? widget.d.assignedOffices
            .map((a) => a.officeId)
            .where((id) => id != _officeId)
            .toSet()
        : c.coOfficeIds.where((id) => id != _officeId).toSet();
  }

  Future<void> _save() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Save reclassification?',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        content: Text(
          'Category: ${categoryById(_categoryId).name}\n'
          'Primary office: ${officeById(_officeId).name}'
          '${_coOfficeIds.isEmpty ? '' : '\nCo-offices: ${_coOfficeIds.map((id) => officeById(id).shortName).join(', ')}'}\n\n'
          'This correction will also be saved for AI retraining.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text('Confirm')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final api = context.read<ApiService>();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await api.reclassifyComplaint(
        id: widget.d.complaint.id,
        categoryId: _categoryId,
        officeId: _officeId,
        coOfficeIds: _coOfficeIds.toList(),
      );
      if (!mounted) return;
      setState(() => _saving = false);
      widget.onDone();
      if (mounted) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            icon: const Icon(Icons.check_circle_rounded,
                color: Color(0xFF2E7D32), size: 56),
            title: const Text('Reclassification Saved',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            content: const Text(
              'Category and office routing have been updated, and the correction was recorded.',
              textAlign: TextAlign.center,
              style: TextStyle(height: 1.5),
            ),
            actionsAlignment: MainAxisAlignment.center,
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24),
                    child: Text('OK')),
              ),
            ],
          ),
        );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.displayMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Failed to save reclassification. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Reclassify / Reassign Offices',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(
          'Correct the category or assigned offices if the AI routing needs adjustment.',
          style: TextStyle(color: context.mutedCol, fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _categoryId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Category'),
          items: kCategories
              .map((cat) => DropdownMenuItem(
                  value: cat.id,
                  child: Text(cat.name, overflow: TextOverflow.ellipsis)))
              .toList(),
          onChanged: (v) {
            if (v == null) return;
            setState(() {
              _categoryId = v;
              _officeId = categoryById(v).officeId;
              _coOfficeIds.remove(_officeId);
            });
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _officeId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Primary office'),
          items: kOffices
              .map((o) => DropdownMenuItem(
                  value: o.id,
                  child: Text(o.name, overflow: TextOverflow.ellipsis)))
              .toList(),
          onChanged: (v) {
            if (v == null) return;
            setState(() {
              _officeId = v;
              _coOfficeIds.remove(_officeId);
            });
          },
        ),
        const SizedBox(height: 12),
        Text('Co-assigned offices',
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: context.mutedCol)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final o in kOffices)
              if (o.id != _officeId)
                FilterChip(
                  label:
                      Text(o.shortName, style: const TextStyle(fontSize: 12)),
                  selected: _coOfficeIds.contains(o.id),
                  onSelected: (sel) {
                    setState(() {
                      if (sel) {
                        _coOfficeIds.add(o.id);
                      } else {
                        _coOfficeIds.remove(o.id);
                      }
                    });
                  },
                ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          MessageBanner(message: _error!),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.edit_note_rounded, size: 18),
          label: const Text('Save reclassification'),
        ),
      ]),
    );
  }
}

/// EP-07: PATCH /api/complaints/{id}/status. Only legal next statuses are offered.
class _UpdateCard extends StatefulWidget {
  const _UpdateCard(
      {required this.d, required this.role, required this.onDone});
  final ComplaintDetail d;
  final UserRole role;
  final VoidCallback onDone;

  @override
  State<_UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends State<_UpdateCard> {
  final _form = GlobalKey<FormState>();
  final _msg = TextEditingController();
  ComplaintStatus? _next;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final next = _next!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Change status to ${next.label}?',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        content: const Text('The citizen will be notified of this update.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text('Confirm')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final api = context.read<ApiService>();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final actualStatus = await api.updateStatus(
          id: widget.d.complaint.id, status: next, message: _msg.text);
      if (!mounted) return;
      _msg.clear();
      setState(() {
        _saving = false;
        _next = null;
      });
      widget.onDone();
      final statusChanged = actualStatus == next;
      // Show a centered success dialog reflecting the real server status
      if (mounted) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            icon: const Icon(Icons.check_circle_rounded,
                color: Color(0xFF2E7D32), size: 56),
            title: Text(
              statusChanged ? 'Status Updated' : 'Office Update Recorded',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            content: Text(
              statusChanged
                  ? 'Complaint status is now ${actualStatus.label}.\nThe citizen will be notified of this update.'
                  : 'Your office marked this as ${next.label}.\nOverall status remains ${actualStatus.label} until all assigned offices respond.',
              textAlign: TextAlign.center,
              style: const TextStyle(height: 1.5),
            ),
            actionsAlignment: MainAxisAlignment.center,
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24),
                  child: Text('OK'),
                ),
              ),
            ],
          ),
        );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.displayMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Update failed. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = allowedNext(widget.d.complaint.status)
        .where((s) =>
            widget.role != UserRole.staff || s != ComplaintStatus.reviewed)
        .toList();
    return _Box(
      child: Form(
        key: _form,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Update status and respond',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          if (options.isEmpty)
            const Text(
                'This complaint is closed. No further updates are possible.',
                style: TextStyle(color: AppColors.muted))
          else ...[
            DropdownButtonFormField<ComplaintStatus>(
              key: ValueKey('next-${widget.d.complaint.status.name}'),
              initialValue: _next,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'New status *'),
              items: options
                  .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                  .toList(),
              onChanged: (v) => setState(() => _next = v),
              validator: (v) => v == null ? 'Choose the new status.' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _msg,
              minLines: 3,
              maxLines: 5,
              maxLength: 500,
              autofillHints: const [],
              decoration: const InputDecoration(
                labelText: 'Response to the citizen (optional)',
                alignLabelWithHint: true,
              ),
              validator: (v) => (v ?? '').length > 500
                  ? 'Keep the response under 500 characters.'
                  : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              MessageBanner(message: _error!),
            ],
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: Colors.white))
                  : const Text('Save update'),
            ),
          ],
        ]),
      ),
    );
  }
}

class _VerificationPhotoCard extends StatelessWidget {
  const _VerificationPhotoCard({required this.c});
  final Complaint c;

  void _openFullScreen(
      BuildContext context, String imageUrl, Map<String, String> headers) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black.withValues(alpha: 0.9),
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            Center(
              child: InteractiveViewer(
                panEnabled: true,
                minScale: 0.8,
                maxScale: 5.0,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    imageUrl,
                    headers: headers,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Padding(
                      padding: EdgeInsets.all(32),
                      child: Text('Failed to load full image',
                          style: TextStyle(color: Colors.white)),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.white24),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<ApiService>();
    final imageUrl = api.getAttachmentUrl(c.id);
    final headers = api.authHeaders;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.verified_outlined, size: 18, color: context.accentCol),
        const SizedBox(width: 8),
        Text('Verification Photo / Evidence',
            style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: context.accentCol)),
        const Spacer(),
        if (c.isImageAttachment && imageUrl.isNotEmpty)
          TextButton.icon(
            onPressed: () => _openFullScreen(context, imageUrl, headers),
            icon: const Icon(Icons.zoom_in_rounded, size: 16),
            label:
                const Text('View Full Screen', style: TextStyle(fontSize: 12)),
          ),
      ]),
      const SizedBox(height: 8),
      if (c.isImageAttachment && imageUrl.isNotEmpty)
        GestureDetector(
          onTap: () => _openFullScreen(context, imageUrl, headers),
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 280),
            decoration: BoxDecoration(
              color: context.panelBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.borderCol),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                alignment: Alignment.bottomRight,
                children: [
                  Center(
                    child: Image.network(
                      imageUrl,
                      headers: headers,
                      fit: BoxFit.contain,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return const Padding(
                          padding: EdgeInsets.all(40),
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) => Padding(
                        padding: const EdgeInsets.all(24),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.broken_image_rounded,
                              size: 36, color: context.mutedCol),
                          const SizedBox(height: 8),
                          Text(c.attachmentName ?? 'Attached photo',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 13)),
                          const SizedBox(height: 4),
                          Text('Could not load image preview from server.',
                              style: TextStyle(
                                  color: context.mutedCol, fontSize: 12)),
                        ]),
                      ),
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.all(10),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.touch_app_rounded,
                          color: Colors.white, size: 14),
                      SizedBox(width: 4),
                      Text('Tap to expand',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        )
      else
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.panelBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderCol),
          ),
          child: Row(children: [
            Icon(Icons.description_outlined,
                color: context.accentCol, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.attachmentName ?? 'Document attached',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13.5)),
                    const SizedBox(height: 2),
                    Text('Verification document attached by citizen',
                        style:
                            TextStyle(color: context.mutedCol, fontSize: 12)),
                  ]),
            ),
          ]),
        ),
    ]);
  }
}
