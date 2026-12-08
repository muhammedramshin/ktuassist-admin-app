import 'package:flutter/material.dart';
import '../../core/api.dart';
import '../../core/json.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/ui.dart';

class ScrapersPage extends StatefulWidget {
  const ScrapersPage({super.key});
  @override
  State<ScrapersPage> createState() => _ScrapersPageState();
}

class _ScrapersPageState extends State<ScrapersPage> {
  Json report = {};
  bool loading = true;
  String? error;
  final Set<String> triggering = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = asMap(unwrap(await api.get('admin/scrapers')));
      if (!mounted) return;
      setState(() {
        report = r;
        error = null;
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          loading = false;
        });
      }
    }
  }

  Future<void> _trigger(Json scraper) async {
    final key = str(scraper['key']);
    if (key.isEmpty || triggering.contains(key) || truthy(dig(scraper, 'sync.running'))) {
      return;
    }
    setState(() => triggering.add(key));
    try {
      final res = asMap(unwrap(await api.post('admin/scrapers/$key/trigger')));
      if (!mounted) return;
      toast(context, str(res['message'], '${str(scraper['name'])} sync finished.'));
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() => error = errorText(e));
        toast(context, errorText(e));
        await _load();
      }
    } finally {
      if (mounted) setState(() => triggering.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Scrapers',
    subtitle: 'Worker health, sync activity and delivery status',
    loading: loading,
    error: error,
    onRetry: _load,
    onRefresh: _load,
    actions: [
      IconButton(
        tooltip: 'Refresh',
        onPressed: _load,
        icon: const Icon(Icons.refresh_rounded),
      ),
    ],
    children: [
      if (report['checked_at'] != null)
        Text('Checked ${fmtDate(report['checked_at'], time: true)}'),
      for (final s in rowsOf(report['scrapers']))
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RecordTile(
                leading: const IconBadge(Icons.sync_rounded),
                title: str(s['name']),
                subtitle: str(dig(s, 'worker.message')),
                pills: [
                  Pill(
                    truthy(dig(s, 'worker.running'))
                        ? 'Worker online'
                        : 'Worker offline',
                    tone: truthy(dig(s, 'worker.running'))
                        ? Tone.success
                        : Tone.danger,
                  ),
                  Pill(
                    truthy(dig(s, 'sync.running'))
                        ? 'Sync running'
                        : pretty(dig(s, 'sync.last_run.status')),
                    tone: truthy(dig(s, 'sync.last_run.ok'))
                        ? Tone.success
                        : Tone.warning,
                  ),
                ],
              ),
              Text('Schedule: ${str(s['schedule'], 'Not scheduled')}'),
              Text('Next run: ${fmtDate(s['next_run_at'], time: true)}'),
              Text(
                'Last finished: ${fmtDate(dig(s, 'sync.last_run.finished_at'), time: true)}',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in asMap(s['records']).entries)
                    if (e.value is num) Pill('${pretty(e.key)}: ${e.value}'),
                  for (final e in asMap(dig(s, 'sync.last_run')).entries)
                    if (e.value is num) Pill('${pretty(e.key)}: ${e.value}'),
                ],
              ),
              if (dig(s, 'records.latest') != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Latest: ${pick(dig(s, 'records.latest'), ['title', 'caption'])}',
                  ),
                ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: loading ||
                          triggering.contains(str(s['key'])) ||
                          truthy(dig(s, 'sync.running'))
                      ? null
                      : () => _trigger(s),
                  icon: triggering.contains(str(s['key']))
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow_rounded),
                  label: Text(
                    triggering.contains(str(s['key']))
                        ? 'Running…'
                        : truthy(dig(s, 'sync.running'))
                            ? 'Sync in progress'
                            : 'Trigger now',
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
