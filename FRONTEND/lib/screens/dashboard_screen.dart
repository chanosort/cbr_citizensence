import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart' show ContentAlign;

import '../core/constants.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../providers/auth_provider.dart';
import '../providers/dashboard_provider.dart';
import '../services/api_service.dart';
import '../tour/guided_tour.dart';
import '../tour/tour_steps.dart';
import '../widgets/app_shell.dart';
import '../widgets/charts.dart';
import '../widgets/chips.dart';
import '../widgets/help_tip.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _menuKey = GlobalKey();
  final _helpKey = GlobalKey();
  final _profileKey = GlobalKey();
  final _submitBtnKey = GlobalKey();
  final _recentKey = GlobalKey();
  final _statsKey = GlobalKey();
  final _trendKey = GlobalKey();
  final _navMyComplaintsKey = GlobalKey();
  final _navAssignedKey = GlobalKey();
  final _navReportsKey = GlobalKey();
  final _navUsersKey = GlobalKey();
  bool _tourChecked = false;
  late bool _announcementsPending;

  @override
  void initState() {
    super.initState();
    _announcementsPending =
        context.read<AuthProvider>().consumeLandingAnnouncementsPrompt();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<DashboardProvider>().load();
      if (context.read<AuthProvider>().user?.role == UserRole.citizen) {
        context.read<DashboardProvider>().loadCitizenStats(forceClear: true);
      }
    });
  }

  Future<bool> _startTour({bool force = false, VoidCallback? onClosed}) async {
    if (!mounted) return false;
    final user = context.read<AuthProvider>().user;
    if (user == null || user.role != UserRole.citizen) return false;
    const steps = TourCopy.citizenDashboardSteps;

    final specs = [
      TourTargetSpec(step: steps[0], key: _submitBtnKey, align: ContentAlign.bottom),
      TourTargetSpec(step: steps[1], key: _navMyComplaintsKey, align: ContentAlign.right),
      TourTargetSpec(step: steps[2], key: _statsKey, align: ContentAlign.bottom),
      TourTargetSpec(step: steps[3], key: _recentKey, align: ContentAlign.top),
      TourTargetSpec(
        step: steps[4],
        key: _menuKey.currentContext != null ? _menuKey : _profileKey,
        align: ContentAlign.bottom,
      ),
      TourTargetSpec(step: steps[5], key: _helpKey, align: ContentAlign.bottom),
    ];

    return GuidedTourController.startIfNeeded(
      context,
      flagKey: GuidedTourController.dashboardFlagKey(user.id, user.role),
      newAccountFlagKey:
          GuidedTourController.newAccountFlagKey(user.id, user.role),
      specs: specs,
      force: force,
      onClosed: onClosed,
    );
  }

  Future<void> _runLandingFlow() async {
    final tourOpened = await _startTour(onClosed: _showLandingAnnouncements);
    if (!tourOpened) await _showLandingAnnouncements();
  }

  Future<void> _showLandingAnnouncements() async {
    if (!mounted || !_announcementsPending) return;
    _announcementsPending = false;
    try {
      final items = await context.read<ApiService>().publicAnnouncements();
      if (!mounted || items.isEmpty || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      var page = 0;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            final item = items[page];
            return AlertDialog(
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              clipBehavior: Clip.antiAlias,
              titlePadding: EdgeInsets.zero,
              title: Container(
                decoration: const BoxDecoration(
                  color: AppColors.navy,
                  border: Border(
                    bottom: BorderSide(color: AppColors.gold, width: 3),
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                    horizontal: 18, vertical: 14),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.campaign_outlined,
                            color: Colors.white, size: 24),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'City Announcements',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              contentPadding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  key: ValueKey(page),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item.category.trim().isNotEmpty) ...[
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: context.accentCol.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            child: Text(
                              item.category.toUpperCase(),
                              style: TextStyle(
                                color: context.accentCol,
                                fontWeight: FontWeight.w700,
                                fontSize: 11,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Text(
                        item.title,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        item.content,
                        style: TextStyle(color: context.mutedCol, height: 1.5),
                      ),
                    ],
                  ),
                ),
              ),
              actionsPadding: const EdgeInsets.fromLTRB(12, 0, 16, 12),
              actionsAlignment: items.length > 1
                  ? MainAxisAlignment.spaceBetween
                  : MainAxisAlignment.end,
              actions: [
                if (items.length > 1)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Previous announcement',
                        onPressed: page == 0
                            ? null
                            : () => setDialogState(() => page--),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text(
                        '${page + 1} of ${items.length}',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      IconButton(
                        tooltip: 'Next announcement',
                        onPressed: page == items.length - 1
                            ? null
                            : () => setDialogState(() => page++),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Continue'),
                ),
              ],
            );
          },
        ),
      );
    } catch (_) {
      // Keep the landing page available if announcements cannot be loaded.
    }
  }

  @override
  Widget build(BuildContext context) {
    final dash = context.watch<DashboardProvider>();
    final user = context.watch<AuthProvider>().user;
    final data = dash.data;

    Widget body;
    if (dash.loading && data == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (dash.error != null) {
      if (_announcementsPending) {
        WidgetsBinding.instance.addPostFrameCallback(
            (_) => _showLandingAnnouncements());
      }
      body = Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.cloud_off_rounded, size: 40, color: context.mutedCol),
          const SizedBox(height: 10),
          Text(dash.error!),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: () => context.read<DashboardProvider>().load(),
            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('Try again')),
          ),
        ]),
      );
    } else if (data == null || user == null) {
      body = const SizedBox.shrink();
    } else {
      final dashboardProvider = context.read<DashboardProvider>();
      if (!_tourChecked) {
        _tourChecked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _runLandingFlow());
      }
      body = _Content(
        data: data,
        citizenStats: dash.citizenStats,
        citizenStatsLoading: dash.citizenStatsLoading,
        citizenStatsError: dash.citizenStatsError,
        citizenChartDays: dash.citizenChartDays,
        user: user,
        submitBtnKey: _submitBtnKey,
        recentKey: _recentKey,
        statsKey: _statsKey,
        trendKey: _trendKey,
        onRefresh: () async {
          await dashboardProvider.load(forceClear: true);
          if (user.role == UserRole.citizen) {
            await dashboardProvider.loadCitizenStats(forceClear: true);
          }
        },
        onCitizenRetry: () => dashboardProvider.loadCitizenStats(forceClear: true),
        onCitizenRangeChanged: (days) => dashboardProvider.loadCitizenStats(days: days),
      );
    }

    return AppShell(
      title: 'Overview',
      activeLabel: 'Dashboard',
      menuKey: _menuKey,
      helpKey: _helpKey,
      profileKey: _profileKey,
      navKeys: {
        UserRole.citizen.listLabel: _navMyComplaintsKey,
        UserRole.staff.listLabel: _navAssignedKey,
        'Reports': _navReportsKey,
        'Users & Offices': _navUsersKey,
      },
      onReplayTour: user?.role == UserRole.citizen ? () => _startTour(force: true) : null,
      child: body,
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({
    required this.data,
    required this.citizenStats,
    required this.citizenStatsLoading,
    required this.citizenStatsError,
    required this.citizenChartDays,
    required this.user,
    required this.submitBtnKey,
    required this.recentKey,
    required this.statsKey,
    required this.trendKey,
    required this.onRefresh,
    required this.onCitizenRetry,
    required this.onCitizenRangeChanged,
  });
  final DashboardData data;
  final CitizenDashboardStats? citizenStats;
  final bool citizenStatsLoading;
  final String? citizenStatsError;
  final int citizenChartDays;
  final AppUser user;
  final GlobalKey submitBtnKey;
  final GlobalKey recentKey;
  final GlobalKey statsKey;
  final GlobalKey trendKey;
  final Future<void> Function() onRefresh;
  final VoidCallback onCitizenRetry;
  final ValueChanged<int> onCitizenRangeChanged;

  @override
  Widget build(BuildContext context) {
    final isCitizen = user.role == UserRole.citizen;
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 900;
      final recent = _RecentCard(
        headerKey: recentKey,
        complaints: data.recent,
        isCitizen: isCitizen,
        listRoute: user.role.listRoute,
      );
      final cats = _CategoryCard(shares: data.categories);
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            _Greeting(user: user, submitBtnKey: submitBtnKey),
            const SizedBox(height: 16),
            if (isCitizen) ...[
              KeyedSubtree(
                key: statsKey,
                child: CitizenAnalyticsSection(
                  stats: citizenStats,
                  loading: citizenStatsLoading,
                  error: citizenStatsError,
                  days: citizenChartDays,
                hasComplaints: (citizenStats?.totalComplaints ?? 0) > 0,
                  onRetry: onCitizenRetry,
                  onRangeChanged: onCitizenRangeChanged,
                ),
              ),
            ] else ...[
              KeyedSubtree(key: statsKey, child: _StatsPanel(d: data)),
              const SizedBox(height: 18),
              KeyedSubtree(key: trendKey, child: _TrendCard(d: data)),
            ],
            const SizedBox(height: 18),
            if (wide)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 6, child: recent),
                const SizedBox(width: 18),
                Expanded(flex: 4, child: cats),
              ])
            else ...[
              recent,
              const SizedBox(height: 18),
              cats,
            ],
          ],
        ),
      );
    });
  }
}

