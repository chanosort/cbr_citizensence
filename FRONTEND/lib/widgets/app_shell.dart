import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/constants.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../core/format.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import 'seal_logo.dart';

class NavItem {
  final String label;
  final IconData icon;
  final String route;
  const NavItem(this.label, this.icon, this.route);
}

List<NavItem> navFor(UserRole role) {
  switch (role) {
    case UserRole.citizen:
      return [
        NavItem('Dashboard', Icons.space_dashboard_outlined, role.home),
        const NavItem('Submit Complaint', Icons.edit_note_rounded, '/submit-complaint'),
        NavItem(role.listLabel, Icons.list_alt_rounded, role.listRoute),
        const NavItem('Settings', Icons.settings_outlined, '/settings'),
      ];
    case UserRole.staff:
      return [
        NavItem('Dashboard', Icons.space_dashboard_outlined, role.home),
        NavItem(role.listLabel, Icons.assignment_outlined, role.listRoute),
        const NavItem('Settings', Icons.settings_outlined, '/settings'),
      ];
    case UserRole.admin:
      return [
        NavItem('Dashboard', Icons.space_dashboard_outlined, role.home),
        NavItem(role.listLabel, Icons.list_alt_rounded, role.listRoute),
        const NavItem('Reports', Icons.bar_chart_rounded, '/reports-analytics'),
        const NavItem('Flagged / Review', Icons.flag_rounded, '/admin/flagged'),
        const NavItem('Users & Offices', Icons.groups_2_outlined, '/admin/users'),
        const NavItem('Settings', Icons.settings_outlined, '/settings'),
      ];
  }
}

/// Blue sidebar + top bar, like the reference dashboard. Becomes a drawer on
/// narrow screens.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.title,
    required this.activeLabel,
    required this.child,
    this.menuKey,
    this.helpKey,
    this.profileKey,
    this.navKeys = const {},
    this.onReplayTour,
  });
  final String title;
  final String activeLabel;
  final Widget child;
  final GlobalKey? menuKey;
  final GlobalKey? helpKey;
  final GlobalKey? profileKey;
  final Map<String, GlobalKey> navKeys;
  final VoidCallback? onReplayTour;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const SizedBox.shrink();

    return LayoutBuilder(builder: (context, box) {
      if (box.maxHeight <= 50 || box.maxWidth <= 50) {
        return const SizedBox.shrink();
      }
      final wide = box.maxWidth >= 960;
      final content = Column(children: [
        _TopBar(
          title: widget.title,
          user: user,
          showMenu: !wide,
          allowSearch: widget.activeLabel == user.role.listLabel,
          menuKey: widget.menuKey,
          helpKey: widget.helpKey,
          onReplayTour: widget.onReplayTour,
        ),
        Expanded(child: widget.child),
      ]);
      return Scaffold(
        drawer: wide
            ? null
            : Drawer(
                backgroundColor: AppColors.navy,
                child: _Sidebar(
                  user: user,
                  activeLabel: widget.activeLabel,
                  inDrawer: true,
                ),
              ),
        body: wide
            ? Row(children: [
                SizedBox(
                  width: 260,
                  child: _Sidebar(
                    user: user,
                    activeLabel: widget.activeLabel,
                    inDrawer: false,
                    profileKey: widget.profileKey,
                    navKeys: widget.navKeys,
                  ),
                ),
                Expanded(child: content),
              ])
            : SafeArea(child: content),
      );
    });
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.user,
    required this.activeLabel,
    required this.inDrawer,
    this.profileKey,
    this.navKeys = const {},
  });
  final AppUser user;
  final String activeLabel;
  final bool inDrawer;
  final GlobalKey? profileKey;
  final Map<String, GlobalKey> navKeys;

  @override
  Widget build(BuildContext context) {
    final items = navFor(user.role);
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.navy, AppColors.navyDark],
        ),
      ),
      child: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
            child: Row(children: [
              SealLogo(size: 52),
              SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text('CitizenSense',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                  ),
                  Text('Cabadbaran City',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white70, fontSize: 12)),
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 20, bottom: 16),
            child: Container(width: 36, height: 3, color: AppColors.gold),
          ),
          // Profile + Notification Bell transferred to the side panel
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            child: _AccountCard(
              key: profileKey,
              user: user,
            ),
          ),
          Expanded(
            child: ListView(children: [
              for (final it in items)
                _NavTile(
                  key: navKeys[it.label],
                  icon: it.icon,
                  label: it.label,
                  active: it.label == activeLabel,
                  onTap: () {
                    if (inDrawer) Navigator.of(context).pop();
                    context.go(it.route);
                  },
                ),
            ]),
          ),
          _NavTile(
            icon: Icons.logout_rounded,
            label: 'Logout',
            active: false,
            onTap: () {
              if (inDrawer) Navigator.of(context).pop();
              context.read<AuthProvider>().logout();
            },
          ),
          const SizedBox(height: 16),
        ]),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({super.key, required this.icon, required this.label, required this.active, required this.onTap});
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.horizontal(left: Radius.circular(28));
    return Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 6),
      child: Material(
        color: active ? Colors.white : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(children: [
              Icon(icon, size: 22, color: active ? AppColors.navy : Colors.white70),
              const SizedBox(width: 14),
              Expanded(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: active ? AppColors.navy : Colors.white,
                      fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                    )),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.user,
    required this.showMenu,
    required this.allowSearch,
    this.menuKey,
    this.helpKey,
    this.onReplayTour,
  });
  final String title;
  final AppUser user;
  final bool showMenu;
  final bool allowSearch;
  final GlobalKey? menuKey;
  final GlobalKey? helpKey;
  final VoidCallback? onReplayTour;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final showSearch = allowSearch && box.maxWidth >= 760;
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
        child: Row(children: [
          if (showMenu)
            Builder(
              builder: (ctx) => IconButton(
                key: menuKey,
                tooltip: 'Open menu',
                icon: const Icon(Icons.menu_rounded),
                onPressed: () => Scaffold.of(ctx).openDrawer(),
              ),
            ),
          Expanded(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          if (showSearch) ...[
            const SizedBox(width: 20),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: TextField(
                  textInputAction: TextInputAction.search,
                  onSubmitted: (q) => context.go(
                      '${user.role.listRoute}?q=${Uri.encodeQueryComponent(q.trim())}'),
                  decoration: const InputDecoration(
                    hintText: 'Search complaints',
                    isDense: true,
                    prefixIcon: Icon(Icons.search_rounded, size: 20),
                  ),
                ),
              ),
            ),
          ],
          if (onReplayTour != null) ...[
            const SizedBox(width: 6),
            IconButton(
              key: helpKey,
              tooltip: 'Replay guided tour',
              icon: const Icon(Icons.help_outline_rounded),
              onPressed: onReplayTour,
            ),
          ],
        ]),
      );
    });
  }
}

