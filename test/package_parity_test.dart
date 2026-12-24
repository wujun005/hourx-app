import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/packages/package_purchase.dart';

PackageSpecPart _part(int type, int value, {bool identified = true}) =>
    PackageSpecPart(
      typeKey: 'type:$type',
      typeLabel: 'Type $type',
      valueKey: 'value:$value',
      valueLabel: 'Value $value',
      typeId: identified ? '$type' : null,
      valueId: identified ? '$value' : null,
    );
PackageSpecItem _item(int id, List<List<(int, int)>> rows) =>
    PackageSpecItem('$id', [
      for (final (index, row) in rows.indexed)
        PackageSku(
          '${id * 10 + index + 1}',
          'SKU $id-$index',
          parts: [for (final p in row) _part(p.$1, p.$2)],
        ),
    ]);
Map<String, dynamic> _snapshotItem(int id, {int? fixed}) => {
  'packageItemId': id,
  'bindType': fixed == null ? 1 : 2,
  'spuId': id + 100,
  if (fixed == null) 'chosenSkuId': id + 200 else 'skuId': fixed,
  'redeemTimes': 3,
  'spuNameI18n': {'en': '<p>Home cleaning</p>'},
  'specs': [
    {
      'specTypeNameI18n': {'en': '<p>Rooms</p>'},
      'specValueNameI18n': {'en': '4 BHK'},
    },
  ],
};
Map<String, dynamic> _order(List<dynamic> items) => {
  'orderId': 42,
  'packageOrder': true,
  'packageSnapshot': {'packageId': 2, 'items': items},
};
void main() {
  setUp(() {
    Get.testMode = true;
    Get.locale = const Locale('en');
  });
  tearDown(Get.reset);

  test(
    'shared dimensions use stable identity and retain local choices atomically',
    () {
      List<List<(int, int)>> combinations(int localType, List<int> values) => [
        for (final size in [21, 22])
          for (final local in values)
            for (final furnishing in [11, 12])
              [(1, furnishing), (2, size), (localType, local)],
      ];
      final items = [
        _item(20, combinations(3, [31, 32])),
        _item(30, combinations(4, [41, 42])),
      ];
      final definitions = findPackageSharedSpecs(items);
      expect(definitions.map((group) => group.id).toSet(), {
        'type:1',
        'type:2',
      });
      final current = {'20': '203', '30': '303'};
      expect(
        resolvePackageSharedSpecs(
          items,
          definitions,
          current,
          patch: {'type:1': 'value:12'},
        ),
        {'20': '204', '30': '304'},
      );
      expect(
        resolvePackageSharedSpecs(
          items,
          definitions,
          current,
          patch: {'type:1': 'value:12', 'type:2': 'value:22'},
        ),
        {'20': '208', '30': '308'},
      );
      expect(current, {'20': '203', '30': '303'});
    },
  );

  test('unsupported joint tuples and unrelated component do not share invalid combinations', () {
    final conflicting = [
      _item(20, [
        [(1, 11), (2, 21)],
        [(1, 12), (2, 22)],
      ]),
      _item(30, [
        [(1, 11), (2, 22)],
        [(1, 12), (2, 21)],
      ]),
    ];
    expect(findPackageSharedSpecs(conflicting), isEmpty);
    expect(
      findPackageSharedSpecs([
        ...conflicting,
        _item(40, [
          [(9, 91)],
          [(9, 92)],
        ]),
        _item(50, [
          [(9, 91)],
          [(9, 92)],
        ]),
      ]).single.id,
      'type:9',
    );
    final rows = [
      [(1, 11), (2, 21)],
      [(1, 12), (2, 21)],
      [(1, 11), (2, 22)],
    ];
    final items = [_item(20, rows), _item(30, rows)];
    expect(
      resolvePackageSharedSpecs(
        items,
        findPackageSharedSpecs(items),
        {'20': '203', '30': '303'},
        patch: {'type:1': 'value:12'},
      ),
      isNull,
    );
  });

  test('unequal or incomplete value sets keep every service option available locally', () {
    for (final items in [
      [
        _item(20, [
          [(1, 11)],
          [(1, 12)],
        ]),
        _item(30, [
          [(1, 11)],
          [(1, 13)],
        ]),
      ],
      [
        _item(20, [
          [(1, 11)],
          [],
        ]),
        _item(30, [
          [(1, 11)],
          [(1, 12)],
        ]),
      ],
      [
        PackageSpecItem('20', [
          PackageSku(
            '201',
            'Same label',
            parts: [_part(1, 11, identified: false)],
          ),
        ]),
        PackageSpecItem('30', [
          PackageSku(
            '301',
            'Same label',
            parts: [_part(1, 11, identified: false)],
          ),
        ]),
      ],
    ]) {
      expect(findPackageSharedSpecs(items), isEmpty);
    }
  });

  test(
    'fixed bindings are displayed but never sent as selectable SKU overrides',
    () {
      final plan = PackagePurchasePlan.parse({
        'displaySalePrice': 100,
        'redeemTimes': 5,
        'items': [
          {
            'packageItemId': 1,
            'spuId': 101,
            'bindType': 2,
            'skuId': 501,
            'redeemTimes': 1,
          },
          {
            'packageItemId': 2,
            'spuId': 102,
            'bindType': 1,
            'redeemTimes': 4,
            'skuOptions': [
              {'skuId': 502},
              {'skuId': 503},
            ],
          },
        ],
      })!;
      expect(plan.visits, 4);
      expect(plan.choiceFor(plan.initialSelections)!.selections, [
        {'packageItemId': 2, 'spuId': 102, 'skuId': 502},
      ]);
      expect(plan.choiceFor({'1': '999', '2': '502'}), isNull);
      expect(
        plan.choiceFor({'1': '501', '2': '503'})!.selections.single['skuId'],
        503,
      );
    },
  );

  test('visit count is longest service not summed trips and list names correct legacy sum', () {
    expect(
      packageVisitCount({
        'redeemTimes': 5,
        'items': [
          {'redeemTimes': 4},
          {'redeemTimes': 1},
        ],
      }),
      4,
    );
    expect(
      packageVisitCount({
        'redeemTimes': 5,
        'packageName': '4 visits home care',
      }),
      4,
    );
    expect(
      packageVisitCount({
        'redeemTimes': 5,
        'nameI18n': {'en': '4 visits each service'},
      }),
      5,
    );
    expect(
      packageVisitCount({
        'items': [
          {'redeemTimes': 0},
          {'redeemTimes': 1.5},
        ],
      }),
      0,
    );
  });

  test('purchased snapshot includes all unique services with actual fixed and chosen SKUs', () {
    final items = [
      _snapshotItem(1),
      _snapshotItem(2, fixed: 999),
      _snapshotItem(1),
    ];
    final services = purchasedPackageServices(
      _order(items),
      orderId: '42',
      packageId: '2',
    )!;
    expect(services.map((service) => service['skuId']).toList(), [
      '201',
      '999',
    ]);
    expect(services.first['name'], 'Home cleaning');
    expect(services.first['spec'], 'Rooms: 4 BHK');
  });

  test(
    'incomplete or unrelated snapshots fail closed without partial bookings',
    () {
      for (final invalid in [
        null,
        {..._snapshotItem(2), 'chosenSkuId': null},
        {..._snapshotItem(2), 'spuId': 0},
        {..._snapshotItem(2), 'redeemTimes': 0},
        {..._snapshotItem(2), 'redeemTimes': 1.5},
      ]) {
        expect(
          purchasedPackageServices(
            _order([_snapshotItem(1), invalid]),
            orderId: '42',
            packageId: '2',
          ),
          isNull,
        );
      }
      for (final order in [
        {
          ..._order([_snapshotItem(1)]),
          'orderId': 43,
        },
        {
          ..._order([_snapshotItem(1)]),
          'packageOrder': false,
          'orderType': 1,
        },
        {
          ..._order([_snapshotItem(1)]),
          'packageSnapshot': {
            'packageId': 3,
            'items': [_snapshotItem(1)],
          },
        },
      ]) {
        expect(
          purchasedPackageServices(order, orderId: '42', packageId: '2'),
          isNull,
        );
      }
    },
  );

  test('follow-up includes every remaining service and rejects ambiguous SPU bindings', () {
    final order = {
      ..._order([_snapshotItem(1), _snapshotItem(2, fixed: 999)]),
      'packageItems': [
        {'bindType': 1, 'spuId': 101, 'remainingTimes': 2},
        {'bindType': 2, 'spuId': 102, 'skuId': 999, 'remainingTimes': 0},
      ],
    };
    expect(
      purchasedPackageServices(
        order,
        orderId: '42',
        packageId: '2',
        remainingOnly: true,
      )!.map((service) => service['skuId']).toList(),
      ['201'],
    );
    final duplicate = {
      ..._order([
        _snapshotItem(1),
        {..._snapshotItem(1), 'chosenSkuId': 555},
      ]),
      'packageItems': [
        {'bindType': 1, 'spuId': 101, 'remainingTimes': 1},
      ],
    };
    expect(
      purchasedPackageServices(
        duplicate,
        orderId: '42',
        packageId: '2',
        remainingOnly: true,
      ),
      isNull,
    );
    expect(
      purchasedPackageServices(
        {
          ...order,
          'packageItems': [
            {'bindType': 1, 'spuId': 101, 'redeemTimes': 3, 'occupiedTimes': 2},
          ],
        },
        orderId: '42',
        packageId: '2',
        remainingOnly: true,
      )!.single['remainingTimes'],
      1,
    );
  });

  test('legacy spec ID hydration is scoped to service and deduplicates detail reads', () async {
    final api = _MetadataApi();
    final line = {
      'specTypeNameI18n': {'en': 'Rooms'},
      'specValueNameI18n': {'en': '4 BHK'},
    };
    Map<String, dynamic> item(int id) => {
      'packageItemId': id,
      'spuId': 101,
      'bindType': 1,
      'skuOptions': [
        {
          'skuId': 501,
          'specI18n': [line],
        },
      ],
    };
    final source = {
      'items': [item(1), item(2)],
    };
    final result = await hydratePackageSpecIds(source, api);
    expect(api.calls, ['/client/product/detail/101']);
    final resultLine =
        (((result['items'] as List).first as Map)['skuOptions'] as List)
                .first['specI18n']
                .first
            as Map;
    expect(resultLine['specTypeId'], '1');
    expect(resultLine['specValueId'], '14');
    expect(line.containsKey('specTypeId'), isFalse);
    final ambiguous = _MetadataApi(ambiguous: true);
    final unresolved = await hydratePackageSpecIds(source, ambiguous);
    expect(
      ((((unresolved['items'] as List).first as Map)['skuOptions'] as List)
                  .first['specI18n']
                  .first
              as Map)
          .containsKey('specTypeId'),
      isFalse,
    );
    final wrong = await hydratePackageSpecIds(
      source,
      _MetadataApi(wrongService: true),
    );
    expect(
      ((((wrong['items'] as List).first as Map)['skuOptions'] as List)
                  .first['specI18n']
                  .first
              as Map)
          .containsKey('specTypeId'),
      isFalse,
    );
  });
  _followupRegressions();
}