class CitizenAnalyticsSection extends StatelessWidget {
  const CitizenAnalyticsSection({
    super.key,
    required this.stats,
    required this.loading,
    required this.error,
    required this.days,
    required this.hasComplaints,
    required this.onRetry,
    required this.onRangeChanged,
  });

  final CitizenDashboardStats? stats;
  final bool loading;
  final String? error;
  final int days;
  final bool hasComplaints;
  final VoidCallback onRetry;
  final ValueChanged<int> onRangeChanged;

  @override
  Widget build(BuildContext context) {
    if (loading && stats == null) {
      return const _AnalyticsSkeleton();
    }
    if (error != null && stats == null) {
      return _Card(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_rounded, size: 38),
            const SizedBox(height: 8),
            Text(error!, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ]),
        ),
      );
    }
    if (!hasComplaints) {
      return _Card(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.insights_rounded, size: 38, color: context.mutedCol),
            const SizedBox(height: 8),
            const Text(
              'You have no complaints yet. Tap Submit a complaint to start.',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ]),
        ),
      );
    }
    final value = stats;
    if (value == null) return const SizedBox.shrink();
    return Column(children: [
      _CitizenStatsPanel(stats: value),
      const SizedBox(height: 18),
      _CitizenTrendCard(
        stats: value,
        days: days,
        onRangeChanged: onRangeChanged,
      ),
    ]);
  }
}

