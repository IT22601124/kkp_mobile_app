import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../dio/dio_client.dart';
import '../resources/api_routes.dart';

enum SyncItemType { createSale, settleCredit, createShop }

enum SyncItemStatus { pending, syncing, failed }

class SyncQueueItem {
  final String id; // RFC 4122 UUID v4 (also used as backend request_key)
  final SyncItemType type;
  final String title;
  final String subtitle;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final SyncItemStatus status;
  final int retryCount;
  final String? lastError;

  const SyncQueueItem({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    required this.payload,
    required this.createdAt,
    this.status = SyncItemStatus.pending,
    this.retryCount = 0,
    this.lastError,
  });

  SyncQueueItem copyWith({
    SyncItemStatus? status,
    int? retryCount,
    String? lastError,
    bool clearError = false,
    Map<String, dynamic>? payload,
  }) {
    return SyncQueueItem(
      id: id,
      type: type,
      title: title,
      subtitle: subtitle,
      payload: payload ?? this.payload,
      createdAt: createdAt,
      status: status ?? this.status,
      retryCount: retryCount ?? this.retryCount,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'title': title,
    'subtitle': subtitle,
    'payload': payload,
    'created_at': createdAt.toIso8601String(),
    'status': status.name,
    'retry_count': retryCount,
    'last_error': lastError,
  };

  factory SyncQueueItem.fromJson(Map<String, dynamic> json) {
    final typeName = json['type']?.toString() ?? SyncItemType.createSale.name;
    final statusName = json['status']?.toString() ?? SyncItemStatus.pending.name;
    return SyncQueueItem(
      id: json['id']?.toString() ?? OfflineSyncService.generateUuidV4(),
      type: SyncItemType.values.firstWhere(
        (t) => t.name == typeName,
        orElse: () => SyncItemType.createSale,
      ),
      title: json['title']?.toString() ?? 'Pending Action',
      subtitle: json['subtitle']?.toString() ?? '',
      payload: json['payload'] is Map
          ? Map<String, dynamic>.from(json['payload'] as Map)
          : <String, dynamic>{},
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
      status: SyncItemStatus.values.firstWhere(
        (s) => s.name == statusName,
        orElse: () => SyncItemStatus.pending,
      ),
      retryCount: (json['retry_count'] is num)
          ? (json['retry_count'] as num).toInt()
          : 0,
      lastError: json['last_error']?.toString(),
    );
  }
}

class SyncRunResult {
  final int syncedCount;
  final int failedCount;
  final int remainingCount;
  final bool offline;
  final bool authRequired;

  const SyncRunResult({
    this.syncedCount = 0,
    this.failedCount = 0,
    this.remainingCount = 0,
    this.offline = false,
    this.authRequired = false,
  });
}

/// Manages local read-through offline caching and a persistent, idempotent
/// FIFO outbox queue for field actions captured when cellular signal drops.
class OfflineSyncService extends ChangeNotifier {
  static final OfflineSyncService _instance = OfflineSyncService._internal();
  factory OfflineSyncService() => _instance;
  OfflineSyncService._internal();

  final DioClient _dioClient = DioClient();

  int? _activeUserId;
  bool _isOnline = true;
  bool _isSyncing = false;
  DateTime? _lastSyncedAt;
  List<SyncQueueItem> _queue = [];
  Timer? _monitorTimer;

  /// Optional callback fired after one or more queued items sync successfully.
  Future<void> Function()? onSyncedRefresh;

  bool get isOnline => _isOnline;
  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  List<SyncQueueItem> get queue => List.unmodifiable(_queue);
  int get totalQueuedCount => _queue.length;
  int get pendingCount =>
      _queue.where((i) => i.status == SyncItemStatus.pending || i.status == SyncItemStatus.syncing).length;
  int get failedCount =>
      _queue.where((i) => i.status == SyncItemStatus.failed).length;
  bool get hasPendingOrFailed => _queue.isNotEmpty;

