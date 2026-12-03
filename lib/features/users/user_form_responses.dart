import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../widgets/ui.dart';
import '../../widgets/dialogs.dart';
import '../forms/forms_pages.dart';

String responseValue(dynamic value) {
  if (value == null || value == '') return '—';
  if (value is bool) return value ? 'Yes' : 'No';
  if (value is List) {
    return value.isEmpty ? '—' : value.map(responseValue).join(', ');
  }
  if (value is Map) {
    final item = asMap(value);
    final name = pick(item, ['name', 'label', 'id'], '—');
    final code = str(item['code']);
    return code.isEmpty ? name : '$name ($code)';
  }
  return str(value, '—');
}

class UserFormResponses extends StatefulWidget {
  const UserFormResponses({super.key, required this.userId});
  final dynamic userId;

  @override
  State<UserFormResponses> createState() => _UserFormResponsesState();
}

class _UserFormResponsesState extends State<UserFormResponses> {
  List<Json> responses = [];
  PageMeta meta = const PageMeta();
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load([int page = 1]) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await api.get(
        'admin/users/${widget.userId}/form-responses',
        query: {'page': page},
      );
      if (!mounted) return;
      setState(() {
        responses = rowsOf(result);
        meta = PageMeta.of(result);
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = errorText(e, 'Could not load submitted forms.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const SkeletonList(count: 2);
    if (error != null) {
      return ErrorState(message: error!, onRetry: () => _load(meta.page));
    }
    if (responses.isEmpty) {
      return const EmptyState(
        icon: Icons.description_outlined,
        title: 'No forms submitted yet',
        message: 'Responses submitted by this user will appear here.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader('Submitted forms (${meta.total ?? responses.length})'),
        for (final response in responses)
          Panel(child: _ResponseDetails(response: response)),
        if (meta.lastPage > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: meta.hasPrev ? () => _load(meta.page - 1) : null,
                child: const Text('Previous'),
              ),
              Text('Page ${meta.page} of ${meta.lastPage}'),
              TextButton(
                onPressed: meta.hasNext ? () => _load(meta.page + 1) : null,
                child: const Text('Next'),
              ),
            ],
          ),
      ],
    );
  }
}

class _ResponseDetails extends StatelessWidget {
  const _ResponseDetails({required this.response});
  final Json response;

  @override
  Widget build(BuildContext context) {
    final form = asMap(response['form']);
    final answers = asMap(response['answers']);
    final labels = <String, String>{
      for (final field in rowsOf(form['fields']))
        str(field['key']): str(field['label']),
    };
    return ExpansionTile(
      title: Text(str(form['title'], 'Form unavailable')),
      subtitle: Text(
        'Submitted ${fmtDate(response['created_at'], time: true)} · Response #${response['id']}',
      ),
      childrenPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        if (answers.isEmpty) const Text('No answers recorded.'),
        for (final entry in answers.entries)
          KV(
            str(labels[entry.key], entry.key.replaceAll('_', ' ')),
            responseValue(entry.value),
          ),
        if (form['id'] != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => push(context, FormDetailPage(id: form['id'])),
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Open form responses'),
            ),
          ),
      ],
    );
  }
}
