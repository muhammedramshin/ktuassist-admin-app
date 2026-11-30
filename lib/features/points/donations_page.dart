import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/ui.dart';
import '../users/user_manage_page.dart';

class DonationsPage extends StatelessWidget {
  const DonationsPage({super.key});

  Future<void> _confirm(
    BuildContext context,
    Json row,
    VoidCallback reload,
  ) async {
    final amount = row['amount'];
    final name = personName(row['user'], 'student');
    if (!await confirmDialog(
      context,
      title: 'Mark donation confirmed?',
      message: 'Confirm ₹$amount from $name was received on UPI.',
      confirmLabel: 'Mark confirmed',
    )) {
      return;
    }
    try {
      await api.post('admin/donations/${row['id']}/confirm');
      if (context.mounted) toast(context, 'Donation confirmed');
      reload();
    } catch (e) {
      if (context.mounted) {
        toast(context, errorText(e, 'Could not confirm donation.'), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PagedListPage(
    title: 'Donations',
    subtitle: 'Student UPI support payments to ktuassist.in@ybl',
    path: 'admin/donations',
    searchKey: 'search',
    searchHint: 'Search student, note, amount…',
    perPage: 25,
    emptyTitle: 'No donations match these filters',
    emptyIcon: Icons.volunteer_activism_outlined,
    tabs: const [
      TabOption('all', 'All'),
      TabOption('initiated', 'Initiated'),
      TabOption('confirmed', 'Confirmed'),
    ],
    initialTab: 'all',
    tabQuery: (t) => {'status': t},
    countsOf: (r) => asMap(asMap(r)['counts']),
    headerExtra: (context, reload) => _DonationTotals(reload: reload),
    itemBuilder: (context, r, reload) {
      final status = str(r['status']);
      final confirmed = status == 'confirmed';
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RecordTile(
              leading: const IconBadge(Icons.volunteer_activism_outlined),
              title: '₹${r['amount']} · ${personName(r['user'])}',
              subtitle: [
                if (str(dig(r, 'user.username')).isNotEmpty)
                  '@${str(dig(r, 'user.username'))}',
                str(r['upi_id']),
                if (str(r['note']).isNotEmpty) str(r['note']),
              ].where((s) => s.isNotEmpty).join(' · '),
              meta: fmtDate(r['created_at'], time: true),
              pills: [
                Pill.status(status),
                if (confirmed && r['confirmed_at'] != null)
                  Pill(
                    'Confirmed ${fmtDate(r['confirmed_at'], time: true)}',
                    tone: Tone.success,
                  ),
              ],
              onTap: r['user_id'] == null
                  ? null
                  : () => push(context, UserManagePage(userId: r['user_id'])),
            ),
            if (!confirmed)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: () => _confirm(context, r, reload),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Mark confirmed'),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _DonationTotals extends StatefulWidget {
  const _DonationTotals({required this.reload});
  final VoidCallback reload;

  @override
  State<_DonationTotals> createState() => _DonationTotalsState();
}

class _DonationTotalsState extends State<_DonationTotals> {
  Json totals = {};
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final res = asMap(
        await api.get(
          'admin/donations',
          query: {'per_page': 1, 'status': 'all'},
        ),
      );
      if (!mounted) return;
      setState(() {
        totals = asMap(res['totals']);
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading && totals.isEmpty) return const SizedBox.shrink();
    final initiated = totals['initiated_amount'] ?? 0;
    final confirmed = totals['confirmed_amount'] ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Pill('Initiated ₹$initiated', tone: Tone.warning),
          Pill('Confirmed ₹$confirmed', tone: Tone.success),
        ],
      ),
    );
  }
}
