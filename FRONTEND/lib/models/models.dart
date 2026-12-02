import 'dart:typed_data';

import '../core/constants.dart';

DateTime _dt(dynamic v) =>
    DateTime.tryParse((v as String?) ?? '')?.toLocal() ?? DateTime.now();

class AppUser {
  final int id;
  final String name;
  final String? username;
  final String email;
  final UserRole role;
  final int? officeId; // staff only: assigned office
  final String? avatarUrl;

  const AppUser({
    required this.id,
    required this.name,
    this.username,
    required this.email,
    required this.role,
    this.officeId,
    this.avatarUrl,
  });

  String get firstName {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.isEmpty || parts.first.isEmpty ? name : parts.first;
  }

  String get initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: (j['id'] as num).toInt(),
        name: j['name'] as String,
        username: j['username'] as String?,
        email: j['email'] as String,
        role: UserRole.values.firstWhere((r) => r.name == j['role'],
            orElse: () => UserRole.citizen),
        officeId: (j['office_id'] as num?)?.toInt(),
        avatarUrl: j['avatar_url'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (username != null) 'username': username,
        'email': email,
        'role': role.name,
        if (officeId != null) 'office_id': officeId,
        if (avatarUrl != null) 'avatar_url': avatarUrl,
      };
}

class AuthSession {
  final AppUser user;
  final String token;
  const AuthSession(this.user, this.token);
}

/// A file chosen for upload (JPG/PNG/PDF, max 5 MB).
class PickedAttachment {
  final String name;
  final Uint8List bytes;
  const PickedAttachment(this.name, this.bytes);
  int get size => bytes.length;
}

enum Priority { low, medium, high, critical }

Priority priorityFrom(String? s) =>
    Priority.values.firstWhere((p) => p.name == (s ?? '').toLowerCase(),
        orElse: () => Priority.low);

enum ComplaintStatus {
  submitted,
  received,
  reviewed,
  inProgress,
  resolved,
  closed,
  flagged,
  needsReview
}

extension ComplaintStatusX on ComplaintStatus {
  String get label => switch (this) {
        ComplaintStatus.submitted => 'Submitted',
        ComplaintStatus.received => 'Received',
        ComplaintStatus.reviewed => 'Reviewed',
        ComplaintStatus.inProgress => 'In Progress',
        ComplaintStatus.resolved => 'Resolved',
        ComplaintStatus.closed => 'Closed',
        ComplaintStatus.flagged => 'Flagged',
        ComplaintStatus.needsReview => 'Needs Review',
      };
  String get apiName => switch (this) {
        ComplaintStatus.inProgress => 'in_progress',
        ComplaintStatus.needsReview => 'needs_review',
        _ => name,
      };
  bool get isOpen =>
      this != ComplaintStatus.resolved && this != ComplaintStatus.closed;
}

ComplaintStatus statusFrom(String? s) => ComplaintStatus.values
    .firstWhere((x) => x.apiName == s, orElse: () => ComplaintStatus.submitted);

/// Legal status transitions (used by EP-07; the server enforces them too with 409).
List<ComplaintStatus> allowedNext(ComplaintStatus s) => switch (s) {
      // submitted: staff must receive first; cannot skip to closed
      ComplaintStatus.submitted => const [ComplaintStatus.received],
      // received: reviewed (multi-office gate) or directly in-progress
      ComplaintStatus.received => const [
          ComplaintStatus.reviewed,
          ComplaintStatus.inProgress
        ],
      // reviewed: multi-office gate passed — in-progress or resolve
      ComplaintStatus.reviewed => const [
          ComplaintStatus.inProgress,
          ComplaintStatus.resolved
        ],
      // inProgress: can only be resolved
      ComplaintStatus.inProgress => const [ComplaintStatus.resolved],
      // resolved: close or re-open
      ComplaintStatus.resolved => const [
          ComplaintStatus.closed,
          ComplaintStatus.inProgress
        ],
      ComplaintStatus.closed => const <ComplaintStatus>[],
      ComplaintStatus.flagged => const [
          ComplaintStatus.received,
          ComplaintStatus.submitted
        ],
      ComplaintStatus.needsReview => const [
          ComplaintStatus.received,
          ComplaintStatus.reviewed,
          ComplaintStatus.inProgress
        ],
    };

