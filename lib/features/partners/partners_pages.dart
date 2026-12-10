import 'package:flutter/material.dart';
import '../../core/api.dart';
import '../../core/json.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/forms.dart';
import '../../widgets/ui.dart';
import '../../widgets/dialogs.dart';
import '../events/events_pages.dart';
import '../marketplace/marketplace_pages.dart';
import '../users/user_manage_page.dart';

class PartnersPage extends StatelessWidget {
  const PartnersPage({super.key});
  @override
  Widget build(BuildContext context) => PagedListPage(
    title: 'Partners',
    subtitle: 'Manage applications, services and listings',
    path: 'admin/partners',
    searchKey: 'search',
    searchHint: 'Search name, email, organisation or phone',
    tabs: const [
      TabOption('all', 'All'),
      TabOption('pending', 'Pending'),
      TabOption('approved', 'Approved'),
      TabOption('rejected', 'Rejected'),
    ],
    initialTab: 'all',
    tabQuery: (value) => {'status': value},
    filters: const [
      PagedFilter(
        'type',
        'Profile type',
        options: [
          Opt('tutor', 'Tutor'),
          Opt('employer', 'Employer'),
          Opt('organiser', 'Event organiser'),
        ],
      ),
      PagedFilter(
        'has_requests',
        'Requests',
        options: [Opt('1', 'Pending service requests')],
      ),
    ],
    countsOf: (result) => asMap(asMap(result)['summary']),
    itemBuilder: (context, row, reload) => Panel(
      child: RecordTile(
        leading: const IconBadge(Icons.handshake_outlined),
        title: str(dig(row, 'user.name'), 'Partner'),
        subtitle: [
          str(row['organisation']),
          str(dig(row, 'user.email')),
          str(row['phone']),
        ].where((s) => s.isNotEmpty).join(' · '),
        meta:
            'Pending service requests: ${row['pending_service_requests_count'] ?? 0}',
        pills: [Pill.status(str(row['approval_status']))],
        onTap: () async {
          await push(context, PartnerManagePage(id: row['id']));
          reload();
        },
      ),
    ),
  );
}

const services = {
  'events': 'Events',
  'jobs': 'Jobs & internships',
  'tuition': 'Tuition',
};
const methodLabels = {
  'none': 'Not needed',
  'external_link': 'Link',
  'email': 'Email',
  'phone': 'Phone / WhatsApp',
  'internal': 'Collect responses',
};

class PartnerManagePage extends StatefulWidget {
  const PartnerManagePage({super.key, required this.id});
  final dynamic id;
  @override
  State<PartnerManagePage> createState() => _PartnerManagePageState();
}