class _AnalyticsSkeleton extends StatelessWidget {
  const _AnalyticsSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget block(double height, {double? width}) => Container(
          height: height,
          width: width,
          decoration: BoxDecoration(
            color: context.borderCol.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(8),
          ),
        );
    return Column(key: const Key('citizen-analytics-skeleton'), children: [
      Container(
        height: 190,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: context.panelBg,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(children: [
          for (var i = 0; i < 3; i++) ...[
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  block(28, width: 30),
                  const SizedBox(height: 12),
                  block(14, width: 75),
                  const SizedBox(height: 8),
                  block(28, width: 82),
                  const Spacer(),
                  block(3),
                ])),
            if (i < 2) const SizedBox(width: 14),
          ],
        ]),
      ),
      const SizedBox(height: 18),
      Container(
        height: 300,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: context.cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.borderCol),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            block(18, width: 160),
            const Spacer(),
            block(28, width: 105)
          ]),
          const SizedBox(height: 22),
          block(3, width: 130),
          const SizedBox(height: 18),
          Expanded(
              child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [for (var i = 0; i < 5; i++) block(1)],
          )),
        ]),
      ),
    ]);
  }
}

class _CitizenStatsPanel extends StatelessWidget {
  const _CitizenStatsPanel({required this.stats});
  final CitizenDashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final cards = [
      _StatBlock(
        icon: Icons.hourglass_top_rounded,
        color: AppColors.seal,
        label: 'Pending',
        value: stats.pending,
        delta: stats.pendingDelta,
        goodWhenUp: false,
      ),
      _StatBlock(
        icon: Icons.autorenew_rounded,
        color: const Color(0xFFEF9F1A),
        label: 'In Progress',
        value: stats.inProgress,
        delta: stats.inProgressDelta,
        goodWhenUp: true,
      ),
      _StatBlock(
        icon: Icons.task_alt_rounded,
        color: AppColors.forest,
        label: 'Solved',
        value: stats.solved,
        delta: stats.solvedDelta,
        goodWhenUp: true,
      ),
    ];

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 960;
      final complaintTotal =
          _CitizenComplaintTotal(total: stats.totalComplaints);
      final feedback = Column(mainAxisSize: MainAxisSize.min, children: [
        const Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
          Text('Feedback Rating',
              style: TextStyle(fontWeight: FontWeight.w800)),
          HelpTip(
            message:
                'The average of the ratings you gave on your resolved complaints.',
          ),
        ]),
        const SizedBox(height: 5),
        _CitizenFeedback(rating: stats.feedbackAverage),
      ]);

      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: context.panelBg,
          borderRadius: BorderRadius.circular(22),
          border: context.isDark ? Border.all(color: context.borderCol) : null,
        ),
        child: wide
            ? Row(children: [
                Expanded(
                  flex: 6,
                  child: Row(children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 16),
                      Expanded(child: cards[i]),
                    ],
                  ]),
                ),
                Container(
                  width: 1,
                  height: 160,
                  color: context.borderCol,
                  margin: const EdgeInsets.symmetric(horizontal: 22),
                ),
                Expanded(
                  flex: 5,
                  child: Row(children: [
                    Expanded(child: Center(child: complaintTotal)),
                    Expanded(child: Center(child: feedback)),
                  ]),
                ),
              ])
            : Column(children: [
                Wrap(
                  spacing: 20,
                  runSpacing: 20,
                  children: [
                    for (final card in cards)
                      SizedBox(
                        width: box.maxWidth >= 340
                            ? (box.maxWidth - 20) / 2
                            : box.maxWidth,
                        child: card,
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Divider(color: context.borderCol),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 24,
                  runSpacing: 20,
                  alignment: WrapAlignment.center,
                  children: [
                    complaintTotal,
                    SizedBox(width: 190, child: Center(child: feedback))
                  ],
                ),
              ]),
      );
    });
  }
}

