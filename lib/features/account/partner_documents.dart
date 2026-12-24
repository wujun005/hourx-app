import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:hourx_app/core/network/api_client.dart';

const partnerDocumentLimit = 20;
const partnerDocumentMaxBytes = 20 * 1024 * 1024;

class PartnerUploadedDocument {
  const PartnerUploadedDocument({required this.name, required this.url});

  final String name;
  final String url;
}

String? partnerDocumentError(String name, int? size) {
  if (!RegExp(r'\.(pdf|jpe?g|png)$', caseSensitive: false).hasMatch(name)) {
    return 'partner.documentTypes';
  }
  if (size == null || size <= 0 || size > partnerDocumentMaxBytes) {
    return 'partner.documentSize';
  }
  return null;
}

Future<PartnerUploadedDocument> uploadPartnerDocument(
  ApiClient api,
  PlatformFile file,
  int size,
) async {
  final issue = partnerDocumentError(file.name, size);
  if (issue != null) throw ArgumentError(issue);
  final data = FormData.fromMap({
    'file': MultipartFile.fromStream(
      file.readAsByteStream,
      size,
      filename: file.name,
      contentType: DioMediaType.parse(
        file.name.toLowerCase().endsWith('.pdf')
            ? 'application/pdf'
            : file.name.toLowerCase().endsWith('.png')
            ? 'image/png'
            : 'image/jpeg',
      ),
    ),
  });
  final response = await api.upload('/client/file/upload', data);
  if (response is! String || response.trim().isEmpty) {
    throw ApiException('partner.documentUploadFailed');
  }
  return PartnerUploadedDocument(name: file.name, url: response.trim());
}
