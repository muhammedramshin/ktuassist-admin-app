import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../theme/app_theme.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/ui.dart';
import '../users/user_manage_page.dart';

class CampusStoriesPage extends StatelessWidget {
  const CampusStoriesPage({super.key});

  Future<void> _delete(
    BuildContext context,
    Json row,
    VoidCallback reload,
  ) async {
    if (!await confirmDialog(
      context,
      title: 'Remove campus story?',
      message:
          'Deletes the image and likes. Students will no longer see this story.',
      confirmLabel: 'Remove',
      destructive: true,
    )) {
      return;
    }
    try {
      await api.delete('admin/campus-stories/${row['id']}');
      if (context.mounted) toast(context, 'Story removed');
      reload();
    } catch (e) {
      if (context.mounted) {
        toast(context, errorText(e, 'Could not remove story.'), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PagedListPage(
    title: 'Campus stories',
    subtitle: '24-hour photo stories from college campuses',
    path: 'admin/campus-stories',
    searchKey: 'search',
    searchHint: 'Caption, student name, username…',
    perPage: 25,
    emptyTitle: 'No campus stories match these filters',
    emptyIcon: Icons.collections_outlined,
    tabs: const [
      TabOption('active', 'Active'),
      TabOption('expired', 'Expired'),
      TabOption('all', 'All'),
    ],
    tabQuery: (t) => {'status': t},
    itemBuilder: (context, r, reload) {
      final image = str(r['image_url']);
      final active = truthy(r['is_active']);
      final caption = str(r['caption']);
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RecordTile(
              leading: const IconBadge(Icons.collections_outlined),
              title: personName(r['user']),
              subtitle: [
                if (str(dig(r, 'user.username')).isNotEmpty)
                  '@${str(dig(r, 'user.username'))}',
                collegeName(r['college']),
                if (caption.isNotEmpty) caption,
              ].where((s) => s.isNotEmpty).join(' · '),
              meta: [
                _storyMeta(r),
                fmtDate(r['created_at'], time: true),
              ].where((s) => s.isNotEmpty).join(' · '),
              pills: [
                Pill(
                  active ? 'Active' : 'Expired',
                  tone: active ? Tone.success : Tone.neutral,
                ),
                if (r['like_count'] != null)
                  Pill(
                    '${r['like_count']} likes',
                    dense: true,
                    icon: Icons.favorite_rounded,
                  ),
              ],
              onTap: r['user_id'] == null
                  ? null
                  : () => push(context, UserManagePage(userId: r['user_id'])),
            ),
            if (image.startsWith('http')) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(Brand.radius),
                child: AspectRatio(
                  aspectRatio: 9 / 16,
                  child: Image.network(
                    image,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      color: context.colors.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: const Icon(Icons.broken_image_outlined),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _delete(context, r, reload),
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Remove story'),
              ),
            ),
          ],
        ),
      );
    },
  );
}

String _storyMeta(Json row) {
  final expires = parseDate(row['expires_at']);
  if (expires == null) return '';
  final diff = expires.difference(DateTime.now());
  if (!truthy(row['is_active']) || diff.isNegative) return 'Expired';
  if (diff.inHours < 1) return '${diff.inMinutes}m left';
  if (diff.inDays < 1) return '${diff.inHours}h left';
  return '${diff.inDays}d left';
}