class _CitizenComplaintTotal extends StatelessWidget {
  const _CitizenComplaintTotal({required this.total});
  final int total;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.assignment_outlined, size: 46, color: context.accentCol),
          const SizedBox(height: 8),
          const Text('Total Complaints',
              style: TextStyle(fontWeight: FontWeight.w800)),
          Text('All time', style: TextStyle(color: context.mutedCol, fontSize: 12)),
          const SizedBox(height: 6),
          Text('$total',
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
        ],
      );
}

class _CitizenFeedback extends StatelessWidget {
  const _CitizenFeedback({required this.rating});
  final double? rating;

  @override
  Widget build(BuildContext context) {
    if (rating == null) {
      return SizedBox(
        width: 190,
        child: Column(children: [
          Icon(Icons.sentiment_satisfied_alt_rounded,
              size: 42, color: context.accentCol),
          const SizedBox(height: 4),
          Text('All time',
              style: TextStyle(color: context.mutedCol, fontSize: 12)),
          const SizedBox(height: 3),
          const Text('No ratings yet',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            'Rate your resolved complaints to see your average here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.mutedCol, fontSize: 12),
          ),
        ]),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.sentiment_satisfied_alt_rounded,
          size: 42, color: context.accentCol),
      const SizedBox(height: 4),
      Text('All time', style: TextStyle(color: context.mutedCol, fontSize: 12)),
      Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(rating!.toStringAsFixed(1),
                style:
                    const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
            const SizedBox(width: 4),
            Text('of 5',
                style: TextStyle(
                    color: context.mutedCol, fontWeight: FontWeight.w600)),
          ]),
    ]);
  }
}

class _CitizenTrendCard extends StatelessWidget {
  const _CitizenTrendCard({
    required this.stats,
    required this.days,
    required this.onRangeChanged,
  });
  final CitizenDashboardStats stats;
  final int days;
  final ValueChanged<int> onRangeChanged;

