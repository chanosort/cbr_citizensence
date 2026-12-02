import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart' show ContentAlign;

import '../core/constants.dart';
import '../core/validators.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../providers/dashboard_provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../services/mock_classifier.dart';
import '../tour/guided_tour.dart';
import '../tour/tour_steps.dart';
import '../widgets/app_shell.dart';
import '../widgets/auth_layout.dart' show MessageBanner;
import '../widgets/chips.dart';
import '../widgets/classification_card.dart';
import '../widgets/help_tip.dart';
import '../widgets/terms_dialog.dart';

class SubmitComplaintScreen extends StatefulWidget {
  const SubmitComplaintScreen({super.key});

  @override
  State<SubmitComplaintScreen> createState() => _SubmitComplaintScreenState();
}

class _SubmitComplaintScreenState extends State<SubmitComplaintScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final _descFocus = FocusNode();
  bool _descriptionEdited = false;
  final _purok = TextEditingController();
  final _landmark = TextEditingController();
  late final TapGestureRecognizer _termsTap;

  int? _categoryId;
  bool _categoryManuallySet =
      false; // true once the citizen picks a category manually
  int? _officeId;
  int? _locationId;
  bool _officeTouched = false;
  int _officeVersion = 0;
  int _categoryVersion =
      0; // forces the category dropdown to show programmatic change

  PickedAttachment? _attachment;
  String? _attachmentError;

  bool _agreed = false;
  bool _termsError = false;
  bool _showValidation = false;
  bool _sending = false;
  String? _submitError;
  final _fieldErrors = <String, String>{};

  Classification? _result;
  bool _classifying = false;
  String? _classifyError;
  String? _descriptionCheckError;
  bool _revealDescriptionOnRejection = false;
  Timer? _debounce;
  int _reqId = 0;

  final _descKey = GlobalKey();
  final _categoryKey = GlobalKey();
  final _locationKey = GlobalKey();
  final _photoKey = GlobalKey();
  final _submitKey = GlobalKey();
  final _termsKey = GlobalKey();
  final _attachmentFieldKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _termsTap = TapGestureRecognizer()..onTap = _openTerms;
    WidgetsBinding.instance.addPostFrameCallback((_) => _startFormTour());
  }

  void _startFormTour({bool force = false}) {
    if (!mounted) return;
    final user = context.read<AuthProvider>().user;
    if (user == null || user.role != UserRole.citizen) return;
    const steps = TourCopy.submitComplaintSteps;
    GuidedTourController.startIfNeeded(
      context,
      flagKey: GuidedTourController.submitFormFlagKey(user.id),
      newAccountFlagKey:
          GuidedTourController.newAccountFlagKey(user.id, user.role),
      force: force,
      specs: [
        TourTargetSpec(
            step: steps[0], key: _descKey, align: ContentAlign.bottom),
        TourTargetSpec(
            step: steps[1], key: _categoryKey, align: ContentAlign.bottom),
        TourTargetSpec(
            step: steps[2], key: _locationKey, align: ContentAlign.top),
        TourTargetSpec(step: steps[3], key: _photoKey, align: ContentAlign.top),
        TourTargetSpec(
            step: steps[4], key: _submitKey, align: ContentAlign.top),
      ],
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _termsTap.dispose();
    _title.dispose();
    _desc.dispose();
    _descFocus.dispose();
    _purok.dispose();
    _landmark.dispose();
    super.dispose();
  }

  Future<void> _openTerms() async {
    final ok = await showTermsDialog(context);
    if (ok == true && mounted) {
      setState(() {
        _agreed = true;
        _termsError = false;
      });
    }
  }

  Future<void> _pickFile() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'pdf'],
        withData: true,
      );
      if (!mounted || res == null || res.files.isEmpty) return;
      final f = res.files.single;
      final bytes = f.bytes;
      if (bytes == null) return;
      if (bytes.length > 5 * 1024 * 1024) {
        setState(() {
          _attachment = null;
          _fieldErrors.remove('attachment');
          _attachmentError =
              'Only JPG, PNG, or PDF files up to 5MB are allowed.';
        });
        return;
      }
      setState(() {
        _attachment = PickedAttachment(f.name, bytes);
        _fieldErrors.remove('attachment');
        _attachmentError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _attachmentError = 'Could not open the file picker.');
    }
  }

  String _size(int b) => b < 1024 * 1024
      ? '${(b / 1024).ceil()} KB'
      : '${(b / 1024 / 1024).toStringAsFixed(1)} MB';

  /// NLP auto-detection: reads the description and auto-fills category + office + priority.
  void _autoDetectFromDescription(String text) {
    _debounce?.cancel();
    if (_validateDescription(text) != null) return;

    // Auto-detect category from text (only if user hasn't manually chosen)
    if (!_categoryManuallySet) {
      final detectedCatId = MockClassifier.detectCategory(text);
      if (detectedCatId != null && detectedCatId != _categoryId) {
        setState(() {
          _categoryId = detectedCatId;
          _categoryVersion++;
          if (!_officeTouched) {
            _officeId = categoryById(detectedCatId).officeId;
            _officeVersion++;
          }
        });
      }
    }

    // Run the full classification for the current description.
    _debounce = Timer(const Duration(milliseconds: 250), _classify);
  }

  /// Runs the ML/NLP classification check.
  Future<void> _classify() async {
    final text = _desc.text.trim();
    if (_validateDescription(text) != null) return;
    final api = context.read<ApiService>();
    final id = ++_reqId;
    setState(() {
      _classifying = true;
      _classifyError = null;
    });
    try {
      // Let the classifier read the full description unless the citizen
      // explicitly chose a category. An auto-detected category is only a hint.
      final r = await api.classify(
        categoryId: _categoryManuallySet ? _categoryId : null,
        locationId: _locationId,
        description: text,
      );
      if (!mounted || id != _reqId) return;
      setState(() {
        _result = r;
        _descriptionCheckError = null;
        _classifying = false;
        if (r.triageStatus == 'REJECTED' || r.isJoke) {
          if (!_categoryManuallySet && _categoryId != null) {
            _categoryId = null;
            _categoryVersion++;
          }
          if (!_officeTouched && _officeId != null) {
            _officeId = null;
            _officeVersion++;
          }
        } else {
          if (!_categoryManuallySet &&
              r.categoryId != null &&
              r.categoryId != _categoryId) {
            _categoryId = r.categoryId;
            _categoryVersion++;
          }
          if (!_officeTouched && r.officeId != null && r.officeId != _officeId) {
            _officeId = r.officeId;
            _officeVersion++;
          }
        }
      });
      _revealDescriptionFeedback();
    } on ApiException catch (e) {
      if (!mounted || id != _reqId) return;
      final details = e.details['description'];
      setState(() {
        _classifying = false;
        if (e.code == 'TRIAGE_REJECTED') {
          _descriptionCheckError = e.message;
        } else if (e.code == 'VALIDATION_ERROR' && details is String) {
          _descriptionCheckError = details;
        } else {
          _classifyError = e.message;
        }
      });
      _revealDescriptionFeedback();
    } catch (_) {
      if (!mounted || id != _reqId) return;
      setState(() {
        _classifying = false;
        _classifyError = 'Classification failed.';
      });
      _revealDescriptionFeedback();
    }
  }

  void _revealDescriptionFeedback() {
    final afterSubmit = _revealDescriptionOnRejection;
    _revealDescriptionOnRejection = false;
    if (afterSubmit && _descriptionError != null) {
      _revealError(fallback: _descKey);
    } else if (_descriptionError != null || _descriptionAdvice != null) {
      _keepDescriptionVisibleWhileTyping();
    }
  }

  void _keepDescriptionVisibleWhileTyping() {
    if (!_descFocus.hasFocus || MediaQuery.sizeOf(context).width >= 600) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _descKey.currentContext;
      if (field == null || !_descFocus.hasFocus) return;
      final target = field.findRenderObject();
      final scrollable = Scrollable.maybeOf(field);
      if (target == null || scrollable == null) return;
      final viewport = RenderAbstractViewport.maybeOf(target);
      if (viewport == null) return;
      final position = scrollable.position;
      final top = viewport.getOffsetToReveal(target, 0).offset;
      final bottom = viewport.getOffsetToReveal(target, 1).offset;
      if (top < position.pixels || bottom > position.pixels) {
        Scrollable.ensureVisible(field, alignment: 0.03);
      }
    });
  }

  void _onCategoryChanged(int? v) {
    if (v == null) return;
    _debounce?.cancel();
    setState(() {
      _fieldErrors.remove('category_id');
      _categoryId = v;
      _categoryManuallySet = true;
      if (!_officeTouched) {
        _officeId = categoryById(v).officeId;
        _officeVersion++;
      }
    });
    _classify();
  }

  String? get _classificationRejection {
    final result = _result;
    if (result == null || (result.triageStatus != 'REJECTED' && !result.isJoke)) {
      return null;
    }
    if (result.userFeedbackMessage.trim().isNotEmpty) {
      return result.userFeedbackMessage;
    }
    if (result.jokeReason.trim().isNotEmpty) return result.jokeReason;
    return 'We could not identify a city issue. Describe what happened, '
        'who or what was affected, and what action is needed.';
  }

  String? _validateDescription(String? value) {
    final localError = validateComplaintDescription(value);
    if (localError != null) return localError;
    final jokeReason = MockClassifier.obviousJokeReason(value ?? '');
    if (jokeReason == null) return null;
    return '$jokeReason Explain the city issue you need help with.';
  }

  String? get _descriptionError =>
      _fieldErrors['description'] ??
      _descriptionCheckError ??
      _classificationRejection ??
      (_descriptionEdited ? _validateDescription(_desc.text) : null);

  String? get _descriptionAdvice => _result?.triageStatus == 'NEEDS_REVIEW'
      ? (_result!.userFeedbackMessage.isNotEmpty
          ? _result!.userFeedbackMessage
          : 'Add details about what happened and the help you need. The city will review your report.')
      : null;

  void _onDescChanged(String text) {
    _reqId++;
    setState(() {
      _descriptionEdited = true;
      _fieldErrors.remove('description');
      _descriptionCheckError = null;
      _revealDescriptionOnRejection = false;
      _result = null;
      _classifying = false;
      _classifyError = null;
    });
    _autoDetectFromDescription(text);
    _keepDescriptionVisibleWhileTyping();
  }

  void _clearFieldError(String field) {
    if (_fieldErrors.containsKey(field)) {
      setState(() => _fieldErrors.remove(field));
    }
  }

  void _revealError({
    Set<FormFieldState<Object?>>? invalidFields,
    GlobalKey? fallback,
  }) {
    // Wait for inline errors to lay out and the keyboard to start closing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final fields = invalidFields ?? _form.currentState?.validateGranularly();
      // Programmatic dropdown updates can re-register fields in a different order.
      BuildContext? firstField;
      var top = double.infinity;
      for (final field in fields ?? const <FormFieldState<Object?>>{}) {
        if (!field.mounted) continue;
        final box = field.context.findRenderObject();
        if (box is! RenderBox || !box.hasSize) continue;
        final y = box.localToGlobal(Offset.zero).dy;
        if (y < top) {
          firstField = field.context;
          top = y;
        }
      }
      final target = firstField ?? fallback?.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(target,
            alignment: 0.04, duration: const Duration(milliseconds: 240));
      }
    });
  }

  Widget _fieldError(BuildContext context, String message) =>
      Semantics(liveRegion: true, child: Text(message));

  Widget _descriptionFeedbackBanner(BuildContext context, String message) {
    final isDark = context.isDark;
    final showIcon = MediaQuery.sizeOf(context).width >= 420;
    final accent = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
    final bgColor =
        isDark ? accent.withValues(alpha: 0.14) : const Color(0xFFFFF7ED);
    final text = Text(
      message,
      style: TextStyle(
        color: accent,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        height: 1.35,
      ),
    );
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: showIcon
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(Icons.info_outline_rounded,
                          size: 16, color: accent),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: text),
                  ],
                )
              : text,
        ),
      ),
    );
  }

  Widget _descriptionErrorText(BuildContext context, String message) =>
      _descriptionFeedbackBanner(context, message);

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _submitError = null;
      _termsError = !_agreed;
      _showValidation = true;
    });
    final invalidFields = _form.currentState!.validateGranularly();
    if (invalidFields.isNotEmpty || !_agreed) {
      _revealDescriptionOnRejection =
          ((_debounce?.isActive ?? false) || _classifying) &&
          _validateDescription(_desc.text) == null;
      _revealError(
        invalidFields: invalidFields,
        fallback: _termsKey,
      );
      return;
    }

    final api = context.read<ApiService>();
    final description = _desc.text.trim();
    setState(() => _sending = true);
    try {
      final c = await api.submitComplaint(
        title: _title.text.trim(),
        description: description,
        categoryId: _categoryId!,
        officeId: _officeId!,
        locationId: _locationId!,
        purok: _purok.text.trim(),
        landmark: _landmark.text.trim(),
        attachment: _attachment,
      );
      if (!mounted) return;
      final dashboard = context.read<DashboardProvider>();
      setState(() => _sending = false);
      await _showSuccess(c);
      if (mounted) {
        await dashboard.load(forceClear: true);
        await dashboard.loadCitizenStats(forceClear: true);
        if (mounted) context.go(UserRole.citizen.home);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'TRIAGE_REJECTED' && description != _desc.text.trim()) {
        setState(() => _sending = false);
        return;
      }
      final fieldErrors = <String, String>{
        if (e.code == 'TRIAGE_REJECTED') 'description': e.message,
        if (e.code == 'VALIDATION_ERROR')
          for (final field in const [
            'description',
            'category_id',
            'title',
            'location_id',
            'purok',
            'landmark',
            'office_id',
            'attachment',
          ])
            if (e.details[field] case final String message) field: message,
      };
      setState(() {
        _sending = false;
        _fieldErrors.addAll(fieldErrors);
        if (fieldErrors.isEmpty) _submitError = e.displayMessage;
      });
      if (fieldErrors.isNotEmpty) {
        _revealError(fallback: _attachmentFieldKey);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _submitError =
            'Submission failed. Your details are still here, please try again.';
      });
    }
  }

  Future<void> _showSuccess(Complaint c) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: AppColors.forest.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_circle_rounded,
                      color: AppColors.forest, size: 44),
                ),
                const SizedBox(height: 14),
                Text(
                  c.needsReview
                      ? 'Submitted for Review'
                      : 'Complaint Submitted!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                      color: ctx.inkCol),
                ),
                const SizedBox(height: 6),
                Text(
                  c.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: ctx.accentCol,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5),
                ),
                const SizedBox(height: 2),
                Text(
                  'Submitted ${fmtDate(c.createdAt)}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: ctx.mutedCol, fontSize: 12),
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ctx.panelBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ctx.borderCol),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _kv(
                          'Category',
                          Text(categoryById(c.categoryId).name,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700))),
                      _kv('Priority', PriorityChip(c.priority)),
                      if (c.needsReview)
                        _kv(
                            'Next step',
                            const Text(
                                'An administrator will review this before routing.',
                                textAlign: TextAlign.right))
                      else
                        _kv(
                            'Sent to',
                            Text(officeById(c.officeId).name,
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700))),
                      _kv('Status', StatusChip(c.status)),
                    ],
                  ),
                ),
                if (c.priority == Priority.critical) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'This looks like an emergency. Please also call 911.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: AppColors.star, fontWeight: FontWeight.w700),
                  ),
                ],
              ],
            ),
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Back to dashboard'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, Widget v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: SizedBox(
          width: 300,
          child: Row(children: [
            Expanded(child: Text(k, style: TextStyle(color: context.mutedCol))),
            Flexible(child: v),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Submit Complaint',
      activeLabel: 'Submit Complaint',
      onReplayTour: () => _startFormTour(force: true),
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 980;
        final compact = box.maxWidth < 420;
        final card = ClassificationCard(
          hasCategory: _categoryId != null,
          loading: _classifying,
          result: _result,
          error: _classifyError,
        );
        return SingleChildScrollView(
          padding:
              EdgeInsets.fromLTRB(compact ? 12 : 20, 4, compact ? 12 : 20, 32),
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 6, child: _formCard(inlineCard: null)),
                  const SizedBox(width: 20),
                  Expanded(flex: 4, child: card),
                ])
              : _formCard(inlineCard: card),
        );
      }),
    );
  }

  Widget _formCard({required Widget? inlineCard}) {
    const space = SizedBox(height: 16);
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 420;
    final mobile = width < 600;
    final descriptionAdvice = _descriptionAdvice;
    return Container(
      padding: EdgeInsets.all(compact ? 14 : 24),
      decoration: BoxDecoration(
        color: context.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderCol),
      ),
      child: Form(
        key: _form,
        autovalidateMode: _showValidation
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('File a complaint',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
              'Fire, injury, or danger to life? Call 911 first, then file here.',
              style: TextStyle(color: context.mutedCol)),
          const SizedBox(height: 22),

          // ── Description FIRST — NLP reads this to auto-detect category ──
          const Row(children: [
            Text('Description',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            SizedBox(width: 6),
            HelpTip(
              message:
                  'Write what happened in English, Tagalog, or Bisaya. Include details that will help staff understand the issue.',
            ),
          ]),
          const SizedBox(height: 8),
          TextFormField(
            key: _descKey,
            controller: _desc,
            focusNode: _descFocus,
            minLines: mobile ? 3 : 5,
            maxLines: mobile ? 3 : 8,
            maxLength: 1000,
            onChanged: _onDescChanged,
            forceErrorText: _descriptionError,
            errorBuilder: _descriptionErrorText,
            decoration: InputDecoration(
              labelText: 'What happened? *',
              alignLabelWithHint: true,
              counterText: '',
              helper: descriptionAdvice != null
                  ? _descriptionFeedbackBanner(context, descriptionAdvice)
                  : (_classifying || (_debounce?.isActive ?? false)
                      ? const Text('Checking description…')
                      : null),
            ),
            validator: _validateDescription,
          ),
          const SizedBox(height: 4),
          Text(
            'Include what happened, who or what was affected, and what help is needed.',
            style:
                TextStyle(fontSize: 11, color: context.mutedCol, height: 1.3),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '${_desc.text.length}/1000',
              style: TextStyle(fontSize: 10, color: context.mutedCol),
            ),
          ),

          // ── NLP auto-detection hint ────────────────────────────────────
          if (_result?.triageStatus == 'ROUTED' &&
              _categoryId != null &&
              !_categoryManuallySet &&
              !_result!.isJoke) ...[
            Builder(builder: (context) {
              final isDark = context.isDark;
              final isMulti =
                  _result != null && _result!.coOfficeIds.isNotEmpty;
              final officeDisplay = isMulti && _result!.officeNames.isNotEmpty
                  ? _result!.officeNames.join(' & ')
                  : (_officeId != null
                      ? officeById(_officeId!).name
                      : 'Suggested office');
              final accent = isMulti
                  ? (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1))
                  : (isDark ? const Color(0xFF4ADE80) : AppColors.forest);
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark
                      ? accent.withValues(alpha: 0.14)
                      : (isMulti
                          ? const Color(0xFFE0F2FE)
                          : const Color(0xFFE8F5E9)),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: 0.4)),
                ),
                child: Row(children: [
                  Icon(
                    isMulti ? Icons.hub_rounded : Icons.auto_awesome_rounded,
                    size: 18,
                    color: accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: TextStyle(
                          fontSize: 13,
                          color: accent,
                          height: 1.35,
                        ),
                        children: [
                          TextSpan(
                            text: isMulti
                                ? 'NLP Multi-Office Dispatch: '
                                : 'NLP Auto-Triage: ',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text: (_result?.category ?? '').isNotEmpty
                                ? _result?.category ?? 'Complaint category'
                                : categoryById(_categoryId ?? 10).name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(
                              text: isMulti
                                  ? ' → Joint Action: '
                                  : ' → Routed to: '),
                          TextSpan(
                            text: officeDisplay,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          if (isMulti)
                            const TextSpan(
                              text:
                                  ' (All listed offices will receive this complaint)',
                              style: TextStyle(
                                  fontStyle: FontStyle.italic, fontSize: 12),
                            ),
                        ],
                      ),
                    ),
                  ),
                ]),
              );
            }),
            const SizedBox(height: 10),
          ],

          if (inlineCard != null && _classificationRejection == null) ...[
            space,
            inlineCard,
          ],
          space,

          // ── Category dropdown — auto-filled by NLP, user can override ──
          KeyedSubtree(
            key: _categoryKey,
            child: DropdownButtonFormField<int>(
              key: ValueKey('cat-$_categoryVersion'),
              initialValue: _categoryId,
              forceErrorText: _fieldErrors['category_id'],
              errorBuilder: _fieldError,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Category *',
                suffixIcon: const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: HelpTip(
                    message:
                        'Auto-detected from your description using NLP. You can change it if another category fits better.',
                  ),
                ),
                helperText: _categoryManuallySet
                    ? 'You chose this category.'
                    : 'Auto-detected from your description. Change it if needed.',
                helperMaxLines: 2,
              ),
              items: kCategories
                  .map((c) => DropdownMenuItem(
                        value: c.id,
                        child: Row(children: [
                          Icon(c.icon, size: 18, color: context.accentCol),
                          const SizedBox(width: 10),
                          Flexible(
                              child: Text(c.name,
                                  overflow: TextOverflow.ellipsis)),
                        ]),
                      ))
                  .toList(),
              onChanged: _onCategoryChanged,
              validator: (v) =>
                  v == null ? 'Select a category for the issue.' : null,
            ),
          ),
          space,
          TextFormField(
            controller: _title,
            onChanged: (_) => _clearFieldError('title'),
            forceErrorText: _fieldErrors['title'],
            errorBuilder: _fieldError,
            maxLength: 100,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Complaint title *'),
            validator: (v) {
              final n = (v ?? '').trim().length;
              if (n == 0) return 'Enter a short title for the complaint.';
              if (n < 5) return 'Use at least 5 characters for the title.';
              return n > 100
                  ? 'Use 100 characters or fewer for the title.'
                  : null;
            },
          ),
          space,
          FormField<int>(
            initialValue: _locationId,
            forceErrorText: _fieldErrors['location_id'],
            validator: (v) =>
                v == null ? 'Select the barangay where this happened.' : null,
            builder: (state) {
              final selected = _locationId == null
                  ? null
                  : kBarangays.firstWhere((b) => b.id == _locationId,
                      orElse: () => kBarangays.first);
              return InkWell(
                key: _locationKey,
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  final picked =
                      await _pickBarangayDialog(context, _locationId);
                  if (picked != null && mounted) {
                    setState(() {
                      _fieldErrors.remove('location_id');
                      _locationId = picked;
                    });
                    state.didChange(picked);
                    _classify();
                  }
                },
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Barangay *',
                    error: state.errorText == null
                        ? null
                        : _fieldError(context, state.errorText!),
                    suffixIcon: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HelpTip(
                          message:
                              'Select the Cabadbaran barangay where the issue happened.',
                        ),
                        SizedBox(width: 4),
                        Icon(Icons.search_rounded),
                        SizedBox(width: 10),
                      ],
                    ),
                  ),
                  child: Text(
                    selected?.name ??
                        'Tap to search & select barangay (31 barangays)',
                    style: TextStyle(
                      color: selected == null ? context.mutedCol : null,
                    ),
                  ),
                ),
              );
            },
          ),
          space,
          TextFormField(
            controller: _purok,
            onChanged: (_) => _clearFieldError('purok'),
            forceErrorText: _fieldErrors['purok'],
            errorBuilder: _fieldError,
            maxLength: kPurokMaxLength,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Purok *',
              hintText: 'e.g. 3',
            ),
            validator: (value) =>
                validateLocationPart(value, 'Purok', kPurokMaxLength),
          ),
          space,
          TextFormField(
            controller: _landmark,
            onChanged: (_) => _clearFieldError('landmark'),
            forceErrorText: _fieldErrors['landmark'],
            errorBuilder: _fieldError,
            maxLength: kLandmarkMaxLength,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Landmark *',
              hintText: 'e.g. Public market entrance',
            ),
            validator: (value) =>
                validateLocationPart(value, 'Landmark', kLandmarkMaxLength),
          ),
          space,
          DropdownButtonFormField<int>(
            key: ValueKey('office-$_officeVersion'),
            initialValue: _officeId,
            forceErrorText: _fieldErrors['office_id'],
            errorBuilder: _fieldError,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Send to office *',
              suffixIcon: const Padding(
                padding: EdgeInsets.only(right: 8),
                child: HelpTip(
                  message:
                      'The city office suggested to handle your complaint. You can override this if needed.',
                ),
              ),
              helperText: _officeTouched
                  ? 'You chose this office.'
                  : 'Auto-suggested from your complaint. Change it if another office should handle this.',
              helperMaxLines: 2,
            ),
            items: kOffices
                .map((o) => DropdownMenuItem(
                    value: o.id,
                    child: Text(o.name, overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: (v) => setState(() {
              _fieldErrors.remove('office_id');
              _officeId = v;
              _officeTouched = true;
            }),
            validator: (v) => v == null
                ? 'Select the office that should receive this.'
                : null,
          ),
          space,
          Wrap(
            key: _photoKey,
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.add_a_photo_outlined,
                  size: 18, color: context.accentCol),
              const Text('Verification Photo / Proof',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                    color: context.panelBg,
                    borderRadius: BorderRadius.circular(6)),
                child: Text('Optional',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: context.mutedCol)),
              ),
              const HelpTip(
                message:
                    'Optional photo or PDF (max 5MB) showing the issue so city staff can verify it quickly.',
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Upload a clear photo or document of the issue. City staff and administrators can view this image to verify and respond to your complaint faster.',
            style:
                TextStyle(color: context.mutedCol, fontSize: 12, height: 1.35),
          ),
          const SizedBox(height: 10),
          if (_attachment == null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _pickFile,
                icon: const Icon(Icons.upload_file_rounded, size: 18),
                label: const Text('Upload Photo (JPG, PNG) or PDF (max 5MB)'),
              ),
            )
          else ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.panelBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.borderCol),
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Icon(Icons.check_circle_rounded,
                          color: AppColors.forest, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_attachment!.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13)),
                              Text(_size(_attachment!.size),
                                  style: TextStyle(
                                      color: context.mutedCol, fontSize: 11.5)),
                            ]),
                      ),
                      TextButton.icon(
                        onPressed: _pickFile,
                        icon:
                            const Icon(Icons.change_circle_outlined, size: 16),
                        label: const Text('Change',
                            style: TextStyle(fontSize: 12)),
                      ),
                      IconButton(
                        tooltip: 'Remove photo',
                        icon: const Icon(Icons.close_rounded,
                            color: AppColors.star),
                        onPressed: () => setState(() {
                          _attachment = null;
                          _attachmentError = null;
                          _fieldErrors.remove('attachment');
                        }),
                      ),
                    ]),
                    if (_attachment!.name.toLowerCase().endsWith('.jpg') ||
                        _attachment!.name.toLowerCase().endsWith('.jpeg') ||
                        _attachment!.name.toLowerCase().endsWith('.png') ||
                        _attachment!.name.toLowerCase().endsWith('.webp')) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: double.infinity,
                          constraints: const BoxConstraints(maxHeight: 180),
                          color: Colors.black12,
                          child: Image.memory(
                            _attachment!.bytes,
                            fit: BoxFit.contain,
                            alignment: Alignment.centerLeft,
                          ),
                        ),
                      ),
                    ],
                  ]),
            ),
          ],
          if ((_fieldErrors['attachment'] ?? _attachmentError)
              case final String message)
            Padding(
              key: _attachmentFieldKey,
              padding: const EdgeInsets.only(top: 6),
              child: DefaultTextStyle(
                style: TextStyle(
                    color: Theme.of(context).colorScheme.error, fontSize: 12.5),
                child: _fieldError(context, message),
              ),
            ),
          const SizedBox(height: 18),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: _agreed,
                onChanged: (v) => setState(() {
                  _agreed = v ?? false;
                  if (_agreed) _termsError = false;
                }),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text.rich(TextSpan(
                      style: TextStyle(height: 1.4, color: context.inkCol),
                      children: [
                        const TextSpan(
                            text:
                                'I confirm these details are true and I agree to the '),
                        TextSpan(
                          text: 'Terms of Use and Data Privacy Notice',
                          recognizer: _termsTap,
                          style: TextStyle(
                              color: context.accentCol,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline),
                        ),
                        const TextSpan(
                            text:
                                ', including automatic NLP classification of my complaint.'),
                      ])),
                ),
              ),
            ],
          ),
          if (_termsError)
            Padding(
              key: _termsKey,
              padding: const EdgeInsets.only(left: 12, bottom: 4),
              child: DefaultTextStyle(
                style: TextStyle(
                    color: Theme.of(context).colorScheme.error, fontSize: 12.5),
                child:
                    _fieldError(context, 'Agree to the terms before submitting.'),
              ),
            ),
          if (_submitError != null) ...[
            const SizedBox(height: 12),
            MessageBanner(message: _submitError!),
          ],
          const SizedBox(height: 16),
          ElevatedButton(
            key: _submitKey,
            onPressed: _sending ? null : _submit,
            child: _sending
                ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                        SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.5, color: Colors.white)),
                        SizedBox(width: 12),
                        Text('Submitting…'),
                      ])
                : const Text('Submit complaint'),
          ),
        ]),
      ),
    );
  }
}

