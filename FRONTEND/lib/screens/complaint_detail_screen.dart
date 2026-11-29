import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/constants.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../widgets/app_shell.dart';
import '../widgets/auth_layout.dart' show MessageBanner, showCenterPromptDialog;
import '../widgets/chips.dart';
import '../widgets/classification_card.dart';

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
          const Icon(Icons.search_off_rounded, size: 40, color: AppColors.muted),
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
          (role == UserRole.staff && user?.officeId == d.complaint.officeId);
      body = LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 980;
        final main = _Main(d: d, showCitizen: role != UserRole.citizen);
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
              keywords: d.keywords,
            ),
          ),
          if (canUpdate) ...[
            const SizedBox(height: 18),
            _UpdateCard(d: d, onDone: () => _load(quiet: true)),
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
    return AppShell(title: 'Complaint #${widget.id}', activeLabel: role.listLabel, child: body);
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
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.line),
        ),
        child: child,
      );
}

class _Main extends StatelessWidget {
  const _Main({required this.d, required this.showCitizen});
  final ComplaintDetail d;
  final bool showCitizen;

  @override
  Widget build(BuildContext context) {
    final c = d.complaint;
    Widget kv(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 110, child: Text(k, style: const TextStyle(color: AppColors.muted, fontSize: 13))),
            Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 6, children: [PriorityChip(c.priority), StatusChip(c.status)]),
          const SizedBox(height: 12),
          Text(c.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.25)),
          const SizedBox(height: 16),
          kv('Category', categoryById(c.categoryId).name),
          kv('Sent to', officeById(c.officeId).name),
          kv('Location', d.locationName.isEmpty ? 'â€”' : d.locationName),
          kv('Submitted', fmtDate(c.createdAt)),
          if (showCitizen && c.citizenName.isNotEmpty) kv('Filed by', c.citizenName),
          const Divider(color: AppColors.line, height: 28),
          const Text('Description', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(c.description.isEmpty ? 'No description provided.' : c.description,
              style: const TextStyle(height: 1.5)),
          if (c.hasAttachment) ...[
            const Divider(color: AppColors.line, height: 28),
            _VerificationPhotoCard(c: c),
          ],
        ]),
      ),
      const SizedBox(height: 18),
      _Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Responses from the office', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          if (d.responses.isEmpty)
            const Text('No response yet. You will be notified when the office replies.',
                style: TextStyle(color: AppColors.muted))
          else
            for (final r in d.responses.reversed)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.panel, borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.message, style: const TextStyle(height: 1.45)),
                  const SizedBox(height: 6),
                  Text('${r.staffName} Â· ${fmtDate(r.createdAt)}',
                      style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ]),
              ),
        ]),
      ),
      const SizedBox(height: 18),
      _Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Status history', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          _Timeline(items: d.history.reversed.toList()),
        ]),
      ),
    ]);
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
                    color: i == 0 ? AppColors.navy : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.navy, width: 2),
                  ),
                ),
                if (i < items.length - 1) Expanded(child: Container(width: 2, color: AppColors.line)),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    StatusChip(items[i].status),
                    Text(fmtDate(items[i].at), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                  ]),
                  if (items[i].note.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(items[i].note, style: const TextStyle(height: 1.4)),
                  ],
                  if (items[i].by.isNotEmpty)
                    Text('by ${items[i].by}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ]),
              ),
            ),
          ]),
        ),
    ]);
  }
}

class _FeedbackCard extends StatefulWidget {
  const _FeedbackCard({required this.complaint, required this.canRate, required this.onDone});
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
    final isResolved = c.status == ComplaintStatus.resolved || c.status == ComplaintStatus.closed;
    final alreadyRated = c.rating != null;

