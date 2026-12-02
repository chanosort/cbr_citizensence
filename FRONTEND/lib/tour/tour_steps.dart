import '../core/constants.dart';

/// Data model for a single guided-tour step.
/// All tour copy lives in this file so it is easy to edit or translate (e.g. English / Bisaya).
class TourStepText {
  const TourStepText({
    required this.id,
    required this.title,
    required this.description,
  });

  final String id;
  final String title;
  final String description;
}

class TourCopy {
  TourCopy._();

  static const String okayButton = 'Okay';
  static const String lastButton = 'Got it!';
  static const String skipButton = 'Skip';

  static List<TourStepText> dashboardStepsFor(UserRole role) {
    switch (role) {
      case UserRole.citizen:
        return citizenDashboardSteps;
      case UserRole.staff:
        return staffDashboardSteps;
      case UserRole.admin:
        return adminDashboardSteps;
    }
  }

  static const List<TourStepText> citizenDashboardSteps = [
    TourStepText(
      id: 'citizen_submit',
      title: 'Submit a Complaint',
      description: 'Tap here anytime to report a concern in your barangay. Our system helps route it to the right city office.',
    ),
    TourStepText(
      id: 'citizen_tracking',
      title: 'My Complaints',
      description: 'Open this to view all complaints you have filed and check their latest progress.',
    ),
    TourStepText(
      id: 'citizen_analytics',
      title: 'Your Complaint Analytics',
      description: 'Track your complaint counts, all-time total, ratings, and recent trends.',
    ),
    TourStepText(
      id: 'citizen_status',
      title: 'Status & Updates',
      description: 'See your recent complaints and their status here. Tap any complaint to view full details or notifications.',
    ),
    TourStepText(
      id: 'citizen_menu',
      title: 'Profile & Menu',
      description: 'Use the menu to switch pages, check notifications, change settings, or log out.',
    ),
    TourStepText(
      id: 'citizen_help',
      title: 'Help & Replay Tour',
      description: 'Tap this help icon whenever you want to replay this guided tour.',
    ),
  ];

  static const List<TourStepText> staffDashboardSteps = [
    TourStepText(
      id: 'staff_assigned',
      title: 'Assigned Complaints',
      description: 'View complaints routed to your city office, sorted by urgency so critical cases come first.',
    ),
    TourStepText(
      id: 'staff_review',
      title: 'Complaint Overview',
      description: 'Monitor pending, in-progress, and resolved complaints for your office at a glance.',
    ),
    TourStepText(
      id: 'staff_update',
      title: 'Update Status & Respond',
      description: 'Tap any complaint in the list to review details, update its status, or send a reply to the citizen.',
    ),
    TourStepText(
      id: 'staff_menu',
      title: 'Menu & Replay Tour',
      description: 'Use the menu to navigate or tap the help icon anytime to replay this tour.',
    ),
  ];

  static const List<TourStepText> adminDashboardSteps = [
    TourStepText(
      id: 'admin_summary',
      title: 'Dashboard Summary',
      description: 'Track citywide complaint totals, service-level target progress, and citizen feedback ratings.',
    ),
    TourStepText(
      id: 'admin_reports',
      title: 'Reports & Analytics',
      description: 'Open Reports to explore complaint trends, office performance, and exportable summaries.',
    ),
    TourStepText(
      id: 'admin_users',
      title: 'Manage Offices & Users',
      description: 'Manage staff accounts, office assignments, and flagged complaints from the sidebar.',
    ),
    TourStepText(
      id: 'admin_menu',
      title: 'Menu & Replay Tour',
      description: 'Use the menu to navigate or tap the help icon anytime to replay this tour.',
    ),
  ];

  static const List<TourStepText> submitComplaintSteps = [
    TourStepText(
      id: 'submit_description',
      title: 'Describe What Happened',
      description: 'Write your concern in English, Tagalog, or Bisaya. The system reads this to suggest the category and priority.',
    ),
    TourStepText(
      id: 'submit_category',
      title: 'Category',
      description: 'Auto-detected from your description. You can change it if another category fits better.',
    ),
    TourStepText(
      id: 'submit_location',
      title: 'Incident Location',
      description: 'Select the barangay where the issue happened, then enter its purok and a nearby landmark.',
    ),
    TourStepText(
      id: 'submit_photo',
      title: 'Photo Proof (Optional)',
      description: 'Attach a clear photo or PDF so city staff can verify and respond faster.',
    ),
    TourStepText(
      id: 'submit_button',
      title: 'Submit Complaint',
      description: 'Once you agree to the terms, tap Submit complaint to send it straight to the assigned office.',
    ),
  ];
}
