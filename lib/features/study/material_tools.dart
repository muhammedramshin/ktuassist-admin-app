import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/api.dart';
import '../../core/job_poll.dart';
import '../../core/json.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/document_preview.dart';
import '../../widgets/forms.dart';
import '../../widgets/ui.dart';

Future<void> shareAdminFile(
  BuildContext context,
  String path,
  String name,
) async {
  await runAction(context, () async {
    final bytes = await api.bytes(path);
    if (!context.mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'application/pdf', name: name)],
        fileNameOverrides: [name],
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  });
}

const _stampDefaults = {
  'stamp_mode': 'stamp_only',
  'watermark_enabled': true,
  'text': 'app.ktuassist.in',
  'link': 'https://app.ktuassist.in',
  'position': 'bottom-left',
  'angle': 0,
  'opacity': 0.12,
  'margin': 18,
  'promo_enabled': true,
};

Future<List<Map<String, dynamic>>> loadStampPresets() async {
  final data = await api.get('materials/stamp-configs');
  final raw = data is Map ? data['configs'] : null;
  if (raw is! List) return [];
  return [
    for (final row in raw)
      if (row is Map) Map<String, dynamic>.from(row),
  ];
}

Map<String, dynamic> stampFormFromConfig(Map<String, dynamic> preset) {
  final watermark = preset['watermark'] is Map
      ? Map<String, dynamic>.from(preset['watermark'] as Map)
      : <String, dynamic>{};
  final promo = preset['promo_page'] is Map
      ? Map<String, dynamic>.from(preset['promo_page'] as Map)
      : <String, dynamic>{};
  return {
    ..._stampDefaults,
    'watermark_enabled': watermark['enabled'] ?? true,
    'text': watermark['text'] ?? _stampDefaults['text'],
    'link': watermark['link'] ?? _stampDefaults['link'],
    'position': watermark['position'] ?? 'bottom-left',
    'font_size': watermark['font_size'],
    'angle': watermark['angle'] ?? 0,
    'opacity': watermark['opacity'] ?? .12,
    'margin': watermark['margin'] ?? 18,
    'promo_enabled': promo['enabled'] ?? true,
    if (promo['template_id'] != null) 'template_id': promo['template_id'],
    'template_name': preset['name'] ?? '',
  };
}

Future<void> saveStampConfig(
  String name,
  Map<String, dynamic> values, {
  String? id,
}) async {
  final font = values['font_size'];
  final template = values['template_id'];
  final body = {
    'name': name,
    'watermark': {
      'enabled': truthy(values['watermark_enabled']),
      'position': values['position'],
      'text': values['text'],
      'link': values['link'],
      'font_size': font == null || '$font'.trim().isEmpty ? null : font,
      'angle': values['angle'],
      'opacity': values['opacity'],
      'margin': values['margin'],
    },
    'promo_page': {
      'enabled': truthy(values['promo_enabled']),
      'template_id': template == null || '$template'.trim().isEmpty
          ? null
          : template,
    },
  };
  if (id != null && id.isNotEmpty) {
    await api.put('materials/stamp-configs/$id', body);
  } else {
    await api.post('materials/stamp-configs', body);
  }
}

class MaterialTools extends StatefulWidget {
  const MaterialTools({
    super.key,
    required this.material,
    required this.onChanged,
  });
  final Json material;
  final Future<void> Function() onChanged;
  @override
  State<MaterialTools> createState() => _MaterialToolsState();
}

class _MaterialToolsState extends State<MaterialTools> {
  bool busy = false;
  Json get m => widget.material;
  Json get file => asMap(m['file_data']);

