import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/address/address_form_page.dart';
import 'package:hourx_app/features/address/address_map_page.dart';
import 'package:hourx_app/features/address/google_address_map.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
// Substitute the native geocoder boundary without calling a remote service.
// ignore: depend_on_referenced_packages
import 'package:geocoding_platform_interface/geocoding_platform_interface.dart'
    as geo;

void main() {
  tearDown(Get.reset);
  const mapsChannel = MethodChannel('hourx/maps_configuration');

  void mockMaps(Future<Object?> Function(MethodCall) handler) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(mapsChannel, handler);
    addTearDown(() => messenger.setMockMethodCallHandler(mapsChannel, null));
  }

  testWidgets('Arabic map uses Arabic search, prompts and RTL controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GoogleAddressMap(languageCode: 'ar', onSelect: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final search = find.byKey(const Key('map-address-search'));
    expect(
      tester.widget<TextField>(search).decoration!.hintText,
      'ابحث عن منطقة أو شارع أو مبنى',
    );
    expect(Directionality.of(tester.element(search)), TextDirection.rtl);
    expect(find.byTooltip('استخدم موقعي الحالي'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'unconfigured native map keeps search and address entry available',
    (tester) async {
      Get.testMode = true;
      Get.put(AuthController(MemoryStore()));
      Get.put(AddressBook(MemoryStore()));
      await tester.pumpWidget(const GetMaterialApp(home: AddressMapPage()));
      await tester.pumpAndSettle();

      expect(find.byType(AddressFormPage), findsOneWidget);
      expect(find.byType(GoogleAddressMap), findsOneWidget);
      expect(find.byKey(const Key('map-address-search')), findsOneWidget);
      expect(
        find.text('Search for an address or enter it below.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Use current location'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'address search keeps exact coordinates and rejects results outside the UAE',
    (tester) async {
      mockMaps((call) async {
        if (call.method == 'isConfigured') return false;
        throw PlatformException(code: 'PLACES_UNAVAILABLE');
      });
      final factory = _AddressGeocoderFactory();
      final previous = geo.GeocodingPlatformFactory.instance;
      geo.GeocodingPlatformFactory.instance = factory;
      addTearDown(() {
        if (previous != null) geo.GeocodingPlatformFactory.instance = previous;
      });
      final selections = <MapAddressPick>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GoogleAddressMap(
              languageCode: 'en',
              onSelect: selections.add,
            ),
          ),
        ),
      );
      final search = find.byKey(const Key('map-address-search'));
      await tester.enterText(search, 'Dubai Marina');
      await tester.pump();
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();

      expect(factory.query, 'Dubai Marina, United Arab Emirates');
      expect(factory.locale, const Locale('en', 'AE'));
      expect(selections.single.latitude, 25.08652);
      expect(selections.single.longitude, 55.14596);
      expect(selections.single.street, '17 Marina Walk');
      expect(selections.single.building, 'Marina Gate');

      factory.countryCode = 'US';
      await tester.enterText(search, 'Outside service area');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(selections, hasLength(1));
      expect(
        find.text(
          'Could not find this address in the UAE. Try a different search.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'address suggestions ignore older queries and select the exact place',
    (tester) async {
      final oldResults = Completer<List<Map<String, String>>>();
      final calls = <MethodCall>[];
      mockMaps((call) async {
        calls.add(call);
        switch (call.method) {
          case 'isConfigured':
            return false;
          case 'searchPlaces':
            if (call.arguments['query'] == 'Marina') return oldResults.future;
            return [
              {
                'id': 'gate',
                'title': 'Marina Gate',
                'subtitle': 'Dubai Marina, Dubai',
              },
            ];
          case 'getPlace':
            return {
              'latitude': 25.08652,
              'longitude': 55.14596,
              'formattedAddress': 'Marina Gate, Marina Walk, Dubai',
              'addressComponents': [
                {
                  'text': 'Marina Walk',
                  'types': ['route'],
                },
                {
                  'text': 'Dubai Marina',
                  'types': ['neighborhood'],
                },
                {
                  'text': 'Marina Gate',
                  'types': ['premise'],
                },
              ],
            };
        }
        throw MissingPluginException();
      });
      final selections = <MapAddressPick>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GoogleAddressMap(
              languageCode: 'en',
              onSelect: selections.add,
            ),
          ),
        ),
      );

      final search = find.byKey(const Key('map-address-search'));
      await tester.enterText(search, 'Marina');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.enterText(search, 'Marina Ga');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      oldResults.complete([
        {'id': 'old', 'title': 'Old result', 'subtitle': ''},
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Old result'), findsNothing);
      expect(selections, isEmpty);

      await tester.tap(find.text('Marina Gate'));
      await tester.pumpAndSettle();
      final searchCall = calls.lastWhere(
        (call) => call.method == 'searchPlaces',
      );
      expect(calls.last.method, 'getPlace');
      expect(calls.last.arguments['id'], 'gate');
      expect(
        calls.last.arguments['sessionToken'],
        searchCall.arguments['sessionToken'],
      );
      expect(selections.single.latitude, 25.08652);
      expect(selections.single.longitude, 55.14596);
      expect(selections.single.street, 'Marina Walk');
      expect(selections.single.community, 'Dubai Marina');
      expect(selections.single.building, 'Marina Gate');
    },
  );

  testWidgets(
    'current location asks for foreground permission and keeps the returned GPS point',
    (tester) async {
      final factory = _AddressGeocoderFactory();
      final previousGeocoder = geo.GeocodingPlatformFactory.instance;
      geo.GeocodingPlatformFactory.instance = factory;
      final platform = _MapLocation();
      final previousLocation = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = platform;
      addTearDown(() {
        if (previousGeocoder != null) {
          geo.GeocodingPlatformFactory.instance = previousGeocoder;
        }
        GeolocatorPlatform.instance = previousLocation;
      });
      final selections = <MapAddressPick>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GoogleAddressMap(
              languageCode: 'en',
              onSelect: selections.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(platform.permissionRequests, 0);
      await tester.tap(find.byTooltip('Use current location'));
      await tester.pumpAndSettle();

      expect(platform.permissionRequests, 1);
      expect(selections.single.latitude, 25.12012);
      expect(selections.single.longitude, 55.19019);
      expect(selections.single.community, 'Dubai Marina');
    },
  );

  testWidgets(
    'repinning updates the map values and confirms manual villa details',
    (tester) async {
      Get.testMode = true;
      tester.view.physicalSize = const Size(500, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = MemoryStore();
      Get.put(AuthController(store));
      final book = Get.put(AddressBook(store));
      await tester.pumpWidget(
        GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('en'),
          home: const Scaffold(body: Text('Address fixture')),
        ),
      );
      Get.to(() => const AddressFormPage());
      await tester.pumpAndSettle();

      void pick(int number, {bool resolved = true}) {
        tester
            .widget<GoogleAddressMap>(find.byType(GoogleAddressMap))
            .onSelect(
              MapAddressPick(
                formatted: 'Pin $number',
                community: resolved ? 'Community $number' : '',
                street: resolved ? 'Street $number' : '',
                building: resolved ? 'Building $number' : '',
                latitude: 25 + number / 100,
                longitude: 55.12,
                addressResolved: resolved,
              ),
            );
      }

      Finder field(String hint) => find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.hintText == hint,
      );

      Future<void> show(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
      }

      final building = field('e.g. Boulevard Plaza 1 or Villa 18');
      pick(1);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -750));
      await tester.pumpAndSettle();
      final chips = [
        for (final key in ['home', 'office', 'other'])
          tester.getRect(
            find
                .ancestor(
                  of: find.text('addr.$key'.tr),
                  matching: find.byType(InkWell),
                )
                .first,
          ),
      ];
      expect(chips.first.left, closeTo(16, .01));
      expect(chips.last.right, closeTo(484, .01));
      expect(chips.last.left - chips[1].right, closeTo(8, .01));
      expect(chips[1].left - chips.first.right, closeTo(8, .01));
      expect(tester.widget<TextField>(building).controller!.text, 'Building 1');
      pick(2);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(building).controller!.text, 'Building 2');

      await show(building);
      await tester.enterText(building, 'Villa 18');
      pick(3);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(building).controller!.text, 'Villa 18');
      pick(4, resolved: false);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(building).controller!.text, 'Villa 18');

      final noUnit = find.text('Villa or property with no unit or floor');
      await show(noUnit);
      await tester.tap(noUnit);
      await tester.pumpAndSettle();
      expect(field('e.g. Apt 1204, Floor 12'), findsNothing);

      final save = find.text('Save address');
      await show(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(book.saved, isEmpty);
      expect(
        find.text(
          'Confirm that your address details match the pin before saving.',
        ),
        findsOneWidget,
      );

      final confirm = find.text(
        'I’ve checked that these address details match the new pin.',
      );
      await show(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      for (final (hint, value) in [
        ('e.g. Ahmed Ali', 'Test Guest'),
        ('50 123 4567', '501234567'),
      ]) {
        await show(field(hint));
        await tester.enterText(field(hint), value);
      }
      await show(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      final saved = book.saved.single;
      expect(saved.building, 'Villa 18');
      expect(saved.unit, isEmpty);
      expect(saved.community, 'Community 3');
      expect(saved.latitude, 25.04);
      expect(tester.takeException(), isNull);
    },
  );
}

class _AddressGeocoderFactory extends geo.GeocodingPlatformFactory {
  String countryCode = 'AE';
  String? query;
  Locale? locale;

  @override
  geo.Geocoding createGeocoding(geo.GeocodingCreationParams params) =>
      _AddressGeocoder(params, this);
}

class _AddressGeocoder extends geo.Geocoding {
  _AddressGeocoder(super.params, this.factory) : super.implementation();

  final _AddressGeocoderFactory factory;

  @override
  Future<List<geo.Location>> locationFromAddress(
    String address, {
    Locale? locale,
  }) async {
    factory.query = address;
    factory.locale = locale;
    return [geo.Location(latitude: 25.08652, longitude: 55.14596)];
  }

  @override
  Future<List<geo.Placemark>> placemarkFromCoordinates(
    double latitude,
    double longitude, {
    Locale? locale,
  }) async => [
    geo.Placemark(
      name: 'Marina Gate',
      thoroughfare: 'Marina Walk',
      subThoroughfare: '17',
      subLocality: 'Dubai Marina',
      isoCountryCode: factory.countryCode,
    ),
  ];
}

class _MapLocation extends GeolocatorPlatform {
  int permissionRequests = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.denied;

  @override
  Future<LocationPermission> requestPermission() async {
    permissionRequests++;
    return LocationPermission.whileInUse;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => Position(
    longitude: 55.19019,
    latitude: 25.12012,
    timestamp: DateTime.utc(2026),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}
