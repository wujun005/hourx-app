import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/format/input_digits.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/auth_layout.dart';
import 'package:hourx_app/features/account/partner_application.dart';
import 'package:hourx_app/features/account/partner_documents.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';

class _Category {
  const _Category(this.id, this.label, this.other);

  final String id;
  final String label;
  final bool other;
}

class PartnerPage extends StatefulWidget {
  const PartnerPage({super.key});

  @override
  State<PartnerPage> createState() => _PartnerPageState();
}

class _PartnerPageState extends State<PartnerPage> {
  final _company = TextEditingController();
  final _license = TextEditingController();
  final _expiry = TextEditingController();
  final _vat = TextEditingController();
  final _years = TextEditingController();
  final _office = TextEditingController();
  final _contact = TextEditingController();
  final _email = TextEditingController();
  final _mobile = TextEditingController();
  final _whatsapp = TextEditingController();
  final _workers = TextEditingController();
  final _lead = TextEditingController();
  final _note = TextEditingController();
  final _serviceNote = TextEditingController();
  var _mobileDial = '+971';
  var _whatsappDial = '+971';
  var _start = const TimeOfDay(hour: 8, minute: 0);
  var _end = const TimeOfDay(hour: 20, minute: 0);
  var _categoriesLoading = false;
  String? _categoriesError;
  final _selected = <String>{};
  var _same = true;
  var _saturday = true;
  var _sunday = true;
  var _holiday = true;
  bool? _emergency;
  bool? _uniform;
  var _emaar = false;
  var _nakheel = false;
  var _holdings = false;
  var _otherCommunity = false;
  var _busy = false;
  var _vatUploading = false;
  final _vatFiles = <PartnerUploadedDocument>[];
  var _done = false;
  List<_Category> _categories = const [];

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  @override
  void dispose() {
    for (final controller in [
      _company,
      _license,
      _expiry,
      _vat,
      _years,
      _office,
      _contact,
      _email,
      _mobile,
      _whatsapp,
      _workers,
      _lead,
      _note,
      _serviceNote,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCategories() async {
    setState(() {
      _categoriesLoading = true;
      _categoriesError = null;
    });
    try {
      final data = await Get.find<ApiClient>().get(
        '/client/supplier/onboarding/service-categories',
      );
      if (!mounted) return;
      final rows = data is List ? data : const [];
      setState(() {
        _categories = [
          for (final item in rows)
            if (item is Map)
              _Category(
                (item['categoryId'] ?? '').toString(),
                catalogText(
                  _names(item['nameI18n']),
                  (item['categoryName'] ?? '').toString(),
                ),
                item['other'] == true || '${item['categoryId']}' == '0',
              ),
        ].where((item) => item.id.isNotEmpty).toList();
      });
    } catch (_) {
      if (mounted) {
        setState(() => _categoriesError = 'partner.categoriesFailed'.tr);
      }
    } finally {
      if (mounted) setState(() => _categoriesLoading = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || _done || _vatUploading) return;
    int? optionalNumber(TextEditingController controller) {
      final value = normalizeDigits(controller.text.trim());
      return value.isEmpty ? null : int.tryParse(value) ?? -1;
    }

    String time(TimeOfDay value) =>
        '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
    final otherService = _categories.any(
      (category) => category.other && _selected.contains(category.id),
    );
    final payload = <String, dynamic>{
      'supplierType': 1,
      'companyName': _company.text.trim(),
      'tradeLicenseNo': _license.text.trim(),
      'licenseExpiry': normalizeDigits(_expiry.text.trim()),
      'officeAddress': _office.text.trim(),
      'contactPerson': _contact.text.trim(),
      'emaarOnboarded': _emaar ? 1 : 0,
      'nakheelOnboarded': _nakheel ? 1 : 0,
      'dubaiHoldingsOnboarded': _holdings ? 1 : 0,
      'otherCommunityOnboarded': _otherCommunity ? 1 : 0,
      'applyRenmark': _otherCommunity ? _note.text.trim() : null,
      'vatTrn': _vat.text.trim().isEmpty ? null : _vat.text.trim(),
      'vatTrnFile': _vat.text.trim().isEmpty
          ? null
          : _vatFiles.map((file) => file.url).toList(),
      'mobile': normalizeDialedPhone(_mobile.text, _mobileDial),
      'whatsapp': normalizeDialedPhone(
        _same ? _mobile.text : _whatsapp.text,
        _same ? _mobileDial : _whatsappDial,
      ),
      'email': _email.text.trim(),
      'yearsInBusiness': optionalNumber(_years),
      'totalAvailableWorkers': optionalNumber(_workers),
      'minLeadTimeHours': optionalNumber(_lead),
      'workingHours': '${time(_start)}-${time(_end)}',
      'weekendService': _saturday || _sunday ? 1 : 0,
      'saturdayService': _saturday ? 1 : 0,
      'sundayService': _sunday ? 1 : 0,
      'publicHolidayService': _holiday ? 1 : 0,
      'emergencyService': _emergency == null
          ? null
          : _emergency!
          ? 1
          : 0,
      'wearUniform': _uniform == null
          ? null
          : _uniform!
          ? 1
          : 0,
      'expectedServiceCategoryIds': _selected.isEmpty
          ? null
          : [for (final id in _selected) int.tryParse(id) ?? id],
      'expectedServiceRemark':
          otherService && _serviceNote.text.trim().isNotEmpty
          ? _serviceNote.text.trim()
          : null,
    };
    final issue = partnerApplicationError(payload);
    if (issue != null) {
      showToast(issue.tr);
      return;
    }
    setState(() => _busy = true);
    try {
      await Get.find<ApiClient>().post(
        '/client/supplier/onboarding/submit',
        payload,
      );
      if (mounted) setState(() => _done = true);
    } on ApiException catch (error) {
      if (mounted) showToast(error.message);
    } catch (_) {
      if (mounted) showToast('partner.submitFailed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_done) {
      return Scaffold(
        appBar: AppBar(centerTitle: true, title: Text('partner.title'.tr)),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Text('partner.done'.tr, style: AppText.screen),
        ),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        centerTitle: true,
        title: Text('HourX', style: AppText.title.copyWith(fontSize: 20)),
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
        children: [
          Text(
            'partner.title'.tr,
            style: AppText.screen.copyWith(fontSize: 26),
          ),
          const SizedBox(height: 8),
          Text('partner.applicationLead'.tr, style: AppText.body),
          const SizedBox(height: 16),
          HourxField(controller: _company, label: 'partner.company'.tr),
          const SizedBox(height: 12),
          HourxField(controller: _license, label: 'partner.license'.tr),
          const SizedBox(height: 12),
          TextField(
            controller: _expiry,
            readOnly: true,
            onTap: _pickExpiry,
            decoration: InputDecoration(
              labelText: 'partner.expiry'.tr,
              hintText: 'YYYY-MM-DD',
              suffixIcon: const Icon(Icons.calendar_today_outlined),
            ),
          ),
          const SizedBox(height: 12),
          HourxField(controller: _office, label: 'partner.office'.tr),
          const SizedBox(height: 12),
          HourxField(controller: _contact, label: 'partner.contact'.tr),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('partner-vat'),
            controller: _vat,
            maxLength: 128,
            decoration: InputDecoration(labelText: 'partner.vat'.tr),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _vat,
            builder: (context, value, _) => value.text.trim().isEmpty
                ? const SizedBox.shrink()
                : _vatDocuments(),
          ),
          HourxField(controller: _years, label: 'partner.years'.tr),
          const SizedBox(height: 12),
          HourxField(controller: _email, label: 'partner.email'.tr),
          const SizedBox(height: 12),
          _phoneField(
            _mobile,
            'partner.mobile'.tr,
            _mobileDial,
            (value) => _mobileDial = value,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('partner.same'.tr),
            value: _same,
            onChanged: (value) => setState(() => _same = value),
          ),
          if (!_same) ...[
            _phoneField(
              _whatsapp,
              'partner.whatsapp'.tr,
              _whatsappDial,
              (value) => _whatsappDial = value,
            ),
            const SizedBox(height: 12),
          ],
          HourxField(controller: _workers, label: 'partner.workers'.tr),
          const SizedBox(height: 12),
          HourxField(controller: _lead, label: 'partner.leadTime'.tr),
          const SizedBox(height: 16),
          Text('partner.services'.tr, style: AppText.label),
          if (_categoriesLoading) const LinearProgressIndicator(),
          if (_categoriesError != null) ...[
            Text(
              _categoriesError!,
              style: AppText.body.copyWith(color: AppColors.danger),
            ),
            TextButton(
              onPressed: _categoriesLoading ? null : _loadCategories,
              child: Text('common.retry'.tr),
            ),
          ],
          Wrap(
            spacing: 8,
            children: [
              for (final category in _categories)
                FilterChip(
                  label: Text(category.label),
                  selected: _selected.contains(category.id),
                  onSelected: (value) {
                    setState(() {
                      if (value) {
                        _selected.add(category.id);
                      } else {
                        _selected.remove(category.id);
                      }
                    });
                  },
                ),
            ],
          ),
          if (_categories.any(
            (category) => category.other && _selected.contains(category.id),
          ))
            HourxField(
              controller: _serviceNote,
              label: 'partner.serviceNote'.tr,
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('partner.workStart'.tr),
            trailing: Text(_start.format(context)),
            onTap: () => _pickTime(true),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('partner.workEnd'.tr),
            trailing: Text(_end.format(context)),
            onTap: () => _pickTime(false),
          ),
          _bit('partner.sat'.tr, _saturday, (value) => _saturday = value),
          _bit('partner.sun'.tr, _sunday, (value) => _sunday = value),
          _bit('partner.holiday'.tr, _holiday, (value) => _holiday = value),
          _requiredBit(
            'partner.emergency'.tr,
            _emergency,
            (value) => _emergency = value,
          ),
          _requiredBit(
            'partner.uniform'.tr,
            _uniform,
            (value) => _uniform = value,
          ),
          _bit('Emaar', _emaar, (value) => _emaar = value),
          _bit('Nakheel', _nakheel, (value) => _nakheel = value),
          _bit('Dubai Holdings', _holdings, (value) => _holdings = value),
          _bit(
            'addr.other'.tr,
            _otherCommunity,
            (value) => _otherCommunity = value,
          ),
          if (_otherCommunity)
            HourxField(controller: _note, label: 'partner.communityNote'.tr),
          const SizedBox(height: 16),
          HourxButton(
            label: 'partner.submit'.tr,
            busy: _busy,
            onPressed: _vatUploading ? null : _submit,
          ),
        ],
      ),
    );
  }

  Widget _vatDocuments() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('partner.vatCertificate'.tr, style: AppText.label),
          const SizedBox(height: 6),
          Text('partner.documentHint'.tr, style: AppText.body),
          for (var index = 0; index < _vatFiles.length; index++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.description_outlined),
              title: Text(_vatFiles[index].name),
              trailing: IconButton(
                tooltip: 'partner.removeDocument'.tr,
                onPressed: _busy || _vatUploading
                    ? null
                    : () => setState(() => _vatFiles.removeAt(index)),
                icon: const Icon(Icons.close),
              ),
            ),
          OutlinedButton.icon(
            key: const ValueKey('partner-vat-upload'),
            onPressed: _busy || _vatUploading ? null : _pickVatFiles,
            icon: _vatUploading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_file_outlined),
            label: Text(
              (_vatUploading
                      ? 'partner.uploadingDocument'
                      : 'partner.addDocument')
                  .tr,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickVatFiles() async {
    if (_busy || _vatUploading) return;
    setState(() => _vatUploading = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      );
      if (!mounted || files.isEmpty) return;
      if (_vatFiles.length + files.length > partnerDocumentLimit) {
        showToast('partner.documentLimit'.tr);
        return;
      }
      final prepared = <({PlatformFile file, int size})>[];
      for (final file in files) {
        final size = file.lengthSync() ?? await file.length();
        if (!mounted) return;
        final issue = partnerDocumentError(file.name, size);
        if (issue != null) {
          showToast(issue.tr);
          return;
        }
        prepared.add((file: file, size: size!));
      }
      for (final picked in prepared) {
        final document = await uploadPartnerDocument(
          Get.find<ApiClient>(),
          picked.file,
          picked.size,
        );
        if (!mounted) return;
        setState(() => _vatFiles.add(document));
      }
    } on ApiException catch (error) {
      if (mounted) showToast(error.message.tr);
    } catch (_) {
      if (mounted) showToast('partner.documentUploadFailed'.tr);
    } finally {
      if (mounted) setState(() => _vatUploading = false);
    }
  }

  Future<void> _pickExpiry() async {
    final today = DateTime.now();
    final first = DateTime(
      today.year,
      today.month,
      today.day,
    ).add(const Duration(days: 1));
    final current = DateTime.tryParse(_expiry.text);
    final picked = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: DateTime(today.year + 30),
      initialDate: current != null && !current.isBefore(first)
          ? current
          : first,
    );
    if (picked != null && mounted) {
      _expiry.text =
          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    }
  }

  Future<void> _pickTime(bool start) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: start ? _start : _end,
    );
    if (picked != null && mounted) {
      setState(() {
        if (start) {
          _start = picked;
        } else {
          _end = picked;
        }
      });
    }
  }

  Widget _phoneField(
    TextEditingController controller,
    String label,
    String dial,
    ValueChanged<String> change,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: AppText.label),
      const SizedBox(height: 8),
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AuthDialCode(
              value: dial,
              codes: const ['+971', '+966', '+1', '+44', '+91', '+86'],
              onChanged: (value) {
                if (value != null) setState(() => change(value));
              },
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: ValueKey('partner-phone-$label'),
                controller: controller,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.phone,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _requiredBit(String label, bool? value, ValueChanged<bool> change) =>
      Padding(
        key: ValueKey('partner-choice-$label'),
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppText.label),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text('partner.yes'.tr),
                  selected: value == true,
                  onSelected: (_) => setState(() => change(true)),
                ),
                ChoiceChip(
                  label: Text('partner.no'.tr),
                  selected: value == false,
                  onSelected: (_) => setState(() => change(false)),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _bit(String label, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      value: value,
      onChanged: (next) => setState(() => onChanged(next)),
    );
  }
}

Map<String, String> _names(dynamic value) {
  if (value is! Map) return const {};
  return {
    for (final entry in value.entries)
      if (entry.value is String) entry.key.toString(): entry.value as String,
  };
}