  bool get _looksPdf {
    final name = '${file['name'] ?? file['link'] ?? ''}'.toLowerCase();
    final mime = '${file['mime_type'] ?? ''}'.toLowerCase();
    return mime.contains('pdf') || name.contains('.pdf');
  }
  Future<void> _scan() async {
    setState(() => busy = true);
    final fileId = file['id'] ?? m['file_id'] ?? m['file'];
    if (await runAction(
      context,
      () async {
        final started = asMap(await api.post('admin/files/$fileId/scan'));
        if ('${started['status']}' == 'skipped' ||
            '${asMap(started['data'])['scan_result']}' == 'skipped') {
          return asMap(started['data']);
        }
        num? sizeBytes = num.tryParse('${file['size_bytes'] ?? ''}');
        final attempts = jobPollMaxAttempts(JobPollKind.scan, sizeBytes);
        for (var i = 0; i < attempts; i++) {
          await Future<void>.delayed(
            Duration(milliseconds: jobPollDelayMs(i, JobPollKind.scan, sizeBytes)),
          );
          final res = asMap(await api.get('files/$fileId'));
          final row = asMap(res['data'] ?? res);
          sizeBytes = num.tryParse('${row['size_bytes'] ?? ''}') ?? sizeBytes;
          final result = '${row['scan_result'] ?? ''}';
          final status = '${row['status'] ?? ''}';
          if (const {'clean', 'skipped', 'infected', 'failed'}.contains(result) ||
              status == 'ready' ||
              status == 'rejected') {
            if (result == 'failed') {
              throw ApiException(422, 'The scan could not be completed.');
            }
            return row;
          }
        }
        throw ApiException(408, 'Scan is still running on the server. Refresh in a minute.');
      },
      success: 'File scan completed',
    )) {
      await widget.onChanged();
    }
    if (mounted) setState(() => busy = false);
  }

