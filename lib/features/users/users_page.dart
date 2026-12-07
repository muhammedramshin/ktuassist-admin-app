import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../theme/app_theme.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/forms.dart';
import '../../widgets/ui.dart';
import 'user_form.dart';
import 'user_manage_page.dart';
import 'whatsapp_link.dart';

String signupSourceLabel(Json user) {
  final labeled = str(user['signup_source_label']);
  if (labeled.isNotEmpty) return labeled;
  switch (str(user['signup_source']).toLowerCase()) {
    case 'web':
      return 'Web';
    case 'android':
      return 'Android app';
    case 'ios':
      return 'iOS app';
    case 'admin':
      return 'Admin';
    default:
      return 'Unknown';
  }
}

String _monthValue(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';

class UsersPage extends StatefulWidget {
  const UsersPage({super.key});
  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  String section = 'users';
  List<Json> users = [];
  bool loading = true;
  String? error;
  final search = TextEditingController();
  String status = 'all';
  String? role;
  String? verification;
  int shown = 40;

  Json reports = {};
  bool reportsLoading = false;
  String? reportsError;
  String selectedMonth = _monthValue(DateTime.now());
  int reportsRequest = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => error = null);
    try {
      users = rowsOf(await api.get('getusers'), ['users'])
        ..sort((a, b) => str(b['created_at']).compareTo(str(a['created_at'])));
    } catch (e) {
      error = errorText(e);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _loadReports() async {
    final current = ++reportsRequest;
    setState(() {
      reportsLoading = true;
      reportsError = null;
    });
    try {
      final res = asMap(unwrap(await api.get(
        'admin/users/reports',
        query: {'month': selectedMonth},
      )));
      if (!mounted || current != reportsRequest) return;
      setState(() {
        reports = res;
        reportsLoading = false;
      });
    } catch (e) {
      if (!mounted || current != reportsRequest) return;
      setState(() {
        reportsError = errorText(e);
        reportsLoading = false;
      });
    }
  }

  List<Json> get _filtered {
    final q = search.text.trim().toLowerCase();
    return users.where((u) {
      if (status != 'all' && str(u['status'], 'pending') != status) return false;
      if (role != null && u['role'] != role) return false;
      if (verification != null && truthy(u['is_verified']) != (verification == 'verified')) return false;
      if (q.isEmpty) return true;
      return [u['name'], u['email'], u['mobile'], u['role'], u['status'], u['college'], u['branch'], u['semester'], u['username'], u['id']]
          .map(str)
          .join(' ')
          .toLowerCase()
          .contains(q);
    }).toList();
  }

  void _export(List<Json> list) => shareCsv(
    context,
    csvOf(
      const ['Name', 'Email', 'Mobile', 'Role', 'College', 'Branch', 'Semester', 'Status', 'Created At', 'Updated At'],
      list.map((u) => [u['name'], u['email'], u['mobile'], u['role'], u['college'], u['branch'], u['semester'], str(u['status'], 'pending'), fmtDate(u['created_at']), fmtDate(u['updated_at'])]).toList(),
    ),
    'users_export_${ymd(DateTime.now())}.csv',
  );

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse('$selectedMonth-01') ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: 'Select month',
    );
    if (picked == null) return;
    setState(() => selectedMonth = _monthValue(picked));
    await _loadReports();
  }

  int _metric(String group, String key) => toInt(asMap(reports[group])[key]);

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    final roles = {...userRoles, 'editor', 'passout', ...users.map((u) => str(u['role'])).where((r) => r.isNotEmpty)}.toList()..sort();
    int count(bool Function(Json) test) => users.where(test).length;
    final isReports = section == 'reports';
    return AppPage(
      title: 'Users',
      subtitle: isReports ? 'Joins, returning users, and engagement' : null,
      loading: isReports ? (reportsLoading && reports.isEmpty) : loading,
      error: isReports ? reportsError : error,
      onRetry: isReports ? _loadReports : _load,
      onRefresh: isReports ? _loadReports : _load,
      actions: [
        if (!isReports)
          IconButton(tooltip: 'Export CSV', onPressed: users.isEmpty ? null : () => _export(list), icon: const Icon(Icons.ios_share_rounded)),
        if (isReports)
          IconButton(tooltip: 'Pick month', onPressed: _pickMonth, icon: const Icon(Icons.calendar_month_rounded)),
      ],
      fab: isReports
          ? null
          : FloatingActionButton.extended(
              heroTag: 'users-fab',
              onPressed: () async {
                if (await showUserForm(context) && context.mounted) {
                  toast(context, 'User created');
                  _load();
                }
              },
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('New user'),
            ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChipTabs<String>(
            selected: section,
            onSelected: (v) {
              setState(() => section = v);
              if (v == 'reports' && reports.isEmpty && !reportsLoading) {
                _loadReports();
              }
            },
            options: const [
              TabOption('users', 'Users'),
              TabOption('reports', 'Reports'),
            ],
          ),
          const SizedBox(height: 14),
          if (!isReports) ...[
            MetricGrid(
              minTileWidth: 150,
              children: [
                MetricTile(label: 'Total users', value: '${users.length}', icon: Icons.groups_rounded),
                MetricTile(label: 'Active', value: '${count((u) => u['status'] == 'active')}', icon: Icons.bolt_rounded, tone: Tone.success),
                MetricTile(label: 'Students', value: '${count((u) => u['role'] == 'student')}', icon: Icons.school_rounded, tone: Tone.info),
                MetricTile(label: 'Admins', value: '${count((u) => u['role'] == 'admin')}', icon: Icons.admin_panel_settings_rounded, tone: Tone.violet),
              ],
            ),
            const SizedBox(height: 14),
            SearchBox(controller: search, hint: 'Search name, email, mobile, role…', onChanged: (_) => setState(() => shown = 40)),
            const SizedBox(height: 12),
            ChipTabs<String>(
              selected: status,
              onSelected: (v) => setState(() => status = v),
              options: [
                TabOption('all', 'All', count: users.length),
                for (final s in userStatuses) TabOption(s, pretty(s), count: count((u) => str(u['status'], 'pending') == s)),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _FilterChip(
                label: role == null ? 'Role' : 'Role: ${pretty(role)}',
                active: role != null,
                onTap: () async {
                  final picked = await pickFromOptions(context, 'Role', [const Opt(null, 'All roles'), ...roles.map((r) => Opt(r, pretty(r)))], selected: [role]);
                  if (picked != null) setState(() => role = picked.first);
                },
              ),
              _FilterChip(
                label: verification == null ? 'Verification' : pretty(verification),
                active: verification != null,
                onTap: () async {
                  final picked = await pickFromOptions(context, 'Verification', const [Opt(null, 'All'), Opt('verified', 'Verified'), Opt('not_verified', 'Not verified')], selected: [verification]);
                  if (picked != null) setState(() => verification = picked.first);
                },
              ),
              if (role != null || verification != null || status != 'all' || search.text.isNotEmpty)
                TextButton.icon(
                  onPressed: () => setState(() {
                    role = null;
                    verification = null;
                    status = 'all';
                    search.clear();
                  }),
                  icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                  label: Text('Clear · ${list.length} results'),
                ),
            ]),
          ] else ...[
            Text('Selected month: $selectedMonth', style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 10),
            MetricGrid(
              minTileWidth: 150,
              children: [
                MetricTile(label: 'Today joins', value: '${_metric('joins', 'today')}', icon: Icons.today_rounded, tone: Tone.info),
                MetricTile(label: 'Yesterday', value: '${_metric('joins', 'yesterday')}', icon: Icons.history_rounded),
                MetricTile(label: 'This week', value: '${_metric('joins', 'this_week')}', icon: Icons.date_range_rounded, tone: Tone.success),
                MetricTile(label: 'This month', value: '${_metric('joins', 'this_month')}', icon: Icons.calendar_month_rounded, tone: Tone.violet),
                MetricTile(label: 'Selected month', value: '${_metric('joins', 'selected_month')}', icon: Icons.event_rounded, tone: Tone.info),
                MetricTile(label: 'Returning 7d', value: '${_metric('activity', 'returning_7d')}', icon: Icons.replay_rounded, tone: Tone.success),
                MetricTile(label: 'Active 7d', value: '${_metric('activity', 'active_7d')}', icon: Icons.bolt_rounded, tone: Tone.warning),
                MetricTile(label: 'Never logged in', value: '${_metric('totals', 'never_logged_in')}', icon: Icons.person_off_rounded),
              ],
            ),
          ],
        ],
      ),
      children: [
        if (!isReports) ...[
          if (list.isEmpty) const EmptyState(icon: Icons.person_search_rounded, title: 'No users found', message: 'Try a different search or filter.'),
          ...list.take(shown).map((u) => UserTile(user: u, onChanged: _load)),
          if (list.length > shown)
            Center(
              child: OutlinedButton(onPressed: () => setState(() => shown += 60), child: Text('Show more (${list.length - shown} left)')),
            ),
        ] else ...[
          _ReportsBody(
            reports: reports,
            metric: _metric,
            onOpenUser: (id) async {
              await push(context, UserManagePage(userId: id));
              _loadReports();
            },
          ),
        ],
      ],
    );
  }
}

