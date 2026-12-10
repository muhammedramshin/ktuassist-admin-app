import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/api.dart';
import '../../core/json.dart';
import '../../widgets/dialogs.dart';

Future<void> shareLinkOptions(BuildContext context, String url) async {
  final shorten = await showModalBottomSheet<bool>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.copy),
            title: const Text('Copy original link'),
            onTap: () => Navigator.pop(sheet, false),
          ),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('Create and copy short link'),
            subtitle: const Text('app.ktuassist.in/s/…'),
            onTap: () => Navigator.pop(sheet, true),
          ),
        ],
      ),
    ),
  );
  if (shorten == null || !context.mounted) return;
  if (!shorten) {
    await copyText(context, url, 'Link copied');
    return;
  }
  try {
    final result = asMap(
      unwrap(await api.post('admin/short-links', {'destination': url})),
    );
    final code = str(result['code']);
    if (code.isEmpty)
      throw const FormatException('Short link was not returned.');
    final shortUrl = 'https://app.ktuassist.in/s/$code';
    await Clipboard.setData(ClipboardData(text: shortUrl));
    if (context.mounted) toast(context, 'Short link copied: $shortUrl');
  } catch (e) {
    if (context.mounted)
      toast(context, errorText(e, 'Could not create short link.'), error: true);
  }
}