  /// Generates an RFC 4122 v4 UUID suitable for backend `request_key` validation.
  static String generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// Strict network-loss detector: returns true ONLY when the server could not
  /// be reached (never for 4xx/5xx server responses).
  static bool isNetworkError(Object error) {
    if (error is SocketException || error is TimeoutException) {
      return true;
    }
    if (error is DioException) {
      if (error.response != null) {
        return false;
      }
      return error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.error is SocketException ||
          error.error is HandshakeException;
    }
    return false;
  }

  void markOnline() {
    if (!_isOnline) {
      _isOnline = true;
      notifyListeners();
      if (pendingCount > 0 && !_isSyncing) {
        unawaited(syncPending());
      }
    }
  }

  void markOffline() {
    if (_isOnline) {
      _isOnline = false;
      notifyListeners();
    }
  }

  String _cacheStorageKey(String key) =>
      'offline_cache_u${_activeUserId ?? 0}_$key';

  String get _outboxStorageKey => 'offline_outbox_u${_activeUserId ?? 0}';

  /// Binds cache & outbox isolation to the currently authenticated rep.
  Future<void> setActiveUser(int? userId) async {
    if (_activeUserId == userId && _queue.isNotEmpty) return;
    _activeUserId = userId;
    await _loadQueueFromDisk();
    notifyListeners();
    if (userId != null && pendingCount > 0 && !_isSyncing) {
      unawaited(syncPending());
    }
  }

