import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/format/input_digits.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/account/account_banner.dart';
import 'package:hourx_app/features/address/address_list_page.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/notifications/customer_push.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  Map<String, dynamic> _profile = const {};
  List<Map<String, dynamic>> _cards = const [];
  var _editing = false;
  var _busy = false;
  var _cardBusy = false;
  var _cardsLoading = false;
  String? _cardsError;
  var _request = 0;
  Worker? _authWorker;
  String? _section;
  Future<void> _openOrders(int kind) async {
    if (!await ensureLogin() || !mounted) return;
    Get.find<OrdersController>().selectKind(kind);
    Get.find<ShellController>().go(2);
  }

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();

  @override
  void initState() {
    super.initState();
    _authWorker = ever(
      Get.find<AuthController>().session,
      (_) => _sessionChanged(),
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    _authWorker?.dispose();
    _request++;
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  void _sessionChanged() {
    _request++;
    if (!mounted) return;
    setState(() {
      _profile = const {};
      _cards = const [];
      _editing = false;
      _busy = false;
      _cardBusy = false;
      _cardsLoading = false;
      _cardsError = null;
      _section = null;
      _name.clear();
      _phone.clear();
      _email.clear();
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    final auth = Get.find<AuthController>();
    if (!auth.isLoggedIn) return;
    final owner = auth.session.value;
    final revision = auth.revision;
    final request = ++_request;
    if (mounted) setState(() => _cardsLoading = true);
    Future<dynamic> read(String path) async {
      try {
        return await Get.find<ApiClient>().get(path);
      } catch (_) {
        return null;
      }
    }

    final result = await Future.wait([
      read('/client/user/profile'),
      read('/client/payment/methods'),
    ]);
    if (!mounted ||
        request != _request ||
        revision != auth.revision ||
        !identical(owner, auth.session.value)) {
      return;
    }
    setState(() {
      _cardsLoading = false;
      _cardsError = result[1] == null ? 'cards.loadFailed'.tr : null;
      if (result[0] is Map) {
        _profile = (result[0] as Map).cast<String, dynamic>();
      }
      if (result[1] is List) {
        _cards = [
          for (final item in result[1] as List)
            if (item is Map) item.cast<String, dynamic>(),
        ];
      }
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    final auth = Get.find<AuthController>();
    final owner = auth.session.value;
    final revision = auth.revision;
    bool current() =>
        mounted &&
        auth.isLoggedIn &&
        revision == auth.revision &&
        identical(owner, auth.session.value);
    if (!current()) return;
    if (_name.text.trim().isEmpty &&
        _phone.text.trim().isEmpty &&
        _email.text.trim().isEmpty) {
      showToast('account.needField'.tr);
      return;
    }
    final email = _email.text.trim();
    final phone = normalizeDigits(_phone.text.trim());
    if (email.isNotEmpty && !_isEmail(email)) {
      showToast('reg.needEmail'.tr);
      return;
    }
    if (phone.isNotEmpty && !isValidPhoneInput(phone)) {
      showToast('addr.needPhone'.tr);
      return;
    }
    setState(() => _busy = true);
    try {
      final data = await Get.find<ApiClient>().post('/client/user/profile', {
        'name': _name.text.trim(),
        'phone': phone,
        'email': email,
      });
      if (!current()) return;
      if (data is Map) _profile = data.cast<String, dynamic>();
      _editing = false;
      showToast('account.saved'.tr);
    } on ApiException catch (error) {
      showToast(error.message);
    } finally {
      if (current()) setState(() => _busy = false);
    }
  }

  Future<void> _addCard() async {
    if (_cardBusy) return;
    final auth = Get.find<AuthController>();
    final owner = auth.session.value;
    final revision = auth.revision;
    bool current() =>
        mounted &&
        auth.isLoggedIn &&
        revision == auth.revision &&
        identical(owner, auth.session.value);
    if (!current()) return;
    setState(() => _cardBusy = true);
    try {
      final data = await Get.find<ApiClient>().post(
        '/client/payment/setup-intent',
        const {},
      );
      if (!current()) return;
      final map = data is Map
          ? data.cast<String, dynamic>()
          : <String, dynamic>{};
      final secret = map['clientSecret']?.toString() ?? '';
      if (secret.isEmpty) {
        showToast('pay.missing'.tr);
        return;
      }
      final saved = await Get.toNamed(
        AppRoutes.pay,
        arguments: PaymentLaunch(clientSecret: secret, setup: true),
      );
      if (saved == true && current()) await _load();
    } on ApiException catch (error) {
      if (current()) showToast(error.message);
    } finally {
      if (current()) setState(() => _cardBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Get.find<AuthController>();
    final locale = Get.find<LocaleController>();
    return ColoredBox(
      color: AppColors.canvas,
      child: SafeArea(
        bottom: false,
        child: Obx(() {
          final session = auth.session.value;
          final signedIn = session != null && session.isActive;
          final language = locale.languageName;
          final account = session?.account.trim() ?? '';
          String profileValue(String field, String fallback) {
            final value = _profile[field]?.toString().trim() ?? '';
            return value.isEmpty ? fallback : value;
          }

          final username = profileValue(
            'name',
            session?.username?.trim() ?? '',
          );
          final profileName = _isEmail(username) || isValidPhoneInput(username)
              ? ''
              : username;
          final name = !signedIn
              ? 'account.guest'.tr
              : profileName.isEmpty
              ? 'account.bannerName'.tr
              : profileName;
          final phone = profileValue(
            'phone',
            isValidPhoneInput(account) ? account : '',
          );
          final email = profileValue('email', _isEmail(account) ? account : '');
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
                children: [
                  AccountBanner(
                    name: name,
                    details: [
                      'account.bannerDescription'.tr,
                      if (phone.isNotEmpty) _maskPhone(phone),
                      if (email.isNotEmpty) email,
                    ],
                    onTap: signedIn ? null : ensureLogin,
                  ),
                  const SizedBox(height: 12),
                  _MenuCard(
                    children: [
                      _MenuHeading('account.bookingGroup'.tr),
                      _ProfileMenuRow(
                        icon: Icons.receipt_long_outlined,
                        title: 'orders.myOrders'.tr,
                        onTap: () => _openOrders(1),
                      ),
                      _MenuHeading('account.accountGroup'.tr),
                      _Accordion(
                        icon: Icons.location_on_outlined,
                        title: 'account.addresses'.tr,
                        open: _section == 'addresses',
                        onTap: () => _require(() => _toggle('addresses')),
                        child: const SavedAddressesPanel(),
                      ),
                      _Accordion(
                        icon: Icons.credit_card_outlined,
                        title: 'account.payment'.tr,
                        open: _section == 'payments',
                        onTap: () => _require(() => _toggle('payments')),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_cardsLoading) const LinearProgressIndicator(),
                            if (_cardsError != null) ...[
                              Text(
                                _cardsError!,
                                style: AppText.body.copyWith(
                                  color: AppColors.danger,
                                ),
                              ),
                              TextButton(
                                onPressed: _cardsLoading ? null : _load,
                                child: Text('common.retry'.tr),
                              ),
                            ],
                            if (_cards.isEmpty &&
                                !_cardsLoading &&
                                _cardsError == null)
                              Text('account.noCards'.tr, style: AppText.body)
                            else
                              for (final card in _cards)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${card['brand'] ?? ''} ···· ${card['last4'] ?? ''}',
                                              textDirection: TextDirection.ltr,
                                              textAlign:
                                                  Directionality.of(context) ==
                                                      TextDirection.rtl
                                                  ? TextAlign.right
                                                  : TextAlign.left,
                                              style: AppText.label,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          if (card['isDefault'] == true)
                                            Text(
                                              'account.default'.tr,
                                              style: AppText.label.copyWith(
                                                color: AppColors.mint,
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (card['expMonth'] != null &&
                                          card['expYear'] != null)
                                        Text(
                                          'cards.expires'.trParams({
                                            'expiry':
                                                '${card['expMonth'].toString().padLeft(2, '0')}/${card['expYear']}',
                                          }),
                                          style: AppText.body.copyWith(
                                            fontSize: 12,
                                          ),
                                        ),
                                      Text(
                                        (card['allowRedisplay'] == 'always'
                                                ? 'cards.ready'
                                                : 'cards.needsConsent')
                                            .tr,
                                        style: AppText.body.copyWith(
                                          fontSize: 12,
                                        ),
                                      ),
                                      Wrap(
                                        spacing: 6,
                                        children: [
                                          if (card['allowRedisplay'] !=
                                              'always')
                                            TextButton(
                                              onPressed: _cardBusy
                                                  ? null
                                                  : () => _cardAction(
                                                      card,
                                                      'reuse',
                                                    ),
                                              child: Text(
                                                'cards.enableReuse'.tr,
                                              ),
                                            ),
                                          if (card['isDefault'] != true)
                                            TextButton(
                                              onPressed: _cardBusy
                                                  ? null
                                                  : () => _cardAction(
                                                      card,
                                                      'default',
                                                    ),
                                              child: Text(
                                                'cards.makeDefault'.tr,
                                              ),
                                            ),
                                          IconButton(
                                            onPressed: _cardBusy
                                                ? null
                                                : () => _cardAction(
                                                    card,
                                                    'remove',
                                                  ),
                                            tooltip: 'cart.remove'.tr,
                                            icon: const Icon(
                                              Icons.delete_outline,
                                              size: 18,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                            Text(
                              'account.payNote'.tr,
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 12,
                              ),
                            ),
                            TextButton(
                              onPressed: _cardBusy ? null : _addCard,
                              child: Text('account.addCard'.tr),
                            ),
                          ],
                        ),
                      ),
                      _MenuHeading('account.settingsGroup'.tr),
                      _Accordion(
                        icon: Icons.person_outline,
                        title: 'account.personal'.tr,
                        open: _section == 'personal',
                        onTap: () => _require(() => _toggle('personal')),
                        child: _personalPanel(profileName, phone, email),
                      ),
                      _Accordion(
                        icon: Icons.notifications_none,
                        title: 'account.updatesTitle'.tr,
                        open: _section == 'notifications',
                        onTap: () => _toggle('notifications'),
                        child: _NotificationSettings(
                          signedIn: Get.find<AuthController>().isLoggedIn,
                          onSignIn: () => unawaited(ensureLogin()),
                        ),
                      ),
                      _Accordion(
                        icon: Icons.support_agent_outlined,
                        title: 'account.support'.tr,
                        open: _section == 'support',
                        onTap: () => _toggle('support'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'account.supportDesc'.tr,
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'account.faqTitle'.tr,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'account.faqBookQ'.tr,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              'account.faqBookA'.tr,
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'account.faqOrderQ'.tr,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              'account.faqOrderA'.tr,
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 12,
                              ),
                            ),
                            TextButton(
                              onPressed: openWhatsApp,
                              child: Text('account.whatsapp'.tr),
                            ),
                            TextButton(
                              onPressed: () =>
                                  openExternal(AppConfig.supportEmail),
                              child: const Text('support@hourxportal.com'),
                            ),
                            TextButton(
                              onPressed: openFaq,
                              child: Text('account.faqs'.tr),
                            ),
                          ],
                        ),
                      ),
                      _ProfileMenuRow(
                        icon: Icons.info_outline,
                        title: 'account.about'.tr,
                        onTap: () => Get.toNamed(AppRoutes.about),
                      ),
                      _ProfileMenuRow(
                        icon: Icons.description_outlined,
                        title: 'account.terms'.tr,
                        onTap: openTerms,
                      ),
                      _ProfileMenuRow(
                        icon: Icons.privacy_tip_outlined,
                        title: 'account.privacy'.tr,
                        onTap: openPrivacy,
                      ),
                      if (signedIn)
                        _ProfileMenuRow(
                          icon: Icons.person_remove_outlined,
                          title: 'deletion.title'.tr,
                          onTap: () => Get.toNamed(AppRoutes.accountDeletion),
                        )
                      else
                        _ProfileMenuRow(
                          icon: Icons.person_remove_outlined,
                          title: 'home.deletion'.tr,
                          onTap: openDataDeletion,
                        ),
                      _ProfileMenuRow(
                        icon: Icons.language_outlined,
                        title: 'account.language'.tr,
                        trailing: language,
                        onTap: () => showLocalePicker(context),
                      ),
                    ],
                  ),
                  if (!signedIn) ...[
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: ensureLogin,
                      child: Text(
                        'account.signInCta'.tr,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _MenuCard(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.handshake_outlined,
                                  color: AppColors.ink,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'account.partnerTitle'.tr,
                                    style: AppText.title.copyWith(fontSize: 17),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('account.partnerDesc'.tr, style: AppText.body),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () => Get.toNamed(AppRoutes.partner),
                              child: Text(
                                'account.partnerApply'.tr,
                                textAlign: TextAlign.center,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  openExternal(AppConfig.partnerEmail),
                              icon: const Icon(Icons.mail_outline, size: 17),
                              label: Text(
                                Uri.parse(AppConfig.partnerEmail).path,
                                textDirection: TextDirection.ltr,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (signedIn) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () async {
                        final approved = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            scrollable: true,
                            title: Text('account.signOutConfirm'.tr),
                            content: Text('account.signOutMessage'.tr),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: Text('account.cancel'.tr),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: Text('account.signOut'.tr),
                              ),
                            ],
                          ),
                        );
                        if (approved != true ||
                            !mounted ||
                            !identical(auth.session.value, session)) {
                          return;
                        }
                        await auth.logout();
                        await refreshOrders();
                        if (!mounted) return;
                        setState(() {
                          _profile = const {};
                          _cards = const [];
                          _section = null;
                        });
                      },
                      child: Text(
                        'account.signOut'.tr,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Future<void> _cardAction(Map<String, dynamic> card, String action) async {
    if (_cardBusy) return;
    final auth = Get.find<AuthController>();
    final owner = auth.session.value;
    final revision = auth.revision;
    bool current() =>
        mounted &&
        auth.isLoggedIn &&
        revision == auth.revision &&
        identical(owner, auth.session.value);
    if (!current()) return;
    final id = card['paymentMethodId']?.toString() ?? '';
    if (id.isEmpty) return;
    if (action == 'remove' || action == 'reuse') {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(
            (action == 'remove' ? 'cards.removeTitle' : 'cards.enableReuse').tr,
          ),
          content: Text(
            (action == 'remove' ? 'cards.removeConfirm' : 'cards.reuseConsent')
                .trParams({'last4': '${card['last4'] ?? '••••'}'}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('account.cancel'.tr),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(
                (action == 'remove' ? 'cart.remove' : 'cards.enableReuse').tr,
              ),
            ),
          ],
        ),
      );
      if (approved != true || !current()) return;
    }
    setState(() => _cardBusy = true);
    try {
      final client = Get.find<ApiClient>();
      final path = '/client/payment/methods/${Uri.encodeComponent(id)}';
      if (action == 'remove') {
        await client.delete(path);
      } else if (action == 'default') {
        await client.put('$path/default', const {});
      } else {
        // Only this explicit confirmation enables checkout redisplay. Setting
        // a default or listing a saved card never grants reuse consent.
        await client.put('$path/redisplay-consent', const {'consent': true});
      }
      if (current()) await _load();
    } on ApiException catch (error) {
      if (current()) showToast(error.message);
    } catch (_) {
      if (current()) showToast('cards.actionFailed'.tr);
    } finally {
      if (current()) setState(() => _cardBusy = false);
    }
  }

  void _toggle(String id) =>
      setState(() => _section = _section == id ? null : id);

  Future<void> _require(VoidCallback action) async {
    if (!await ensureLogin()) return;
    if (mounted) action();
  }

  Widget _personalPanel(String name, String phone, String email) {
    if (_editing) {
      return Column(
        children: [
          TextButton(
            onPressed: () => setState(() => _editing = false),
            child: Text('account.cancel'.tr),
          ),
          HourxField(controller: _name, label: 'account.name'.tr),
          const SizedBox(height: 8),
          HourxField(controller: _phone, label: 'account.phone'.tr),
          const SizedBox(height: 8),
          HourxField(controller: _email, label: 'account.email'.tr),
          const SizedBox(height: 8),
          HourxButton(label: 'account.save'.tr, busy: _busy, onPressed: _save),
        ],
      );
    }
    String shown(String value) =>
        value.isEmpty ? 'account.notProvided'.tr : value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: () {
              _name.text = name;
              _phone.text = phone;
              _email.text = email;
              setState(() => _editing = true);
            },
            child: Text('account.editProfile'.tr),
          ),
        ),
        _Detail('account.name'.tr, shown(name)),
        _Detail('account.phone'.tr, shown(_maskPhone(phone))),
        _Detail('account.email'.tr, shown(email)),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('account.password'.tr),
          subtitle: const Text('••••••••'),
          trailing: Text(
            'account.change'.tr,
            style: const TextStyle(color: Color(0xFF05152B)),
          ),
          onTap: () => Get.toNamed(AppRoutes.security),
        ),
      ],
    );
  }
}

bool _isEmail(String value) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);

String _maskPhone(String phone) {
  final digits = normalizeDigits(phone).replaceAll(RegExp(r'[^\d+]'), '');
  final match = RegExp(r'^(\+?\d{3})\d+(\d{4})$').firstMatch(digits);
  return match == null ? phone : '${match[1]}****${match[2]}';
}

class _MenuCard extends StatelessWidget {
  const _MenuCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.line),
      ),
      child: Column(
        children: [
          for (var index = 0; index < children.length; index++) ...[
            if (index > 0 &&
                children[index] is! _MenuHeading &&
                children[index - 1] is! _MenuHeading)
              const Divider(height: 1, color: Color(0xFFF1F4F7)),
            children[index],
          ],
        ],
      ),
    );
  }
}

class _MenuHeading extends StatelessWidget {
  const _MenuHeading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        label.toUpperCase(),
        style: AppText.label.copyWith(
          color: AppColors.mist,
          fontSize: 11,
          letterSpacing: 1.3,
        ),
      ),
    ),
  );
}

