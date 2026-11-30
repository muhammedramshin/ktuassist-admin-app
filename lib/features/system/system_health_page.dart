import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';

class SystemHealthPage extends StatefulWidget {
  const SystemHealthPage({super.key});

  @override
  State<SystemHealthPage> createState() => _SystemHealthPageState();
}

class _SystemHealthPageState extends State<SystemHealthPage> {
  Json report = {};
  bool loading = true;
  String? error;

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
      final res = asMap(unwrap(await api.get('admin/system-health')));
      if (!mounted) return;
      setState(() {
        report = res;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = errorText(e, 'Could not load system health.');
        loading = false;
      });
    }
  }

  Tone _tone(String status) => switch (status) {
    'ok' => Tone.success,
    'degraded' => Tone.warning,
    'critical' => Tone.danger,
    _ => Tone.neutral,
  };

  String _label(String status) => switch (status) {
    'ok' => 'Healthy',
    'degraded' => 'Needs attention',
    'critical' => 'Action needed',
    _ => pretty(status),
  };

  String _title(String key) => switch (key) {
    'database' => 'Database',
    'cache' => 'Cache',
    'redis' => 'Redis',
    'queue' => 'Queues',
    'storage' => 'Disk storage',
    'runtime' => 'Runtime',
    'platform' => 'Platform signals',
    _ => pretty(key),
  };

  List<({String label, String value})> _details(Json check) {
    const skip = {
      'status',
      'ok',
      'message',
      'error',
      'queues',
      'load_average',
    };
    final rows = <({String label, String value})>[];
    for (final entry in check.entries) {
      if (skip.contains(entry.key) || entry.value == null) continue;
      if (entry.value is Map || entry.value is List) continue;
      rows.add((label: pretty(entry.key), value: '${entry.value}'));
    }
    final queues = check['queues'];
    if (queues is List && queues.isNotEmpty) {
      rows.add((
        label: 'Queue backlog',
        value: queues
            .whereType<Map>()
            .map((q) => '${q['name']}: ${q['pending']}')
            .join(' · '),
      ));
    }
    final load = asMap(check['load_average']);
    if (load.isNotEmpty) {
      rows.add((
        label: 'Load average',
        value:
            '1m ${load['1m'] ?? '—'} · 5m ${load['5m'] ?? '—'} · 15m ${load['15m'] ?? '—'}',
      ));
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final app = asMap(report['app']);
    final checks = asMap(report['checks']);
    final status = str(report['status'], 'unknown');

    return AppPage(
      title: 'System health',
      subtitle: 'Database, Redis, queues, disk and runtime signals',
      loading: loading && report.isEmpty,
      error: error,
      onRetry: _load,
      onRefresh: _load,
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      children: [
        if (report['checked_at'] != null)
          Text('Checked ${fmtDate(report['checked_at'], time: true)}'),
        if (report.isNotEmpty)
          Panel(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Overall', style: context.text.labelMedium),
                      const SizedBox(height: 4),
                      Text(
                        _label(status),
                        style: context.text.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          str(app['name'], 'KTU Assist'),
                          str(app['env']),
                          if (str(app['laravel_version']).isNotEmpty)
                            'Laravel ${app['laravel_version']}',
                          if (str(app['php_version']).isNotEmpty)
                            'PHP ${app['php_version']}',
                        ].where((s) => s.isNotEmpty).join(' · '),
                      ),
                    ],
                  ),
                ),
                Pill(_label(status), tone: _tone(status)),
              ],
            ),
          ),
        for (final entry in checks.entries)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RecordTile(
                  leading: IconBadge(
                    switch (entry.key) {
                      'database' => Icons.storage_rounded,
                      'cache' => Icons.bolt_rounded,
                      'redis' => Icons.memory_rounded,
                      'queue' => Icons.view_agenda_outlined,
                      'storage' => Icons.sd_storage_outlined,
                      'runtime' => Icons.speed_rounded,
                      'platform' => Icons.monitor_heart_outlined,
                      _ => Icons.health_and_safety_outlined,
                    },
                  ),
                  title: _title(entry.key),
                  subtitle: str(asMap(entry.value)['message']),
                  pills: [
                    Pill(
                      _label(str(asMap(entry.value)['status'])),
                      tone: _tone(str(asMap(entry.value)['status'])),
                    ),
                  ],
                ),
                if (str(asMap(entry.value)['error']).isNotEmpty)
                  Banner2(
                    str(asMap(entry.value)['error']),
                    tone: Tone.danger,
                  ),
                for (final row in _details(asMap(entry.value)))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: KV(row.label, row.value),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