/// Result of the NLP/ML component: category, sentiment, priority.
class Classification {
  final String category;
  final int? categoryId;
  final String sentiment; // negative | neutral | positive
  final Priority priority;
  final double confidence; // 0..1
  final int? officeId;
  final List<int> coOfficeIds;
  final List<String> officeNames;
  final List<String> keywords;
  final bool categoryOnly;
  final bool isJoke;
  final String jokeReason;
  final List<String> jokeWords;
  final String triageStatus;
  final String userFeedbackMessage;

  const Classification({
    required this.category,
    this.categoryId,
    required this.sentiment,
    required this.priority,
    required this.confidence,
    this.officeId,
    this.coOfficeIds = const [],
    this.officeNames = const [],
    this.keywords = const [],
    this.categoryOnly = false,
    this.isJoke = false,
    this.jokeReason = '',
    this.jokeWords = const [],
    this.triageStatus = 'ROUTED',
    this.userFeedbackMessage = '',
  });

  factory Classification.fromJson(Map<String, dynamic> j) => Classification(
        category: (j['category'] as String?) ?? '',
        categoryId: (j['category_id'] as num?)?.toInt(),
        sentiment: (j['sentiment'] as String?) ?? 'neutral',
        priority: priorityFrom(j['priority'] as String?),
        confidence: (j['confidence'] as num?)?.toDouble() ?? 0,
        officeId: (j['office_id'] as num?)?.toInt(),
        coOfficeIds: ((j['co_office_ids'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        officeNames:
            List<String>.from((j['office_names'] as List?) ?? const []),
        keywords: List<String>.from((j['keywords'] as List?) ?? const []),
        categoryOnly: (j['category_only'] as bool?) ?? false,
        isJoke: (j['is_joke'] as bool?) ?? false,
        jokeReason: (j['joke_reason'] as String?) ?? '',
        jokeWords: List<String>.from((j['joke_words'] as List?) ?? const []),
        triageStatus: (j['triage_status'] as String?) ??
            (j['status'] as String?) ??
            'ROUTED',
        userFeedbackMessage: (j['user_feedback_message'] as String?) ?? '',
      );
}

class Complaint {
  final int id;
  final String title;
  final String description;
  final int categoryId;
  final int officeId;
  final int locationId;
  final String locationDetails;
  final String purok;
  final String landmark;
  final ComplaintStatus status;
  final Priority priority;
  final String sentiment;
  final DateTime createdAt;
  final String citizenName;
  final String citizenEmail;
  final String? attachmentName;
  final String? attachmentUrl;
  final List<int> coOfficeIds;
  final int? rating;
  final String? feedbackComment;
  final DateTime? feedbackAt;
  final bool flagged;
  final String? flagReason;
  final bool needsReview;

  bool get hasAttachment =>
      attachmentName != null && attachmentName!.trim().isNotEmpty;

  bool get isImageAttachment {
    if (!hasAttachment) return false;
    final lower = attachmentName!.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif');
  }

  const Complaint({
    required this.id,
    required this.title,
    required this.description,
    required this.categoryId,
    required this.officeId,
    required this.status,
    required this.priority,
    required this.sentiment,
    required this.createdAt,
    this.locationId = 0,
    this.locationDetails = '',
    this.purok = '',
    this.landmark = '',
    this.citizenName = '',
    this.citizenEmail = '',
    this.attachmentName,
    this.attachmentUrl,
    this.coOfficeIds = const [],
    this.rating,
    this.feedbackComment,
    this.feedbackAt,
    this.flagged = false,
    this.flagReason,
    this.needsReview = false,
  });

  Complaint copyWith({
    ComplaintStatus? status,
    String? attachmentName,
    String? attachmentUrl,
    int? rating,
    String? feedbackComment,
  }) =>
      Complaint(
        id: id,
        title: title,
        description: description,
        categoryId: categoryId,
        officeId: officeId,
        locationId: locationId,
        locationDetails: locationDetails,
        purok: purok,
        landmark: landmark,
        status: status ?? this.status,
        priority: priority,
        sentiment: sentiment,
        createdAt: createdAt,
        citizenName: citizenName,
        citizenEmail: citizenEmail,
        attachmentName: attachmentName ?? this.attachmentName,
        attachmentUrl: attachmentUrl ?? this.attachmentUrl,
        coOfficeIds: coOfficeIds,
        rating: rating ?? this.rating,
        feedbackComment: feedbackComment ?? this.feedbackComment,
        feedbackAt: feedbackAt,
        flagged: flagged,
        flagReason: flagReason,
        needsReview: needsReview,
      );

  factory Complaint.fromJson(Map<String, dynamic> j) => Complaint(
        id: (j['id'] as num).toInt(),
        title: (j['title'] as String?) ?? '',
        description: (j['description'] as String?) ?? '',
        categoryId: (j['category_id'] as num?)?.toInt() ?? 10,
        officeId: (j['office_id'] as num?)?.toInt() ?? 7,
        locationId: (j['location_id'] as num?)?.toInt() ?? 0,
        locationDetails: (j['location_details'] as String?) ?? '',
        purok: (j['purok'] as String?) ?? '',
        landmark: (j['landmark'] as String?) ?? '',
        status: statusFrom(j['status'] as String?),
        priority: priorityFrom(j['priority'] as String?),
        sentiment: (j['sentiment'] as String?) ?? 'neutral',
        createdAt: _dt(j['created_at']),
        citizenName: (j['citizen_name'] as String?) ?? '',
        citizenEmail: (j['citizen_email'] as String?) ?? '',
        attachmentName: j['attachment_name'] as String?,
        attachmentUrl: j['attachment_url'] as String?,
        coOfficeIds: ((j['co_office_ids'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        rating: (j['rating'] as num?)?.toInt(),
        feedbackComment: j['feedback_comment'] as String?,
        feedbackAt: j['feedback_at'] != null ? _dt(j['feedback_at']) : null,
        flagged: (j['flagged'] as bool?) ?? false,
        flagReason: j['flag_reason'] as String?,
        needsReview: (j['needs_review'] as bool?) ?? false,
      );
}

class ResponseEntry {
  final String message;
  final String staffName;
  final DateTime createdAt;
  final int? officeId;
  const ResponseEntry(this.message, this.staffName, this.createdAt,
      {this.officeId});

  factory ResponseEntry.fromJson(Map<String, dynamic> j) => ResponseEntry(
        (j['message'] as String?) ?? '',
        (j['staff_name'] as String?) ?? 'Office staff',
        _dt(j['created_at']),
        officeId: (j['office_id'] as num?)?.toInt(),
      );
}

/// Per-office assignment record from complaint_offices_tbl.
class AssignedOffice {
  final int officeId;
  final String status; // pending | in_progress | resolved
  final DateTime? updatedAt;
  const AssignedOffice(
      {required this.officeId, required this.status, this.updatedAt});

  factory AssignedOffice.fromJson(Map<String, dynamic> j) => AssignedOffice(
        officeId: (j['office_id'] as num).toInt(),
        status: (j['status'] as String?) ?? 'pending',
        updatedAt: j['updated_at'] != null
            ? DateTime.tryParse(j['updated_at'] as String)?.toLocal()
            : null,
      );
}

/// A flagged or needs_review complaint as returned by GET /api/admin/flagged-complaints.
class FlaggedComplaint {
  final int id;
  final String title;
  final String description;
  final String? flagReason;
  final bool flagged;
  final bool needsReview;
  final String status;
  final DateTime createdAt;
  final String citizenName;
  final int categoryId;
  final int officeId;
  final List<AssignedOffice> assignedOffices;

  const FlaggedComplaint({
    required this.id,
    required this.title,
    required this.description,
    this.flagReason,
    this.flagged = false,
    this.needsReview = false,
    required this.status,
    required this.createdAt,
    this.citizenName = '',
    this.categoryId = 0,
    this.officeId = 0,
    this.assignedOffices = const [],
  });

  factory FlaggedComplaint.fromJson(Map<String, dynamic> j) => FlaggedComplaint(
        id: (j['id'] as num).toInt(),
        title: (j['title'] as String?) ?? '',
        description: (j['description'] as String?) ?? '',
        flagReason: j['flag_reason'] as String?,
        flagged: (j['flagged'] as bool?) ?? false,
        needsReview: (j['needs_review'] as bool?) ?? false,
        status: (j['status'] as String?) ?? 'submitted',
        createdAt: _dt(j['created_at']),
        citizenName: (j['citizen_name'] as String?) ?? '',
        categoryId: (j['category_id'] as num?)?.toInt() ?? 0,
        officeId: (j['office_id'] as num?)?.toInt() ?? 0,
        assignedOffices: ((j['assigned_offices'] as List?) ?? const [])
            .map((e) =>
                AssignedOffice.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

class HistoryEntry {
  final ComplaintStatus status;
  final String note;
  final String by;
  final DateTime at;
  const HistoryEntry(this.status, this.note, this.by, this.at);

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        statusFrom(j['status'] as String?),
        (j['note'] as String?) ?? '',
        (j['by'] as String?) ?? '',
        _dt(j['at']),
      );
}

class ComplaintMessage {
  final int id;
  final String senderRole;
  final String senderName;
  final String message;
  final DateTime createdAt;

  const ComplaintMessage({
    required this.id,
    required this.senderRole,
    required this.senderName,
    required this.message,
    required this.createdAt,
  });

  factory ComplaintMessage.fromJson(Map<String, dynamic> j) => ComplaintMessage(
        id: (j['id'] as num?)?.toInt() ?? 0,
        senderRole: (j['sender_role'] as String?) ?? 'citizen',
        senderName: (j['sender_name'] as String?) ?? 'User',
        message: (j['message'] as String?) ?? '',
        createdAt: _dt(j['created_at']),
      );
}

class ActivityLogItem {
  final int id;
  final int? actorId;
  final String actorName;
  final String actorRole;
  final String action;
  final String summary;
  final String? targetType;
  final int? targetId;
  final DateTime createdAt;

  const ActivityLogItem({
    required this.id,
    this.actorId,
    required this.actorName,
    required this.actorRole,
    required this.action,
    required this.summary,
    this.targetType,
    this.targetId,
    required this.createdAt,
  });

  factory ActivityLogItem.fromJson(Map<String, dynamic> j) => ActivityLogItem(
        id: (j['id'] as num?)?.toInt() ?? 0,
        actorId: (j['actor_id'] as num?)?.toInt(),
        actorName: (j['actor_name'] as String?) ?? 'System',
        actorRole: (j['actor_role'] as String?) ?? 'system',
        action: (j['action'] as String?) ?? '',
        summary: (j['summary'] as String?) ?? '',
        targetType: j['target_type'] as String?,
        targetId: (j['target_id'] as num?)?.toInt(),
        createdAt: _dt(j['created_at']),
      );
}

/// EP-05: complaint + ML result + responses + status history + follow-up messages.
class ComplaintDetail {
  final Complaint complaint;
  final String locationName;
  final double confidence;
  final List<String> keywords;
  final List<ResponseEntry> responses;
  final List<HistoryEntry> history;
  final List<ComplaintMessage> messages;
  final List<AssignedOffice> assignedOffices;

  const ComplaintDetail({
    required this.complaint,
    required this.locationName,
    required this.confidence,
    required this.keywords,
    required this.responses,
    required this.history,
    this.messages = const [],
    this.assignedOffices = const [],
  });

  factory ComplaintDetail.fromJson(Map<String, dynamic> j) => ComplaintDetail(
        complaint: Complaint.fromJson(j),
        locationName: (j['location'] as String?) ?? '',
        confidence: (j['confidence'] as num?)?.toDouble() ?? 0,
        keywords: List<String>.from((j['keywords'] as List?) ?? const []),
        responses: ((j['responses'] as List?) ?? const [])
            .map((e) =>
                ResponseEntry.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        history: ((j['history'] as List?) ?? const [])
            .map((e) =>
                HistoryEntry.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        messages: ((j['messages'] as List?) ?? const [])
            .map((e) =>
                ComplaintMessage.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        assignedOffices: ((j['assigned_offices'] as List?) ?? const [])
            .map((e) =>
                AssignedOffice.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

class CategoryShare {
  final String name;
  final int percent;
  const CategoryShare(this.name, this.percent);
}

class LabelCount {
  final String label;
  final int count;
  const LabelCount(this.label, this.count);
}

class DashboardData {
  final int pending, inProgress, solved;
  final int pendingDelta, inProgressDelta, solvedDelta;
  final double serviceLevel, serviceTarget, feedbackRating;
  final List<String> chartLabels;
  final List<double> pendingSeries, inProgressSeries;
  final List<Complaint> recent;
  final List<CategoryShare> categories;

  const DashboardData({
    required this.pending,
    required this.inProgress,
    required this.solved,
    required this.pendingDelta,
    required this.inProgressDelta,
    required this.solvedDelta,
    required this.serviceLevel,
    required this.serviceTarget,
    required this.feedbackRating,
    required this.chartLabels,
    required this.pendingSeries,
    required this.inProgressSeries,
    required this.recent,
    required this.categories,
  });

  factory DashboardData.fromJson(Map<String, dynamic> j) {
    final chart = (j['chart'] as Map?)?.cast<String, dynamic>() ?? const {};
    List<double> nums(dynamic v) =>
        ((v as List?) ?? const []).map((e) => (e as num).toDouble()).toList();
    return DashboardData(
      pending: (j['pending'] as num?)?.toInt() ?? 0,
      inProgress: (j['in_progress'] as num?)?.toInt() ?? 0,
      solved: (j['solved'] as num?)?.toInt() ?? 0,
      pendingDelta: (j['pending_delta'] as num?)?.toInt() ?? 0,
      inProgressDelta: (j['in_progress_delta'] as num?)?.toInt() ?? 0,
      solvedDelta: (j['solved_delta'] as num?)?.toInt() ?? 0,
      serviceLevel: (j['service_level'] as num?)?.toDouble() ?? 0,
      serviceTarget: (j['service_target'] as num?)?.toDouble() ?? 75,
      feedbackRating: (j['feedback_rating'] as num?)?.toDouble() ?? 0,
      chartLabels: List<String>.from((chart['labels'] as List?) ?? const []),
      pendingSeries: nums(chart['pending']),
      inProgressSeries: nums(chart['in_progress']),
      recent: ((j['recent'] as List?) ?? const [])
          .map((e) => Complaint.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      categories: ((j['categories'] as List?) ?? const [])
          .map((e) => CategoryShare(
              (e as Map)['name'] as String, (e['percent'] as num).toInt()))
          .toList(),
    );
  }
}

class CitizenDashboardDay {
  final DateTime date;
  final int pending, inProgress;

  const CitizenDashboardDay({
    required this.date,
    required this.pending,
    required this.inProgress,
  });

  factory CitizenDashboardDay.fromJson(Map<String, dynamic> json) =>
      CitizenDashboardDay(
        date: DateTime.parse(json['date'] as String),
        pending: (json['pending'] as num?)?.toInt() ?? 0,
        inProgress: (json['in_progress'] as num?)?.toInt() ?? 0,
      );
}

class CitizenDashboardStats {
  final int totalComplaints;
  final int pending, inProgress, solved;
  final int pendingDelta, inProgressDelta, solvedDelta;
  final double serviceLevelPercent, target;
  final double? feedbackAverage;
  final int feedbackCount;
  final List<CitizenDashboardDay> daily;

  const CitizenDashboardStats({
    required this.totalComplaints,
    required this.pending,
    required this.inProgress,
    required this.solved,
    required this.pendingDelta,
    required this.inProgressDelta,
    required this.solvedDelta,
    required this.serviceLevelPercent,
    required this.target,
    required this.feedbackAverage,
    required this.feedbackCount,
    required this.daily,
  });

  factory CitizenDashboardStats.fromJson(Map<String, dynamic> json) =>
      CitizenDashboardStats(
        totalComplaints: (json['total_complaints'] as num?)?.toInt() ?? 0,
        pending: (json['pending'] as num?)?.toInt() ?? 0,
        inProgress: (json['in_progress'] as num?)?.toInt() ?? 0,
        solved: (json['solved'] as num?)?.toInt() ?? 0,
        pendingDelta: (json['pending_delta'] as num?)?.toInt() ?? 0,
        inProgressDelta: (json['in_progress_delta'] as num?)?.toInt() ?? 0,
        solvedDelta: (json['solved_delta'] as num?)?.toInt() ?? 0,
        serviceLevelPercent:
            (json['service_level_percent'] as num?)?.toDouble() ?? 0,
        target: (json['target'] as num?)?.toDouble() ?? 75,
        feedbackAverage: (json['feedback_average'] as num?)?.toDouble(),
        feedbackCount: (json['feedback_count'] as num?)?.toInt() ?? 0,
        daily: ((json['daily'] as List?) ?? const [])
            .map((row) => CitizenDashboardDay.fromJson(
                (row as Map).cast<String, dynamic>()))
            .toList(),
      );
}

/// Filters for GET /api/reports (EP-08).
class ReportFilter {
  final int days; // 0 = all time
  final int? officeId;
  final int? categoryId;
  const ReportFilter({this.days = 30, this.officeId, this.categoryId});
}

class ReportData {
  final int total, open, resolved;
  final List<LabelCount> byCategory, byOffice, byPriority, byStatus;
  final List<Complaint> rows;

  const ReportData({
    required this.total,
    required this.open,
    required this.resolved,
    required this.byCategory,
    required this.byOffice,
    required this.byPriority,
    required this.byStatus,
    required this.rows,
  });

  double get serviceLevel => total == 0 ? 0 : resolved / total * 100;

  factory ReportData.fromJson(Map<String, dynamic> j) {
    List<LabelCount> lc(dynamic v) => ((v as List?) ?? const [])
        .map((e) => LabelCount(
            (e as Map)['label'] as String, (e['count'] as num).toInt()))
        .toList();
    return ReportData(
      total: (j['total'] as num?)?.toInt() ?? 0,
      open: (j['open'] as num?)?.toInt() ?? 0,
      resolved: (j['resolved'] as num?)?.toInt() ?? 0,
      byCategory: lc(j['by_category']),
      byOffice: lc(j['by_office']),
      byPriority: lc(j['by_priority']),
      byStatus: lc(j['by_status']),
      rows: ((j['rows'] as List?) ?? const [])
          .map((e) => Complaint.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
    );
  }
}

class UserRecord {
  final int id;
  final String name;
  final String email;
  final UserRole role;
  final int? officeId;
  final bool active;
  final bool isActive;
  const UserRecord(
    this.id,
    this.name,
    this.email,
    this.role,
    this.officeId,
    this.active, {
    bool? isActive,
  }) : isActive = isActive ?? active;

  factory UserRecord.fromJson(Map<String, dynamic> j) {
    final activeFlag = (j['active'] as bool?) ?? true;
    final isActiveFlag = (j['is_active'] as bool?) ?? activeFlag;
    return UserRecord(
      (j['id'] as num).toInt(),
      (j['name'] as String?) ?? '',
      (j['email'] as String?) ?? '',
      UserRole.values.firstWhere((r) => r.name == j['role'],
          orElse: () => UserRole.citizen),
      (j['office_id'] as num?)?.toInt(),
      activeFlag && isActiveFlag,
      isActive: isActiveFlag && activeFlag,
    );
  }
}

class OfficeSummary {
  final int id;
  final String name;
  final int staffCount, openCount, totalCount;
  const OfficeSummary(
      this.id, this.name, this.staffCount, this.openCount, this.totalCount);

  factory OfficeSummary.fromJson(Map<String, dynamic> j) => OfficeSummary(
        (j['id'] as num).toInt(),
        (j['name'] as String?) ?? '',
        (j['staff_count'] as num?)?.toInt() ?? 0,
        (j['open_count'] as num?)?.toInt() ?? 0,
        (j['total_count'] as num?)?.toInt() ?? 0,
      );
}

class AppNotice {
  final String text;
  final DateTime at;
  final int? complaintId;
  final bool isRead;
  const AppNotice(this.text, this.at, this.complaintId, {this.isRead = false});

  factory AppNotice.fromJson(Map<String, dynamic> j) => AppNotice(
        (j['text'] as String?) ?? '',
        _dt(j['at']),
        (j['complaint_id'] as num?)?.toInt(),
        isRead: (j['is_read'] as bool?) ?? false,
      );
}

class AnnouncementItem {
  final int id;
  final String title;
  final String content;
  final String category;
  final String status; // 'approved' | 'pending' | 'rejected'
  final bool isActive;
  final int createdById;
  final String createdByName;
  final String createdByRole;
  final String? reviewedByName;
  final DateTime createdAt;

  const AnnouncementItem({
    required this.id,
    required this.title,
    required this.content,
    required this.category,
    required this.status,
    required this.isActive,
    required this.createdById,
    required this.createdByName,
    required this.createdByRole,
    this.reviewedByName,
    required this.createdAt,
  });

  factory AnnouncementItem.fromJson(Map<String, dynamic> j) => AnnouncementItem(
        id: (j['id'] as num).toInt(),
        title: (j['title'] as String?) ?? '',
        content: (j['content'] as String?) ?? '',
        category: (j['category'] as String?) ?? 'Announcement',
        status: (j['status'] as String?) ?? 'approved',
        isActive: (j['is_active'] as bool?) ?? true,
        createdById: (j['created_by_id'] as num?)?.toInt() ?? 0,
        createdByName: (j['created_by_name'] as String?) ?? 'Admin',
        createdByRole: (j['created_by_role'] as String?) ?? 'admin',
        reviewedByName: j['reviewed_by_name'] as String?,
        createdAt: _dt(j['created_at']),
      );
}
