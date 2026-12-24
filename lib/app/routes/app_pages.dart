import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/features/home/about_page.dart';
import 'package:hourx_app/features/account/partner_page.dart';
import 'package:hourx_app/features/account/security_page.dart';
import 'package:hourx_app/features/account/account_deletion_page.dart';
import 'package:hourx_app/features/account/support_content_page.dart';
import 'package:hourx_app/features/address/address_form_page.dart';
import 'package:hourx_app/features/address/address_list_page.dart';
import 'package:hourx_app/features/address/address_map_page.dart';
import 'package:hourx_app/features/auth/login_page.dart';
import 'package:hourx_app/features/auth/register_page.dart';
import 'package:hourx_app/features/booking/booking_page.dart';
import 'package:hourx_app/features/booking/confirmed_page.dart';
import 'package:hourx_app/features/booking/order_confirm_page.dart';
import 'package:hourx_app/features/booking/review_page.dart';
import 'package:hourx_app/features/commerce/payment_page.dart';
import 'package:hourx_app/features/orders/booking_detail_page.dart';
import 'package:hourx_app/features/orders/order_addons_page.dart';
import 'package:hourx_app/features/packages/package_detail_page.dart';
import 'package:hourx_app/features/packages/packages_page.dart';
import 'package:hourx_app/features/promotions/campaign_services_page.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';
import 'package:hourx_app/features/promotions/promotion_popup.dart';
import 'package:hourx_app/features/services/service_categories_page.dart';
import 'package:hourx_app/features/services/service_detail_page.dart';
import 'package:hourx_app/features/services/services_page.dart';
import 'package:hourx_app/features/shell/shell_page.dart';

abstract final class AppPages {
  static final pages = <GetPage<dynamic>>[
    GetPage(name: AppRoutes.about, page: () => const AboutPage()),
    GetPage(
      name: AppRoutes.shell,
      page: () => const ShellPage(),
      binding: ShellBinding(),
    ),
    GetPage(
      name: AppRoutes.serviceCategories,
      page: () => const ServiceCategoriesPage(),
    ),
    GetPage(name: AppRoutes.browse, page: () => const ServiceBrowsePage()),
    GetPage(
      name: AppRoutes.campaign,
      page: () {
        final target = Get.arguments;
        final id = target is CampaignPromotionTarget
            ? target.id
            : target is String
            ? target
            : '';
        final numericId = int.tryParse(id);
        return PromotionPopupHost(
          page: numericId != null && numericId > 0
              ? 'campaigns/$numericId'
              : null,
          child: CampaignServicesPage(
            campaignId: id,
            coupon: target is CampaignPromotionTarget ? target.coupon : '',
          ),
        );
      },
    ),
    GetPage(
      name: AppRoutes.service,
      page: () => const PromotionPopupHost(
        page: 'services',
        child: ServiceDetailPage(),
      ),
      binding: ServiceDetailBinding(),
    ),
    GetPage(
      name: AppRoutes.package,
      page: () => const PromotionPopupHost(
        page: 'packages',
        child: PackageDetailPage(),
      ),
      binding: PackageDetailBinding(),
    ),
    GetPage(
      name: AppRoutes.booking,
      page: () => const BookingPage(),
      binding: BookingBinding(),
    ),
    GetPage(name: AppRoutes.confirm, page: () => const OrderConfirmPage()),
    GetPage(name: AppRoutes.pay, page: () => const PaymentPage()),
    GetPage(
      name: AppRoutes.packages,
      page: () =>
          const PromotionPopupHost(page: 'packages', child: PackagesPage()),
    ),
    GetPage(name: AppRoutes.security, page: () => const SecurityPage()),
    GetPage(
      name: AppRoutes.accountDeletion,
      page: () => const AccountDeletionPage(),
    ),
    GetPage(
      name: AppRoutes.dataDeletion,
      page: () => const SupportContentPage(SupportContent.deletion),
    ),
    GetPage(
      name: AppRoutes.terms,
      page: () => const SupportContentPage(SupportContent.terms),
    ),
    GetPage(
      name: AppRoutes.privacy,
      page: () => const SupportContentPage(SupportContent.privacy),
    ),
    GetPage(
      name: AppRoutes.faq,
      page: () => const SupportContentPage(SupportContent.faq),
    ),
    GetPage(name: AppRoutes.partner, page: () => const PartnerPage()),
    GetPage(name: AppRoutes.review, page: () => const ReviewPage()),
    GetPage(name: AppRoutes.confirmed, page: () => const ConfirmedPage()),
    GetPage(name: AppRoutes.orderAddons, page: () => const OrderAddonsPage()),
    GetPage(
      name: AppRoutes.bookingDetail,
      page: () => const BookingDetailPage(),
    ),
    GetPage(name: AppRoutes.address, page: () => const AddressMapPage()),
    GetPage(name: AppRoutes.addressForm, page: () => const AddressFormPage()),
    GetPage(name: AppRoutes.addresses, page: () => const AddressListPage()),
    GetPage(
      name: AppRoutes.login,
      page: () => const LoginPage(),
      binding: LoginBinding(),
    ),
    GetPage(
      name: AppRoutes.register,
      page: () => const RegisterPage(),
      binding: RegisterBinding(),
    ),
  ];
}
