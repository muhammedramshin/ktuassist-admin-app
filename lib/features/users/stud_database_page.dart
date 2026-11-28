import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../widgets/crud_page.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/forms.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/ui.dart';
import 'whatsapp_link.dart';
import 'whatsapp_templates_page.dart';

const _importChunk = 2000;
const _sourceMapChunk = 200;

List<FieldSpec> _fields() => [
      const FieldSpec('name', 'Name'),
      const FieldSpec('profile_name', 'Profile name'),
      const FieldSpec('username', 'Username'),
      const FieldSpec('phone', 'Phone', type: FieldType.phone, required: true),
      const FieldSpec('whatsapp_id', 'WhatsApp ID'),
      const FieldSpec('source_group', 'Source group', maxLength: 100),
      const FieldSpec(
        'contacted_status',
        'Contacted status',
        type: FieldType.select,
        options: [
          Opt('', '— None —'),
          Opt('messaged', 'Messaged'),
          Opt('accepted', 'Accepted'),
          Opt('rejected', 'Rejected'),
        ],
      ),
      const FieldSpec('remarks', 'Remarks', type: FieldType.multiline),
      FieldSpec(
        'tag_ids',
        'Tags',
        type: FieldType.multiSelect,
        loadOptions: () async {
          final rows = rowsOf(await api.get('admin/stud-database/tags'));
          return [for (final t in rows) Opt(t['id'], str(t['name'], '#${t['id']}'))];
        },
      ),
    ];

List<int> _tagIdsOf(Json row) {
  final raw = row['tag_ids'] ?? row['tags'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is num)
        item.toInt()
      else if (item is Map && item['id'] != null)
        toInt(item['id']),
  ].where((id) => id > 0).toList();
}

List<String> _tagNamesOf(Json row) {
  final tags = row['tags'];
  if (tags is! List) return const [];
  return [
    for (final t in tags)
      if (t is Map && str(t['name']).isNotEmpty) str(t['name']),
  ];
}

Json _payload(Json v) {
  final tagIds = <int>[];
  final rawTags = v['tag_ids'];
  if (rawTags is List) {
    for (final item in rawTags) {
      final id = toInt(item);
      if (id > 0) tagIds.add(id);
    }
  }
  return {
    'name': _emptyToNull(v['name']),
    'profile_name': _emptyToNull(v['profile_name']),
    'username': _emptyToNull(v['username']),
    'phone': str(v['phone']).trim(),
    'whatsapp_id': _emptyToNull(v['whatsapp_id']),
    'source_group': _trim100(_emptyToNull(v['source_group'])),
    'contacted_status': _emptyToNull(v['contacted_status']),
    'remarks': _emptyToNull(v['remarks']),
    'tag_ids': tagIds,
  };
}

dynamic _emptyToNull(dynamic v) {
  final s = str(v).trim();
  return s.isEmpty ? null : s;
}

String? _trim100(dynamic v) {
  if (v == null) return null;
  final s = str(v);
  if (s.length <= 100) return s;
  return s.substring(0, 100);
}

String _pick(Map<String, String> row, List<String> keys) {
  for (final key in keys) {
    final value = row[key];
    if (value != null && value.trim().isNotEmpty) return value.trim();
  }
  return '';
}

class StudDatabasePage extends StatelessWidget {
  const StudDatabasePage({super.key});