/// Opens the Notifications dialog and marks unread notifications as read.
Future<void> showNotificationsDialog(BuildContext context) async {
  final api = context.read<ApiService>();
  List<AppNotice> items = const [];
  try {
    items = await api.notifications();
    api.markNotificationsRead().catchError((_) {});
  } catch (_) {}
  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: ctx.cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(Icons.notifications_active_rounded, color: ctx.accentCol, size: 22),
          const SizedBox(width: 8),
          const Text('Notifications', style: TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: items.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.check_circle_outline, color: ctx.mutedCol, size: 20),
                    const SizedBox(width: 8),
                    Text('No new notifications.', style: TextStyle(color: ctx.mutedCol)),
                  ],
                ),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final n in items)
                    _NoticeRow(
                      notice: n,
                      onTap: n.complaintId == null
                          ? null
                          : () {
                              Navigator.of(ctx).pop();
                              context.go('/complaints/${n.complaintId}');
                            },
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

class _NoticeRow extends StatelessWidget {
  const _NoticeRow({required this.notice, this.onTap});
  final AppNotice notice;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isStatus = notice.text.contains('resolved') || notice.text.contains('processed') || notice.text.contains('received') || notice.text.contains('closed');
    final icon = isStatus ? Icons.update_rounded : Icons.assignment_add;
    final color = isStatus ? AppColors.forest : context.accentCol;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(notice.text, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(fmtDate(notice.at), style: TextStyle(fontSize: 11.5, color: context.mutedCol)),
                ],
              ),
            ),
            if (onTap != null)
              Icon(Icons.chevron_right_rounded, color: context.mutedCol, size: 18),
          ],
        ),
      ),
    );
  }
}

class _AccountCard extends StatefulWidget {
  const _AccountCard({super.key, required this.user});
  final AppUser user;

  @override
  State<_AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<_AccountCard> {
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _refreshUnread();
  }

  @override
  void didUpdateWidget(covariant _AccountCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.id != widget.user.id) {
      _refreshUnread();
    }
  }

  Future<void> _refreshUnread() async {
    try {
      final items = await context.read<ApiService>().notifications();
      if (!mounted) return;
      final count = items.where((n) => !n.isRead).length;
      setState(() => _unread = count);
    } catch (_) {
      // Keep badge unchanged if notifications fail to load.
    }
  }

  Future<void> _openNotifications() async {
    await showNotificationsDialog(context);
    if (!mounted) return;
    setState(() => _unread = 0);
    _refreshUnread();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final badgeText = _unread > 9 ? '9+' : '$_unread';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
      ),
      child: Row(children: [
        CircleAvatar(
          radius: 19,
          backgroundColor: Colors.white,
          backgroundImage: (user.avatarUrl != null && user.avatarUrl!.isNotEmpty)
              ? NetworkImage(context.read<ApiService>().getAvatarUrl(user.avatarUrl))
              : null,
          child: (user.avatarUrl == null || user.avatarUrl!.isEmpty)
              ? Text(
                  user.initials,
                  style: const TextStyle(color: AppColors.navy, fontWeight: FontWeight.w800, fontSize: 13),
                )
              : null,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                user.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
              ),
              Text(
                user.role.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        Semantics(
          label: _unread > 0 ? 'Notifications, $badgeText unread' : 'Notifications',
          button: true,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                tooltip: 'Notifications',
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: const EdgeInsets.all(6),
                icon: Icon(
                  _unread > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                  color: Colors.white,
                  size: 21,
                ),
                onPressed: _openNotifications,
              ),
              if (_unread > 0)
                Positioned(
                  right: 2,
                  top: 2,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: AppColors.star,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.navyDark, width: 1.2),
                      ),
                      child: Text(
                        badgeText,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}