    return _Box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(children: [
            Icon(Icons.star_rate_rounded, color: AppColors.gold, size: 22),
            SizedBox(width: 6),
            Text('Citizen Feedback & Rating', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 10),
          if (alreadyRated) ...[
            Row(children: [
              for (var i = 1; i <= 5; i++)
                Icon(
                  i <= (c.rating ?? 0) ? Icons.star_rounded : Icons.star_border_rounded,
                  color: AppColors.gold,
                  size: 28,
                ),
              const SizedBox(width: 8),
              Text('${c.rating}/5', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ]),
            if ((c.feedbackComment ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.panel, borderRadius: BorderRadius.circular(12)),
                child: Text(c.feedbackComment!, style: const TextStyle(height: 1.4)),
              ),
            ],
          ] else if (!isResolved) ...[
            const Text(
              'You can rate and leave feedback once this complaint is Resolved or Closed.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
          ] else if (widget.canRate) ...[
            const Text('How satisfied are you with the resolution?', style: TextStyle(color: AppColors.muted, fontSize: 13)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i star${i > 1 ? 's' : ''}',
                    onPressed: _saving ? null : () => setState(() => _rating = i),
                    icon: Icon(
                      i <= _rating ? Icons.star_rounded : Icons.star_border_rounded,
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
                      width: 20, height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : const Text('Submit Feedback'),
            ),
          ],
        ],
      ),
    );
  }
}

/// EP-07: PATCH /api/complaints/{id}/status. Only legal next statuses are offered.
class _UpdateCard extends StatefulWidget {
  const _UpdateCard({required this.d, required this.onDone});
  final ComplaintDetail d;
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
        title: Text('Change status to ${next.label}?', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        content: const Text('The citizen will be notified of this update.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('Confirm')),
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
      await api.updateStatus(id: widget.d.complaint.id, status: next, message: _msg.text);
      if (!mounted) return;
      _msg.clear();
      setState(() {
        _saving = false;
        _next = null;
      });
      widget.onDone();
      // Show a centered success dialog instead of a bottom snackbar
      if (mounted) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            icon: const Icon(Icons.check_circle_rounded, color: Color(0xFF2E7D32), size: 56),
            title: const Text('Status Updated', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            content: Text(
              'Complaint status has been changed to ${next.label}.\nThe citizen will be notified of this update.',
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
    final options = allowedNext(widget.d.complaint.status);
    return _Box(
      child: Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Update status and respond', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          if (options.isEmpty)
            const Text('This complaint is closed. No further updates are possible.',
                style: TextStyle(color: AppColors.muted))
          else ...[
            DropdownButtonFormField<ComplaintStatus>(
              key: ValueKey('next-${widget.d.complaint.status.name}'),
              initialValue: _next,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'New status *'),
              items: options.map((s) => DropdownMenuItem(value: s, child: Text(s.label))).toList(),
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
              validator: (v) => (v ?? '').length > 500 ? 'Keep the response under 500 characters.' : null,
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
                      width: 22, height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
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

  void _openFullScreen(BuildContext context, String imageUrl, Map<String, String> headers) {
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
                      child: Text('Failed to load full image', style: TextStyle(color: Colors.white)),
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
        const Icon(Icons.verified_outlined, size: 18, color: AppColors.navy),
        const SizedBox(width: 8),
        const Text('Verification Photo / Evidence',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.navy)),
        const Spacer(),
        if (c.isImageAttachment && imageUrl.isNotEmpty)
          TextButton.icon(
            onPressed: () => _openFullScreen(context, imageUrl, headers),
            icon: const Icon(Icons.zoom_in_rounded, size: 16),
            label: const Text('View Full Screen', style: TextStyle(fontSize: 12)),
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
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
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
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.broken_image_rounded, size: 36, color: AppColors.muted),
                          const SizedBox(height: 8),
                          Text(c.attachmentName ?? 'Attached photo',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                          const SizedBox(height: 4),
                          const Text('Could not load image preview from server.',
                              style: TextStyle(color: AppColors.muted, fontSize: 12)),
                        ]),
                      ),
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.all(10),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.touch_app_rounded, color: Colors.white, size: 14),
                      SizedBox(width: 4),
                      Text('Tap to expand',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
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
            color: AppColors.panel,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(children: [
            const Icon(Icons.description_outlined, color: AppColors.navy, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.attachmentName ?? 'Document attached',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                const SizedBox(height: 2),
                const Text('Verification document attached by citizen',
                    style: TextStyle(color: AppColors.muted, fontSize: 12)),
              ]),
            ),
          ]),
        ),
    ]);
  }
}