  @override
  Widget build(BuildContext context) => PagedListPage(
        title: 'Student database',
        subtitle: 'Outreach contacts · phone is unique',
        path: 'admin/stud-database',
        searchKey: 'q',
        searchHint: 'Search name, phone, username…',
        perPage: 50,
        emptyIcon: Icons.contact_phone_outlined,
        emptyTitle: 'No contacts yet',
        tabs: const [
          TabOption('all', 'All'),
          TabOption('none', 'Pending'),
          TabOption('messaged', 'Messaged'),
          TabOption('accepted', 'Accepted'),
          TabOption('rejected', 'Rejected'),
        ],
        initialTab: 'all',
        tabQuery: (t) =>
            (t.isEmpty || t == 'all') ? const {} : {'contacted_status': t},
        countsOf: (r) => asMap(asMap(r)['counts']),
        filters: [
          PagedFilter(
            'tag_id',
            'Tag',
            icon: Icons.label_outline_rounded,
            loadOptions: () async {
              final rows = rowsOf(await api.get('admin/stud-database/tags'));
              return [
                for (final t in rows) Opt(t['id'], str(t['name'], '#${t['id']}')),
              ];
            },
          ),
        ],
        headerExtra: (context, reload) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  await _import(context);
                  reload();
                },
                icon: const Icon(Icons.upload_file_rounded),
                label: const Text('Import'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await _mapTags(context);
                  reload();
                },
                icon: const Icon(Icons.new_label_outlined),
                label: const Text('Map tags'),
              ),
              OutlinedButton.icon(
                onPressed: () => openWhatsAppTemplates(context),
                icon: const Icon(Icons.chat_rounded),
                label: const Text('WA templates'),
              ),
            ],
          ),
        ),
        fabBuilder: (context, reload) => FloatingActionButton.extended(
          onPressed: () async {
            await _edit(context);
            reload();
          },
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add contact'),
        ),
        onExport: (rows) async {
          await shareCsv(
            context,
            csvOf(
              const [
                'Name',
                'Profilename',
                'Username',
                'Phone',
                'WhatsappId',
                'Source group',
                'Contacted status',
                'Remarks',
              ],
              [
                for (final r in rows)
                  [
                    r['name'],
                    r['profile_name'],
                    r['username'],
                    r['phone'],
                    r['whatsapp_id'],
                    r['source_group'],
                    r['contacted_status'],
                    r['remarks'],
                  ],
              ],
            ),
            'stud_database_page.csv',
          );
        },
        itemBuilder: (context, row, reload) {
          final phone = str(row['phone']);
          final status = str(row['contacted_status']);
          final tagNames = _tagNamesOf(row);
          return RecordTile(
            leading: const IconBadge(Icons.person_outline_rounded),
            title: str(row['name'], phone.isEmpty ? '#${row['id']}' : phone),
            subtitle: [
              if (str(row['profile_name']).isNotEmpty) str(row['profile_name']),
              if (str(row['username']).isNotEmpty) '@${row['username']}',
              if (str(row['source_group']).isNotEmpty) str(row['source_group']),
            ].where((e) => e.isNotEmpty).join(' · '),
            meta: [
              if (phone.isNotEmpty) phone,
              if (str(row['remarks']).isNotEmpty) str(row['remarks']),
            ].where((e) => e.isNotEmpty).join(' · '),
            pills: [
              if (status.isNotEmpty) Pill.status(status),
              for (final name in tagNames.take(4)) Pill(name, tone: Tone.info, dense: true),
              if (tagNames.length > 4) Pill('+${tagNames.length - 4}', dense: true),
            ],
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (phone.isNotEmpty)
                  WhatsAppButton(
                    phone,
                    contactId: toInt(row['id']),
                    onMarkedMessaged: reload,
                  ),
                IconButton(
                  icon: const Icon(Icons.more_horiz_rounded),
                  onPressed: () => _rowMenu(context, row, reload),
                ),
              ],
            ),
            onTap: () async {
              await _edit(context, row);
              reload();
            },
            onLongPress: () => _rowMenu(context, row, reload),
          );
        },
      );
}