  /// One tap: verify → stamp with the default template → assign → delete original.
  Future<void> _verifyStampAssign() async {
    final materialId = m['id'];
    if (materialId == null || file.isEmpty || truthy(m['is_stamped'])) return;
    if (!await confirmDialog(
      context,
      title: 'Verify, stamp & assign?',
      message:
          'This verifies the material, stamps it with the default template, assigns the stamped PDF to students, and deletes the original file.',
      destructive: true,
      confirmLabel: 'Verify & assign',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    if (await runAction(
      context,
      () async {
        if (!truthy(m['is_verified'])) {
          await api.put('materials/$materialId/verify', {'is_verified': true});
        }
        final queued = asMap(await api.post('materials/$materialId/stamp', {}));
        final jobId = queued['job_id'];
        Json stampedFile = {};
        if (jobId != null) {
          final sizeBytes = num.tryParse('${file['size_bytes'] ?? ''}');
          final attempts = jobPollMaxAttempts(JobPollKind.stamp, sizeBytes);
          for (var i = 0; i < attempts; i++) {
            await Future<void>.delayed(
              Duration(
                milliseconds: jobPollDelayMs(i, JobPollKind.stamp, sizeBytes),
              ),
            );
            final status = asMap(
              await api.get('materials/$materialId/stamp-jobs/$jobId'),
            );
            stampedFile = asMap(status['stamped_file']);
            if (status['status'] == 'failed') {
              throw ApiException(
                422,
                '${status['error'] ?? 'Stamp job failed.'}',
              );
            }
            if (status['finished'] == true || status['status'] == 'succeeded') {
              break;
            }
          }
        }
        final stampedId = stampedFile['id'];
        if (stampedId == null) {
          throw ApiException(
            422,
            'Stamp finished without a stamped file. Assign a stamped variant manually.',
          );
        }
        await api.post(
          'materials/$materialId/stamped-files/$stampedId/assign',
          {'keep_original': false},
        );
      },
      success: 'Verified, stamped and assigned. Original deleted.',
    )) {
      await widget.onChanged();
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _setScanStatus() async {
    final fileId = file['id'] ?? m['file_id'] ?? m['file'];
    if (fileId == null || file.isEmpty) return;
    final current = '${file['scan_result'] ?? 'not_scanned'}';
    final picked = await pickFromOptions(context, 'Set scan status', const [
      Opt('clean', 'Clean (ready for students)'),
      Opt('skipped', 'Skipped (ready, no antivirus)'),
      Opt('not_scanned', 'Not scanned (pending)'),
      Opt('failed', 'Failed (pending retry)'),
      Opt('infected', 'Infected (reject / hide)'),
    ]);
    if (picked == null || picked.isEmpty) return;
    final next = '${picked.first}';
    if (next == current) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Scan status is already set to that value.')),
      );
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    if (await runAction(
      context,
      () => api.patch('admin/files/$fileId/scan-status', {'scan_result': next}),
      success: 'Scan status updated',
    )) {
      await widget.onChanged();
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _clean() async {
    final result = await showFormSheet(
      context,
      title: 'Clean material PDF',
      intro:
          'Cleaning runs immediately and may take a few minutes. A separate variant is created from the original PDF. Preview it before assigning; scanned cleanup can affect faint writing.',
      submitLabel: 'Clean PDF',
      fields: [
        const FieldSpec(
          'profile',
          'Cleaning method',
          type: FieldType.select,
          required: true,
          defaultValue: 'auto',
          options: [
            Opt('auto', 'Recognized overlays and footers'),
            Opt('scanned_ktunotes', 'KTU Notes scanned-page layout'),
            Opt('scanned_ktuspecial', 'KTU Special scanned-page layout'),
          ],
          helper:
              'Scanned cleanup changes page images and requires a careful preview.',
        ),
        const FieldSpec(
          'remove_promo',
          'Remove recognized promotional cover',
          type: FieldType.toggle,
          defaultValue: false,
        ),
        FieldSpec(
          'remove_author_overlay',
          'Remove recognized author-name overlay',
          type: FieldType.toggle,
          defaultValue: false,
          helper: 'Applies only to the known Abhijith I.S. overlay.',
          visibleWhen: (values) => values['profile'] == 'auto',
        ),
      ],
      onSubmit: (v) async {
        try {
          await api.postWithTimeout(
            'materials/${m['id']}/clean',
            {
              'profile': v['profile'],
              'remove_promo': truthy(v['remove_promo']),
              'remove_author_overlay': v['profile'] == 'auto' && truthy(v['remove_author_overlay']),
            },
            const Duration(seconds: 330),
          );
        } on TimeoutException {
          throw const FormatException(
            'Cleaning timed out. Refresh the material to check for a completed variant before retrying.',
          );
        } on ApiException catch (error) {
          if (const {408, 502, 503, 504}.contains(error.status)) {
            throw const FormatException(
              'The connection ended before cleaning completed. Refresh the material to check for a variant before retrying.',
            );
          }
          rethrow;
        }
      },
    );
    if (result != null) await widget.onChanged();
  }

  Future<void> _stamp() async {
    final presets = await loadStampPresets();
    var initial = Map<String, dynamic>.from(_stampDefaults);
    String? presetId;
    if (presets.isNotEmpty) {
      if (!mounted) return;
      final picked = await pickFromOptions(context, 'Stamp configuration', [
        const Opt('defaults', 'Recommended defaults'),
        for (final preset in presets) Opt(preset['id'], '${preset['name']}'),
      ]);
      if (picked == null || picked.isEmpty) return;
      final chosen = picked.first;
      if (chosen != 'defaults') {
        Map<String, dynamic>? match;
        for (final preset in presets) {
          if (preset['id'] == chosen) match = preset;
        }
        if (match != null) initial = stampFormFromConfig(match);
        presetId = '$chosen';
      }
    }
    if (!mounted) return;
    final savedName = '${initial['template_name'] ?? ''}'.trim();
    final result = await showFormSheet(
      context,
      title: 'Stamp material PDF',
      intro:
          'Choose a saved setup first, or name this one so you can reuse it.',
      initial: initial,
      fields: [
        const FieldSpec(
          'template_name',
          'Configuration template',
          hint: 'Leave empty to stamp without saving',
          maxLength: 80,
        ),
        FieldSpec(
          'stamp_mode',
          'Output',
          type: FieldType.select,
          required: true,
          defaultValue: 'stamp_only',
          options: const [
            Opt('stamp_only', 'Stamp only'),
            Opt('compress_and_stamp', 'Compress & stamp'),
          ],
        ),
        const FieldSpec(
          'watermark_enabled',
          'Watermark',
          type: FieldType.toggle,
          defaultValue: true,
        ),
        const FieldSpec(
          'text',
          'Watermark text',
          required: true,
          defaultValue: 'app.ktuassist.in',
          maxLength: 120,
        ),
        const FieldSpec(
          'link',
          'Watermark link',
          required: true,
          type: FieldType.url,
          defaultValue: 'https://app.ktuassist.in',
        ),
        FieldSpec(
          'position',
          'Position',
          type: FieldType.select,
          defaultValue: 'bottom-left',
          options: [
            for (final v in [
              'top-left',
              'top-center',
              'top-right',
              'center-left',
              'center-center',
              'center-right',
              'bottom-left',
              'bottom-center',
              'bottom-right',
            ])
              Opt(v, pretty(v)),
          ],
        ),
        const FieldSpec(
          'font_size',
          'Font size (blank for automatic)',
          type: FieldType.decimal,
          min: 8,
          max: 72,
        ),
        const FieldSpec(
          'angle',
          'Angle',
          type: FieldType.decimal,
          min: -90,
          max: 90,
          defaultValue: 0,
        ),
        const FieldSpec(
          'opacity',
          'Opacity',
          type: FieldType.decimal,
          min: 0,
          max: 1,
          defaultValue: .12,
        ),
        const FieldSpec(
          'margin',
          'Margin',
          type: FieldType.decimal,
          min: 4,
          max: 80,
          defaultValue: 18,
        ),
        const FieldSpec(
          'promo_enabled',
          'Append branding page',
          type: FieldType.toggle,
          defaultValue: true,
        ),
        FieldSpec(
          'template_id',
          'Branding template',
          type: FieldType.select,
          required: true,
          visibleWhen: (v) => truthy(v['promo_enabled']),
          loadOptions: () async => optsOf(
            rowsOf(await api.get('materials/stamp-templates'), ['templates']),
            labelKeys: ['name', 'label', 'title'],
          ),
        ),
      ],
      onSubmit: (v) async {
        final queued = asMap(await api.post('materials/${m['id']}/stamp', {
          'compress': '${v['stamp_mode']}' == 'compress_and_stamp',
          'watermark': {
            'enabled': truthy(v['watermark_enabled']),
            for (final k in [
              'text',
              'link',
              'position',
              'font_size',
              'angle',
              'opacity',
              'margin',
            ])
              k: v[k],
          },
          'promo_page': {
            'enabled': truthy(v['promo_enabled']),
            'template_id': v['template_id'],
          },
        }));
        final jobId = queued['job_id'];
        if (jobId != null) {
          final sizeBytes = num.tryParse('${file['size_bytes'] ?? ''}');
          final attempts = jobPollMaxAttempts(JobPollKind.stamp, sizeBytes);
          for (var i = 0; i < attempts; i++) {
            await Future<void>.delayed(
              Duration(
                milliseconds: jobPollDelayMs(i, JobPollKind.stamp, sizeBytes),
              ),
            );
            final status = asMap(
              await api.get('materials/${m['id']}/stamp-jobs/$jobId'),
            );
            if (status['finished'] == true || status['status'] == 'succeeded') {
              break;
            }
            if (status['status'] == 'failed') {
              throw ApiException(
                422,
                '${status['error'] ?? 'Stamp job failed.'}',
              );
            }
          }
        }
        final name = '${v['template_name'] ?? ''}'.trim();
        if (name.isNotEmpty) {
          await saveStampConfig(
            name,
            {
              for (final key in [
                'watermark_enabled',
                'text',
                'link',
                'position',
                'font_size',
                'angle',
                'opacity',
                'margin',
                'promo_enabled',
                'template_id',
              ])
                key: v[key],
            },
            id: presetId != null && name == savedName ? presetId : null,
          );
        }
      },
    );
    if (result != null) await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      DetailCard(
        title: 'File safety & PDF tools',
        children: [
          KV('Scan', pretty(file['scan_result'] ?? 'not_scanned')),
          KV('File status', pretty(file['status'])),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed:
                    busy ||
                        file.isEmpty ||
                        !_looksPdf ||
                        m['material_request_id'] != null ||
                        truthy(m['is_stamped'])
                    ? null
                    : _verifyStampAssign,
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Verify – Stamp & Assign'),
              ),
              OutlinedButton.icon(
                onPressed: busy || file.isEmpty ? null : _scan,
                icon: const Icon(Icons.security_outlined),
                label: Text(busy ? 'Scanning…' : 'Scan file'),
              ),
              OutlinedButton.icon(
                onPressed: busy || file.isEmpty ? null : _setScanStatus,
                icon: const Icon(Icons.tune_outlined),
                label: const Text('Set scan status'),
              ),
              OutlinedButton.icon(
                onPressed: busy || file.isEmpty ? null : _stamp,
                icon: const Icon(Icons.branding_watermark_outlined),
                label: const Text('Stamp PDF'),
              ),
              OutlinedButton.icon(
                onPressed: busy || file.isEmpty || !_looksPdf ? null : _clean,
                icon: const Icon(Icons.auto_fix_high_outlined),
                label: const Text('Clean PDF'),
              ),
              TextButton(
                onPressed: () async {
                  try {
                    final templates = rowsOf(
                      await api.get('materials/stamp-templates'),
                      ['templates'],
                    );
                    if (!context.mounted) return;
                    final chosen = await pickFromOptions(
                      context,
                      'Preview branding template',
                      optsOf(templates, labelKeys: ['name', 'label', 'title']),
                    );
                    if (chosen != null && context.mounted) {
                      await push(
                        context,
                        DocumentPreviewPage(
                          url:
                              'materials/stamp-templates/${Uri.encodeComponent(str(chosen.first))}/preview',
                          title: 'Branding preview',
                        ),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      toast(context, errorText(e), error: true);
                    }
                  }
                },
                child: const Text('Preview templates'),
              ),
            ],
          ),
        ],
      ),
      if (rowsOf(m['stamped_files']).isNotEmpty)
        const SectionHeader('PDF variants'),
      for (final variant in rowsOf(m['stamped_files']))
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RecordTile(
                title: pick(variant, [
                  'file.name',
                ], '${asMap(variant['options'])['operation'] == 'clean' ? 'Cleaned PDF' : 'Stamped PDF'} #${variant['id']}'),
                meta: fmtDate(variant['created_at'], time: true),
                pills: [
                  if ('${variant['file_id'] ?? dig(variant, 'file.id')}' ==
                      '${file['id']}')
                    const Pill('Assigned', tone: Tone.success),
                ],
              ),
              if (asMap(variant['options'])['operation'] == 'clean')
                Padding(
                  padding: const EdgeInsets.only(left: 16, bottom: 8),
                  child: Text(
                    'Cleaning: ${pretty(asMap(variant['options'])['profile'])}. '
                    '${asMap(asMap(variant['options'])['clean_report'])['lossy'] == true ? 'Scanned images changed; review all pages.' : 'Recognized elements removed.'}',
                  ),
                ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => push(
                      context,
                      DocumentPreviewPage(
                        url: pick(variant, ['file.link']),
                        title: asMap(variant['options'])['operation'] == 'clean' ? 'Cleaned PDF' : 'Stamped PDF',
                      ),
                    ),
                    child: const Text('Preview'),
                  ),
                  TextButton(
                    onPressed: () async {
                      final link = pick(variant, ['file.link']);
                      if (link.isNotEmpty) {
                        await shareAdminFile(
                          context,
                          link,
                          'material-${m['id']}-stamp-${variant['id']}.pdf',
                        );
                      }
                    },
                    child: const Text('Download'),
                  ),
                  FilledButton(
                    onPressed: () async {
                      final result = await showFormSheet(
                        context,
                        title: asMap(variant['options'])['operation'] == 'clean' ? 'Assign cleaned PDF' : 'Assign stamped PDF',
                        intro: 'This changes the file students receive.',
                        fields: [
                          FieldSpec(
                            'keep_original',
                            'Keep original PDF',
                            type: FieldType.toggle,
                            defaultValue: asMap(variant['options'])['operation'] == 'clean',
                            helper:
                                'Turning this off deletes the original PDF from storage.',
                          ),
                        ],
                        onSubmit: (v) async {
                          if (!truthy(v['keep_original']) &&
                              !await confirmDialog(
                                context,
                                title: 'Delete original PDF?',
                                destructive: true,
                                confirmLabel: 'Delete original',
                              )) {
                            throw const FormatException(
                              'Assignment cancelled.',
                            );
                          }
                          await api.post(
                            'materials/${m['id']}/stamped-files/${variant['id']}/assign',
                            v,
                          );
                        },
                      );
                      if (result != null) await widget.onChanged();
                    },
                    child: const Text('Assign'),
                  ),
                  IconButton(
                    tooltip: 'Delete variant',
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () async {
                      if (!await confirmDialog(
                            context,
                            title: 'Delete stamped variant?',
                            message:
                                'If assigned, the material reverts to its original file when available.',
                            destructive: true,
                            confirmLabel: 'Delete',
                          ) ||
                          !context.mounted) {
                        return;
                      }
                      if (await runAction(
                        context,
                        () => api.delete(
                          'materials/${m['id']}/stamped-files/${variant['id']}',
                        ),
                        success: 'Variant deleted',
                      )) {
                        await widget.onChanged();
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
    ],
  );
}
