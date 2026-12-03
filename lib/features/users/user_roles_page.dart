import 'package:flutter/material.dart';
import '../../core/api.dart';
import '../../core/json.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/forms.dart';
import '../../widgets/ui.dart';

class UserRolesPage extends StatefulWidget {
  const UserRolesPage({
    super.key,
    required this.userId,
    this.embedded = false,
    this.onUpdated,
  });
  final dynamic userId;

  /// Renders inside the user details page instead of its own screen.
  final bool embedded;
  final void Function(int balance)? onUpdated;
  @override
  State<UserRolesPage> createState() => _UserRolesPageState();
}

class _UserRolesPageState extends State<UserRolesPage> {
  List<Json> roles = [];
  final Map<String, Json> assignments = {};
  bool loading = true, saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = asMap(
        await api.get('admin/users/${widget.userId}/associative-roles'),
      );
      if (!mounted) return;
      setState(() {
        roles = rowsOf(res['roles']);
        assignments.clear();
        for (final a in rowsOf(res['data'])) {
          if (a['status'] != 'revoked') {
            assignments[str(a['associative_role_id'])] = {
              'associative_role_id': a['associative_role_id'],
              'expires_at': a['expires_at'],
            };
          }
        }
        loading = false;
        error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = errorText(e);
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() => saving = true);
    if (await runAction(context, () async {
      final result = asMap(
        await api.put('admin/users/${widget.userId}/associative-roles', {
          'assignments': assignments.values.toList(),
        }),
      );
      if (result['points_balance'] != null) {
        widget.onUpdated?.call(toInt(result['points_balance']));
      }
    }, success: 'Roles updated')) {
      await _load();
    }
    if (mounted) setState(() => saving = false);
  }

  List<Widget> _roleCards() => [
    for (final r in roles)
      Panel(
        child: Column(
          children: [
            SwitchListTile(
              title: Text(str(r['name'])),
              subtitle: Text('${r['code']} · ${pretty(r['status'])}'),
              value: assignments.containsKey(str(r['id'])),
              onChanged: saving
                  ? null
                  : (on) => setState(() {
                      if (on) {
                        assignments[str(r['id'])] = {
                          'associative_role_id': r['id'],
                          'expires_at': null,
                        };
                      } else {
                        assignments.remove(str(r['id']));
                      }
                    }),
            ),
            if (assignments.containsKey(str(r['id'])))
              ListTile(
                title: const Text('Award points'),
                subtitle: Text(
                  r['award_points_credited'] != null
                      ? '${r['award_points_credited']} points already awarded'
                      : assignments[str(r['id'])]?['award_points'] != null
                      ? '${assignments[str(r['id'])]!['award_points']} points · one-time award'
                      : 'Optional · once per user and role',
                ),
                trailing: r['award_points_credited'] != null
                    ? const Icon(Icons.check_circle_outline_rounded)
                    : const Icon(Icons.edit_outlined),
                onTap: saving || r['award_points_credited'] != null
                    ? null
                    : () async {
                        final key = str(r['id']);
                        final result = await showFormSheet(
                          context,
                          title: 'Award points',
                          intro:
                              'Optional. This award can be made once per user and role.',
                          initial: assignments[key]!,
                          fields: const [
                            FieldSpec(
                              'award_points',
                              'Points',
                              type: FieldType.number,
                              min: 1,
                              max: 1000000,
                              hint: 'Leave blank for no award',
                            ),
                          ],
                          onSubmit: (_) async {},
                        );
                        if (result != null &&
                            mounted &&
                            assignments.containsKey(key)) {
                          setState(() {
                            if (result['award_points'] == null ||
                                str(result['award_points']).isEmpty) {
                              assignments[key]!.remove('award_points');
                            } else {
                              assignments[key]!['award_points'] =
                                  result['award_points'];
                            }
                          });
                        }
                      },
              ),
            if (assignments.containsKey(str(r['id'])))
              ListTile(
                title: const Text('Expires'),
                subtitle: Text(
                  fmtDate(
                    assignments[str(r['id'])]?['expires_at'],
                    fallback: 'Never',
                  ),
                ),
                trailing: const Icon(Icons.edit_calendar_outlined),
                onTap: saving
                    ? null
                    : () async {
                        final result = await showFormSheet(
                          context,
                          title: 'Role expiry',
                          initial: assignments[str(r['id'])]!,
                          fields: const [
                            FieldSpec(
                              'expires_at',
                              'Expires on',
                              type: FieldType.date,
                            ),
                          ],
                          onSubmit: (_) async {},
                        );
                        if (result != null && mounted) {
                          setState(
                            () => assignments[str(r['id'])]!['expires_at'] =
                                result['expires_at'],
                          );
                        }
                      },
              ),
          ],
        ),
      ),
  ];

  Widget _saveButton() => FilledButton(
    onPressed: loading || error != null || saving ? null : _save,
    child: Text(saving ? 'Saving…' : 'Save assignments'),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      if (loading) return const SkeletonList(count: 3);
      if (error != null) return ErrorState(message: error!, onRetry: _load);
      if (roles.isEmpty) {
        return const EmptyState(
          icon: Icons.badge_outlined,
          title: 'No associative roles are available yet',
          message: 'Create one under Associative roles.',
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Panel(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Associative roles'),
              subtitle: Text(
                'Assign roles with an optional expiry and a one-time points award.',
              ),
            ),
          ),
          ..._roleCards(),
          const SizedBox(height: 8),
          _saveButton(),
        ],
      );
    }
    return AppPage(
      title: 'User roles & badges',
      loading: loading,
      error: error,
      onRetry: _load,
      bottomBar: _saveButton(),
      children: _roleCards(),
    );
  }
}