  @override
  Widget build(BuildContext context) {
    final labels = stats.daily.map((e) => shortDay(e.date)).toList();
    final pending = stats.daily.map((e) => e.pending.toDouble()).toList();
    final progress = stats.daily.map((e) => e.inProgress.toDouble()).toList();
    final hasData = stats.daily.length >= 2;
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 8,
          children: [
            const Wrap(
                alignment: WrapAlignment.start,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
              Text('Total Complaints',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              HelpTip(
                message:
                    'See how many of your complaints were submitted each day and their current status.',
              ),
            ]),
            DropdownButton<int>(
              value: days,
              isDense: true,
              underline: const SizedBox.shrink(),
              borderRadius: BorderRadius.circular(12),
              items: const [7, 14, 30]
                  .map((n) =>
                      DropdownMenuItem(value: n, child: Text('Last $n days')))
                  .toList(),
              onChanged: (value) {
                if (value != null) onRangeChanged(value);
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        const CitizenTrendLegend(),
        const SizedBox(height: 12),
        SizedBox(
          height: 260,
          child: hasData
              ? LineChartView(
                  labels: labels,
                  a: pending,
                  b: progress,
                  aName: 'Pending',
                  bName: 'In Progress',
                  aColor: const Color(0xFF2F6BDB),
                  bColor: const Color(0xFF35C2F0),
                )
              : Center(
                  child: Text('No chart data yet.',
                      style: TextStyle(color: context.mutedCol))),
        ),
      ]),
    );
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting({required this.user, required this.submitBtnKey});
  final AppUser user;
  final GlobalKey submitBtnKey;

  @override
  Widget build(BuildContext context) {
    final sub = switch (user.role) {
      UserRole.citizen => 'Here is where your complaints stand.',
      UserRole.staff => 'Complaints routed to ${officeById(user.officeId ?? 7).shortName}.',
      UserRole.admin => 'Citywide complaint activity.',
    };
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 12,
      children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Hello, ${user.firstName}',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(sub, style: TextStyle(color: context.mutedCol)),
        ]),
        if (user.role == UserRole.citizen)
          ElevatedButton.icon(
            key: submitBtnKey,
            onPressed: () => context.go('/submit-complaint'),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Submit a complaint'),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Stats panel (Pending / In Progress / Solved + service level + feedback)
// ---------------------------------------------------------------------------
class _StatsPanel extends StatelessWidget {
  const _StatsPanel({required this.d});
  final DashboardData d;

  @override
  Widget build(BuildContext context) {
    final stats = [
      _StatBlock(
        icon: Icons.hourglass_top_rounded,
        color: AppColors.seal,
        label: 'Pending',
        value: d.pending,
        delta: d.pendingDelta,
        goodWhenUp: false,
      ),
      _StatBlock(
        icon: Icons.autorenew_rounded,
        color: const Color(0xFFEF9F1A),
        label: 'In Progress',
        value: d.inProgress,
        delta: d.inProgressDelta,
        goodWhenUp: true,
      ),
      _StatBlock(
        icon: Icons.task_alt_rounded,
        color: AppColors.forest,
        label: 'Solved',
        value: d.solved,
        delta: d.solvedDelta,
        goodWhenUp: true,
      ),
    ];
    final ring = _ServiceRing(level: d.serviceLevel, target: d.serviceTarget);
    final feedback = _Feedback(rating: d.feedbackRating);

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 860;
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: context.panelBg,
          borderRadius: BorderRadius.circular(22),
          border: context.isDark ? Border.all(color: context.borderCol) : null,
        ),
        child: wide
            ? Row(children: [
                Expanded(
                  flex: 6,
                  child: Row(children: [
                    for (var i = 0; i < stats.length; i++) ...[
                      if (i > 0) const SizedBox(width: 16),
                      Expanded(child: stats[i]),
                    ],
                  ]),
                ),
                Container(width: 1, height: 160, color: context.borderCol, margin: const EdgeInsets.symmetric(horizontal: 22)),
                Expanded(
                  flex: 5,
                  child: Row(children: [Expanded(child: Center(child: ring)), Expanded(child: Center(child: feedback))]),
                ),
              ])
            : Column(children: [
                Wrap(spacing: 28, runSpacing: 20, children: [
                  for (final s in stats) SizedBox(width: 150, child: s),
                ]),
                const SizedBox(height: 20),
                Divider(color: context.borderCol),
                const SizedBox(height: 12),
                Wrap(spacing: 32, runSpacing: 20, alignment: WrapAlignment.center, children: [ring, feedback]),
              ]),
      );
    });
  }
}

