import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hourx_app/app/theme/app_theme.dart';

class MapAddressPick {
  const MapAddressPick({
    required this.formatted,
    required this.community,
    required this.street,
    required this.building,
    required this.latitude,
    required this.longitude,
    this.addressResolved = true,
  });

  final String formatted;
  final String community;
  final String street;
  final String building;
  final double latitude;
  final double longitude;
  final bool addressResolved;
}

class GoogleAddressMap extends StatefulWidget {
  const GoogleAddressMap({
    super.key,
    required this.languageCode,
    required this.onSelect,
    this.latitude,
    this.longitude,
  });

  final String languageCode;
  final ValueChanged<MapAddressPick> onSelect;
  final double? latitude;
  final double? longitude;

  @override
  State<GoogleAddressMap> createState() => _GoogleAddressMapState();
}

class _GoogleAddressMapState extends State<GoogleAddressMap> {
  static const _nativeMap = MethodChannel('hourx/maps_configuration');
  static const _dubai = LatLng(25.2048, 55.2708);
  static const _closeZoom = 17.0;
  static const _timeout = Duration(seconds: 12);

  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  GoogleMapController? _map;
  late LatLng _center;
  LatLng? _selected;
  LatLng? _pendingPin;
  late double _zoom;
  bool? _mapAvailable;
  bool _lookingUp = false;
  String? _status;
  int _lookup = 0;
  Timer? _searchDebounce;
  int _searchRequest = 0;
  String? _sessionToken;
  String? _suggestionStatus;
  List<_PlaceSuggestion> _suggestions = const [];

  bool get _chinese => widget.languageCode.startsWith('zh');
  bool get _arabic => widget.languageCode.startsWith('ar');
  String _text(String en, String zh, String ar) => _chinese
      ? zh
      : _arabic
      ? ar
      : en;
  Locale get _locale =>
      _chinese ? const Locale('zh', 'CN') : Locale(_arabic ? 'ar' : 'en', 'AE');
  Geocoding get _geocoder => Geocoding(locale: _locale);

