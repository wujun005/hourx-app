import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/features/booking/booking_policy_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openExternal(String url) async {
  final uri = Uri.parse(url);
  try {
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) showToast('common.openFailed'.tr);
  } catch (_) {
    showToast('common.openFailed'.tr);
  }
}

Future<void> openWhatsApp() => openExternal(AppConfig.whatsappUrl);

Future<void> openTerms() async => Get.toNamed<void>(AppRoutes.terms);

Future<void> openBookingPolicy() => showBookingPolicyDialog();

Future<void> openPrivacy() async => Get.toNamed<void>(AppRoutes.privacy);

Future<void> openFaq() async => Get.toNamed<void>(AppRoutes.faq);

Future<void> openDataDeletion() async =>
    Get.toNamed<void>(AppRoutes.dataDeletion);

Uri orderWhatsAppUri({
  required String orderNo,
  required String service,
  String? when,
}) {
  String line(String value) => value.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
  final text = [
    'Hello HourX, I need help with my booking.',
    'Booking: ${line(orderNo)}',
    'Service: ${line(service)}',
    if (when != null && when.trim().isNotEmpty) 'Scheduled: ${line(when)}',
  ].join('\n');
  return Uri.parse(AppConfig.whatsappUrl)
      .replace(queryParameters: {'text': text});
}

Future<void> openOrderWhatsApp({
  required String orderNo,
  required String service,
  String? when,
}) => openExternal(
  orderWhatsAppUri(orderNo: orderNo, service: service, when: when).toString(),
);