class _MetadataApi extends ApiClient {
  _MetadataApi({this.ambiguous = false, this.wrongService = false});
  final bool ambiguous;
  final bool wrongService;
  final calls = <String>[];
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    calls.add(path);
    return {
      'id': wrongService ? 102 : 101,
      'specBindings': [
        {
          'specTypeId': 1,
          'specValueIds': [14],
        },
        if (ambiguous)
          {
            'specTypeId': 2,
            'specValueIds': [24],
          },
      ],
      'specTypeNameI18n': {
        '1': {'en': 'Rooms'},
        if (ambiguous) '2': {'en': 'Rooms'},
      },
      'specValueNameI18n': {
        '14': {'en': '4 BHK'},
        if (ambiguous) '24': {'en': '4 BHK'},
      },
    };
  }
}

void _followupRegressions() {
  test('follow-up live quotas work without snapshot counters and keep separate locked addresses', () {
    final order = _followupOrder();
    final services = purchasedPackageServices(
      order,
      orderId: '42',
      packageId: '12',
      remainingOnly: true,
    )!;
    expect(services.map((item) => item['spuId']).toList(), ['7', '8']);
    expect(services.map((item) => item['skuId']).toList(), ['201', '302']);
    expect(services.map((item) => item['remainingTimes']).toList(), [2, 1]);
    expect(services.map((item) => item['lockedAddress']).toList(), [
      'Cleaning Street · Villa 1 · A',
      'AC Street · Tower 2 · B',
    ]);
    expect(services.first['spec'], 'Home size: 2 bedrooms');
    expect(
      services.every(
        (item) => !item.containsKey('firstName') && !item.containsKey('phone'),
      ),
      isTrue,
    );
    expect(
      purchasedPackageServices(order, orderId: '42', packageId: '12'),
      isNull,
    );
  });

  test(
    'follow-up ignores cancelled locks and never copies a prior contact',
    () {
      final order = _followupOrder();
      final items = order['packageItems'] as List;
      for (final key in ['serviceAddress', 'building', 'roomNo']) {
        (items[1] as Map).remove(key);
      }
      order['fulfillmentList'] = [
        {
          'skuId': 302,
          'spuId': 8,
          'scheduleStatus': 2,
          'serviceAddress': 'Cancelled address',
          'firstName': 'Old contact',
          'phone': '000',
        },
      ];
      final mixed = purchasedPackageServices(
        order,
        orderId: '42',
        packageId: '12',
        remainingOnly: true,
      )!;
      expect(mixed.first['lockedAddress'], 'Cleaning Street · Villa 1 · A');
      expect(mixed[1]['lockedAddress'], '');
      (order['fulfillmentList'] as List).add({
        'skuId': 302,
        'spuId': 8,
        'scheduleStatus': 1,
        'serviceAddress': 'Actual AC address',
        'building': 'Tower C',
        'firstName': 'Private',
        'phone': '123',
      });
      final locked = purchasedPackageServices(
        order,
        orderId: '42',
        packageId: '12',
        remainingOnly: true,
      )!;
      expect(locked[1]['lockedAddress'], 'Actual AC address · Tower C');
      expect(locked[1].keys, isNot(contains('phone')));
      expect(locked[1].keys, isNot(contains('firstName')));
    },
  );

  test('follow-up supports fixed live SKUs absent from snapshot and SPU quotas without a chosen SKU', () {
    final order = _followupOrder();
    order['packageSnapshot'] = {'items': []};
    (order['packageItems'] as List).add({
      'bindType': 2,
      'skuId': 202,
      'spuId': 7,
      'remainingTimes': 1,
      'spuNameI18n': {'en': 'Another option'},
    });
    order['fulfillmentList'] = [
      {
        'spuId': 7,
        'scheduleStatus': 1,
        'serviceAddress': 'SPU locked location',
        'phone': 'Do not copy',
      },
    ];
    (order['packageItems'] as List).first.remove('serviceAddress');
    final services = purchasedPackageServices(
      order,
      orderId: '42',
      packageId: '12',
      remainingOnly: true,
    )!;
    expect(services.map((item) => item['spuId']).toList(), ['7', '8', '7']);
    expect(services.map((item) => item['skuId']).toList(), ['', '302', '202']);
    expect(services.first['lockedAddress'], 'SPU locked location');
    expect(services.last['lockedAddress'], '');
    expect(services.last.containsKey('redeemTimes'), isFalse);
  });

  test('follow-up skips exhausted and unproven quotas without requiring their snapshots', () {
    final order = _followupOrder();
    final rows = order['packageItems'] as List;
    rows.add({'spuId': 999, 'bindType': 1});
    rows.add({'spuId': 'invalid', 'remainingTimes': 0});
    rows[1].remove('remainingTimes');
    final services = purchasedPackageServices(
      order,
      orderId: '42',
      packageId: '12',
      remainingOnly: true,
    )!;
    expect(services.length, 2);
    expect(services[1]['remainingTimes'], 1);
    rows.add({'spuId': 'invalid', 'remainingTimes': 1});
    expect(
      purchasedPackageServices(
        order,
        orderId: '42',
        packageId: '12',
        remainingOnly: true,
      ),
      isNull,
    );
  });
}

