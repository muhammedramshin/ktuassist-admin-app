import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../widgets/dialogs.dart';

enum WhatsAppFlavor { personal, business }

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

/// Public wa.me link (fallback / web).
String? whatsappUrl(String? raw) {
  final phone = whatsappPhone(raw);
  return phone == null ? null : 'https://wa.me/$phone';
}

/// Ask which WhatsApp app to use, then open the chat.
Future<void> openWhatsAppChat(BuildContext context, String? raw) async {
  final phone = whatsappPhone(raw);
  if (phone == null) {
    if (context.mounted) toast(context, 'No valid phone number.', error: true);
    return;
  }

  final flavor = await pickOption<WhatsAppFlavor>(
    context,
    title: 'Open chat in',
    options: const [
      SheetOption(
        WhatsAppFlavor.personal,
        'WhatsApp',
        icon: Icons.chat_rounded,
        subtitle: 'Personal WhatsApp app',
      ),
      SheetOption(
        WhatsAppFlavor.business,
        'WhatsApp Business',
        icon: Icons.storefront_rounded,
        subtitle: 'WhatsApp Business app',
      ),
    ],
  );
  if (flavor == null || !context.mounted) return;

  final opened = await launchWhatsAppApp(phone, flavor);
  if (!opened && context.mounted) {
    final fallback = whatsappUrl(phone);
    if (fallback != null) {
      await openLink(context, fallback);
    } else {
      toast(
        context,
        flavor == WhatsAppFlavor.business
            ? 'WhatsApp Business is not installed.'
            : 'WhatsApp is not installed.',
        error: true,
      );
    }
  }
}

/// Opens the chosen WhatsApp app. Returns false if the app could not be launched.
Future<bool> launchWhatsAppApp(String phone, WhatsAppFlavor flavor) async {
  final uris = <Uri>[];

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    final package =
        flavor == WhatsAppFlavor.business ? 'com.whatsapp.w4b' : 'com.whatsapp';
    uris.add(
      Uri.parse(
        'intent://send/?phone=$phone#Intent;scheme=whatsapp;package=$package;end',
      ),
    );
  } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    final scheme =
        flavor == WhatsAppFlavor.business ? 'whatsapp-business' : 'whatsapp';
    uris.add(Uri.parse('$scheme://send?phone=$phone'));
  }

  // Universal fallback schemes (may still open the preferred install if only one exists).
  uris.add(Uri.parse('whatsapp://send?phone=$phone'));
  uris.add(Uri.parse('https://wa.me/$phone'));

  for (final uri in uris) {
    try {
      if (await canLaunchUrl(uri) &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (_) {
      // try next
    }
  }
  return false;
}

class WhatsAppButton extends StatelessWidget {
  const WhatsAppButton(this.number, {super.key});
  final String number;

  @override
  Widget build(BuildContext context) {
    if (whatsappPhone(number) == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Open in WhatsApp',
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      onPressed: () => openWhatsAppChat(context, number),
      icon: const WhatsAppMark(),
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
