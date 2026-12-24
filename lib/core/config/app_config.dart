/// Runtime configuration for the HourX consumer app.
abstract final class AppConfig {
  // Checkout must be explicitly enabled at build time. The sandbox flag only
  // isolates QA storage, API and payment credentials.
  static const tabbyEnabled = bool.fromEnvironment('HOURX_TABBY_ENABLED');
  static const tabbySandbox = bool.fromEnvironment('HOURX_TABBY_SANDBOX');
  static final tabbyName = RegExp(r'Tabby|تابي', caseSensitive: false);

  static bool blockedPaymentHost(Uri uri) {
    if (tabbyEnabled) return false;
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.+$'), '');
    return host == 'tabby.ai' || host.endsWith('.tabby.ai');
  }

  static const _configuredApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://www.hourxhome.com/client-api',
  );

  /// Client API origin. Override with `--dart-define=API_BASE_URL=...`.
  static final apiBaseUrl = tabbySandbox
      ? tabbySandboxApiBaseUrl(_configuredApiBaseUrl)
      : _configuredApiBaseUrl;

  static String tabbySandboxApiBaseUrl(String value) {
    final uri = Uri.tryParse(value);
    final host = uri?.host.toLowerCase().replaceFirst(RegExp(r'\.+$'), '');
    final productionHost =
        host == 'hourxhome.com' || host == 'www.hourxhome.com';
    if (uri == null ||
        uri.scheme != 'https' ||
        host == null ||
        host.isEmpty ||
        (productionHost && uri.path != '/tabby-qa/client-api') ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw StateError('Tabby sandbox requires a separate HTTPS API_BASE_URL.');
    }
    return value;
  }

  static const whatsappUrl =
      'https://wa.me/971502100284/?text=Hi%2C%20I%27m%20interested%20in%20HourX%20services.';

  static const dataDeletionUrl = 'https://www.hourxhome.com/data-deletion';
  static const supportEmail = 'mailto:support@hourxportal.com';
  static const partnerEmail = 'mailto:partners@hourxportal.com';

  /// Same publishable key the HourX website loads in the browser.
  static const stripePublishableKey = tabbySandbox ? '' : _configuredStripeKey;
  static const _configuredStripeKey = String.fromEnvironment(
    'STRIPE_PUBLISHABLE_KEY',
    defaultValue: 'pk_live_51T9SeHGUwhebsPj5Vm3rWmLdGLw6emYvxHnPga4CqCTtORlMbNoFhozbYrWQzzcoBudwd5aE0MQieJvcJPDwA6xY00MC6Y7xU9',
  );
}