class _StatBlock extends StatelessWidget {
  const _StatBlock({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.delta,
    required this.goodWhenUp,
  });
  final IconData icon;
  final Color color;
  final String label;
  final int value, delta;
  final bool goodWhenUp;

  @override
  Widget build(BuildContext context) {
    final good = delta == 0 ? true : (delta > 0) == goodWhenUp;
    final badge = good ? AppColors.forest : AppColors.star;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: color, size: 30),
      const SizedBox(height: 10),
      Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      Text('Last 7 days', style: TextStyle(color: context.mutedCol, fontSize: 12)),
      const SizedBox(height: 8),
      Row(children: [
        Text('$value', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, height: 1.1)),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: badge, borderRadius: BorderRadius.circular(10)),
          child: Text('${delta > 0 ? '+' : ''}$delta%',
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
        ),
      ]),
      const SizedBox(height: 12),
      Container(height: 3, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
    ]);
  }
}

class _ServiceRing extends StatelessWidget {
  const _ServiceRing({required this.level, required this.target});
  final double level, target;

  @override
  Widget build(BuildContext context) {
    final color = level >= target ? AppColors.forest : const Color(0xFFEF9F1A);
    return SizedBox(
      width: 160,
      height: 160,
      child: Stack(alignment: Alignment.center, children: [
        Positioned.fill(
          child: CustomPaint(
            painter: RingPainter(
              value: level / 100,
              color: color,
              trackColor: context.isDark ? context.borderCol : Colors.white,
            ),
          ),
        ),
        Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Service Level', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 2),
          Text('${level.toStringAsFixed(1)}%',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          Text('Target ${target.toStringAsFixed(0)}%',
              style: TextStyle(color: context.mutedCol, fontSize: 11.5)),
        ]),
      ]),
    );
  }
}

class _Feedback extends StatelessWidget {
  const _Feedback({required this.rating});
  final double rating;

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.sentiment_satisfied_alt_rounded, size: 46, color: context.accentCol),
      const SizedBox(height: 8),
      const Text('Feedback Rating', style: TextStyle(fontWeight: FontWeight.w800)),
      Text('All time', style: TextStyle(color: context.mutedCol, fontSize: 12)),
      const SizedBox(height: 6),
      Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(rating.toStringAsFixed(1), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
          const SizedBox(width: 4),
          Text('of 5', style: TextStyle(color: context.mutedCol, fontWeight: FontWeight.w600)),
        ],
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Total complaints trend
// ---------------------------------------------------------------------------
class _Card extends StatelessWidget {
  const _Card({required this.child}) : padding = const EdgeInsets.all(20);
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: context.cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.borderCol),
        ),
        child: child,
      );
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.d});
  final DashboardData d;

  @override
  Widget build(BuildContext context) {
    final hasData = d.pendingSeries.length >= 2 && d.chartLabels.length == d.pendingSeries.length;
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Text('Total Complaints', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: context.borderCol),
            ),
            child: Text('Last 14 days', style: TextStyle(fontSize: 12, color: context.mutedCol)),
          ),
        ]),
        const SizedBox(height: 10),
        const CitizenTrendLegend(),
        const SizedBox(height: 12),
        SizedBox(
          height: 260,
          child: hasData
              ? LineChartView(
                  labels: d.chartLabels,
                  a: d.pendingSeries,
                  b: d.inProgressSeries,
                  aName: 'Pending',
                  bName: 'In Progress',
                  aColor: const Color(0xFF2F6BDB),
                  bColor: const Color(0xFF35C2F0),
                )
              : Center(child: Text('No chart data yet.', style: TextStyle(color: context.mutedCol))),
        ),
      ]),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 6,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            width: 14,
            height: 4,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Text(label, style: TextStyle(fontSize: 12, color: context.mutedCol)),
        ],
      );
}

