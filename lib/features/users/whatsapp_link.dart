import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../theme/app_theme.dart';
import '../../widgets/dialogs.dart';

/// Digits-only international phone for WhatsApp (10-digit → India 91…).
String? whatsappPhone(String? raw) {
  final digits = (raw ?? '').replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;
  var phone = digits;
  if (phone.length == 10) {
    phone = '91$phone';
  } else if (phone.length == 11 && phone.startsWith('0')) {
    phone = '91${phone.substring(1)}';
  }
  if (phone.length < 8 || phone.length > 15) return null;
  return phone;
}

/// Public wa.me link with optional prefilled text. Android shows the native app chooser.
String? whatsappUrl(String? raw, {String? text}) {
  final phone = whatsappPhone(raw);
  if (phone == null) return null;
  final message = (text ?? '').trim();
  if (message.isEmpty) return 'https://wa.me/$phone';
  return 'https://wa.me/$phone?text=${Uri.encodeComponent(message)}';
}

class WaTemplate {
  const WaTemplate({
    required this.id,
    required this.name,
    this.message,
    this.imageUrl,
  });

  final int id;
  final String name;
  final String? message;
  final String? imageUrl;

  factory WaTemplate.fromJson(Json row) => WaTemplate(
        id: toInt(row['id']),
        name: str(row['name']),
        message: _nullIfEmpty(str(row['message'])),
        imageUrl: _nullIfEmpty(str(row['image_url'])),
      );

  bool get hasImage => (imageUrl ?? '').isNotEmpty;
}

class WhatsAppPickerResult {
  const WhatsAppPickerResult({this.template, this.markAsMessaged = false});
  final WaTemplate? template;
  final bool markAsMessaged;
}

String? _nullIfEmpty(String s) {
  final t = s.trim();
  return t.isEmpty ? null : t;
}

Future<List<WaTemplate>> loadWaTemplates() async {
  final rows = rowsOf(await api.get('admin/stud-database/whatsapp-templates'));
  return [for (final r in rows) WaTemplate.fromJson(r)];
}

/// Ask which template to use (or none), then open WhatsApp.
/// When [contactId] is set, offers “Mark as messaged” and updates that stud-database row.
Future<void> openWhatsAppChat(
  BuildContext context,
  String? raw, {
  int? contactId,
  VoidCallback? onMarkedMessaged,
}) async {
  final phone = whatsappPhone(raw);
  if (phone == null) {
    if (context.mounted) toast(context, 'No valid phone number.', error: true);
    return;
  }

  List<WaTemplate> templates = const [];
  try {
    templates = await loadWaTemplates();
  } catch (_) {}
  if (!context.mounted) return;

  final canMark = contactId != null && contactId > 0;
  WhatsAppPickerResult? result;
  if (templates.isNotEmpty || canMark) {
    result = await showWhatsAppTemplatePicker(
      context,
      templates: templates,
      canMarkMessaged: canMark,
    );
    if (result == null || !context.mounted) return;
  } else {
    result = const WhatsAppPickerResult();
  }

  if (result.markAsMessaged && canMark) {
    try {
      await api.put('admin/stud-database/$contactId', {'contacted_status': 'messaged'});
      onMarkedMessaged?.call();
    } catch (e) {
      if (context.mounted) {
        toast(context, 'Opened WhatsApp, but could not mark as messaged.', error: true);
      }
    }
  }
  if (!context.mounted) return;
  await launchWhatsApp(context, phone, template: result.template);
}

Future<WhatsAppPickerResult?> showWhatsAppTemplatePicker(
  BuildContext context, {
  required List<WaTemplate> templates,
  bool canMarkMessaged = false,
}) {
  return showModalBottomSheet<WhatsAppPickerResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _WhatsAppTemplatePickerSheet(
      templates: templates,
      canMarkMessaged: canMarkMessaged,
    ),
  );
}