class _ProfileMenuRow extends StatelessWidget {
  const _ProfileMenuRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailing,
    this.open = false,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final String? trailing;
  final bool open;

  @override
  Widget build(BuildContext context) {
    return Ink(
      color: open ? AppColors.sandSoft : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: AppColors.ink, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title, style: AppText.label.copyWith(fontSize: 14)),
              ),
              const SizedBox(width: 8),
              if (trailing != null) ...[
                Text(trailing!, style: AppText.body.copyWith(fontSize: 12)),
                const SizedBox(width: 6),
              ],
              Icon(
                open ? Icons.expand_less : Icons.chevron_right,
                color: AppColors.mist,
                size: 19,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NotificationSettings extends StatelessWidget {
  const _NotificationSettings({required this.signedIn, required this.onSignIn});

  final bool signedIn;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<CustomerPush>()) {
      return Text('push.unavailable'.tr, style: AppText.body);
    }
    if (!signedIn) {
      return TextButton(onPressed: onSignIn, child: Text('push.signIn'.tr));
    }
    final push = Get.find<CustomerPush>();
    return Obx(() {
      final status = push.status.value;
      final statusKey = switch (status) {
        PushStatus.off => null,
        PushStatus.connecting => 'push.connecting',
        PushStatus.active => 'push.active',
        PushStatus.blocked => 'push.blocked',
        PushStatus.retry => 'push.retry',
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('account.bookingNotes'.tr, style: AppText.label),
            subtitle: Text(
              'push.description'.tr,
              style: AppText.body.copyWith(fontSize: 12),
            ),
            value: push.enabled.value,
            onChanged: push.saving.value
                ? null
                : (value) => unawaited(push.setEnabled(value)),
          ),
          if (statusKey != null)
            Text(statusKey.tr, style: AppText.body.copyWith(fontSize: 12)),
          if (status == PushStatus.blocked)
            TextButton(
              onPressed: push.openSettings,
              child: Text('push.settings'.tr),
            ),
          if (status == PushStatus.retry)
            TextButton(
              onPressed: push.syncDevice,
              child: Text('common.retry'.tr),
            ),
        ],
      );
    });
  }
}

class _Accordion extends StatelessWidget {
  const _Accordion({
    required this.icon,
    required this.title,
    required this.open,
    required this.onTap,
    required this.child,
  });

  final IconData icon;
  final String title;
  final bool open;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _ProfileMenuRow(icon: icon, title: title, onTap: onTap, open: open),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: SizedBox(width: double.infinity, child: child),
          ),
      ],
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Expanded(
            child: Text(
              label,
              style: AppText.body.copyWith(fontSize: 13, height: 1.35),
            ),
          ),
          Expanded(flex: 2, child: Text(value, style: AppText.label)),
        ],
      ),
    );
  }
}
