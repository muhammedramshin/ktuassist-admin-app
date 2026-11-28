import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/uploader.dart';
import 'whatsapp_link.dart';

Future<void> openWhatsAppTemplates(BuildContext context) =>
    push(context, const WhatsAppTemplatesPage());

class WhatsAppTemplatesPage extends StatefulWidget {
  const WhatsAppTemplatesPage({super.key});

  @override
  State<WhatsAppTemplatesPage> createState() => _WhatsAppTemplatesPageState();
}

class _WhatsAppTemplatesPageState extends State<WhatsAppTemplatesPage> {
  bool loading = true;
  List<WaTemplate> rows = const [];
  final search = TextEditingController();
  final expandedIds = <int>{};

  @override
  void initState() {
    super.initState();
    search.addListener(() => setState(() {}));
    _reload();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  List<WaTemplate> get filteredRows {
    final q = search.text.trim().toLowerCase();
    if (q.isEmpty) return rows;
    return [for (final row in rows) if (row.name.toLowerCase().contains(q)) row];
  }

  Future<void> _reload() async {
    setState(() => loading = true);
    try {
      final list = await loadWaTemplates();
      if (!mounted) return;
      final keep = {for (final row in list) row.id};
      setState(() {
        rows = list;
        expandedIds.removeWhere((id) => !keep.contains(id));
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      toast(context, errorText(e, 'Could not load templates.'), error: true);
    }
  }

  void _toggleExpand(WaTemplate row) {
    if ((row.message ?? '').isEmpty && !row.hasImage) return;
    setState(() {
      if (!expandedIds.add(row.id)) expandedIds.remove(row.id);
    });
  }

  Future<void> _edit([WaTemplate? row]) async {
    final name = TextEditingController(text: row?.name ?? '');
    final message = TextEditingController(text: row?.message ?? '');
    var imageUrl = row?.imageUrl ?? '';
    var saving = false;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModal) {
          Future<void> pickImage() async {
            final uploaded = await showUploader(
              context,
              register: false,
              imagesOnly: true,
              folder: 'stud-database/whatsapp-templates',
            );
            if (uploaded == null) return;
            setModal(() => imageUrl = uploaded.link);
          }

          Future<void> submit() async {
            final n = name.text.trim();
            final m = message.text.trim();
            final img = imageUrl.trim();
            if (n.isEmpty) {
              toast(context, 'Template name is required.', error: true);
              return;
            }
            if (m.isEmpty && img.isEmpty) {
              toast(context, 'Add a message or an image attachment.', error: true);
              return;
            }
            setModal(() => saving = true);
            try {
              final body = {
                'name': n,
                'message': m.isEmpty ? null : m,
                'image_url': img.isEmpty ? null : img,
              };
              if (row == null) {
                await api.post('admin/stud-database/whatsapp-templates', body);
              } else {
                await api.put('admin/stud-database/whatsapp-templates/${row.id}', body);
              }
              if (context.mounted) Navigator.pop(context, true);
            } catch (e) {
              if (context.mounted) {
                toast(context, errorText(e, 'Save failed.'), error: true);
                setModal(() => saving = false);
              }
            }
          }

          final bottom = MediaQuery.viewInsetsOf(context).bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottom),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    row == null ? 'New template' : 'Edit template',
                    style: context.text.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Message name',
                      border: OutlineInputBorder(),
                    ),
                    textCapitalization: TextCapitalization.sentences,
                    maxLength: 120,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: message,
                    decoration: const InputDecoration(
                      labelText: 'Message / image caption',
                      border: OutlineInputBorder(),
                      alignLabelWithHint: true,
                    ),
                    minLines: 3,
                    maxLines: 6,
                    maxLength: 4000,
                  ),
                  const SizedBox(height: 8),
                  if (imageUrl.isNotEmpty) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Image.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            color: context.colors.surfaceContainerHighest,
                            alignment: Alignment.center,
                            child: const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: saving ? null : () => setModal(() => imageUrl = ''),
                        child: const Text('Remove image'),
                      ),
                    ),
                  ],
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: saving ? null : pickImage,
                        icon: const Icon(Icons.image_outlined),
                        label: Text(imageUrl.isEmpty ? 'Attach image' : 'Replace image'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: saving ? null : submit,
                        child: Text(row == null ? 'Add' : 'Update'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    name.dispose();
    message.dispose();
    if (saved == true && mounted) {
      toast(context, row == null ? 'Template created' : 'Template updated');
      await _reload();
    }
  }

  Future<void> _delete(WaTemplate row) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete template?',
      message: 'Delete “${row.name}”? This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    if (await runAction(
      context,
      () => api.delete('admin/stud-database/whatsapp-templates/${row.id}'),
      success: 'Template deleted',
    )) {
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = filteredRows;
    return Scaffold(
      appBar: AppBar(
        title: const Text('WA templates'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add template'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No templates yet.\nAdd a message name, text, and optional image.',
                      textAlign: TextAlign.center,
                      style: context.text.bodyLarge?.copyWith(color: context.tones.muted),
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                    children: [
                      TextField(
                        controller: search,
                        decoration: InputDecoration(
                          hintText: 'Search templates by name…',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: search.text.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: () => search.clear(),
                                ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (filtered.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'No templates match “${search.text.trim()}”.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: context.tones.muted),
                          ),
                        )
                      else
                        ...[
                          for (var i = 0; i < filtered.length; i++) ...[
                            if (i > 0) const SizedBox(height: 8),
                            _TemplateCard(
                              row: filtered[i],
                              expanded: expandedIds.contains(filtered[i].id),
                              onToggle: () => _toggleExpand(filtered[i]),
                              onEdit: () => _edit(filtered[i]),
                              onDelete: () => _delete(filtered[i]),
                            ),
                          ],
                        ],
                    ],
                  ),
                ),
    );
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    required this.row,
    required this.expanded,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final WaTemplate row;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  bool get canExpand => (row.message ?? '').isNotEmpty || row.hasImage;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (row.hasImage)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      row.imageUrl!,
                      width: 44,
                      height: 44,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(Icons.image_outlined),
                    ),
                  )
                else
                  const CircleAvatar(
                    radius: 22,
                    child: Icon(Icons.short_text_rounded),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap: canExpand ? onToggle : null,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  row.name,
                                  style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              if (canExpand)
                                Icon(
                                  expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                                  color: context.tones.muted,
                                ),
                            ],
                          ),
                          if (row.hasImage)
                            Text(
                              'Image + caption',
                              style: context.text.labelSmall?.copyWith(
                                color: const Color(0xFF25D366),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'edit') onEdit();
                    if (v == 'delete') onDelete();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
            ),
            if (expanded) ...[
              if (row.hasImage) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.network(
                      row.imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const ColoredBox(
                        color: Color(0xFFE2E8F0),
                        child: Icon(Icons.broken_image_outlined),
                      ),
                    ),
                  ),
                ),
              ],
              if ((row.message ?? '').isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  row.message!,
                  style: context.text.bodyMedium?.copyWith(color: context.tones.muted),
                ),
              ],
            ],
            if (canExpand)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onToggle,
                  child: Text(expanded ? 'Collapse' : 'Expand'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