  Future<void> _loadQueueFromDisk() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_outboxStorageKey);
      if (raw == null || raw.isEmpty) {
        _queue = [];
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _queue = decoded
            .whereType<Map>()
            .map((m) => SyncQueueItem.fromJson(Map<String, dynamic>.from(m)))
            .map((item) => item.status == SyncItemStatus.syncing
                ? item.copyWith(status: SyncItemStatus.pending)
                : item)
            .toList();
      } else {
        _queue = [];
      }
    } catch (e) {
      debugPrint('OfflineSyncService: failed to load queue: $e');
      _queue = [];
    }
  }

  Future<void> _saveQueueToDisk() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _outboxStorageKey,
        jsonEncode(_queue.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('OfflineSyncService: failed to save queue: $e');
    }
  }

  /// Stores JSON-serializable data (List or Map) in the per-user offline cache.
  Future<void> saveCache(String key, dynamic value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheStorageKey(key), jsonEncode(value));
    } catch (e) {
      debugPrint('OfflineSyncService: cache write failed ($key): $e');
    }
  }

  /// Reads cached JSON data for the active user, or returns null if absent.
  Future<dynamic> readCache(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheStorageKey(key));
      if (raw == null || raw.isEmpty) return null;
      return jsonDecode(raw);
    } catch (e) {
      debugPrint('OfflineSyncService: cache read failed ($key): $e');
      return null;
    }
  }

  /// Copies a temporary picked bank slip photo into persistent app storage so
  /// OS cache eviction cannot delete it before signal returns.
  Future<String?> persistSlipFileForOffline(String? sourcePath) async {
    if (sourcePath == null || sourcePath.isEmpty) return null;
    try {
      final source = File(sourcePath);
      if (!await source.exists()) return null;
      final docsDir = await getApplicationDocumentsDirectory();
      final slipsDir = Directory('${docsDir.path}/offline_slips');
      if (!await slipsDir.exists()) {
        await slipsDir.create(recursive: true);
      }
      final normalized = sourcePath.replaceAll('\\', '/');
      final originalName = normalized.split('/').last;
      final dotIdx = originalName.lastIndexOf('.');
      final ext = (dotIdx != -1 && dotIdx < originalName.length - 1)
          ? originalName.substring(dotIdx)
          : '.jpg';
      final destPath = '${slipsDir.path}/${generateUuidV4()}$ext';
      await source.copy(destPath);
      return destPath;
    } catch (e) {
      debugPrint('OfflineSyncService: failed to persist offline slip: $e');
      return sourcePath;
    }
  }

  Future<void> _cleanupPersistedSlip(String? path) async {
    if (path == null || !path.contains('offline_slips')) return;
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  /// Appends an action to the persistent FIFO outbox queue.
  Future<SyncQueueItem> enqueue({
    String? id,
    required SyncItemType type,
    required String title,
    required String subtitle,
    required Map<String, dynamic> payload,
  }) async {
    final item = SyncQueueItem(
      id: id ?? generateUuidV4(),
      type: type,
      title: title,
      subtitle: subtitle,
      payload: Map<String, dynamic>.from(payload),
      createdAt: DateTime.now(),
      status: SyncItemStatus.pending,
    );
    _queue.add(item);
    _isOnline = false;
    await _saveQueueToDisk();
    notifyListeners();
    return item;
  }

  /// Removes a single item (e.g. a permanently failed record) from the queue.
  Future<void> removeItem(String id) async {
    final idx = _queue.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final removed = _queue.removeAt(idx);
    await _cleanupItemFiles(removed);
    await _saveQueueToDisk();
    notifyListeners();
  }

  /// Resets a failed item back to pending and triggers sync.
  Future<SyncRunResult> retryItem(String id) async {
    final idx = _queue.indexWhere((e) => e.id == id);
    if (idx != -1) {
      _queue[idx] = _queue[idx].copyWith(
        status: SyncItemStatus.pending,
        clearError: true,
      );
      await _saveQueueToDisk();
      notifyListeners();
    }
    return syncPending();
  }

  /// Lightweight probe against backend health endpoint.
  Future<bool> checkConnectivity() async {
    try {
      final response = await _dioClient.get(
        ApiRoutes.CHECKHEALTH,
        options: Options(
          sendTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
        ),
      );
      final reachable = response.statusCode != null && response.statusCode! < 500;
      if (_isOnline != reachable) {
        _isOnline = reachable;
        notifyListeners();
      }
      return reachable;
    } catch (e) {
      if (isNetworkError(e)) {
        markOffline();
        return false;
      }
      // Server responded (e.g. non-2xx) — connectivity itself is up.
      if (!_isOnline) {
        _isOnline = true;
        notifyListeners();
      }
      return true;
    }
  }

  /// Starts a gentle background connectivity monitor that only pings when
  /// offline or when queued items are waiting to sync.
  void startMonitoring() {
    _monitorTimer?.cancel();
    _monitorTimer = Timer.periodic(const Duration(seconds: 20), (_) async {
      if (_isSyncing) return;
      if (!_isOnline || pendingCount > 0) {
        final online = await checkConnectivity();
        if (online && pendingCount > 0) {
          await syncPending();
        }
      }
    });
  }

  void stopMonitoring() {
    _monitorTimer?.cancel();
    _monitorTimer = null;
  }

  /// Sequentially syncs pending queued items in strict FIFO order.
  /// Safe to call repeatedly — concurrent calls are ignored via `_isSyncing`.
  Future<SyncRunResult> syncPending({bool includeFailed = false}) async {
    if (_isSyncing) {
      return SyncRunResult(remainingCount: _queue.length);
    }

    if (includeFailed) {
      for (int i = 0; i < _queue.length; i++) {
        if (_queue[i].status == SyncItemStatus.failed) {
          _queue[i] = _queue[i].copyWith(
            status: SyncItemStatus.pending,
            clearError: true,
          );
        }
      }
      await _saveQueueToDisk();
    }

    final hasWork = _queue.any((e) => e.status == SyncItemStatus.pending);
    if (!hasWork) {
      await checkConnectivity();
      return SyncRunResult(
        remainingCount: _queue.length,
        offline: !_isOnline,
      );
    }

    _isSyncing = true;
    notifyListeners();

    int synced = 0;
    int failed = 0;
    bool hitOffline = false;
    bool hitAuthError = false;

    try {
      final online = await checkConnectivity();
      if (!online) {
        hitOffline = true;
        return SyncRunResult(
          remainingCount: _queue.length,
          offline: true,
        );
      }

      // Iterate by snapshot of pending IDs in FIFO order
      final pendingIds = _queue
          .where((e) => e.status == SyncItemStatus.pending)
          .map((e) => e.id)
          .toList();

      for (final id in pendingIds) {
        final idx = _queue.indexWhere((e) => e.id == id);
        if (idx == -1) continue;

        _queue[idx] = _queue[idx].copyWith(status: SyncItemStatus.syncing);
        notifyListeners();

        try {
          await _executeQueueItem(_queue[idx]);
          final completed = _queue.removeAt(idx);
          await _cleanupItemFiles(completed);
          synced++;
          _lastSyncedAt = DateTime.now();
          await _saveQueueToDisk();
          notifyListeners();
        } on DioException catch (e) {
          if (isNetworkError(e)) {
            _queue[idx] = _queue[idx].copyWith(
              status: SyncItemStatus.pending,
              retryCount: _queue[idx].retryCount + 1,
            );
            _isOnline = false;
            hitOffline = true;
            await _saveQueueToDisk();
            notifyListeners();
            break;
          }

          final statusCode = e.response?.statusCode ?? 0;
          if (statusCode == 401) {
            _queue[idx] = _queue[idx].copyWith(status: SyncItemStatus.pending);
            hitAuthError = true;
            await _saveQueueToDisk();
            notifyListeners();
            break;
          }

          if (statusCode >= 500) {
            // Transient server error — keep pending for next retry cycle.
            _queue[idx] = _queue[idx].copyWith(
              status: SyncItemStatus.pending,
              retryCount: _queue[idx].retryCount + 1,
              lastError: 'Server temporarily unavailable (HTTP $statusCode).',
            );
            await _saveQueueToDisk();
            notifyListeners();
            break;
          }

          // Permanent 4xx rejection (validation/business rule): mark failed so
          // it does not loop forever or block other valid items.
          final msg = _extractServerError(e);
          _queue[idx] = _queue[idx].copyWith(
            status: SyncItemStatus.failed,
            retryCount: _queue[idx].retryCount + 1,
            lastError: msg,
          );
          failed++;
          await _saveQueueToDisk();
          notifyListeners();
        } catch (e) {
          if (isNetworkError(e)) {
            _queue[idx] = _queue[idx].copyWith(
              status: SyncItemStatus.pending,
              retryCount: _queue[idx].retryCount + 1,
            );
            _isOnline = false;
            hitOffline = true;
            await _saveQueueToDisk();
            notifyListeners();
            break;
          }
          _queue[idx] = _queue[idx].copyWith(
            status: SyncItemStatus.failed,
            retryCount: _queue[idx].retryCount + 1,
            lastError: e.toString().replaceAll('Exception: ', ''),
          );
          failed++;
          await _saveQueueToDisk();
          notifyListeners();
        }
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
    }

    if (synced > 0 && onSyncedRefresh != null) {
      try {
        await onSyncedRefresh!();
      } catch (e) {
        debugPrint('OfflineSyncService: post-sync refresh error: $e');
      }
    }

    return SyncRunResult(
      syncedCount: synced,
      failedCount: failed,
      remainingCount: _queue.length,
      offline: hitOffline,
      authRequired: hitAuthError,
    );
  }

  Future<String> _uploadSlipFile(String filePath) async {
    final normalized = filePath.replaceAll('\\', '/');
    final fileName = normalized.split('/').last;
    final formData = FormData.fromMap({
      'bank_slip': await MultipartFile.fromFile(
        filePath,
        filename: fileName.isNotEmpty ? fileName : 'bank_slip.jpg',
      ),
    });

    final response = await _dioClient.post(
      ApiRoutes.uploadBankSlipUrl,
      data: formData,
    );
    final body = response.data;
    if (body is Map) {
      final data = body['data'] is Map ? body['data'] as Map : body;
      final path = (data['slip_path'] ?? data['path'] ?? data['slip_image'])
          ?.toString();
      if (path != null && path.isNotEmpty) {
        return path;
      }
    }
    throw Exception('Failed to upload queued bank slip.');
  }

  Future<void> _executeQueueItem(SyncQueueItem item) async {
    switch (item.type) {
      case SyncItemType.createSale:
        final payload = Map<String, dynamic>.from(item.payload);
        payload['request_key'] = item.id;

        final localSlipPath = payload.remove('bank_slip_file_path')?.toString();
        final existingSlip = payload['bank_slip']?.toString();
        if ((existingSlip == null || existingSlip.isEmpty) &&
            localSlipPath != null &&
            localSlipPath.isNotEmpty &&
            await File(localSlipPath).exists()) {
          payload['bank_slip'] = await _uploadSlipFile(localSlipPath);
        }

        if (payload['payments'] is List) {
          final updatedPayments = <Map<String, dynamic>>[];
          for (final raw in (payload['payments'] as List)) {
            if (raw is! Map) continue;
            final entry = Map<String, dynamic>.from(raw);
            final splitLocalPath = entry.remove('slip_file_path')?.toString();
            final splitSlip = entry['slip_image']?.toString();
            if ((splitSlip == null || splitSlip.isEmpty) &&
                splitLocalPath != null &&
                splitLocalPath.isNotEmpty &&
                await File(splitLocalPath).exists()) {
              entry['slip_image'] = await _uploadSlipFile(splitLocalPath);
            }
            updatedPayments.add(entry);
          }
          payload['payments'] = updatedPayments;
        }

        await _dioClient.post(ApiRoutes.salesUrl, data: payload);
        break;

      case SyncItemType.settleCredit:
        final payload = Map<String, dynamic>.from(item.payload);
        final shopId = payload.remove('shop_id');
        payload['request_key'] = item.id;
        payload['payment_type'] =
            (payload['payment_type'] ?? 'CASH').toString().toUpperCase();

        final localSlipPath = payload.remove('bank_slip_file_path')?.toString();
        final existingSlip = payload['bank_slip']?.toString();
        if ((existingSlip == null || existingSlip.isEmpty) &&
            localSlipPath != null &&
            localSlipPath.isNotEmpty &&
            await File(localSlipPath).exists()) {
          payload['bank_slip'] = await _uploadSlipFile(localSlipPath);
        }

        await _dioClient.post(
          '${ApiRoutes.settleCreditUrl}/$shopId/settle-credit',
          data: payload,
        );
        break;

      case SyncItemType.createShop:
        final payload = Map<String, dynamic>.from(item.payload);
        await _dioClient.post(ApiRoutes.createShopUrl, data: payload);
        break;
    }
  }

  Future<void> _cleanupItemFiles(SyncQueueItem item) async {
    if (item.type != SyncItemType.createSale &&
        item.type != SyncItemType.settleCredit) {
      return;
    }
    await _cleanupPersistedSlip(item.payload['bank_slip_file_path']?.toString());
    if (item.payload['payments'] is List) {
      for (final raw in (item.payload['payments'] as List)) {
        if (raw is Map) {
          await _cleanupPersistedSlip(raw['slip_file_path']?.toString());
        }
      }
    }
  }

  String _extractServerError(DioException e) {
    final data = e.response?.data;
    if (data is Map) {
      if (data['errors'] is Map && (data['errors'] as Map).isNotEmpty) {
        final firstVal = (data['errors'] as Map).values.first;
        if (firstVal is List && firstVal.isNotEmpty) {
          return firstVal.first.toString();
        }
        return firstVal.toString();
      }
      if (data['message'] != null && data['message'].toString().isNotEmpty) {
        return data['message'].toString();
      }
    }
    return 'Server rejected request (HTTP ${e.response?.statusCode ?? 'error'}).';
  }
}