Future<void> launchWhatsApp(
  BuildContext context,
  String phone, {
  WaTemplate? template,
}) async {
  final caption = (template?.message ?? '').trim();
  final imageUrl = (template?.imageUrl ?? '').trim();

  if (imageUrl.isNotEmpty) {
    final shared = await _shareTemplateImage(context, imageUrl, caption);
    if (shared) return;
    // Fallback: open image + chat with caption so the admin can attach it.
    if (context.mounted) await openLink(context, imageUrl);
  }

  final opened = await _openChat(phone, caption);
  if (!opened && context.mounted) {
    toast(context, 'Could not open WhatsApp.', error: true);
  }
}

Future<bool> _openChat(String phone, String text) async {
  final query = <String, String>{'phone': phone};
  if (text.trim().isNotEmpty) query['text'] = text.trim();
  final uris = <Uri>[
    if (!kIsWeb) Uri(scheme: 'whatsapp', host: 'send', queryParameters: query),
    if (whatsappUrl(phone, text: text) != null) Uri.parse(whatsappUrl(phone, text: text)!),
  ];

  for (final uri in uris) {
    try {
      if (await canLaunchUrl(uri) &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (_) {}
  }
  return false;
}

Future<bool> _shareTemplateImage(
  BuildContext context,
  String imageUrl,
  String caption,
) async {
  try {
    final res = await http.get(Uri.parse(imageUrl));
    if (res.statusCode < 200 || res.statusCode >= 300) return false;
    final bytes = res.bodyBytes;
    if (bytes.isEmpty) return false;
    final contentType = res.headers['content-type'] ?? 'image/jpeg';
    final mime = contentType.split(';').first.trim();
    final ext = mime.contains('png')
        ? 'png'
        : mime.contains('webp')
            ? 'webp'
            : 'jpg';
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(bytes, mimeType: mime, name: 'whatsapp-template.$ext'),
        ],
        text: caption.isEmpty ? null : caption,
        fileNameOverrides: ['whatsapp-template.$ext'],
      ),
    );
    return true;
  } catch (_) {
    if (context.mounted) {
      toast(context, 'Could not share the template image.', error: true);
    }
    return false;
  }
}

class WhatsAppButton extends StatelessWidget {
  const WhatsAppButton(
    this.number, {
    super.key,
    this.contactId,
    this.onMarkedMessaged,
  });
  final String number;
  final int? contactId;
  final VoidCallback? onMarkedMessaged;

  @override
  Widget build(BuildContext context) {
    if (whatsappPhone(number) == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Open in WhatsApp',
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      onPressed: () => openWhatsAppChat(
        context,
        number,
        contactId: contactId,
        onMarkedMessaged: onMarkedMessaged,
      ),
      icon: const WhatsAppMark(),
    );
  }
}

class _WhatsAppTemplatePickerSheet extends StatefulWidget {
  const _WhatsAppTemplatePickerSheet({
    required this.templates,
    required this.canMarkMessaged,
  });

  final List<WaTemplate> templates;
  final bool canMarkMessaged;

  @override
  State<_WhatsAppTemplatePickerSheet> createState() => _WhatsAppTemplatePickerSheetState();
}

class _WhatsAppTemplatePickerSheetState extends State<_WhatsAppTemplatePickerSheet> {
  final search = TextEditingController();
  final expandedIds = <int>{};
  late bool markAsMessaged = widget.canMarkMessaged;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  List<WaTemplate> get filtered {
    final q = search.text.trim().toLowerCase();
    if (q.isEmpty) return widget.templates;
    return [for (final t in widget.templates) if (t.name.toLowerCase().contains(q)) t];
  }

