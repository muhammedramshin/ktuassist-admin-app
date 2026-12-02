import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../theme/app_theme.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/ui.dart';

class SignupSettingsPage extends StatefulWidget {
  const SignupSettingsPage({super.key});

  @override
  State<SignupSettingsPage> createState() => _SignupSettingsPageState();
}

class _SignupSettingsPageState extends State<SignupSettingsPage> {
  static const _options = [
    (
      'pending',
      'Pending',
      'New accounts start as pending. They can still use the app until you change or ban them.',
    ),
    (
      'active',
      'Active',
      'New accounts are active immediately after signup — no review gate.',
    ),
  ];

  String current = 'pending';
  String selected = 'pending';
  Json? updatedBy;
  String? updatedAt;
  bool loading = true;
  bool saving = false;
  String? error;

  bool get dirty => selected != current;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _apply(Json data) {
    final status = str(data['default_signup_status']) == 'active'
        ? 'active'
        : 'pending';
    current = status;
    selected = status;
    updatedAt = str(data['updated_at']).isEmpty ? null : str(data['updated_at']);
    updatedBy = asMap(data['updated_by']);
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = asMap(unwrap(await api.get('admin/app-settings')));
      if (!mounted) return;
      setState(() {
        _apply(data);
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = errorText(e, 'Could not load signup settings.');
        loading = false;
      });
    }
  }

  String? get _editorLabel {
    final by = updatedBy;
    if (by == null || by.isEmpty) return null;
    final name = str(by['name']);
    if (name.isNotEmpty) return name;
    final username = str(by['username']);
    if (username.isNotEmpty) return '@$username';
    return by['id'] != null ? 'User #${by['id']}' : null;
  }

  Future<void> _save() async {
    if (!dirty || saving) return;
    setState(() => saving = true);
    final ok = await runAction(
      context,
      () async {
        final res = asMap(
          unwrap(
            await api.put('admin/app-settings', {
              'default_signup_status': selected,
            }),
          ),
        );
        if (mounted) setState(() => _apply(res));
      },
      success: 'New signups will start as $selected.',
    );
    if (mounted) setState(() => saving = false);
    if (ok) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Signup settings',
      subtitle:
          'Choose the default account status for new registrations. Existing users are not affected.',
      loading: loading,
      error: error,
      onRetry: _load,
      onRefresh: _load,
      maxWidth: 720,
      bottomBar: FilledButton.icon(
        onPressed: dirty && !saving ? _save : null,
        icon: saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.save_rounded),
        label: Text(saving ? 'Saving…' : 'Save setting'),
      ),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'CURRENT DEFAULT',
                style: context.text.labelSmall?.copyWith(
                  color: context.tones.muted,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                current == 'active' ? 'Active' : 'Pending',
                style: context.text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (updatedAt != null || _editorLabel != null) ...[
                const SizedBox(height: 6),
                Text(
                  [
                    if (updatedAt != null) 'Updated ${timeAgo(updatedAt)}',
                    if (_editorLabel != null) 'by $_editorLabel',
                  ].join(' · '),
                  style: context.text.bodySmall?.copyWith(
                    color: context.tones.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SectionHeader('Default status for new signups'),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<String>(
                segments: [
                  for (final option in _options)
                    ButtonSegment(value: option.$1, label: Text(option.$2)),
                ],
                selected: {selected},
                onSelectionChanged: saving
                    ? null
                    : (values) {
                        if (values.isEmpty) return;
                        setState(() => selected = values.first);
                      },
              ),
              const SizedBox(height: 12),
              Text(
                _options.firstWhere((o) => o.$1 == selected).$3,
                style: context.text.bodyMedium?.copyWith(
                  color: context.tones.muted,
                ),
              ),
            ],
          ),
        ),
        const Banner2(
          'This only applies to accounts created after you save. Change individual users from the Users screens if needed.',
          tone: Tone.info,
        ),
      ],
    );
  }
}
