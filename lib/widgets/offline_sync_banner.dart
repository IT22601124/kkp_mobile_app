import 'package:flutter/material.dart';

import '../services/offline_sync_service.dart';
import '../theme/app_theme.dart';
import 'app_snack_bar.dart';

/// Compact, non-intrusive banner shown only when offline, syncing, or holding
/// queued field records waiting for synchronization.
class OfflineSyncBanner extends StatelessWidget {
  const OfflineSyncBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = OfflineSyncService();
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        if (sync.isOnline && !sync.hasPendingOrFailed && !sync.isSyncing) {
          return const SizedBox.shrink();
        }

        final isDark = Theme.of(context).brightness == Brightness.dark;
        final Color accent;
        final IconData icon;
        final String label;

        if (sync.isSyncing) {
          accent = AppColors.cyanAccent;
          icon = Icons.sync_rounded;
          label = 'Syncing ${sync.pendingCount} offline record(s)...';
        } else if (!sync.isOnline) {
          accent = AppColors.amberWarning;
          icon = Icons.cloud_off_rounded;
          label = sync.hasPendingOrFailed
              ? 'No Signal • ${sync.totalQueuedCount} queued to sync'
              : 'No Signal • Working from cached data';
        } else if (sync.failedCount > 0) {
          accent = AppColors.roseDanger;
          icon = Icons.error_outline_rounded;
          label = '${sync.failedCount} offline record(s) need review';
        } else {
          accent = AppColors.primaryOrange;
          icon = Icons.cloud_upload_rounded;
          label = '${sync.pendingCount} offline record(s) ready to sync';
        }

        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => showSyncQueueSheet(context),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: isDark ? 0.18 : 0.12),
                border: Border(
                  bottom: BorderSide(
                    color: accent.withValues(alpha: 0.4),
                    width: 1,
                  ),
                ),
              ),
              child: Row(
                children: [
                  if (sync.isSyncing)
                    SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    )
                  else
                    Icon(icon, size: 17, color: accent),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? AppColors.darkTextMain
                            : AppColors.lightTextMain,
                      ),
                    ),
                  ),
                  if (!sync.isSyncing) ...[
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        final res = await sync.syncPending(
                          includeFailed: sync.failedCount > 0,
                        );
                        if (!context.mounted) return;
                        _showSyncFeedback(context, res);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          sync.hasPendingOrFailed ? 'Sync' : 'Retry',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: isDark
                          ? AppColors.darkTextSub
                          : AppColors.lightTextSub,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static void _showSyncFeedback(BuildContext context, SyncRunResult res) {
    if (res.authRequired) {
      AppSnackBar.showError(
        context,
        title: 'Session Expired',
        message: 'Please sign in again to finish syncing queued records.',
      );
    } else if (res.offline) {
      AppSnackBar.showWarning(
        context,
        title: 'Still Offline',
        message:
            'No connection to server yet. Queued records are safely saved on this device.',
      );
    } else if (res.syncedCount > 0 && res.failedCount == 0) {
      AppSnackBar.showSuccess(
        context,
        title: 'Sync Complete',
        message: 'Synced ${res.syncedCount} offline record(s) to server.',
      );
    } else if (res.failedCount > 0) {
      AppSnackBar.showError(
        context,
        title: 'Sync Needs Review',
        message:
            'Synced ${res.syncedCount}, failed ${res.failedCount}. Tap the sync bar to inspect.',
      );
    } else if (res.remainingCount == 0) {
      AppSnackBar.showSuccess(
        context,
        title: 'Back Online',
        message: 'Connection restored and all records are up to date.',
      );
    }
  }
}

/// Displays the Offline Sync Queue bottom sheet for inspecting, retrying, or
/// discarding queued offline actions.
Future<void> showSyncQueueSheet(BuildContext context) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => const _SyncQueueSheetContent(),
  );
}

