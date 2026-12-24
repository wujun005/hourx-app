import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/analytics/usage_analytics.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/account/account_deletion.dart';
import 'package:hourx_app/features/account/account_deletion_page.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_store.dart';

Map<String, dynamic> state(String status) => {
  'status': status,
  'reviewWithinBusinessDays': 7,
  'completionWithinBusinessDays': 7,
  if (status != 'none') 'requestId': 'request-1',
  if (status != 'none') 'requestedAt': '2026-11-19T10:00:00Z',
  if (status == 'completed') 'completedAt': '2026-11-20T10:00:00Z',
};

class _Api extends ApiClient {
  int reads = 0;
  final writes = <Map<String, dynamic>>[];
  Future<dynamic> Function()? readAction;
  Future<dynamic> Function()? writeAction;

  @override
  Future<dynamic> getForSession(
    String path, {
    required Session session,
    required int revision,
    Map<String, dynamic>? query,
  }) => get(path, query: query);

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) => post(path, body);

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    expect(path, AccountDeletionRepository.path);
    reads++;
    return readAction == null ? state('none') : await readAction!();
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    expect(path, AccountDeletionRepository.path);
    writes.add({...body});
    return writeAction == null ? state('requested') : await writeAction!();
  }
}

class _ResponseAdapter implements HttpClientAdapter {
  _ResponseAdapter(this.status, this.payload);
  final int status;
  final Map<String, dynamic> payload;
  RequestOptions? request;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    calls++;
    return ResponseBody.fromString(
      jsonEncode(payload),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _SlowStore extends MemoryStore {
  _SlowStore(this.target);
  final String target;
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> writeString(String key, String? value) async {
    if (key == target && value != null && !started.isCompleted) {
      started.complete();
      await release.future;
    }
    await super.writeString(key, value);
  }
}

class _FailingRemovalStore extends MemoryStore {
  _FailingRemovalStore(this.target);
  final String target;
  @override
  Future<void> writeString(String key, String? value) {
    if (key == target && value == null) {
      return Future.error(StateError('disk unavailable'));
    }
    return super.writeString(key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryStore store;
  late AuthController auth;
  late _Api api;
  late AccountDeletionRepository repository;
  const alice = Session(token: 'test-alice', account: 'alice', userId: 'alice');
  const bob = Session(token: 'test-bob', account: 'bob', userId: 'bob');
  String key(String prefix, String owner) =>
      '$prefix.${Uri.encodeComponent(owner)}';

  Future<void> setup({MemoryStore? memory}) async {
    store = memory ?? MemoryStore();
    auth = Get.put(AuthController(store));
    await auth.adopt(alice);
    api = _Api();
    Get.put<ApiClient>(api);
    repository = Get.put(AccountDeletionRepository(api, auth, store));
  }

  setUp(() async {
    Get.testMode = true;
    await setup();
  });
  tearDown(Get.reset);

  test('unknown or missing states are never interpreted as deletion', () {
    for (final payload in [
      null,
      {},
      {'status': 'deleted'},
      true,
    ]) {
      expect(
        () => AccountDeletionState.fromPayload(payload),
        throwsA(isA<ApiException>()),
      );
    }
    expect(
      AccountDeletionState.fromPayload(state('requested')).status,
      AccountDeletionStatus.requested,
    );
  });

  test('pending/completed replies require valid identity, timestamps and explicit completion commitment', () async {
    final malformed = <Map<String, dynamic>>[
      {...state('requested')}..remove('requestId'),
      {...state('processing'), 'requestId': '   '},
      {...state('processing'), 'requestId': 123},
      {...state('requested')}..remove('requestedAt'),
      {...state('requested'), 'requestedAt': '2026-02-31T10:00:00Z'},
      {...state('requested'), 'requestedAt': 'invalid'},
      {...state('completed')}..remove('completedAt'),
      {...state('completed'), 'completedAt': '2026-11-18T10:00:00Z'},
      {...state('completed')}..remove('completionWithinBusinessDays'),
      {...state('none')}..remove('completionWithinBusinessDays'),
      {...state('requested'), 'completionWithinBusinessDays': '7'},
      {...state('requested'), 'completionWithinBusinessDays': 0},
    ];
    final ownedKey = key(AddressBook.storageKey, 'id:alice');
    await store.writeString(ownedKey, 'private');
    for (final payload in malformed) {
      api.readAction = () async => payload;
      await expectLater(
        repository.read(repository.captureOwner()!),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'DELETION_BAD_RESPONSE',
          ),
        ),
      );
      expect(auth.session.value, same(alice));
      expect(store.readString(ownedKey), 'private');
    }
  });

  for (final method in ['GET', 'POST']) {
    test(
      '$method owner change during async interception never reaches network adapter',
      () async {
        final adapter = _ResponseAdapter(200, {
          'code': 200,
          'data': state('requested'),
        });
        final dio = Dio(BaseOptions(baseUrl: 'https://unit-test.invalid'));
        dio.httpClientAdapter = adapter;
        final client = ApiClient(dio: dio);
        final entered = Completer<void>();
        final release = Completer<void>();
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) async {
              entered.complete();
              await release.future;
              handler.next(options);
            },
          ),
        );
        final currentRevision = auth.revision;
        final pending = method == 'GET'
            ? client.getForSession(
                AccountDeletionRepository.path,
                session: alice,
                revision: currentRevision,
              )
            : client.postForSession(
                AccountDeletionRepository.path,
                {'password': 'test password', 'confirmation': 'DELETE'},
                session: alice,
                revision: currentRevision,
              );
        final rejected = expectLater(
          pending,
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              'API_SESSION_CHANGED',
            ),
          ),
        );
        await entered.future;
        await auth.adopt(bob);
        release.complete();
        await rejected;
        expect(adapter.calls, 0);
        expect(auth.session.value, same(bob));
      },
    );
  }

  test(
    'adapter restores snapshot auth if a later interceptor overwrites it',
    () async {
      final adapter = _ResponseAdapter(200, {
        'code': 200,
        'data': state('requested'),
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://unit-test.invalid'));
      dio.httpClientAdapter = adapter;
      final client = ApiClient(dio: dio);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            options.headers['Authorization'] = 'Bearer unrelated-test-token';
            handler.next(options);
          },
        ),
      );
      await client.postForSession(
        AccountDeletionRepository.path,
        {'password': 'test', 'confirmation': 'DELETE'},
        session: alice,
        revision: auth.revision,
      );
      expect(
        adapter.request!.headers['Authorization'],
        'Bearer ${alice.token}',
      );
      expect(adapter.request!.extra['hourx.authToken'], alice.token);
    },
  );

  test(
    'POST 5xx reconciles an already accepted request with one GET',
    () async {
      api.writeAction = () async =>
          throw ApiException('upstream failed', statusCode: 502);
      api.readAction = () async => state('requested');
      final result = await repository.submit(
        repository.captureOwner()!,
        'test',
      );
      expect(result.state.status, AccountDeletionStatus.requested);
      expect(api.writes, hasLength(1));
      expect(api.reads, 1);
      expect(auth.session.value, same(alice));
    },
  );

  for (final status in [200, 400]) {
    test(
      'real ApiClient unwraps deletion HTTP $status without losing owner',
      () async {
        final adapter = _ResponseAdapter(
          status,
          status == 200
              ? {'code': 200, 'data': state('requested')}
              : {
                  'success': false,
                  'code': 400,
                  'errorCode': 'REAUTH_FAILED',
                  'message': 'incorrect',
                },
        );
        final dio = Dio(BaseOptions(baseUrl: 'https://unit-test.invalid'));
        dio.httpClientAdapter = adapter;
        final client = ApiClient(dio: dio);
        final liveRepository = AccountDeletionRepository(client, auth, store);
        final pending = liveRepository.submit(
          liveRepository.captureOwner()!,
          '  test password  ',
        );
        if (status == 200) {
          expect((await pending).state.status, AccountDeletionStatus.requested);
        } else {
          await expectLater(
            pending,
            throwsA(
              isA<ApiException>().having(
                (e) => e.code,
                'code',
                'REAUTH_FAILED',
              ),
            ),
          );
        }
        expect(auth.session.value, same(alice));
        expect(adapter.request!.data, {
          'password': '  test password  ',
          'confirmation': 'DELETE',
        });
        expect(adapter.request!.extra['hourx.authRevision'], auth.revision);
      },
    );
  }

  test(
    'same-owner concurrent submission is coalesced and sends no user id',
    () async {
      final pending = Completer<dynamic>();
      api.writeAction = () => pending.future;
      final owner = repository.captureOwner()!;
      final first = repository.submit(owner, '  test password  ');
      final second = repository.submit(owner, 'second password');
      expect(identical(first, second), isTrue);
      expect(api.writes, [
        {'password': '  test password  ', 'confirmation': 'DELETE'},
      ]);
      pending.complete(state('requested'));
      expect((await first).state.status, AccountDeletionStatus.requested);
      expect(auth.session.value, same(alice));
    },
  );

  test(
    'wrong password preserves the session and is not retried or queried',
    () async {
      api.writeAction = () async => throw ApiException(
        'incorrect',
        statusCode: 400,
        code: 'REAUTH_FAILED',
      );
      await expectLater(
        repository.submit(repository.captureOwner()!, 'wrong'),
        throwsA(isA<ApiException>()),
      );
      expect(auth.session.value, same(alice));
      expect(store.readString(AuthController.storageKey), isNotNull);
      expect(api.reads, 0);
      expect(api.writes, hasLength(1));
    },
  );

  test(
    'uncertain POST queries status once without replaying a request',
    () async {
      api.writeAction = () async => throw ApiException('timeout');
      api.readAction = () async => state('requested');
      final reply = await repository.submit(repository.captureOwner()!, 'test');
      expect(reply.state.status, AccountDeletionStatus.requested);
      expect(api.writes, hasLength(1));
      expect(api.reads, 1);
      expect(auth.session.value, same(alice));
    },
  );

  test('a timeout with no confirmed request is never success', () async {
    api.writeAction = () async => throw ApiException('timeout');
    await expectLater(
      repository.submit(repository.captureOwner()!, 'test'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.code,
          'code',
          'DELETION_UNCONFIRMED',
        ),
      ),
    );
    expect(api.writes, hasLength(1));
    expect(api.reads, 1);
    expect(auth.session.value, same(alice));
  });

  test('pending status preserves private disk data and login', () async {
    final address = key(AddressBook.storageKey, 'id:alice');
    await store.writeString(address, 'private-address');
    await store.writeString(usageAnonymousKey, 'test-analytics-id');
    api.readAction = () async => state('processing');
    final reply = await repository.read(repository.captureOwner()!);
    expect(reply.state.status, AccountDeletionStatus.processing);
    expect(store.readString(address), 'private-address');
    expect(store.readString(usageAnonymousKey), 'test-analytics-id');
    expect(auth.session.value, same(alice));
  });

  test(
    'completed response removes only the captured owner and signs out',
    () async {
      final ownAddress = key(AddressBook.storageKey, 'id:alice');
      final ownDrafts = key(BookingStore.storageKey, 'id:alice');
      final other = key(AddressBook.storageKey, 'id:bob');
      await store.writeString(ownAddress, 'private');
      await store.writeString(ownDrafts, 'private');
      await store.writeString(other, 'other-account');
      await store.writeString('locale', 'ar');
      await store.writeString(usageAnonymousKey, 'old-analytics');
      api.readAction = () async => state('completed');
      final owner = repository.captureOwner()!;
      final result = await repository.read(owner);
      expect(result.state.status, AccountDeletionStatus.completed);
      expect(result.signedOutRevision, auth.revision);
      expect(auth.session.value, isNull);
      expect(store.readString(AuthController.storageKey), isNull);
      expect(store.readString(ownAddress), isNull);
      expect(store.readString(ownDrafts), isNull);
      expect(store.readString(usageAnonymousKey), isNull);
      expect(store.readString(other), 'other-account');
      expect(store.readString('locale'), 'ar');
    },
  );

  test(
    'late pending response cannot belong to a replacement session',
    () async {
      final pending = Completer<dynamic>();
      api.writeAction = () => pending.future;
      final request = repository.submit(repository.captureOwner()!, 'test');
      final error = expectLater(
        request,
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'DELETION_OWNER_CHANGED',
          ),
        ),
      );
      await auth.adopt(bob);
      pending.complete(state('requested'));
      await error;
      expect(auth.session.value, same(bob));
    },
  );

  test(
    'late completed response purges old owner but never logs out new owner',
    () async {
      final oldKey = key(AddressBook.storageKey, 'id:alice');
      final newKey = key(AddressBook.storageKey, 'id:bob');
      await store.writeString(oldKey, 'old');
      await store.writeString(newKey, 'new');
      final pending = Completer<dynamic>();
      api.readAction = () => pending.future;
      final request = repository.read(repository.captureOwner()!);
      await auth.adopt(bob);
      pending.complete(state('completed'));
      final result = await request;
      expect(result.signedOutRevision, isNull);
      expect(store.readString(oldKey), isNull);
      expect(store.readString(newKey), 'new');
      expect(auth.session.value, same(bob));
    },
  );

  for (final prefix in [AddressBook.storageKey, BookingStore.storageKey]) {
    test('completed cleanup wins over a queued $prefix disk write', () async {
      Get.reset();
      final target = key(prefix, 'id:alice');
      final slow = _SlowStore(target);
      await setup(memory: slow);
      final book = Get.put(AddressBook(store, eagerSync: false));
      final drafts = Get.put(BookingStore(store, auth: auth));
      final writing = prefix == AddressBook.storageKey
          ? book.add(
              const SavedAddress(
                id: '1',
                label: 'home',
                title: 'Test',
                line: 'Test',
                building: '',
                unit: '',
                firstName: '',
                lastName: '',
                phone: '',
                access: '',
                placeId: 'marina',
              ),
            )
          : drafts.add(
              BookingDraft(
                id: '1',
                title: 'Test',
                priceAed: 1,
                day: DateTime(2026, 11, 20),
                slot: '10:00',
                address: 'Test',
                contact: '',
                note: '',
              ),
            );
      await slow.started.future;
      api.readAction = () async => state('completed');
      final completion = repository.read(repository.captureOwner()!);
      slow.release.complete();
      await writing;
      await completion;
      expect(store.readString(target), isNull);
      expect(auth.session.value, isNull);
      expect(book.saved, isEmpty);
    });
  }

  test(
    'actual completed result reports any local cleanup failure truthfully',
    () async {
      Get.reset();
      final addressKey = key(AddressBook.storageKey, 'id:alice');
      await setup(memory: _FailingRemovalStore(addressKey));
      await store.writeString(addressKey, 'private');
      api.readAction = () async => state('completed');
      final result = await repository.read(repository.captureOwner()!);
      expect(result.state.status, AccountDeletionStatus.completed);
      expect(result.localCleanupFailed, isTrue);
      expect(auth.session.value, isNull);
      expect(store.readString(addressKey), 'private');
    },
  );

  Future<void> pumpPage(
    WidgetTester tester, {
    String language = 'en',
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: Locale(language),
        fallbackLocale: const Locale('en'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('en'), Locale('zh'), Locale('ar')],
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const AccountDeletionPage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> prepare(WidgetTester tester) async {
    final password = find.byKey(const ValueKey('deletion-password'));
    await tester.scrollUntilVisible(
      password,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(password);
    await tester.pumpAndSettle();
    await tester.enterText(password, 'test password');
    final agree = find.byKey(const ValueKey('deletion-agree'));
    await tester.scrollUntilVisible(
      agree,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(agree);
    await tester.pumpAndSettle();
    await tester.tap(agree);
    await tester.pumpAndSettle();
    final submit = find.byKey(const ValueKey('deletion-submit'));
    await tester.scrollUntilVisible(
      submit,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('password and acknowledgement are required before confirmation', (
    tester,
  ) async {
    await pumpPage(tester);
    final submit = find.byKey(const ValueKey('deletion-submit'));
    await tester.scrollUntilVisible(
      submit,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('deletion.completeFields'.tr), findsOneWidget);
    expect(find.byKey(const ValueKey('deletion-confirm')), findsNothing);
    expect(api.writes, isEmpty);
  });

  testWidgets('cancel confirmation makes no deletion request', (tester) async {
    await pumpPage(tester);
    await prepare(tester);
    await tester.tap(find.byKey(const ValueKey('deletion-cancel')));
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    expect(auth.session.value, same(alice));
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('deletion-password')))
          .controller!
          .text,
      isEmpty,
    );
  });

  testWidgets(
    'confirmation sends once, preserves login and displays requested status',
    (tester) async {
      await pumpPage(tester);
      await prepare(tester);
      final confirm = tester.widget<FilledButton>(
        find.byKey(const ValueKey('deletion-confirm')),
      );
      confirm.onPressed!();
      confirm.onPressed!();
      await tester.pumpAndSettle();
      expect(api.writes, hasLength(1));
      expect(auth.session.value, same(alice));
      await tester.ensureVisible(find.byKey(const ValueKey('deletion-status')));
      expect(find.text('deletion.status.requested'.tr), findsOneWidget);
      expect(find.text('deletion.status.completed'.tr), findsNothing);
      expect(find.byKey(const ValueKey('deletion-submit')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'wrong password remains editable, clears password and keeps session',
    (tester) async {
      api.writeAction = () async => throw ApiException(
        'incorrect',
        statusCode: 400,
        code: 'REAUTH_FAILED',
      );
      await pumpPage(tester);
      await prepare(tester);
      await tester.tap(find.byKey(const ValueKey('deletion-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('deletion.wrongPassword'.tr), findsOneWidget);
      expect(find.byKey(const ValueKey('deletion-password')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('deletion-password')))
            .controller!
            .text,
        isEmpty,
      );
      expect(auth.session.value, same(alice));
    },
  );

  for (final code in [404, 503]) {
    testWidgets('$code status read is unavailable with no submit control', (
      tester,
    ) async {
      api.readAction = () async =>
          throw ApiException('unavailable', statusCode: code);
      await pumpPage(tester);
      expect(find.text('deletion.unavailable'.tr), findsOneWidget);
      expect(find.byKey(const ValueKey('deletion-submit')), findsNothing);
      expect(api.writes, isEmpty);
      expect(auth.session.value, same(alice));
    });
  }

  testWidgets(
    'unknown submission requires status refresh before another submit',
    (tester) async {
      api.writeAction = () async => throw ApiException('timeout');
      await pumpPage(tester);
      await prepare(tester);
      await tester.tap(find.byKey(const ValueKey('deletion-confirm')));
      await tester.pumpAndSettle();
      expect(api.writes, hasLength(1));
      expect(api.reads, 2);
      expect(find.text('deletion.uncertain'.tr), findsOneWidget);
      expect(find.byKey(const ValueKey('deletion-submit')), findsNothing);
      final refresh = find.byKey(const ValueKey('deletion-refresh'));
      await tester.ensureVisible(refresh);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(api.reads, 3);
      expect(api.writes, hasLength(1));
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('deletion-submit')),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('deletion-submit')), findsOneWidget);
    },
  );

  testWidgets(
    'replacement session hides the form and late success cannot navigate',
    (tester) async {
      final pending = Completer<dynamic>();
      api.writeAction = () => pending.future;
      await pumpPage(tester);
      await prepare(tester);
      await tester.tap(find.byKey(const ValueKey('deletion-confirm')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() => auth.adopt(bob));
      pending.complete(state('requested'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(auth.session.value, same(bob));
      expect(find.text('auth.sessionChanged'.tr), findsOneWidget);
      expect(find.text('deletion.status.requested'.tr), findsNothing);
      expect(find.byKey(const ValueKey('deletion-password')), findsNothing);
    },
  );

  for (final language in ['en', 'zh', 'ar']) {
    testWidgets('deletion form and confirmation fit 320px / 2x / $language', (
      tester,
    ) async {
      await pumpPage(tester, language: language, scale: 2);
      expect(tester.takeException(), isNull);
      await prepare(tester);
      expect(
        find.byKey(const ValueKey('deletion-confirm')).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('deletion-cancel')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