Future<void> _rowMenu(BuildContext context, Json row, VoidCallback reload) async {
  final phone = str(row['phone']);
  final action = await pickOption<String>(
    context,
    title: str(row['name'], phone),
    options: [
      if (phone.isNotEmpty)
        const SheetOption(
          'whatsapp',
          'Open WhatsApp',
          icon: Icons.chat_rounded,
          subtitle: 'Pick a message template or continue',
        ),
      const SheetOption('edit', 'Edit', icon: Icons.edit_outlined),
      const SheetOption(
        'delete',
        'Delete',
        icon: Icons.delete_outline_rounded,
        destructive: true,
      ),
    ],
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case 'whatsapp':
      await openWhatsAppChat(
        context,
        phone,
        contactId: toInt(row['id']),
        onMarkedMessaged: reload,
      );
    case 'edit':
      await _edit(context, row);
      reload();
    case 'delete':
      final ok = await confirmDialog(
        context,
        title: 'Delete contact?',
        message: 'Delete $phone? This cannot be undone.',
        confirmLabel: 'Delete',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      if (await runAction(
        context,
        () => api.delete('admin/stud-database/${row['id']}'),
        success: 'Contact deleted',
      )) {
        reload();
      }
  }
}

Future<void> _edit(BuildContext context, [Json? row]) async {
  await showFormSheet(
    context,
    title: row == null ? 'Add contact' : 'Edit contact',
    fields: _fields(),
    initial: row == null
        ? const {'tag_ids': <int>[]}
        : {...row, 'tag_ids': _tagIdsOf(row)},
    submitLabel: row == null ? 'Create' : 'Save changes',
    onSubmit: (values) async {
      final body = _payload(values);
      if (row == null) {
        await api.post('admin/stud-database', body);
      } else {
        await api.put('admin/stud-database/${row['id']}', body);
      }
    },
  );
}

Future<void> _mapTags(BuildContext context) async {
  final tagRows = rowsOf(await api.get('admin/stud-database/tags'));
  if (!context.mounted) return;

  var tags = [
    for (final t in tagRows) Opt(t['id'], str(t['name'], '#${t['id']}')),
  ];

  if (tags.isEmpty) {
    final created = await showFormSheet(
      context,
      title: 'Create a tag first',
      fields: const [FieldSpec('name', 'Tag name', required: true)],
      submitLabel: 'Create tag',
      onSubmit: (values) async {
        await api.post('admin/stud-database/tags', {
          'name': str(values['name']).trim(),
        });
      },
    );
    if (created == null || !context.mounted) return;
    final refreshed = rowsOf(await api.get('admin/stud-database/tags'));
    tags = [
      for (final t in refreshed) Opt(t['id'], str(t['name'], '#${t['id']}')),
    ];
    if (!context.mounted || tags.isEmpty) return;
  }

  final pickedTags = await pickFromOptions(
    context,
    'Select tags',
    tags,
    multi: true,
  );
  if (pickedTags == null || pickedTags.isEmpty || !context.mounted) return;

  final sourceRows = rowsOf(
    await api.get('admin/stud-database/source-groups'),
  );
  if (!context.mounted) return;
  final sources = [
    for (final s in sourceRows)
      Opt(
        str(s['source_group']),
        '${s['source_group']} (${s['contacts_count'] ?? 0})',
      ),
  ];
  if (sources.isEmpty) {
    toast(context, 'No source groups found.', error: true);
    return;
  }

  final pickedSources = await pickFromOptions(
    context,
    'Select source groups',
    sources,
    multi: true,
  );
  if (pickedSources == null || pickedSources.isEmpty || !context.mounted) {
    return;
  }

  final mode = await pickOption<String>(
    context,
    title: 'How should tags apply?',
    options: const [
      SheetOption('add', 'Add tags', icon: Icons.add_rounded),
      SheetOption('replace', 'Replace tags', icon: Icons.sync_rounded),
      SheetOption(
        'remove',
        'Remove tags',
        icon: Icons.remove_circle_outline_rounded,
        destructive: true,
      ),
    ],
  );
  if (mode == null || !context.mounted) return;

  final tagIds = [
    for (final id in pickedTags) toInt(id),
  ].where((id) => id > 0).toList();
  final sourceGroups = [
    for (final s in pickedSources) str(s),
  ].where((s) => s.isNotEmpty).toList();

  await runAction(
    context,
    () async {
      var updated = 0;
      for (var i = 0; i < sourceGroups.length; i += _sourceMapChunk) {
        final chunk = sourceGroups.sublist(
          i,
          i + _sourceMapChunk > sourceGroups.length
              ? sourceGroups.length
              : i + _sourceMapChunk,
        );
        final res = asMap(
          await api.post('admin/stud-database/tags/map', {
            'tag_ids': tagIds,
            'source_groups': chunk,
            'mode': mode,
          }),
        );
        updated += toInt(res['updated']);
      }
      return updated;
    },
    success: 'Tags mapped to selected sources',
  );
}

Future<void> _import(BuildContext context) async {
  final choice = await pickOption<String>(
    context,
    title: 'Import student database',
    options: const [
      SheetOption(
        'file',
        'Choose CSV or Excel file',
        icon: Icons.upload_file_rounded,
        subtitle: 'Split into batches of 2,000 rows',
      ),
      SheetOption(
        'template',
        'Share template',
        icon: Icons.table_view_rounded,
      ),
    ],
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'template') {
    await shareCsv(
      context,
      csvOf(
        const [
          'Name',
          'Profilename',
          'Username',
          'Phone',
          'WhatsappId',
          'Source group',
          'Contacted status',
          'Remarks',
        ],
        const [
          [
            'Anu Krishnan',
            'anu_ktu',
            'anu01',
            '9876543210',
            'wa-anu',
            'WhatsApp CE',
            'messaged',
            'First batch',
          ],
        ],
      ),
      'stud_database_template.csv',
    );
    return;
  }

  final mode = await pickOption<String>(
    context,
    title: 'On duplicate phone',
    options: const [
      SheetOption(
        'update',
        'Update existing',
        icon: Icons.sync_rounded,
        subtitle: 'Overwrite matching phone rows',
      ),
      SheetOption(
        'skip',
        'Skip duplicates',
        icon: Icons.skip_next_rounded,
        subtitle: 'Keep the current contact as-is',
      ),
    ],
  );
  if (!context.mounted || mode == null) return;

  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['csv', 'xlsx', 'xls'],
  );
  if (file == null || !context.mounted) return;

  List<Map<String, String>> sheetRows;
  try {
    sheetRows = parseSheet(file.name, await file.readAsBytes());
  } catch (_) {
    if (context.mounted) {
      toast(context, 'Could not read the file.', error: true);
    }
    return;
  }
  if (!context.mounted) return;
  if (sheetRows.isEmpty) {
    toast(context, 'The file has no data rows.', error: true);
    return;
  }
  if (sheetRows.length > 100000) {
    toast(context, 'Import up to 100,000 rows at a time.', error: true);
    return;
  }

  final payloadRows = <Json>[];
  for (final row in sheetRows) {
    final phone = _pick(row, const [
      'phone',
      'mobile',
      'phone number',
      'mobile number',
    ]);
    payloadRows.add({
      'name': _pick(row, const ['name']),
      'profile_name': _pick(row, const [
        'profile name',
        'profilename',
        'profile',
      ]),
      'username': _pick(row, const ['username', 'user name']),
      'phone': phone,
      'whatsapp_id': _pick(row, const [
        'whatsapp id',
        'whatsappid',
        'whatsapp',
        'wa id',
      ]),
      'source_group': _trim100(
        _pick(row, const [
          'source group',
          'source groups',
          'sourcegroup',
          'group',
          'source',
        ]),
      ),
      'contacted_status': _pick(row, const [
        'contacted status',
        'contactedstatus',
        'status',
        'contact status',
      ]),
      'remarks': _pick(row, const ['remarks', 'remark', 'note', 'notes']),
    });
  }

  if (!await confirmDialog(
        context,
        title: 'Import ${file.name}?',
        message:
            '${payloadRows.length} rows will be sent in batches of $_importChunk. Duplicate phones will be ${mode == 'skip' ? 'skipped' : 'updated'}.',
        confirmLabel: 'Import',
      ) ||
      !context.mounted) {
    return;
  }

  var created = 0, updated = 0, skipped = 0, unchanged = 0, failed = 0;
  final batches = (payloadRows.length / _importChunk).ceil();

  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 18),
          Expanded(child: Text('Importing…')),
        ],
      ),
    ),
  );

  try {
    for (var i = 0; i < payloadRows.length; i += _importChunk) {
      final chunk = payloadRows.sublist(
        i,
        i + _importChunk > payloadRows.length
            ? payloadRows.length
            : i + _importChunk,
      );
      final res = asMap(
        await api.post('admin/stud-database/import', {
          'dry_run': false,
          'duplicate_mode': mode,
          'rows': chunk,
        }),
      );
      created += toInt(res['created']);
      updated += toInt(res['updated']);
      skipped += toInt(res['skipped']);
      unchanged += toInt(res['unchanged']);
      failed += toInt(res['failed']);
    }
  } catch (e) {
    if (context.mounted) {
      Navigator.pop(context);
      toast(context, errorText(e), error: true);
    }
    return;
  }

  if (!context.mounted) return;
  Navigator.pop(context);
  await showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Import done'),
      content: Text(
        '$created added · $updated updated · $skipped skipped · $unchanged unchanged · $failed failed\n'
        '${payloadRows.length} rows in $batches batch${batches == 1 ? '' : 'es'}.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}