class _PartnerManagePageState extends State<PartnerManagePage> {
  Json partner = {}, counts = {};
  List<Json> requests = [], listings = [];
  Map<String, bool> config = {};
  Map<String, List<String>> methods = {};
  String type = 'events', error = '';
  bool loading = true, busy = false, listingLoading = false;
  int page = 1, lastPage = 1;
  final note = TextEditingController();
  String get base => 'admin/partners/${widget.id}';
  bool get configDirty => services.keys.any(
    (k) => config[k] != (asMap(partner['listing_services'])[k] == true),
  );
  bool get methodsDirty => services.keys.any((k) {
    final saved = (asMap(partner['registration_methods'])[k] as List? ?? [])
        .map((e) => '$e')
        .toSet();
    final now = (methods[k] ?? []).toSet();
    return saved.length != now.length || !saved.containsAll(now);
  });
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final response = asMap(await api.get(base));
      final value = asMap(response['data']);
      if (!mounted) return;
      setState(() {
        partner = value;
        counts = asMap(response['listing_counts']);
        requests = rowsOf(response['service_requests']);
        note.text = str(value['review_note']);
        config = {
          for (final k in services.keys)
            k: asMap(value['listing_services'])[k] == true,
        };
        methods = {
          for (final k in services.keys)
            k: (asMap(value['registration_methods'])[k] as List? ?? [])
                .map((e) => '$e')
                .toList(),
        };
        loading = false;
      });
      await loadListings();
    } catch (e) {
      if (mounted)
        setState(() {
          error = errorText(e);
          loading = false;
        });
    }
  }

  Future<void> loadListings([int p = 1]) async {
    final selected = type;
    setState(() {
      listingLoading = true;
    });
    try {
      final res = await api.get('$base/listings/$selected', query: {'page': p});
      if (!mounted || type != selected) return;
      final meta = PageMeta.of(res);
      setState(() {
        listings = rowsOf(res);
        page = meta.page;
        lastPage = meta.lastPage;
        listingLoading = false;
      });
    } catch (e) {
      if (mounted && type == selected)
        setState(() {
          error = errorText(e);
          listingLoading = false;
        });
    }
  }

  Future<void> action(Future<dynamic> Function() call, String success) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await call();
      if (!mounted) return;
      toast(context, success);
      await load();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> review(String status) async {
    if (status == 'rejected' && note.text.trim().isEmpty) {
      setState(() => error = 'Enter a rejection reason.');
      return;
    }
    await action(
      () => api.put('$base/review', {
        'approval_status': status,
        'review_note': note.text.trim().isEmpty ? null : note.text.trim(),
        if (status == 'approved') 'listing_services': config,
      }),
      'Partner review updated',
    );
  }

  Future<void> editProfile() async {
    final organisation = TextEditingController(
      text: str(partner['organisation']),
    );
    final phone = TextEditingController(text: str(partner['phone']));
    final selected = (partner['types'] as List? ?? []).map((e) => '$e').toSet();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Edit partner profile'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: organisation,
                  decoration: const InputDecoration(labelText: 'Organisation'),
                ),
                TextField(
                  controller: phone,
                  decoration: const InputDecoration(labelText: 'Phone'),
                ),
                for (final entry in {
                  'tutor': 'Tutor',
                  'employer': 'Employer',
                  'organiser': 'Event organiser',
                }.entries)
                  CheckboxListTile(
                    title: Text(entry.value),
                    value: selected.contains(entry.key),
                    onChanged: (v) => update(() {
                      if (v == true) {
                        selected.add(entry.key);
                      } else {
                        selected.remove(entry.key);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (phone.text.trim().isNotEmpty && selected.isNotEmpty)
                  Navigator.pop(dialogContext, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result == true && mounted)
      await action(
        () => api.put(base, {
          'organisation': organisation.text.trim(),
          'phone': phone.text.trim(),
          'types': selected.toList(),
        }),
        'Partner profile updated',
      );
    organisation.dispose();
    phone.dispose();
  }

  Widget account() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        title: Text(str(dig(partner, 'user.name'))),
        subtitle: Text(
          '${str(dig(partner, 'user.email'))}\n${str(partner['organisation'])} · ${str(partner['phone'])}',
        ),
        isThreeLine: true,
      ),
      ListTile(
        title: const Text('Approval'),
        subtitle: Text(str(partner['approval_status'])),
      ),
      ListTile(
        title: const Text('Account status'),
        subtitle: Text(str(dig(partner, 'user.status'))),
      ),
      Wrap(
        spacing: 8,
        children: [
          OutlinedButton(
            onPressed: busy ? null : editProfile,
            child: const Text('Edit profile'),
          ),
          OutlinedButton(
            onPressed: () =>
                push(context, UserManagePage(userId: partner['user_id'])),
            child: const Text('Manage account, points & password'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      const Text(
        'Application review',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      if (partner['approval_status'] != 'approved') ...[
        const Text('Choose services to enable on approval.'),
        for (final entry in services.entries)
          CheckboxListTile(
            title: Text(entry.value),
            value: config[entry.key] ?? false,
            onChanged: busy
                ? null
                : (v) => setState(() => config[entry.key] = v == true),
          ),
      ],
      TextField(
        controller: note,
        maxLength: 2000,
        maxLines: 2,
        decoration: const InputDecoration(
          labelText: 'Review note (required for rejection)',
        ),
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final status in ['approved', 'rejected', 'pending'])
            OutlinedButton(
              onPressed: busy || partner['approval_status'] == status
                  ? null
                  : () => review(status),
              child: Text(
                status == 'approved'
                    ? 'Approve'
                    : status == 'rejected'
                    ? 'Reject'
                    : 'Return to pending',
              ),
            ),
        ],
      ),
    ],
  );
  Widget configuration() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Service requests',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      if (requests.isEmpty) const Text('No service requests.'),
      for (final request in requests)
        ListTile(
          title: Text(
            services[str(request['service'])] ?? str(request['service']),
          ),
          subtitle: Text(
            '${str(request['status'])} ${str(request['review_note'])}',
          ),
          trailing: request['status'] != 'pending'
              ? null
              : Wrap(
                  children: [
                    IconButton(
                      tooltip: 'Approve',
                      onPressed:
                          busy || partner['approval_status'] != 'approved'
                          ? null
                          : () => action(
                              () => api.put(
                                '$base/service-requests/${request['id']}',
                                {'status': 'approved'},
                              ),
                              'Request approved',
                            ),
                      icon: const Icon(Icons.check),
                    ),
                    IconButton(
                      tooltip: 'Reject',
                      onPressed: busy
                          ? null
                          : () => action(
                              () => api.put(
                                '$base/service-requests/${request['id']}',
                                {'status': 'rejected'},
                              ),
                              'Request rejected',
                            ),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
        ),
      const Divider(),
      const Text(
        'Listing services',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      const Text('Disabling a service does not remove existing listings.'),
      for (final entry in services.entries)
        SwitchListTile(
          title: Text(entry.value),
          value: config[entry.key] ?? false,
          onChanged: busy ? null : (v) => setState(() => config[entry.key] = v),
        ),
      FilledButton(
        onPressed: busy || !configDirty
            ? null
            : () => action(
                () => api.put('$base/listing-services', config),
                'Listing services saved',
              ),
        child: Text(busy ? 'Saving…' : 'Save configuration'),
      ),
      const Divider(),
      const Text(
        'Registration methods by listing',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      const Text(
        'Choose the methods the partner may use for each listing type.',
      ),
      for (final entry in services.entries) ...[
        const SizedBox(height: 12),
        Text(entry.value, style: const TextStyle(fontWeight: FontWeight.w600)),
        for (final method in methodLabels.entries.where(
          (m) => entry.key != 'jobs' || m.key != 'none',
        ))
          CheckboxListTile(
            dense: true,
            title: Text(method.value),
            value: methods[entry.key]?.contains(method.key) ?? false,
            onChanged: busy
                ? null
                : (v) => setState(() {
                    final list = methods[entry.key]!;
                    if (v == true) {
                      if (!list.contains(method.key)) list.add(method.key);
                    } else {
                      list.remove(method.key);
                    }
                  }),
          ),
      ],
      FilledButton(
        onPressed: busy || !methodsDirty
            ? null
            : () => action(
                () => api.put('$base/registration-methods', methods),
                'Registration methods saved',
              ),
        child: Text(busy ? 'Saving…' : 'Save registration methods'),
      ),
    ],
  );
  Widget listingView() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        children: [
          for (final s in services.entries)
            ChoiceChip(
              label: Text('${s.value} (${counts[s.key] ?? 0})'),
              selected: type == s.key,
              onSelected: (_) {
                setState(() {
                  type = s.key;
                  listings = [];
                });
                loadListings();
              },
            ),
        ],
      ),
      if (listingLoading)
        const Center(child: CircularProgressIndicator())
      else if (listings.isEmpty)
        const ListTile(title: Text('No listings yet.'))
      else
        for (final item in listings)
          ListTile(
            title: Text(str(item['title'])),
            subtitle: Text(
              '${str(item['status'])} · ${fmtDate(item['created_at'])}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              final Widget target = type == 'events'
                  ? EventManagePage(id: item['id'])
                  : type == 'jobs'
                  ? JobManagePage(id: item['id'])
                  : TuitionManagePage(id: item['id']);
              push(context, target);
            },
          ),
      if (lastPage > 1)
        Row(
          children: [
            TextButton(
              onPressed: page > 1 ? () => loadListings(page - 1) : null,
              child: const Text('Previous'),
            ),
            Text('Page $page of $lastPage'),
            TextButton(
              onPressed: page < lastPage ? () => loadListings(page + 1) : null,
              child: const Text('Next'),
            ),
          ],
        ),
    ],
  );
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Manage partner'),
        bottom: const TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: 'Listings'),
            Tab(text: 'Account management'),
            Tab(text: 'Listing configuration'),
          ],
        ),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : partner.isEmpty
          ? Center(child: Text(error.isEmpty ? 'Partner unavailable' : error))
          : Column(
              children: [
                if (error.isNotEmpty)
                  MaterialBanner(
                    content: Text(error),
                    actions: [
                      TextButton(
                        onPressed: () => setState(() => error = ''),
                        child: const Text('Dismiss'),
                      ),
                    ],
                  ),
                Expanded(
                  child: TabBarView(
                    children: [listingView(), account(), configuration()]
                        .map(
                          (w) => SingleChildScrollView(
                            padding: const EdgeInsets.all(16),
                            child: w,
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
            ),
    ),
  );
}
