import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/location_service.dart';
import '../theme/app_theme.dart';

class _PlaceSearchResult {
  final String title;
  final String subtitle;
  final LatLng position;

  const _PlaceSearchResult({
    required this.title,
    required this.subtitle,
    required this.position,
  });
}

class ShopMapPickerScreen extends StatefulWidget {
  final LatLng? initialPosition;
  const ShopMapPickerScreen({super.key, this.initialPosition});

  @override
  State<ShopMapPickerScreen> createState() => _ShopMapPickerScreenState();
}

class _ShopMapPickerScreenState extends State<ShopMapPickerScreen> {
  final _controller = MapController();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: const {
        'User-Agent': 'kkp_rep_mobile_app/1.0 (com.kkp_mobile_app.kkp_rep_mobile_app)',
        'Accept': 'application/json',
      },
    ),
  );

  late LatLng _selected;
  bool _locating = false;
  bool _searching = false;
  String? _searchError;
  String? _selectedPlaceLabel;
  List<_PlaceSearchResult> _results = const [];
  Timer? _debounce;
  CancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialPosition ?? const LatLng(7.2906, 80.6337);
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.length < 2) {
      _cancelToken?.cancel();
      setState(() {
        _results = const [];
        _searchError = null;
        _searching = false;
      });
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 450), () {
      _searchPlaces(trimmed);
    });
  }

  Future<List<_PlaceSearchResult>> _queryNominatim(
    String query,
    CancelToken token, {
    bool restrictToSriLanka = true,
  }) async {
    final response = await _dio.get(
      'https://nominatim.openstreetmap.org/search',
      cancelToken: token,
      queryParameters: {
        'q': query,
        'format': 'jsonv2',
        'addressdetails': 1,
        'limit': 6,
        if (restrictToSriLanka) 'countrycodes': 'lk',
      },
    );

    if (response.data is! List) return const [];

    final parsed = <_PlaceSearchResult>[];
    for (final item in response.data as List) {
      if (item is! Map) continue;
      final lat = double.tryParse(item['lat']?.toString() ?? '');
      final lon = double.tryParse(item['lon']?.toString() ?? '');
      if (lat == null || lon == null) continue;

      final displayName = item['display_name']?.toString().trim() ?? '';
      final rawName = item['name']?.toString().trim() ?? '';
      final parts = displayName.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      final title = rawName.isNotEmpty
          ? rawName
          : (parts.isNotEmpty ? parts.first : '$lat, $lon');
      final subtitle = displayName.isNotEmpty ? displayName : '$lat, $lon';

      parsed.add(
        _PlaceSearchResult(
          title: title,
          subtitle: subtitle,
          position: LatLng(lat, lon),
        ),
      );
    }
    return parsed;
  }

  Future<void> _searchPlaces(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;

    // Support direct "lat, lng" coordinate input
    final coordMatch = RegExp(
      r'^\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*$',
    ).firstMatch(trimmed);
    if (coordMatch != null) {
      final lat = double.tryParse(coordMatch.group(1)!);
      final lng = double.tryParse(coordMatch.group(2)!);
      if (lat != null && lng != null && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180) {
        final pos = LatLng(lat, lng);
        _selectResult(
          _PlaceSearchResult(
            title: '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
            subtitle: 'Pinned coordinates',
            position: pos,
          ),
        );
        return;
      }
    }

    _cancelToken?.cancel();
    final token = CancelToken();
    _cancelToken = token;

    setState(() {
      _searching = true;
      _searchError = null;
    });

    try {
      var results = await _queryNominatim(trimmed, token, restrictToSriLanka: true);
      if (results.isEmpty && !token.isCancelled) {
        results = await _queryNominatim(trimmed, token, restrictToSriLanka: false);
      }

      if (!mounted || token.isCancelled) return;
      setState(() {
        _results = results;
        _searching = false;
        _searchError = results.isEmpty ? 'No places found for "$trimmed".' : null;
      });
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return;
      if (!mounted) return;
      setState(() {
        _searching = false;
        _results = const [];
        _searchError = 'Unable to search places right now. Check your internet connection.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _results = const [];
        _searchError = 'Unable to search places right now.';
      });
    }
  }

  void _selectResult(_PlaceSearchResult place) {
    _searchFocusNode.unfocus();
    setState(() {
      _selected = place.position;
      _selectedPlaceLabel = place.title;
      _searchController.text = place.title;
      _results = const [];
      _searchError = null;
    });
    _controller.move(_selected, 16);
  }

  Future<void> _locate() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final result = await LocationService().fetchAccuratePosition(
        requestPermission: true,
        targetAccuracyMeters: 20.0,
        maxWait: const Duration(seconds: 12),
        onProgress: (pos) {
          if (!mounted) return;
          final liveLatLng = LatLng(pos.latitude, pos.longitude);
          final acc = pos.accuracy > 0 ? ' (±${pos.accuracy.round()}m)' : '';
          setState(() {
            _selected = liveLatLng;
            _selectedPlaceLabel = 'Refining GPS$acc...';
          });
          _controller.move(liveLatLng, 16.5);
        },
      );
      if (!mounted) return;
      final finalLatLng = LatLng(
        result.position.latitude,
        result.position.longitude,
      );
      final accStr = result.accuracyMeters > 0
          ? ' (±${result.accuracyMeters.round()}m)'
          : '';
      setState(() {
        _selected = finalLatLng;
        _selectedPlaceLabel = result.fromCache
            ? 'Last Known GPS$accStr — tap map to fine-tune'
            : (result.isLowAccuracy
                  ? 'GPS Signal Weak$accStr — tap map to fine-tune'
                  : 'Current GPS Location$accStr');
      });
      _controller.move(finalLatLng, 17);

      if (result.fromCache) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'GPS signal is weak indoors. Centered on last known location$accStr — tap the map to adjust the exact shop pin.',
            ),
            backgroundColor: AppColors.amberWarning,
          ),
        );
      } else if (result.permissionReduced) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Android returned approximate location$accStr. Tap the map to fine-tune the exact shop pin.',
            ),
            backgroundColor: AppColors.amberWarning,
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        final message = error.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: AppColors.roseDanger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _cancelToken?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkCard : Colors.white;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final subTextColor = isDark ? AppColors.darkTextSub : AppColors.lightTextSub;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pin shop location'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, _selected),
            child: const Text('Confirm'),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _controller,
                  options: MapOptions(
                    initialCenter: _selected,
                    initialZoom: 15,
                    onTap: (_, position) {
                      _searchFocusNode.unfocus();
                      setState(() {
                        _selected = position;
                        _selectedPlaceLabel = null;
                        _results = const [];
                        _searchError = null;
                      });
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.kkp_mobile_app.kkp_rep_mobile_app',
                    ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: _selected,
                          width: 48,
                          height: 48,
                          alignment: Alignment.topCenter,
                          child: const Icon(
                            Icons.location_pin,
                            color: Colors.deepOrange,
                            size: 48,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                // Floating Place Search Bar & Results Overlay
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(14),
                        color: cardColor,
                        child: TextField(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          textInputAction: TextInputAction.search,
                          onChanged: _onSearchChanged,
                          onSubmitted: _searchPlaces,
                          decoration: InputDecoration(
                            hintText: 'Search place, town, or address...',
                            hintStyle: TextStyle(fontSize: 13, color: subTextColor),
                            prefixIcon: const Icon(
                              Icons.search,
                              color: AppColors.primaryOrange,
                            ),
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_searching)
                                  const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.primaryOrange,
                                      ),
                                    ),
                                  )
                                else if (_searchController.text.isNotEmpty)
                                  IconButton(
                                    icon: const Icon(Icons.close, size: 18),
                                    tooltip: 'Clear search',
                                    onPressed: () {
                                      _debounce?.cancel();
                                      _cancelToken?.cancel();
                                      _searchController.clear();
                                      setState(() {
                                        _results = const [];
                                        _searchError = null;
                                        _searching = false;
                                      });
                                    },
                                  ),
                              ],
                            ),
                            filled: false,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: borderColor),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: borderColor),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(
                                color: AppColors.primaryOrange,
                                width: 1.5,
                              ),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                      if (_results.isNotEmpty || _searchError != null) ...[
                        const SizedBox(height: 6),
                        Material(
                          elevation: 6,
                          borderRadius: BorderRadius.circular(12),
                          color: cardColor,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 240),
                            child: _searchError != null
                                ? Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.location_off_outlined,
                                          size: 18,
                                          color: subTextColor,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _searchError!,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: subTextColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : ListView.separated(
                                    shrinkWrap: true,
                                    padding: const EdgeInsets.symmetric(vertical: 4),
                                    itemCount: _results.length,
                                    separatorBuilder: (_, _) => Divider(
                                      height: 1,
                                      color: borderColor,
                                    ),
                                    itemBuilder: (ctx, index) {
                                      final place = _results[index];
                                      return ListTile(
                                        dense: true,
                                        leading: const Icon(
                                          Icons.location_on_outlined,
                                          color: AppColors.primaryOrange,
                                          size: 20,
                                        ),
                                        title: Text(
                                          place.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        subtitle: Text(
                                          place.subtitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: subTextColor,
                                          ),
                                        ),
                                        onTap: () => _selectResult(place),
                                      );
                                    },
                                  ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () =>
                launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
            child: const Text('© OpenStreetMap contributors'),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_selectedPlaceLabel != null)
                          Text(
                            _selectedPlaceLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        Text(
                          '${_selected.latitude.toStringAsFixed(6)}, ${_selected.longitude.toStringAsFixed(6)}\nSearch above or tap the map to select a location.',
                          style: TextStyle(fontSize: 12, color: subTextColor),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _locating ? null : _locate,
                    tooltip: 'Use my location',
                    icon: _locating
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _selected),
                    child: const Text('Save pin'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
