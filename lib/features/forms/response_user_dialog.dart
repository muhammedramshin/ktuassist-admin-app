import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../widgets/ui.dart';
import '../../widgets/dialogs.dart';
import '../users/user_manage_page.dart';

Future<void> showResponseUser(BuildContext context, dynamic userId) =>
    showDialog<void>(
      context: context,
      builder: (_) =>
          _ResponseUserDialog(userId: userId, parentContext: context),
    );

class _ResponseUserDialog extends StatefulWidget {
  const _ResponseUserDialog({
    required this.userId,
    required this.parentContext,
  });
  final dynamic userId;
  final BuildContext parentContext;
  @override
  State<_ResponseUserDialog> createState() => _ResponseUserDialogState();
}

class _ResponseUserDialogState extends State<_ResponseUserDialog> {
  Json? user;
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = asMap(
        unwrap(await api.get('getuser_details', query: {'id': widget.userId})),
      );
      final result = asMap(data['user'] ?? data);
      if (data['student_profile'] != null) {
        result['student_profile'] = data['student_profile'];
      }
      if (result['id'] == null) {
        throw const FormatException('User details are unavailable.');
      }
      if (mounted) {
        setState(() {
          user = result;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e, 'Could not load user details.');
          loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = asMap(user?['student_profile']);
    String academic(String key) {
      final value = asMap(profile[key]);
      final name = pick(value, ['college_name', 'name'], 'Not added');
      final code = str(value['code']);
      return code.isEmpty ? name : '$name ($code)';
    }

    return AlertDialog(
      title: const Text('User details'),
      content: SizedBox(
        width: 480,
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : error != null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error!),
                  TextButton(onPressed: _load, child: const Text('Try again')),
                ],
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    KV('Name', personName(user)),
                    KV('User ID', str(user?['id'])),
                    KV('Username', str(user?['username'], 'Not added')),
                    KV('Email', str(user?['email'], 'Not added')),
                    KV('Mobile', str(user?['mobile'], 'Not added')),
                    KV('Role', pretty(user?['role'])),
                    KV('Status', pretty(user?['status'])),
                    if (profile.isNotEmpty) ...[
                      KV('College', academic('college')),
                      KV('Branch', academic('branch')),
                      KV('Semester', academic('semester')),
                      KV('Scheme', academic('scheme')),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        if (user != null)
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              push(widget.parentContext, UserManagePage(userId: widget.userId));
            },
            child: const Text('Open full profile'),
          ),
      ],
    );
  }
}