  void _choose(WaTemplate? template) {
    Navigator.pop(
      context,
      WhatsAppPickerResult(
        template: template,
        markAsMessaged: widget.canMarkMessaged && markAsMessaged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = filtered;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Send on WhatsApp', style: context.text.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Pick a template, or continue with an empty chat. Android will ask which WhatsApp app to use.',
              style: context.text.bodySmall?.copyWith(color: context.tones.muted),
            ),
            if (widget.canMarkMessaged) ...[
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: markAsMessaged,
                onChanged: (v) => setState(() => markAsMessaged = v ?? false),
                title: const Text('Mark as messaged'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
            if (widget.templates.isNotEmpty) ...[
              const SizedBox(height: 4),
              TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search templates by name…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            search.clear();
                            setState(() {});
                          },
                        ),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      side: BorderSide(color: context.colors.outlineVariant, style: BorderStyle.solid),
                    ),
                    onPressed: () => _choose(null),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Continue without template', style: TextStyle(fontWeight: FontWeight.w700)),
                        SizedBox(height: 2),
                        Text('Open chat only', style: TextStyle(color: Color(0xFF25D366), fontSize: 12)),
                      ],
                    ),
                  ),
                  if (widget.templates.isNotEmpty && rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'No templates match “${search.text.trim()}”.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.tones.muted),
                      ),
                    ),
                  for (final t in rows) ...[
                    const SizedBox(height: 8),
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                      if (t.hasImage)
                                        const Text(
                                          'Image + caption',
                                          style: TextStyle(
                                            color: Color(0xFF25D366),
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if ((t.message ?? '').isNotEmpty || t.hasImage)
                                  TextButton(
                                    onPressed: () => setState(() {
                                      if (!expandedIds.add(t.id)) expandedIds.remove(t.id);
                                    }),
                                    child: Text(expandedIds.contains(t.id) ? 'Collapse' : 'Expand'),
                                  ),
                              ],
                            ),
                            if (expandedIds.contains(t.id)) ...[
                              if (t.hasImage) ...[
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(
                                    t.imageUrl!,
                                    height: 120,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                  ),
                                ),
                              ],
                              if ((t.message ?? '').isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  t.message!,
                                  style: context.text.bodySmall?.copyWith(color: context.tones.muted),
                                ),
                              ],
                            ],
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF25D366),
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () => _choose(t),
                                child: const Text('Use template'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class WhatsAppMark extends StatelessWidget {
  const WhatsAppMark({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _WhatsAppPainter()),
    );
  }
}

class _WhatsAppPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final green = Paint()..color = const Color(0xFF25D366);
    canvas.drawCircle(size.center(Offset.zero), size.width / 2, green);
    final s = size.width / 24;
    canvas.save();
    canvas.scale(s);
    final bubble = Path()
      ..moveTo(12, 4.4)
      ..cubicTo(7.6, 4.4, 4.1, 7.7, 4.1, 11.8)
      ..cubicTo(4.1, 13.5, 4.7, 15.1, 5.7, 16.3)
      ..lineTo(4.8, 19.8)
      ..lineTo(8.5, 18.7)
      ..cubicTo(9.6, 19.2, 10.8, 19.4, 12, 19.4)
      ..cubicTo(16.4, 19.4, 19.9, 16.1, 19.9, 12)
      ..cubicTo(19.9, 7.8, 16.4, 4.4, 12, 4.4)
      ..close();
    canvas.drawPath(bubble, Paint()..color = Colors.white);
    final phone = Paint()
      ..color = const Color(0xFF25D366)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(9.2, 9.1)
        ..cubicTo(9.2, 9.1, 8.3, 10.1, 8.8, 11.1)
        ..cubicTo(9.5, 12.5, 11.3, 14.2, 12.7, 14.8)
        ..cubicTo(13.7, 15.2, 14.6, 14.3, 14.6, 14.3)
        ..moveTo(13.6, 13.3)
        ..lineTo(14.8, 14.5)
        ..cubicTo(15.5, 15.2, 15.2, 16.2, 14.3, 16.6)
        ..cubicTo(12.6, 17.4, 10.2, 15.6, 9.1, 13.4)
        ..cubicTo(8.2, 11.6, 8.4, 10.2, 9.2, 9.1),
      phone,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
