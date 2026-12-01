import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/constants.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../widgets/app_shell.dart';
import '../widgets/auth_layout.dart' show showCenterPromptDialog;

/// Admin: manage user accounts and see office workload.
class UsersOfficesScreen extends StatelessWidget {
  const UsersOfficesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppShell(
      title: 'Users & Offices',
      activeLabel: 'Users & Offices',
      child: DefaultTabController(
        length: 2,
        child: Column(children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: AppColors.navy,
              unselectedLabelColor: AppColors.muted,
              indicatorColor: AppColors.gold,
              tabs: [Tab(text: 'Users'), Tab(text: 'Offices')],
            ),
          ),
          Expanded(child: TabBarView(children: [_UsersTab(), _OfficesTab()])),
        ]),
      ),
    );
  }
}

class _UsersTab extends StatefulWidget {
  const _UsersTab();

  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  List<UserRecord>? _users;
  String? _error;
  UserRole? _role;
  final Set<int> _busyIds = <int>{};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final api = context.read<ApiService>();
    setState(() => _error = null);
    try {
      final r = await api.adminUsers();
      if (mounted) setState(() => _users = r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to load users.');
    }
  }

  Future<void> _confirmCitizenAccess(UserRecord u, {required bool grant}) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          grant ? 'Grant Citizen Access?' : 'Revoke Citizen Access?',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                grant
                    ? 'Restore login and app access for ${u.name} (${u.email})?'
                    : 'Block ${u.name} (${u.email}) from logging in and sign out active sessions? Their complaints and history will stay intact.',
                style: TextStyle(color: ctx.mutedCol, height: 1.4),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Reason (optional)',
                  hintText: 'Add a short note for the access log',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: grant ? AppColors.forest : AppColors.star,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(grant ? 'Grant Access' : 'Revoke Access'),
          ),
        ],
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (confirmed != true || !mounted) return;

    setState(() => _busyIds.add(u.id));
    final api = context.read<ApiService>();
    try {
      if (grant) {
        await api.grantCitizenAccess(u.id, reason: reason);
      } else {
        await api.revokeCitizenAccess(u.id, reason: reason);
      }
      await _load();
      if (mounted) {
        await showCenterPromptDialog(
          context,
          title: grant ? 'Access Granted' : 'Access Revoked',
          message: grant
              ? '${u.name} can now log in again.'
              : '${u.name} has been blocked from logging in and existing sessions are invalidated.',
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        await showCenterPromptDialog(
          context,
          title: 'Action Failed',
          message: e.displayMessage,
          good: false,
        );
      }
    } catch (_) {
      if (mounted) {
        await showCenterPromptDialog(
          context,
          title: 'Action Failed',
          message: 'Could not update citizen access. Please try again.',
          good: false,
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(u.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final me = context.watch<AuthProvider>().user;
    if (_error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!),
          TextButton(onPressed: _load, child: const Text('Try again')),
        ]),
      );
    }
    final all = _users;
    if (all == null) return const Center(child: CircularProgressIndicator());

    final q = _search.text.trim().toLowerCase();
    final list = all
        .where((u) =>
            (_role == null || u.role == _role) &&
            (q.isEmpty || u.name.toLowerCase().contains(q) || u.email.toLowerCase().contains(q)))
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Search name or email',
            prefixIcon: Icon(Icons.search_rounded, size: 20),
            isDense: true,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          ChoiceChip(label: const Text('All'), selected: _role == null, onSelected: (_) => setState(() => _role = null)),
          for (final r in UserRole.values)
            ChoiceChip(
              label: Text(r.label),
              selected: _role == r,
              onSelected: (_) => setState(() => _role = _role == r ? null : r),
            ),
        ]),
        const SizedBox(height: 14),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(child: Text('No users match.', style: TextStyle(color: context.mutedCol))),
          ),
        for (final u in list)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: context.cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.borderCol),
            ),
            child: Row(children: [
              CircleAvatar(
                backgroundColor: u.isActive ? AppColors.navy : context.mutedCol,
                child: Text(AppUser(id: u.id, name: u.name, email: u.email, role: u.role).initials,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                      child: Text(u.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    if (u.role == UserRole.citizen) ...[
                      const SizedBox(width: 8),
                      _AccessStatusChip(isActive: u.isActive),
                    ],
                  ]),
                  Text(u.email, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.mutedCol, fontSize: 12.5)),
                  const SizedBox(height: 4),
                  Text(
                    u.role == UserRole.staff && u.officeId != null
                        ? '${u.role.label} · ${officeById(u.officeId!).shortName}'
                        : u.role.label,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.accentCol),
                  ),
                ]),
              ),
              if (u.role == UserRole.citizen && u.email != me?.email) ...[
                const SizedBox(width: 8),
                _busyIds.contains(u.id)
                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                    : OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: u.isActive ? AppColors.star : AppColors.forest,
                          side: BorderSide(color: u.isActive ? AppColors.star : AppColors.forest),
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () => _confirmCitizenAccess(u, grant: !u.isActive),
                        child: Text(u.isActive ? 'Revoke' : 'Grant', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                      ),
              ],
            ]),
          ),
      ],
    );
  }
}

class _AccessStatusChip extends StatelessWidget {
  const _AccessStatusChip({required this.isActive});
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final c = isActive ? AppColors.forest : AppColors.star;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withValues(alpha: 0.5)),
      ),
      child: Text(
        isActive ? 'Active' : 'Revoked',
        style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _OfficesTab extends StatefulWidget {
  const _OfficesTab();

  @override
  State<_OfficesTab> createState() => _OfficesTabState();
}

class _OfficesTabState extends State<_OfficesTab> with AutomaticKeepAliveClientMixin {
  List<OfficeSummary>? _items;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = context.read<ApiService>();
    setState(() => _error = null);
    try {
      final r = await api.adminOffices();
      if (mounted) setState(() => _items = r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to load offices.');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!),
          TextButton(onPressed: _load, child: const Text('Try again')),
        ]),
      );
    }
    final items = _items;
    if (items == null) return const Center(child: CircularProgressIndicator());

    Widget stat(String label, int v, Color c) => Expanded(
          child: Column(children: [
            Text('$v', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c)),
            Text(label, style: TextStyle(fontSize: 11.5, color: context.mutedCol)),
          ]),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        for (final o in items)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.borderCol),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(o.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 12),
              Row(children: [
                stat('Staff accounts', o.staffCount, context.accentCol),
                stat('Open complaints', o.openCount, const Color(0xFFEF9F1A)),
                stat('All complaints', o.totalCount, AppColors.forest),
              ]),
            ]),
          ),
      ],
    );
  }
}