Future<int?> _pickBarangayDialog(BuildContext context, int? currentId) {
  return showDialog<int>(
    context: context,
    builder: (ctx) {
      String query = '';
      return StatefulBuilder(
        builder: (ctx, setS) {
          final filtered = kBarangays
              .where((b) =>
                  query.trim().isEmpty ||
                  b.name.toLowerCase().contains(query.trim().toLowerCase()))
              .toList();
          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('Select Barangay',
                style: TextStyle(fontWeight: FontWeight.w800)),
            content: SizedBox(
              width: 400,
              height: 400,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Search Cabadbaran barangay...',
                      prefixIcon: Icon(Icons.search_rounded),
                      isDense: true,
                    ),
                    onChanged: (v) => setS(() => query = v),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text('No matching barangay.',
                                style: TextStyle(color: ctx.mutedCol)))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final b = filtered[i];
                              final selected = b.id == currentId;
                              return ListTile(
                                dense: true,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                selected: selected,
                                leading: Icon(
                                  selected
                                      ? Icons.check_circle_rounded
                                      : Icons.location_on_outlined,
                                  color:
                                      selected ? ctx.accentCol : ctx.mutedCol,
                                  size: 20,
                                ),
                                title: Text(b.name,
                                    style: TextStyle(
                                        fontWeight: selected
                                            ? FontWeight.w800
                                            : FontWeight.w600)),
                                onTap: () => Navigator.pop(ctx, b.id),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel')),
            ],
          );
        },
      );
    },
  );
}