  @override
  void initState() {
    super.initState();
    final lat = widget.latitude;
    final lng = widget.longitude;
    final hasSavedPin = lat != null && lng != null && _valid(lat, lng);
    _center = hasSavedPin ? LatLng(lat, lng) : _dubai;
    if (hasSavedPin) _selected = _center;
    _zoom = hasSavedPin ? _closeZoom : 12;
    _searchFocus.addListener(_onSearchFocusChanged);
    unawaited(_checkConfiguration());
    if (hasSavedPin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lookup == 0) unawaited(_resolvePin(_center));
      });
    }
  }

  Future<void> _checkConfiguration() async {
    var configured = false;
    try {
      configured = await _nativeMap.invokeMethod<bool>('isConfigured') == true;
    } on MissingPluginException {
      // The form and its search remain available on unsupported platforms.
    } on PlatformException {
      // Leave the manual form available when native configuration fails.
    }
    if (mounted) setState(() => _mapAvailable = configured);
  }

  @override
  void dispose() {
    _lookup++;
    _searchDebounce?.cancel();
    _searchFocus.removeListener(_onSearchFocusChanged);
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  bool _current(int request) => mounted && request == _lookup;

  int _beginLookup() {
    _pendingPin = null;
    setState(() {
      _lookingUp = true;
      _status = _text(
        'Finding this address',
        '正在识别位置',
        'جارٍ تحديد هذا العنوان',
      );
    });
    return ++_lookup;
  }

  void _finishLookup(int request, String message) {
    if (!_current(request)) return;
    _pendingPin = null;
    setState(() {
      _lookingUp = false;
      _status = message;
    });
  }

  Future<void> _resolvePin(LatLng pin, {bool moveCamera = false}) async {
    final request = _beginLookup();
    if (moveCamera) _moveToPin(pin);
    await _readPin(request, pin);
  }

  Future<void> _readPin(
    int request,
    LatLng pin, {
    bool moveCamera = false,
    bool restrictToServiceCountry = false,
  }) async {
    if (!_current(request)) return;
    _pendingPin = pin;
    Placemark? address;
    try {
      final addresses = await _geocoder
          .placemarkFromCoordinates(pin.latitude, pin.longitude)
          .timeout(_timeout);
      address = addresses.firstOrNull;
    } catch (_) {
      // An unavailable address lookup should still preserve this exact pin.
    }
    if (!_current(request)) return;
    final country = address?.isoCountryCode?.trim().toUpperCase() ?? '';
    if (restrictToServiceCountry && country.isNotEmpty && country != 'AE') {
      _finishLookup(request, _searchFailure);
      return;
    }

    _applySelection(
      request,
      _addressPick(pin, address),
      moveCamera: moveCamera,
    );
  }

  void _applySelection(
    int request,
    MapAddressPick pick, {
    required bool moveCamera,
  }) {
    final pin = LatLng(pick.latitude, pick.longitude);
    _selected = pin;
    if (moveCamera) _moveToPin(pin);
    _finishLookup(
      request,
      pick.addressResolved
          ? '${_text('Service address selected', '已选择服务地址', 'تم تحديد عنوان الخدمة')} · ${pick.formatted}'
          : _text(
              'Pin selected. Enter the address details below.',
              '已标记位置，请在下方填写地址详情。',
              'تم تحديد الموقع. أدخل تفاصيل العنوان أدناه.',
            ),
    );
    widget.onSelect(pick);
  }

  String get _searchFailure => _text(
    'Could not find this address in the UAE. Try a different search.',
    '未找到该阿联酋地址，请换一个关键词。',
    'تعذّر العثور على العنوان في الإمارات. جرّب عبارة بحث أخرى.',
  );

  void _onSearchFocusChanged() {
    if (!_searchFocus.hasFocus &&
        (_sessionToken != null || _searchDebounce?.isActive == true)) {
      _clearSuggestions();
    }
  }

  void _clearSuggestions() {
    _searchDebounce?.cancel();
    _searchRequest++;
    _sessionToken = null;
    setState(() {
      _suggestionStatus = null;
      _suggestions = const [];
    });
  }

  void _searchChanged(String value) {
    _searchDebounce?.cancel();
    _searchRequest++;
    _lookup++;
    _pendingPin = null;
    setState(() {
      _lookingUp = false;
      _status = null;
    });
    final query = value.trim();
    if (query.isEmpty) {
      _clearSuggestions();
      return;
    }
    setState(() {
      _suggestions = const [];
      _suggestionStatus = null;
    });
    if (query.length < 2) return;
    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(_findAddress(query)),
    );
  }

  Future<void> _findAddress(String value, {bool submitted = false}) async {
    final query = value.trim();
    if (query.isEmpty || query.length > 240) return;
    if (submitted) _searchFocus.requestFocus();
    _searchDebounce?.cancel();
    final request = ++_searchRequest;
    final sessionToken = _sessionToken ??= Random.secure()
        .nextInt(1 << 32)
        .toString();
    setState(() {
      _suggestionStatus = _text('Searching…', '正在搜索…', 'جارٍ البحث…');
    });
    try {
      final places = await _nativeMap
          .invokeListMethod<Map<Object?, Object?>>('searchPlaces', {
            'query': query,
            'latitude': _center.latitude,
            'longitude': _center.longitude,
            'sessionToken': sessionToken,
          })
          .timeout(_timeout);
      if (!mounted || request != _searchRequest) return;
      final suggestions = [
        for (final place in places ?? const [])
          if (place['id'] case final String id when id.isNotEmpty)
            _PlaceSuggestion(
              id,
              _fieldText(place['title']),
              _fieldText(place['subtitle']),
            ),
      ];
      setState(() {
        _suggestions = suggestions;
        _suggestionStatus = suggestions.isEmpty ? _searchFailure : null;
      });
    } catch (_) {
      if (!mounted || request != _searchRequest) return;
      if (submitted) {
        _clearSuggestions();
        _searchFocus.unfocus();
        await _findAddressWithDevice(query);
      } else {
        setState(() {
          _suggestionStatus = _text(
            'Tap Search to try another lookup, or enter the address manually.',
            '点按搜索可尝试系统查找，也可手动填写地址。',
            'اضغط على البحث للمحاولة مجددًا، أو أدخل العنوان يدويًا.',
          );
        });
      }
    }
  }

  Future<void> _selectPlace(_PlaceSuggestion suggestion) async {
    final sessionToken = _sessionToken;
    _clearSuggestions();
    _searchFocus.unfocus();
    final request = _beginLookup();
    try {
      final place = await _nativeMap
          .invokeMapMethod<String, Object?>('getPlace', {
            'id': suggestion.id,
            'sessionToken': sessionToken,
          })
          .timeout(_timeout);
      if (!_current(request)) return;
      final pick = place == null ? null : _placePick(place, suggestion.title);
      if (pick == null) throw const FormatException();
      _search.text = suggestion.title;
      _applySelection(request, pick, moveCamera: true);
    } catch (_) {
      _finishLookup(
        request,
        _text(
          'Could not load this address. Try again or choose a pin on the map.',
          '无法加载该地址，请重试或在地图上选点。',
          'تعذّر تحميل هذا العنوان. حاول مجددًا أو حدّد موقعًا على الخريطة.',
        ),
      );
    }
  }

  Future<void> _findAddressWithDevice(String query) async {
    final request = _beginLookup();
    try {
      final country = _text(
        'United Arab Emirates',
        '阿拉伯联合酋长国',
        'الإمارات العربية المتحدة',
      );
      final result = await _geocoder
          .locationFromAddress('$query, $country')
          .timeout(_timeout);
      if (!_current(request)) return;
      final location = result.firstOrNull;
      if (location == null || !_valid(location.latitude, location.longitude)) {
        _finishLookup(request, _searchFailure);
        return;
      }
      await _readPin(
        request,
        LatLng(location.latitude, location.longitude),
        moveCamera: true,
        restrictToServiceCountry: true,
      );
    } catch (_) {
      _finishLookup(request, _searchFailure);
    }
  }

  Future<void> _useLocation() async {
    FocusScope.of(context).unfocus();
    final request = _beginLookup();
    final unavailable = _text(
      'Could not get your location. Search or enter the address manually.',
      '无法获取当前位置，请搜索或手动填写地址。',
      'تعذّر تحديد موقعك. ابحث عن العنوان أو أدخله يدويًا.',
    );
    try {
      if (!await Geolocator.isLocationServiceEnabled() || !_current(request)) {
        _finishLookup(request, unavailable);
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (!_current(request)) return;
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!_current(request)) return;
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        _finishLookup(request, unavailable);
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: _timeout,
        ),
      );
      if (!_current(request)) return;
      if (!_valid(position.latitude, position.longitude)) {
        _finishLookup(request, unavailable);
        return;
      }
      await _readPin(
        request,
        LatLng(position.latitude, position.longitude),
        moveCamera: true,
      );
    } catch (_) {
      _finishLookup(request, unavailable);
    }
  }

  Future<void> _animateCamera() async {
    try {
      await _map?.animateCamera(CameraUpdate.newLatLngZoom(_center, _zoom));
    } on PlatformException {
      // The route can close while a native camera animation is running.
    } on StateError {
      // A disposed map controller may no longer accept updates.
    }
  }

  void _moveToPin(LatLng pin) {
    _center = pin;
    _zoom = _closeZoom;
    unawaited(_animateCamera());
  }

  void _cameraSettled() {
    // Programmatic moves and zoom-only gestures should not re-resolve a pin.
    final selected = _pendingPin ?? _selected ?? _dubai;
    if ((_center.latitude - selected.latitude).abs() > 0.000002 ||
        (_center.longitude - selected.longitude).abs() > 0.000002) {
      unawaited(_resolvePin(_center));
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: _arabic ? TextDirection.rtl : TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xFFE2E8F0),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_mapAvailable == true) ...[
            GoogleMap(
              initialCameraPosition: CameraPosition(
                target: _center,
                zoom: _zoom,
              ),
              onMapCreated: (controller) => _map = controller,
              onCameraMove: (camera) {
                _center = camera.target;
                _zoom = camera.zoom;
              },
              onCameraIdle: _cameraSettled,
              onTap: (pin) {
                _searchFocus.unfocus();
                unawaited(_resolvePin(pin, moveCamera: true));
              },
              zoomControlsEnabled: false,
              myLocationButtonEnabled: false,
              mapToolbarEnabled: false,
              rotateGesturesEnabled: false,
              tiltGesturesEnabled: false,
            ),
            const Align(
              alignment: Alignment.center,
              child: FractionalTranslation(
                translation: Offset(0, -0.5),
                child: IgnorePointer(
                  child: Icon(
                    Icons.location_pin,
                    color: Color(0xFF1769C2),
                    size: 40,
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              top: 116,
              end: 12,
              child: Column(
                children: [
                  _mapAction(Icons.add, _text('Zoom in', '放大', 'تكبير'), () {
                    _zoom = (_zoom + 1).clamp(2, 22).toDouble();
                    unawaited(_animateCamera());
                  }),
                  const SizedBox(height: 4),
                  _mapAction(
                    Icons.remove,
                    _text('Zoom out', '缩小', 'تصغير'),
                    () {
                      _zoom = (_zoom - 1).clamp(2, 22).toDouble();
                      unawaited(_animateCamera());
                    },
                  ),
                ],
              ),
            ),
          ],
          PositionedDirectional(
            start: 16,
            end: 16,
            top: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  elevation: 2,
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('map-address-search'),
                          controller: _search,
                          focusNode: _searchFocus,
                          maxLength: 240,
                          textInputAction: TextInputAction.search,
                          onChanged: _searchChanged,
                          onEditingComplete: () {},
                          onSubmitted: (value) =>
                              _findAddress(value, submitted: true),
                          decoration: InputDecoration(
                            hintText: _text(
                              'Search area, street or building',
                              '搜索社区、街道或建筑',
                              'ابحث عن منطقة أو شارع أو مبنى',
                            ),
                            counterText: '',
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: const EdgeInsetsDirectional.only(
                              start: 14,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: _text('Search', '搜索', 'بحث'),
                        onPressed: () => unawaited(
                          _findAddress(_search.text, submitted: true),
                        ),
                        icon: const Icon(Icons.search),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (_suggestionStatus != null || _suggestions.isNotEmpty)
                  _buildSuggestions()
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _mapAvailable == true
                                      ? _text(
                                          'Tap or drag the map to place the pin.',
                                          '点按或拖动地图放置图钉。',
                                          'اضغط على الخريطة أو اسحبها لتحديد الموقع.',
                                        )
                                      : _text(
                                          'Search for an address or enter it below.',
                                          '搜索地址，或在下方手动填写。',
                                          'ابحث عن العنوان أو أدخله أدناه.',
                                        ),
                                  style: AppText.body.copyWith(
                                    fontSize: 12,
                                    color: AppColors.mist,
                                  ),
                                ),
                                if (_status != null) ...[
                                  const SizedBox(height: 4),
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      _status!,
                                      style: AppText.label.copyWith(
                                        fontSize: 12,
                                      ),
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                if (_lookingUp) ...[
                                  const SizedBox(height: 5),
                                  const LinearProgressIndicator(minHeight: 2),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _mapAction(
                        Icons.my_location,
                        _text(
                          'Use current location',
                          '使用当前位置',
                          'استخدم موقعي الحالي',
                        ),
                        () => unawaited(_useLocation()),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildSuggestions() => Material(
    color: Colors.white,
    elevation: 2,
    borderRadius: BorderRadius.circular(12),
    clipBehavior: Clip.antiAlias,
    child: _suggestions.isEmpty
        ? Padding(
            padding: const EdgeInsets.all(12),
            child: Semantics(liveRegion: true, child: Text(_suggestionStatus!)),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 190),
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  itemCount: _suggestions.length,
                  itemBuilder: (context, index) {
                    final suggestion = _suggestions[index];
                    return ListTile(
                      leading: const Icon(Icons.location_on_outlined),
                      title: Text(
                        suggestion.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: suggestion.subtitle.isEmpty
                          ? null
                          : Text(
                              suggestion.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                      onTap: () => unawaited(_selectPlace(suggestion)),
                    );
                  },
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Text(
                  'Google Maps',
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 12, color: Color(0xFF595959)),
                ),
              ),
            ],
          ),
  );

  Widget _mapAction(IconData icon, String tooltip, VoidCallback onPressed) =>
      Material(
        color: Colors.white,
        elevation: 2,
        borderRadius: BorderRadius.circular(12),
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Icon(icon, color: AppColors.ink),
        ),
      );
}

class _PlaceSuggestion {
  const _PlaceSuggestion(this.id, this.title, this.subtitle);

  final String id;
  final String title;
  final String subtitle;
}

String _fieldText(Object? value) => value is String ? value.trim() : '';

MapAddressPick? _placePick(Map<String, Object?> place, String title) {
  final latitude = (place['latitude'] as num?)?.toDouble();
  final longitude = (place['longitude'] as num?)?.toDouble();
  if (latitude == null || longitude == null || !_valid(latitude, longitude)) {
    return null;
  }
  final components = place['addressComponents'] as List? ?? const [];
  String component(List<String> types) {
    for (final component in components.whereType<Map>()) {
      final matched =
          (component['types'] as List?)?.any(types.contains) ?? false;
      final text = _fieldText(component['text']);
      if (matched && text.isNotEmpty) return text;
    }
    return '';
  }

  final formattedAddress = _fieldText(place['formattedAddress']);
  final street = [
    component(['street_number']),
    component(['route']),
  ].where((part) => part.isNotEmpty).join(' ');
  return MapAddressPick(
    formatted: formattedAddress.isEmpty ? title : formattedAddress,
    community: component([
      'neighborhood',
      'sublocality_level_1',
      'sublocality',
      'locality',
      'administrative_area_level_2',
    ]),
    street: street.isEmpty ? title : street,
    building: component(['premise', 'subpremise']),
    latitude: latitude,
    longitude: longitude,
  );
}

bool _valid(double latitude, double longitude) =>
    latitude.isFinite &&
    longitude.isFinite &&
    latitude.abs() <= 90 &&
    longitude.abs() <= 180;

MapAddressPick _addressPick(LatLng pin, Placemark? address) {
  String text(String? value) => value?.trim() ?? '';
  final street = [
    text(address?.subThoroughfare),
    text(address?.thoroughfare),
  ].where((part) => part.isNotEmpty).join(' ');
  final route = street.isEmpty ? text(address?.street) : street;
  final community =
      [
        text(address?.subLocality),
        text(address?.locality),
        text(address?.subAdministrativeArea),
        text(address?.administrativeArea),
      ].where((part) => part.isNotEmpty).firstOrNull ??
      '';
  final name = text(address?.name);
  final building =
      name == route ||
          name == community ||
          name == text(address?.subThoroughfare)
      ? ''
      : name;
  final formatted = [
    building,
    route,
    community,
  ].where((part) => part.isNotEmpty).toSet().join(', ');
  return MapAddressPick(
    formatted: formatted.isEmpty
        ? '${pin.latitude.toStringAsFixed(5)}, ${pin.longitude.toStringAsFixed(5)}'
        : formatted,
    community: community,
    street: route,
    building: building,
    latitude: pin.latitude,
    longitude: pin.longitude,
    addressResolved: formatted.isNotEmpty,
  );
}
