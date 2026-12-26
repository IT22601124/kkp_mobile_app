import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

class LocationFetchException implements Exception {
  final String message;
  final bool openSettingsSuggested;

  const LocationFetchException(
    this.message, {
    this.openSettingsSuggested = false,
  });

  @override
  String toString() => message;
}

class LocationFetchResult {
  final Position position;
  final bool permissionReduced;
  final bool fromCache;

  const LocationFetchResult({
    required this.position,
    this.permissionReduced = false,
    this.fromCache = false,
  });

  double get accuracyMeters => position.accuracy;
  bool get isLowAccuracy => position.accuracy > 50;
  bool get isApproximate => permissionReduced;
}

class LocationService {
  static final LocationService _instance = LocationService._internal();
  factory LocationService() => _instance;
  LocationService._internal();

  double? _userLatitude;
  double? _userLongitude;

  double? get userLatitude => _userLatitude;
  double? get userLongitude => _userLongitude;

  static const double defaultReachedThresholdMeters = 200.0;

  /// Updates the user's current GPS location coordinates.
  void updateUserLocation(double latitude, double longitude) {
    _userLatitude = latitude;
    _userLongitude = longitude;
    debugPrint('LocationService updated user GPS: $latitude, $longitude');
  }

  /// Acquires an accurate GPS position without unnecessary timeouts:
  /// 1. Checks location services & permissions (and detects Android 12+ Approximate mode).
  /// 2. Immediately surfaces a recent cached fix (`getLastKnownPosition`) via [onProgress]
  ///    so the UI centers right away while waiting for a fresh lock.
  /// 3. Streams high-accuracy updates up to [maxWait], keeping the reading with the
  ///    lowest error radius (`accuracy`) and finishing early once within [targetAccuracyMeters].
  /// 4. Falls back to Android's native LocationManager (helps on Xiaomi/MIUI when Fused
  ///    Location stalls) and finally to last-known position instead of failing with a timeout.
  Future<LocationFetchResult> fetchAccuratePosition({
    bool requestPermission = true,
    double targetAccuracyMeters = 20.0,
    Duration maxWait = const Duration(seconds: 12),
    void Function(Position position)? onProgress,
  }) async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationFetchException(
        'Please turn on GPS / Location services and try again.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && requestPermission) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const LocationFetchException(
        'Location permission is required to find your position.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationFetchException(
        'Location permission is permanently denied. Enable Precise Location in App Settings.',
        openSettingsSuggested: true,
      );
    }

    bool reducedAccuracy = false;
    try {
      final accuracyStatus = await Geolocator.getLocationAccuracy();
      reducedAccuracy = accuracyStatus == LocationAccuracyStatus.reduced;
    } catch (_) {
      // Not supported on all platforms/emulators; ignore safely.
    }

    final requestStartedAt = DateTime.now();

    Position? lastKnown;
    try {
      lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null) {
        final age = requestStartedAt.difference(lastKnown.timestamp);
        debugPrint(
          'LocationService lastKnown: ${lastKnown.latitude}, ${lastKnown.longitude} '
          '(acc=${lastKnown.accuracy.toStringAsFixed(1)}m, age=${age.inSeconds}s, mocked=${lastKnown.isMocked})',
        );
      }
    } catch (_) {}

    // Stream live GPS fixes on a single EventChannel. Discard stale cached
    // readings that Android Fused Location emits right when a stream starts.
    Position? bestFresh;
    int freshReadingsCount = 0;
    StreamSubscription<Position>? sub;
    final completer = Completer<Position?>();
    Timer? timer;

    void finish([Position? value]) {
      if (!completer.isCompleted) {
        completer.complete(value ?? bestFresh);
      }
    }

    try {
      timer = Timer(maxWait, () => finish(bestFresh));

      final LocationSettings streamSettings =
          defaultTargetPlatform == TargetPlatform.android
          ? AndroidSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              distanceFilter: 0,
              intervalDuration: const Duration(milliseconds: 500),
            )
          : const LocationSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              distanceFilter: 0,
            );

      sub = Geolocator.getPositionStream(
        locationSettings: streamSettings,
      ).listen(
        (pos) {
          final age = DateTime.now().difference(pos.timestamp);
          debugPrint(
            'LocationService [fused]: ${pos.latitude}, ${pos.longitude} '
            '(acc=${pos.accuracy.toStringAsFixed(1)}m, age=${age.inSeconds}s, mocked=${pos.isMocked})',
          );

          // Ignore stale cached readings emitted immediately when stream starts.
          if (age > const Duration(seconds: 15)) {
            return;
          }

          freshReadingsCount++;
          final bool isBetter =
              bestFresh == null ||
              (pos.accuracy > 0 &&
                  (bestFresh!.accuracy <= 0 ||
                      pos.accuracy <= bestFresh!.accuracy)) ||
              (pos.accuracy <= targetAccuracyMeters &&
                  pos.timestamp.isAfter(bestFresh!.timestamp));

          if (isBetter) {
            bestFresh = pos;
            onProgress?.call(pos);
          }

          final elapsed = DateTime.now().difference(requestStartedAt);
          final hasGoodLock =
              pos.accuracy > 0 && pos.accuracy <= targetAccuracyMeters;
          if (hasGoodLock &&
              (freshReadingsCount >= 2 ||
                  elapsed >= const Duration(seconds: 3))) {
            finish(bestFresh);
          }
        },
        onError: (e) {
          debugPrint('LocationService [fused] error: $e');
          finish(bestFresh);
        },
      );

      bestFresh = await completer.future;
    } finally {
      timer?.cancel();
      await sub?.cancel();
    }

    // Fallback 1: If Fused Location returned nothing or a coarse (> 40m)
    // cell/Wi-Fi reading, query Android's native LocationManager (GPS hardware)
    // and keep whichever fix has tighter accuracy.
    if (bestFresh == null || bestFresh!.accuracy > 40) {
      try {
        final nativePos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.best,
          forceAndroidLocationManager: true,
          timeLimit: const Duration(seconds: 6),
        );
        final nativeAge = DateTime.now().difference(nativePos.timestamp);
        debugPrint(
          'LocationService [gps_native]: ${nativePos.latitude}, ${nativePos.longitude} '
          '(acc=${nativePos.accuracy.toStringAsFixed(1)}m, age=${nativeAge.inSeconds}s)',
        );
        if (nativeAge <= const Duration(seconds: 30) &&
            (bestFresh == null ||
                (nativePos.accuracy > 0 &&
                    nativePos.accuracy < bestFresh!.accuracy))) {
          bestFresh = nativePos;
          onProgress?.call(nativePos);
        }
      } catch (_) {}
    }

    // Fallback 2: Medium/network accuracy quick fix (useful indoors).
    if (bestFresh == null) {
      try {
        final mediumPos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 5),
        );
        debugPrint(
          'LocationService [fallback_medium]: ${mediumPos.latitude}, ${mediumPos.longitude} '
          '(acc=${mediumPos.accuracy.toStringAsFixed(1)}m)',
        );
        bestFresh = mediumPos;
      } catch (_) {}
    }

    final resolved = bestFresh;
    if (resolved != null) {
      updateUserLocation(resolved.latitude, resolved.longitude);
      // If we got an accurate fix (<= 50m), precise location is clearly working
      // even if MIUI's getLocationAccuracy() quirk reported reduced.
      final effectiveReduced = reducedAccuracy && resolved.accuracy > 100;
      return LocationFetchResult(
        position: resolved,
        permissionReduced: effectiveReduced,
        fromCache: false,
      );
    }

    // Fallback 3: Use last known position instead of showing a timeout crash.
    if (lastKnown != null) {
      updateUserLocation(lastKnown.latitude, lastKnown.longitude);
      return LocationFetchResult(
        position: lastKnown,
        permissionReduced: reducedAccuracy && lastKnown.accuracy > 100,
        fromCache: true,
      );
    }

    throw const LocationFetchException(
      'Unable to lock GPS right now. Move outdoors or enable Google Location Accuracy, or tap the map manually.',
    );
  }

  /// Calculates distance in meters between two lat/lng points using Haversine formula.
  static double calculateDistanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    if (lat1 == 0.0 || lon1 == 0.0 || lat2 == 0.0 || lon2 == 0.0) {
      return 999999.0; // Unknown or unconfigured location
    }

    const p = 0.017453292519943295; // Math.PI / 180
    const c = cos;
    final a = 0.5 -
        c((lat2 - lat1) * p) / 2 +
        c(lat1 * p) * c(lat2 * p) * (1 - c((lon2 - lon1) * p)) / 2;
    return 12742000 * asin(sqrt(a)); // 2 * R * 1000 meters
  }

  /// Checks if the shop location is reached based on current position or given coordinates.
  bool isShopReached(
    double shopLat,
    double shopLng, {
    double? currentLat,
    double? currentLng,
    double thresholdMeters = defaultReachedThresholdMeters,
  }) {
    final lat = currentLat ?? _userLatitude;
    final lng = currentLng ?? _userLongitude;

    if (lat == null || lng == null || shopLat == 0.0 || shopLng == 0.0) {
      return false;
    }
    final distance = calculateDistanceMeters(lat, lng, shopLat, shopLng);
    return distance <= thresholdMeters;
  }

  /// Returns calculated distance in meters from user position to shop.
  double getDistanceToShopMeters(
    double shopLat,
    double shopLng, {
    double? currentLat,
    double? currentLng,
  }) {
    final lat = currentLat ?? _userLatitude;
    final lng = currentLng ?? _userLongitude;

    if (lat == null || lng == null) return 999999.0;
    return calculateDistanceMeters(lat, lng, shopLat, shopLng);
  }

  /// Formats distance in meters into user-friendly display string.
  static String formatDistance(double distanceMeters) {
    if (distanceMeters >= 999000.0) {
      return 'Location N/A';
    }
    if (distanceMeters < 1000) {
      return '${distanceMeters.toStringAsFixed(0)} m away';
    }
    return '${(distanceMeters / 1000).toStringAsFixed(1)} km away';
  }
}
