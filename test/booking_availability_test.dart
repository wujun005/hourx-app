import 'package:flutter_test/flutter_test.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/booking/booking_availability.dart';

void main() {
  test(
    'package times intersect both normalized clock and range identities',
    () async {
      final client = _Availability({
        12: [
          {'time': '09:00 - 11:00', 'timeRange': 7, 'available': true},
          {'time': '11:00-13:00', 'timeRange': 8, 'available': true},
          {'time': '13:00', 'timeRange': 9, 'available': true},
        ],
        7: [
          {'time': '9:00 – 11:00', 'timeRange': '7', 'avaiable': 1},
          {'time': '12:00-14:00', 'timeRange': 8, 'available': true},
          {'time': '13:00', 'timeRange': 10, 'available': true},
        ],
      });
      final slots = await loadBookingAvailability(
        client,
        spuIds: ['7', '12', '7'],
        serviceDate: '2099-01-01',
      );
      expect(client.calls, [12, 7]);
      expect(slots, [(label: '09:00 - 11:00', timeRange: 7, open: true)]);
    },
  );

  test('conflicting duplicates and unavailable spelling fail closed', () async {
    final rows = [
      {'time': '09:00', 'timeRange': 7, 'available': true},
      {'time': '9:00', 'timeRange': 7, 'available': false},
      {'time': '11:00', 'timeRange': 9, 'available': true, 'avaiable': false},
      {'time': '12:00', 'timeRange': 10, 'available': '1'},
      {'time': '13:00', 'timeRange': 1.5, 'available': true},
    ];
    final slots = await loadBookingAvailability(
      _Availability({1: rows}),
      spuIds: ['1'],
      serviceDate: '2099-01-01',
    );
    expect(slots, [(label: '12:00', timeRange: 10, open: true)]);
  });

  test('a missing, malformed, or failed service cannot create package availability', () async {
    for (final missing in [null, {}, const FormatException('Unavailable')]) {
      final client = _Availability({
        1: [
          {'time': '09:00', 'timeRange': 7, 'available': true},
        ],
        2: missing,
      });
      await expectLater(
        loadBookingAvailability(
          client,
          spuIds: ['1', '2'],
          serviceDate: '2099-01-01',
        ),
        throwsA(anything),
      );
    }
    expect(
      await loadBookingAvailability(
        _Availability({1: [], 2: []}),
        spuIds: ['1', '2'],
        serviceDate: '2099-01-01',
      ),
      isEmpty,
    );
  });

  test('a purchased package visit sends the order number with every service', () async {
    final client = _Availability({
      7: [
        {'time': '09:00', 'timeRange': 7, 'available': true},
      ],
      8: [
        {'time': '09:00', 'timeRange': 7, 'available': true},
      ],
    });
    await loadBookingAvailability(
      client,
      spuIds: ['8', '7'],
      orderNo: '  PK-42  ',
      serviceDate: '2099-01-01',
    );
    expect(client.queries, [
      {'spuId': 7, 'serviceTime': '2099-01-01', 'orderNo': 'PK-42'},
      {'spuId': 8, 'serviceTime': '2099-01-01', 'orderNo': 'PK-42'},
    ]);
  });

  test('a blank order number is left off the availability request', () async {
    final client = _Availability({
      7: [
        {'time': '09:00', 'timeRange': 7, 'available': true},
      ],
    });
    await loadBookingAvailability(
      client,
      spuIds: ['7'],
      orderNo: '   ',
      serviceDate: '2099-01-01',
    );
    expect(client.queries, [
      {'spuId': 7, 'serviceTime': '2099-01-01'},
    ]);
  });

  test('invalid service identities reject without making a request', () async {
    final client = _Availability({});
    for (final ids in <List<String>>[
      [],
      ['0'],
      ['-1'],
      ['1.5'],
      ['9007199254740992'],
    ]) {
      await expectLater(
        loadBookingAvailability(client, spuIds: ids, serviceDate: '2099-01-01'),
        throwsFormatException,
      );
    }
    expect(client.calls, isEmpty);
  });
}

class _Availability extends ApiClient {
  _Availability(this.rows);
  final Map<int, dynamic> rows;
  final calls = <int>[];
  final queries = <Map<String, dynamic>>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    expect(path, '/client/product/availableSelectTime');
    final id = query!['spuId'] as int;
    calls.add(id);
    queries.add(Map<String, dynamic>.from(query));
    final result = rows[id];
    if (result is Exception) throw result;
    return result;
  }
}
