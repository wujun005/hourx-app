import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';

class _CatalogApi extends ApiClient {
  _CatalogApi(this.payload);
  final Map<String, dynamic> payload;
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async =>
      payload;
}

void main() {
  setUp(() {
    Get.testMode = true;
    Get.locale = const Locale('ar');
  });
  tearDown(Get.reset);

  test(
    'catalog names prefer supplied Arabic and preserve English fallback',
    () {
      expect(
        catalogText({'en': 'Cleaning', 'ar': 'التنظيف', 'zh': '清洁'}),
        'التنظيف',
      );
      expect(
        catalogText({'en': 'Original English service', 'zh': '中文服务'}),
        'Original English service',
      );
      expect(
        catalogText({'ar': '  ', 'en': 'English fallback'}),
        'English fallback',
      );
      expect(
        const BrowseCategory(
          id: '1',
          nameI18n: {'en': 'Repair', 'ar': 'صيانة'},
        ).label,
        'صيانة',
      );
      const package = CarePackage(
        id: '1',
        nameKey: '',
        summaryKey: '',
        priceAed: 100,
        compareAtAed: 100,
        visits: 1,
        validDays: 30,
        includeKeys: [],
        nameI18n: {'en': 'Care plan', 'ar': 'باقة العناية'},
      );
      expect(packageLabel(package), 'باقة العناية');
    },
  );

  test('locale-specific values and zh-CN remain ahead of English fallback', () {
    Get.locale = const Locale('ar', 'AE');
    expect(
      catalogText({'ar-AE': 'خدمة محلية', 'ar': 'خدمة', 'en': 'Service'}),
      'خدمة محلية',
    );
    Get.locale = const Locale('zh');
    expect(catalogText({'en': 'Service', 'zh-CN': '简体服务'}), '简体服务');
    expect(catalogText({'zh': '中文', 'zh-CN': '简体中文', 'en': 'English'}), '中文');
    Get.locale = const Locale('en');
    expect(
      catalogText({'ar': 'خدمة', 'en': 'English service'}),
      'English service',
    );
  });

  test(
    'English catalog prefers English copy and skips Chinese-only content',
    () {
      Get.locale = const Locale('en', 'US');
      expect(
        catalogText({'zh-CN': '中文描述', 'en': '错误语言', 'en_GB': 'English copy'}),
        'English copy',
      );
      expect(
        catalogText({'zh': '中文描述'}, 'Original English'),
        'Original English',
      );
      expect(catalogText({'zh': '中文描述'}, '中文旧文案'), isEmpty);
      expect(const CatalogTag(name: '中文标签').label, isEmpty);
      expect(
        const BrowseCategory(
          id: '1',
          nameI18n: {'zh': '家庭清洁'},
          name: 'Home cleaning',
        ).label,
        'Home cleaning',
      );
    },
  );

  test(
    'English service details keep English content and original reviews',
    () async {
      Get.locale = const Locale('en');
      final repository = RemoteCatalogRepository(
        _CatalogApi({
          'nameI18n': {'zh': '家庭清洁'},
          'spuEnglishName': 'Home cleaning',
          'descI18n': {'en': '<p>错误文案</p>', 'zh': '<p>服务说明</p>'},
          'bookingNoticeI18n': {'zh': '预订须知'},
          'serviceContentI18n': {
            'en': ['Clean floors', '清洁地板'],
            'zh': ['清洁地板'],
          },
          'reviewList': [
            {'content': '很好'},
          ],
        }),
      );
      final product = (await repository.product('1'))!;
      expect(product.name, 'Home cleaning');
      expect(product.descriptionHtml, isEmpty);
      expect(product.notice, isEmpty);
      expect(product.contentHtml, 'Clean floors');
      expect(product.reviews.single.body, '很好');
    },
  );

  test(
    'live product uses supplied Arabic names, options and legacy content',
    () async {
      final repository = RemoteCatalogRepository(
        _CatalogApi({
          'nameI18n': {'en': 'Cleaning', 'ar': 'التنظيف'},
          'descI18n': {'en': 'English description', 'ar': '<p>وصف الخدمة</p>'},
          'bookingNoticeI18n': {'en': 'English notice', 'ar': 'تعليمات الحجز'},
          'serviceContentI18n': {
            'en': ['English scope'],
            'ar': ['تنظيف الأسطح', 'تنظيف الأرضيات'],
          },
          'specBindings': [
            {
              'specTypeId': 10,
              'specValueIds': [11],
            },
          ],
          'specTypeNameI18n': {
            '10': {'en': 'Size', 'ar': 'الحجم'},
          },
          'specValueNameI18n': {
            '11': {'en': 'Small', 'ar': 'صغير'},
          },
          'specValueRemarkI18n': {
            '11': {'en': 'English remark', 'ar': 'ملاحظة'},
          },
        }),
      );
      final product = (await repository.product('1'))!;
      expect(product.name, 'التنظيف');
      expect(product.descriptionHtml, '<p>وصف الخدمة</p>');
      expect(product.notice, 'تعليمات الحجز');
      expect(product.contentHtml, 'تنظيف الأسطح\nتنظيف الأرضيات');
      expect(product.specs.single.label, 'الحجم');
      expect(product.specs.single.options.single.label, 'صغير');
      expect(product.specs.single.options.single.remark, 'ملاحظة');
    },
  );

  for (final empty in [
    '',
    '  ',
    <String>[],
    ['', ' '],
  ]) {
    test(
      'empty Arabic legacy content $empty falls back to original English',
      () async {
        final repository = RemoteCatalogRepository(
          _CatalogApi({
            'serviceContentI18n': {
              'ar': empty,
              'en': ['Original English scope'],
            },
          }),
        );
        expect(
          (await repository.product('1'))!.contentHtml,
          'Original English scope',
        );
      },
    );
  }

  test('zh-CN legacy content is selected before English', () async {
    Get.locale = const Locale('zh');
    final repository = RemoteCatalogRepository(
      _CatalogApi({
        'serviceContentI18n': {
          'en': ['English scope'],
          'zh-CN': ['简体服务内容'],
        },
      }),
    );
    expect((await repository.product('1'))!.contentHtml, '简体服务内容');
  });
}
