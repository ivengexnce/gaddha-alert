import 'package:flutter/material.dart';
import '../models/queued_report.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';

class ReportsScreen extends StatelessWidget {
  final List<QueuedReport> reports;
  final bool isSyncing;
  final VoidCallback onSyncNow;
  final void Function(String reportId) onDeleteLocal;

  const ReportsScreen({
    super.key,
    required this.reports,
    required this.isSyncing,
    required this.onSyncNow,
    required this.onDeleteLocal,
  });

  @override
  Widget build(BuildContext context) {
    final pending =
        reports.where((r) => r.syncState != SyncState.synced).toList();
    final synced =
        reports.where((r) => r.syncState == SyncState.synced).toList();

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Text(
                  'Reports (${reports.length})',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const Spacer(),
                ElevatedButton.icon(
                  onPressed: isSyncing || pending.isEmpty ? null : onSyncNow,
                  icon: isSyncing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync),
                  label: const Text('Sync Queue'),
                ),
              ],
            ),
          ),
          Expanded(
            child: reports.isEmpty
                ? const EmptyOrErrorView(
                    icon: Icons.inbox_outlined,
                    title: 'No reports yet',
                    message: 'Start a ride, run simulation, or tap Flag Pothole on the Ride tab.',
                  )
                : ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      if (pending.isNotEmpty) ...[
                        const Text('Offline / Pending Sync Queue',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        ...pending.map((r) => _ReportTile(
                              report: r,
                              onDelete: () => onDeleteLocal(r.reportId),
                            )),
                        const SizedBox(height: 16),
                      ],
                      if (synced.isNotEmpty) ...[
                        const Text('Submitted to Server',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        ...synced.map((r) => _ReportTile(report: r)),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _ReportTile extends StatelessWidget {
  final QueuedReport report;
  final VoidCallback? onDelete;

  const _ReportTile({required this.report, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final failed = report.syncState == SyncState.failed;
    final synced = report.syncState == SyncState.synced;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(
          synced
              ? Icons.cloud_done
              : failed
                  ? Icons.error_outline
                  : Icons.cloud_queue,
          color: synced
              ? (dark ? AppColors.successDark : AppColors.successLight)
              : failed
                  ? (dark ? AppColors.dangerDark : AppColors.dangerLight)
                  : (dark ? AppColors.warningDark : AppColors.warningLight),
        ),
        title: Text(
          '${report.source.name.toUpperCase()} • '
          '${report.lat.toStringAsFixed(5)}, ${report.lon.toStringAsFixed(5)}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            'ID: ${report.reportId.substring(0, 8)}',
            'Status: ${report.serverStatus ?? report.syncState.name}',
            if (report.isSample) 'SIMULATION',
            if (report.lastError != null) 'Error: ${report.lastError}',
          ].join(' · '),
        ),
        trailing: onDelete != null
            ? IconButton(
                tooltip: 'Delete local queued item',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline),
              )
            : null,
      ),
    );
  }
}