Map<String, dynamic> _followupOrder() => {
  'orderId': 42,
  'orderNo': 'PK-42',
  'orderType': 2,
  'orderStatus': 1,
  'packageId': 12,
  'packageItems': [
    {
      'bindType': 1,
      'skuId': null,
      'spuId': 7,
      'spuNameI18n': {'en': 'Cleaning'},
      'redeemTimes': 3,
      'occupiedTimes': 1,
      'remainingTimes': 2,
      'serviceAddress': 'Cleaning Street',
      'building': 'Villa 1',
      'roomNo': 'A',
    },
    {
      'bindType': 2,
      'skuId': 302,
      'spuId': 8,
      'spuNameI18n': {'en': 'AC service'},
      'redeemTimes': 2,
      'occupiedTimes': 1,
      'remainingTimes': 1,
      'serviceAddress': 'AC Street',
      'building': 'Tower 2',
      'roomNo': 'B',
    },
    {
      'bindType': 2,
      'skuId': 303,
      'spuId': 9,
      'redeemTimes': 1,
      'occupiedTimes': 1,
      'remainingTimes': 0,
    },
  ],
  'packageSnapshot': {
    'items': [
      {
        'bindType': 1,
        'skuId': null,
        'spuId': 7,
        'chosenSkuId': 201,
        'specs': [
          {
            'specTypeNameI18n': {'en': 'Home size'},
            'specValueNameI18n': {'en': '2 bedrooms'},
          },
        ],
      },
      {'bindType': 2, 'skuId': 302, 'spuId': 8},
    ],
  },
  'fulfillmentList': [],
};
