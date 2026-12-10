import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/api.dart';
import '../../core/json.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/ui.dart';
import '../../widgets/dialogs.dart';

class ShortLinksPage extends StatelessWidget {
  const ShortLinksPage({super.key});
  Future<void> create(BuildContext context, VoidCallback reload) async {
    final field = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Create short link'),
        content: TextField(
          controller: field,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Destination URL',
            hintText: 'https://example.com',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, field.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    field.dispose();
    if (url == null || url.isEmpty || !context.mounted) return;
    try {
      final result = asMap(
        unwrap(await api.post('admin/short-links', {'destination': url})),
      );
      final link = 'https://app.ktuassist.in/s/${result['code']}';
      await Clipboard.setData(ClipboardData(text: link));
      if (context.mounted) toast(context, 'Created and copied: $link');
      reload();
    } catch (e) {
      if (context.mounted) toast(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => PagedListPage(
    title: 'Short links',
    subtitle: 'Create and manage links with click counts',
    path: 'admin/short-links',
    emptyTitle: 'No short links yet',
    fabBuilder: (context, reload) => FloatingActionButton.extended(
      onPressed: () => create(context, reload),
      icon: const Icon(Icons.add),
      label: const Text('Create link'),
    ),
    itemBuilder: (context, item, reload) {
      final url = 'https://app.ktuassist.in/s/${item['code']}';
      final active = item['is_active'] == true || item['is_active'] == 1;
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RecordTile(
              title: url,
              subtitle: str(item['destination']),
              meta:
                  '${item['click_count'] ?? 0} clicks · ${fmtDate(item['created_at'])}',
              pills: [Pill.status(active ? 'active' : 'inactive')],
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: url));
                    if (context.mounted) toast(context, 'Short link copied');
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                ),
                TextButton(
                  onPressed: () async {
                    try {
                      await api.patch('admin/short-links/${item['id']}', {
                        'is_active': !active,
                      });
                      reload();
                    } catch (e) {
                      if (context.mounted)
                        toast(context, errorText(e), error: true);
                    }
                  },
                  child: Text(active ? 'Disable' : 'Enable'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
