import 'package:flutter_test/flutter_test.dart';
import 'package:hourx_app/core/analytics/usage_analytics.dart';

void main() {
  test('normalizes wallets and cards', () {
    expect(normalizeUsageChannel('Apple Pay'), 'apple_pay');
    expect(normalizeUsageChannel('Visa •••• 4242'), 'card');
    expect(normalizeUsageChannel('pm_123'), '');
  });

  test('dedupes a funnel and keeps the signed-in user', () {
    final store = <String, String>{};
    final sent = <Map<String, dynamic>>[];
    var serial = 0;
    final tracker = UsageTracker(
      platform: 'ios',
      read: (key) => store[key],
      write: (key, value) => store[key] = value,
      post: sent.addAll,
      now: () => DateTime.utc(2026, 10, 28, 3),
      user: () => (userId: '9', userName: 'Amina'),
      createId: () => 'evt-${serial += 1}',
    );

    tracker.track('home_view');
    tracker.track('home_view');
    tracker.track('service_detail_view', targetId: 'spu-1');
    tracker.track(
      'payment_success',
      orderNo: 'HX1',
      paymentChannel: 'apple_pay',
    );

    expect(sent.map((event) => event['name']), [
      'home_view',
      'service_detail_view',
      'payment_success',
    ]);
    expect(sent.first['platform'], 'ios');
    expect(sent.first['userId'], '9');
    expect(sent.first['userName'], 'Amina');
    expect(sent.last['paymentChannel'], 'apple_pay');
    expect(sent.first['anonymousId'], sent.last['anonymousId']);
    expect(store[usageAnonymousKey], isNotEmpty);
  });
}