class _SyncQueueSheetContent extends StatelessWidget {
  const _SyncQueueSheetContent();

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$d/$mo $h:$m';
  }

  IconData _iconForType(SyncItemType type) {
    switch (type) {
      case SyncItemType.createSale:
        return Icons.receipt_long_rounded;
      case SyncItemType.settleCredit:
        return Icons.payments_rounded;
      case SyncItemType.createShop:
        return Icons.store_rounded;
    }
  }

  String _labelForType(SyncItemType type) {
    switch (type) {
      case SyncItemType.createSale:
        return 'Invoice / Sale';
      case SyncItemType.settleCredit:
        return 'Credit Collection';
      case SyncItemType.createShop:
        return 'New Shop';
    }
  }

  Future<void> _confirmDiscard(
    BuildContext context,
    SyncQueueItem item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Discard Queued Record?',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Remove "${item.title}" (${item.subtitle}) from the offline queue? This action cannot be undone.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.roseDanger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('DISCARD'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await OfflineSyncService().removeItem(item.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sync = OfflineSyncService();

    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final items = sync.queue;
        final online = sync.isOnline;

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.82,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkBorder
                            : AppColors.lightBorder,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Offline Sync Queue',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: (online
                                  ? AppColors.emeraldSuccess
                                  : AppColors.amberWarning)
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              online
                                  ? Icons.cloud_done_rounded
                                  : Icons.cloud_off_rounded,
                              size: 13,
                              color: online
                                  ? AppColors.emeraldSuccess
                                  : AppColors.amberWarning,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              online ? 'Online' : 'Offline',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: online
                                    ? AppColors.emeraldSuccess
                                    : AppColors.amberWarning,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  Text(
                    sync.lastSyncedAt != null
                        ? 'Last synced: ${_formatTime(sync.lastSyncedAt!)} • Protected against duplicates'
                        : 'Queued sales & collections use unique keys so retries never duplicate.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark
                          ? AppColors.darkTextSub
                          : AppColors.lightTextSub,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (items.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        vertical: 28,
                        horizontal: 16,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkInput
                            : AppColors.lightInput,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isDark
                              ? AppColors.darkBorder
                              : AppColors.lightBorder,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            online
                                ? Icons.check_circle_outline_rounded
                                : Icons.wifi_off_rounded,
                            size: 42,
                            color: online
                                ? AppColors.emeraldSuccess
                                : AppColors.amberWarning,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            online
                                ? 'All Records Synced'
                                : 'No Pending Offline Records',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            online
                                ? 'Everything captured in the field is safely synced with the server.'
                                : 'You can still view cached shops/stocks and record sales offline.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? AppColors.darkTextSub
                                  : AppColors.lightTextSub,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final statusColor = switch (item.status) {
                            SyncItemStatus.pending => AppColors.amberWarning,
                            SyncItemStatus.syncing => AppColors.cyanAccent,
                            SyncItemStatus.failed => AppColors.roseDanger,
                          };
                          final statusText = switch (item.status) {
                            SyncItemStatus.pending => 'PENDING',
                            SyncItemStatus.syncing => 'SYNCING',
                            SyncItemStatus.failed => 'NEEDS REVIEW',
                          };

                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkInput
                                  : AppColors.lightInput,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: item.status == SyncItemStatus.failed
                                    ? AppColors.roseDanger.withValues(alpha: 0.5)
                                    : (isDark
                                          ? AppColors.darkBorder
                                          : AppColors.lightBorder),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: statusColor.withValues(
                                          alpha: 0.14,
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        _iconForType(item.type),
                                        size: 18,
                                        color: statusColor,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.title,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${_labelForType(item.type)} • ${item.subtitle}',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: isDark
                                                  ? AppColors.darkTextSub
                                                  : AppColors.lightTextSub,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: statusColor.withValues(
                                          alpha: 0.15,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        statusText,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                          color: statusColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (item.lastError != null &&
                                    item.lastError!.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: AppColors.roseDanger.withValues(
                                        alpha: 0.1,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      item.lastError!,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.roseDanger,
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Saved ${_formatTime(item.createdAt)}',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: isDark
                                            ? AppColors.darkTextSub
                                            : AppColors.lightTextSub,
                                      ),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (!sync.isSyncing &&
                                            item.status !=
                                                SyncItemStatus.syncing)
                                          TextButton.icon(
                                            onPressed: () async {
                                              final res = await sync.retryItem(
                                                item.id,
                                              );
                                              if (context.mounted) {
                                                OfflineSyncBanner
                                                    ._showSyncFeedback(
                                                  context,
                                                  res,
                                                );
                                              }
                                            },
                                            icon: const Icon(
                                              Icons.refresh_rounded,
                                              size: 15,
                                            ),
                                            label: const Text(
                                              'Retry',
                                              style: TextStyle(fontSize: 11.5),
                                            ),
                                            style: TextButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                              ),
                                            ),
                                          ),
                                        if (!sync.isSyncing &&
                                            item.status !=
                                                SyncItemStatus.syncing)
                                          TextButton.icon(
                                            onPressed: () =>
                                                _confirmDiscard(context, item),
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 15,
                                              color: AppColors.roseDanger,
                                            ),
                                            label: const Text(
                                              'Discard',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: AppColors.roseDanger,
                                              ),
                                            ),
                                            style: TextButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      onPressed: sync.isSyncing
                          ? null
                          : () async {
                              final res = await sync.syncPending(
                                includeFailed: sync.failedCount > 0,
                              );
                              if (context.mounted) {
                                OfflineSyncBanner._showSyncFeedback(
                                  context,
                                  res,
                                );
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryOrange,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: sync.isSyncing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.sync_rounded, size: 18),
                      label: Text(
                        sync.isSyncing
                            ? 'Syncing...'
                            : (items.isEmpty
                                  ? 'Check Connection'
                                  : (sync.failedCount > 0
                                        ? 'Retry All & Sync Now'
                                        : 'Sync Now (${items.length})')),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