class CitizenTrendLegend extends StatelessWidget {
  const CitizenTrendLegend({super.key});

  @override
  Widget build(BuildContext context) => const Wrap(
        spacing: 16,
        runSpacing: 8,
        children: [
          _Legend(color: Color(0xFF2F6BDB), label: 'Pending'),
          _Legend(color: Color(0xFF35C2F0), label: 'In Progress'),
        ],
      );
}

// ---------------------------------------------------------------------------
// Recent complaints + category bars
// ---------------------------------------------------------------------------
class _RecentCard extends StatelessWidget {
  const _RecentCard({this.headerKey, required this.complaints, required this.isCitizen, required this.listRoute});
  final GlobalKey? headerKey;
  final List<Complaint> complaints;
  final bool isCitizen;
  final String listRoute;

  @override
  Widget build(BuildContext context) {
    final head = TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.mutedCol);
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(key: headerKey, children: [
          const Expanded(child: Text('Recent Complaints', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
          TextButton(onPressed: () => context.go(listRoute), child: const Text('View all')),
        ]),
        const SizedBox(height: 8),
        if (complaints.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Column(children: [
                Icon(Icons.inbox_outlined, size: 36, color: context.mutedCol),
                const SizedBox(height: 8),
                Text(isCitizen ? 'No complaints yet.' : 'No complaints to show.',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                if (isCitizen) ...[
                  const SizedBox(height: 4),
                  Text('File one and it will show up here.', style: TextStyle(color: context.mutedCol)),
                  const SizedBox(height: 12),
                  TextButton(onPressed: () => context.go('/submit-complaint'), child: const Text('Submit a complaint')),
                ],
              ]),
            ),
          )
        else ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 560,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(flex: 3, child: Text('Date', style: head)),
                  Expanded(flex: 4, child: Text('Category', style: head)),
                  Expanded(
                    flex: 3,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text('Priority', style: head, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 4),
                      const HelpTip(
                        size: 14,
                        message: 'How urgent the concern is (Low, Medium, High, or Critical).',
                      ),
                    ]),
                  ),
                  Expanded(
                    flex: 3,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text('Status', style: head, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 4),
                      const HelpTip(
                        size: 14,
                        message: 'Current progress of your complaint from Submitted to Resolved.',
                      ),
                    ]),
                  ),
                ]),
                Divider(color: context.borderCol, height: 18),
                for (final c in complaints) ...[
                  InkWell(
                    onTap: () => context.go('/complaints/${c.id}'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                        Expanded(flex: 3, child: Text(fmtDate(c.createdAt), style: const TextStyle(fontSize: 12))),
                        Expanded(
                          flex: 4,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(categoryById(c.categoryId).name,
                                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                          ),
                        ),
                        Expanded(flex: 3, child: Align(alignment: Alignment.centerLeft, child: PriorityChip(c.priority))),
                        Expanded(flex: 3, child: Align(alignment: Alignment.centerLeft, child: StatusChip(c.status))),
                      ]),
                    ),
                  ),
                  Divider(color: context.borderCol, height: 14),
                ],
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.shares});
  final List<CategoryShare> shares;

  static const _lightColors = [AppColors.navy, Color(0xFFEF9F1A), AppColors.forest, AppColors.seal];
  static const _darkColors = [Color(0xFF60A5FA), Color(0xFFFBBF24), Color(0xFF4ADE80), Color(0xFF38BDF8)];

  @override
  Widget build(BuildContext context) {
    final palette = context.isDark ? _darkColors : _lightColors;
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Complaints in Category', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 16),
        if (shares.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text('Categories appear after the first complaint.', style: TextStyle(color: context.mutedCol))),
          )
        else
          for (var i = 0; i < shares.length; i++) ...[
            Row(children: [
              Expanded(child: Text(shares[i].name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
              Text('${shares[i].percent}%', style: TextStyle(color: context.mutedCol, fontSize: 12.5)),
            ]),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: shares[i].percent / 100,
                minHeight: 8,
                backgroundColor: context.borderCol,
                color: palette[i % palette.length],
              ),
            ),
            const SizedBox(height: 16),
          ],
      ]),
    );
  }
}