class _ReportsBody extends StatefulWidget {
  const _ReportsBody({
    required this.reports,
    required this.metric,
    required this.onOpenUser,
  });

  final Json reports;
  final int Function(String group, String key) metric;
  final Future<void> Function(dynamic id) onOpenUser;

  @override
  State<_ReportsBody> createState() => _ReportsBodyState();
}

class _ReportsBodyState extends State<_ReportsBody> {
  final Map<String, bool> expandedRanks = {};

  List<Json> _ranked(String key, bool expanded) {
    final rows = rowsOf(widget.reports[key]);
    return expanded ? rows : rows.take(10).toList();
  }

  String _rankLabel(Json row) {
    final name = str(row['name'], 'Unknown');
    final code = str(row['code']);
    return code.isEmpty ? name : '$name · $code';
  }

  List<Widget> _rankSection({
    required String title,
    required String key,
    required Tone tone,
    required IconData emptyIcon,
  }) {
    final expanded = expandedRanks[key] == true;
    final rows = rowsOf(widget.reports[key]);
    return [
      SectionHeader(title, trailing: Text('${rows.length}')),
      for (final entry in _ranked(key, expanded).asMap().entries)
        RecordTile(
          title: '${entry.key + 1}. ${_rankLabel(entry.value)}',
          pills: [Pill('${entry.value['count']} users', tone: tone)],
        ),
      if (rows.isEmpty)
        EmptyState(icon: emptyIcon, title: 'No $title data', message: 'Counts will appear once profiles are linked.'),
      if (rows.length > 10)
        TextButton(
          onPressed: () => setState(() => expandedRanks[key] = !expanded),
          child: Text(expanded ? 'Show top 10' : 'Show all ${rows.length}'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final reports = widget.reports;
    final metric = widget.metric;
    final onOpenUser = widget.onOpenUser;
    final trend = rowsOf(reports['trend']);
    final maxTrend = trend.fold<int>(1, (v, r) => toInt(r['count']) > v ? toInt(r['count']) : v);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Engagement'),
        DetailCard(
          children: [
            KV('Active selected month', '${metric('activity', 'active_selected_month')}'),
            KV('Returning selected month', '${metric('activity', 'returning_selected_month')}'),
            KV('Active today', '${metric('activity', 'active_today')}'),
            KV('Active 30d', '${metric('activity', 'active_30d')}'),
            KV('Total users', '${metric('totals', 'all')}'),
            KV('Verified', '${metric('totals', 'verified')}'),
          ],
        ),
        for (final entry in asMap(reports['breakdowns']).entries)
          DetailCard(
            title: pretty(entry.key),
            children: [
              for (final row in asMap(entry.value).entries) KV(pretty(row.key), str(row.value)),
            ],
          ),
        if (trend.isNotEmpty) ...[
          const SectionHeader('Daily joins (30 days)'),
          DetailCard(
            title: '${pick(trend.first, ['date'])} – ${pick(trend.last, ['date'])}',
            children: [
              SizedBox(
                height: 140,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final day in trend)
                      Expanded(
                        child: Tooltip(
                          message: '${day['date']}: ${day['count']}',
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1.5),
                            child: Container(
                              height: 130 * toInt(day['count']) / maxTrend + 2,
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
        ..._rankSection(
          title: 'Users by college',
          key: 'by_college',
          tone: Tone.success,
          emptyIcon: Icons.apartment_rounded,
        ),
        ..._rankSection(
          title: 'Users by scheme',
          key: 'by_scheme',
          tone: Tone.warning,
          emptyIcon: Icons.rule_rounded,
        ),
        ..._rankSection(
          title: 'Users by course',
          key: 'by_course',
          tone: Tone.info,
          emptyIcon: Icons.menu_book_rounded,
        ),
        ..._rankSection(
          title: 'Users by branch',
          key: 'by_branch',
          tone: Tone.info,
          emptyIcon: Icons.account_tree_outlined,
        ),
        ..._rankSection(
          title: 'Users by semester',
          key: 'by_semester',
          tone: Tone.violet,
          emptyIcon: Icons.school_outlined,
        ),
        const SectionHeader('Most active'),
        for (final user in rowsOf(reports['most_active']))
          RecordTile(
            leading: Avatar(name: personName(user, '?'), url: str(user['avatar_url'])),
            title: personName(user, 'User #${user['id']}'),
            subtitle: [str(user['role']), str(user['email'])].where((e) => e.isNotEmpty).join(' · '),
            pills: [Pill('${user['activity_count']} actions', tone: Tone.info)],
            onTap: () => onOpenUser(user['id']),
          ),
        if (rowsOf(reports['most_active']).isEmpty)
          const EmptyState(icon: Icons.insights_outlined, title: 'No activity yet', message: 'Most-active users will appear here.'),
        const SectionHeader('Most active · selected month'),
        for (final user in rowsOf(reports['most_active_selected_month']))
          RecordTile(
            leading: Avatar(name: personName(user, '?'), url: str(user['avatar_url'])),
            title: personName(user, 'User #${user['id']}'),
            subtitle: [str(user['role']), str(user['email'])].where((e) => e.isNotEmpty).join(' · '),
            pills: [Pill('${user['activity_count']} actions', tone: Tone.violet)],
            onTap: () => onOpenUser(user['id']),
          ),
        const SectionHeader('Recent joins'),
        for (final user in rowsOf(reports['recent_joins']))
          RecordTile(
            leading: Avatar(name: personName(user, '?')),
            title: personName(user, 'User #${user['id']}'),
            subtitle: [signupSourceLabel(user), str(user['role'])].where((e) => e.isNotEmpty).join(' · '),
            meta: fmtDate(user['created_at'], time: true),
            onTap: () => onOpenUser(user['id']),
          ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.active, required this.onTap});
  final String label;
  final bool active;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => FilterChip(
    label: Text(label),
    selected: active,
    showCheckmark: false,
    avatar: Icon(Icons.tune_rounded, size: 16, color: active ? (context.isDark ? Brand.ink : Colors.white) : null),
    labelStyle: TextStyle(color: active ? (context.isDark ? Brand.ink : Colors.white) : null),
    onSelected: (_) => onTap(),
  );
}

class UserTile extends StatelessWidget {
  const UserTile({super.key, required this.user, this.onChanged});
  final Json user;
  final VoidCallback? onChanged;
  @override
  Widget build(BuildContext context) {
    final id = user['id'] ?? user['user_id'];
    return RecordTile(
      leading: Avatar(name: personName(user, '?'), url: str(user['avatar_url'])),
      title: personName(user, 'User #$id'),
      subtitle: [str(user['email']), str(user['mobile'])].where((e) => e.isNotEmpty).join(' · '),
      trailing: whatsappUrl(str(user['mobile'])) == null ? null : WhatsAppButton(str(user['mobile'])),
      meta: [
        'Joined ${fmtDate(user['created_at'])}',
        if (signupSourceLabel(user) != 'Unknown') signupSourceLabel(user),
      ].join(' · '),
      pills: [
        Pill(pretty(str(user['role'], 'user')), tone: Tone.violet),
        Pill.status(str(user['status'], 'pending')),
        if (truthy(user['is_verified'])) const Pill('Verified', tone: Tone.info, icon: Icons.verified_rounded),
        if (signupSourceLabel(user) != 'Unknown')
          Pill(signupSourceLabel(user), tone: Tone.info),
      ],
      onTap: () async {
        await push(context, UserManagePage(userId: id));
        onChanged?.call();
      },
    );
  }
}
