import 'dart:typed_data';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart' hide FormData, Response;
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/account/partner_application.dart';
import 'package:hourx_app/features/account/partner_documents.dart';
import 'package:hourx_app/features/account/partner_page.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';

final class _Document extends PlatformFile {
  _Document(this.name);

  @override
  final String name;
  final int size = 4;
  @override
  Uri get uri => Uri.file('/tmp/$name');
  @override
  get xFile => throw StateError('The upload must stream the file.');
  @override
  int? lengthSync() => size;
  @override
  Future<int?> length() async => size;
  @override
  Future<Uint8List> readAsBytes() =>
      throw StateError('Do not buffer entire selected documents.');
  @override
  Stream<Uint8List> readAsByteStream() =>
      Stream.value(Uint8List.fromList([37, 80, 68, 70]));
}

class _UploadApi extends ApiClient {
  dynamic response = 'https://files.example.test/tax.pdf';
  String? path;
  FormData? form;
  Completer<void>? pending;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => [];

  @override
  Future<dynamic> upload(String path, FormData data) async {
    this.path = path;
    form = data;
    await pending?.future;
    return response;
  }
}

class _Picker extends FilePickerPlatform {
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [_Document('VAT.PDF')];
}

const _application = {
  'supplierType': 2,
  'fullName': 'Fixture Person',
  'dateOfBirth': '1990-01-10',
  'nationality': 'Fixture nationality',
  'residentialCity': 'Dubai',
  'email': 'fixture@example.test',
  'mobile': '+971501234567',
  'whatsapp': '+971501234567',
  'workingHours': '08:00-20:00',
  'saturdayService': 1,
  'sundayService': 1,
  'publicHolidayService': 1,
  'emergencyService': 0,
  'wearUniform': 1,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('VAT TRN requires certificates for either supplier type', () {
    for (final type in [1, 2]) {
      final fields = {
        ..._application,
        'supplierType': type,
        'companyName': 'Fixture Company',
        'tradeLicenseNo': 'Fixture licence',
        'officeAddress': 'Dubai',
        'contactPerson': 'Fixture Person',
        'licenseExpiry': '2030-01-01',
        'vatTrn': '100000000000000',
      };
      expect(partnerApplicationError(fields), 'partner.vatFileRequired');
      expect(
        partnerApplicationError({...fields, 'vatTrnFile': <String>[]}),
        'partner.vatFileRequired',
      );
      expect(
        partnerApplicationError({
          ...fields,
          'vatTrnFile': ['https://files.example.test/tax.pdf'],
        }),
        isNull,
      );
      expect(
        partnerApplicationError({
          ...fields,
          'vatTrnFile': List.filled(21, 'https://files.example.test/tax.pdf'),
        }),
        'partner.documentLimit',
      );
    }
    expect(partnerApplicationError(_application), isNull);
  });

  test(
    'certificate constraints reject unsupported or oversized selections',
    () {
      expect(partnerDocumentError('tax.PDF', partnerDocumentMaxBytes), isNull);
      expect(partnerDocumentError('scan.jpeg', 20), isNull);
      expect(partnerDocumentError('tax.pdf.exe', 20), 'partner.documentTypes');
      expect(partnerDocumentError('tax.pdf', 0), 'partner.documentSize');
      expect(partnerDocumentError('tax.pdf', null), 'partner.documentSize');
      expect(
        partnerDocumentError('tax.pdf', partnerDocumentMaxBytes + 1),
        'partner.documentSize',
      );
    },
  );

  test(
    'multipart upload streams the file and keeps its original name',
    () async {
      final api = _UploadApi();
      final document = await uploadPartnerDocument(
        api,
        _Document('VAT.PDF'),
        4,
      );
      expect(api.path, '/client/file/upload');
      expect(document.name, 'VAT.PDF');
      expect(document.url, api.response);
      final part = api.form!.files.single;
      expect(part.key, 'file');
      expect(part.value.filename, 'VAT.PDF');
      expect('${part.value.contentType}', 'application/pdf');
      expect(part.value.length, 4);
      expect(await part.value.finalize().expand((bytes) => bytes).toList(), [
        37,
        80,
        68,
        70,
      ]);
    },
  );

  test('missing upload URL never creates an apparently uploaded document', () {
    final api = _UploadApi()..response = {'success': true};
    expect(
      uploadPartnerDocument(api, _Document('tax.pdf'), 4),
      throwsA(isA<ApiException>()),
    );
  });

  testWidgets(
    'VAT upload shows files and prevents submission while uploading',
    (tester) async {
      Get.testMode = true;
      final previousPicker = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _Picker();
      addTearDown(() {
        FilePickerPlatform.instance = previousPicker;
        Get.reset();
      });
      final api = Get.put<ApiClient>(_UploadApi()) as _UploadApi;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          translations: AppTranslations(),
          locale: const Locale('en'),
          home: const PartnerPage(),
        ),
      );
      await tester.pumpAndSettle();
      final vat = find.byKey(const ValueKey('partner-vat'));
      await tester.scrollUntilVisible(
        vat,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(vat, '100000000000000');
      await tester.pump();
      final upload = find.byKey(const ValueKey('partner-vat-upload'));
      await tester.ensureVisible(upload);
      api.pending = Completer<void>();
      await tester.tap(upload);
      await tester.pump();
      await tester.pump();
      await tester.scrollUntilVisible(
        find.byType(HourxButton),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester.widget<HourxButton>(find.byType(HourxButton)).onPressed,
        isNull,
      );
      expect(api.path, '/client/file/upload');
      api.pending!.complete();
      await tester.pumpAndSettle();
      expect(
        tester.widget<HourxButton>(find.byType(HourxButton)).onPressed,
        isNotNull,
      );
      final remove = find.byTooltip('partner.removeDocument'.tr);
      await tester.scrollUntilVisible(
        remove,
        -220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('VAT.PDF'), findsOneWidget);
      await Scrollable.ensureVisible(tester.element(remove), alignment: .5);
      await tester.pumpAndSettle();
      expect(remove.hitTestable(), findsOneWidget);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.text('VAT.PDF'), findsNothing);
      await tester.scrollUntilVisible(
        vat,
        -220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(vat, '');
      await tester.pumpAndSettle();
      expect(upload, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
