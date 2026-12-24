/// Mirrors the active C/H5 enrollment rules, without depending on widget state.
String? partnerApplicationError(Map<String, dynamic> fields, {DateTime? now}) {
  final type = fields['supplierType'] ?? 1;
  if (type != 1 && type != 2) return 'partner.required';
  final individual = type == 2;
  final todayValue = now ?? DateTime.now();
  final today = DateTime(todayValue.year, todayValue.month, todayValue.day);
  if (individual) {
    for (final name in ['fullName', 'nationality', 'residentialCity']) {
      final value = '${fields[name] ?? ''}'.trim();
      final maxLength = name == 'fullName' ? 255 : 64;
      if (value.isEmpty || value.length > maxLength) return 'partner.required';
    }
    final birth = _applicationDate(fields['dateOfBirth']);
    if (birth == null || birth.isAfter(today)) return 'partner.birthInvalid';
  } else {
    for (final name in [
      'companyName',
      'tradeLicenseNo',
      'officeAddress',
      'contactPerson',
    ]) {
      if ('${fields[name] ?? ''}'.trim().isEmpty) return 'partner.required';
    }
    final expiry = _applicationDate(fields['licenseExpiry']);
    if (expiry == null || !expiry.isAfter(today)) {
      return 'partner.licenseInvalid';
    }
  }
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
      .hasMatch('${fields['email'] ?? ''}')) {
    return 'reg.needEmail';
  }
  for (final name in ['mobile', 'whatsapp']) {
    if (!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch('${fields[name] ?? ''}')) {
      return 'reg.needPhone';
    }
  }
  final trn = '${fields['vatTrn'] ?? ''}'.trim();
  if (trn.length > 128) return 'partner.required';
  if (trn.isNotEmpty) {
    final documents = fields['vatTrnFile'];
    if (documents is! List || documents.isEmpty) {
      return 'partner.vatFileRequired';
    }
    if (documents.length > 20 ||
        documents.any((item) => item is! String || item.trim().isEmpty)) {
      return 'partner.documentLimit';
    }
  }
  for (final name in [
    'yearsInBusiness',
    if (!individual) 'totalAvailableWorkers',
    'minLeadTimeHours',
  ]) {
    final value = fields[name];
    if (value != null && (value is! int || value < 0)) {
      return 'partner.invalidNumber';
    }
  }
  if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d-([01]\d|2[0-3]):[0-5]\d$')
      .hasMatch('${fields['workingHours'] ?? ''}')) {
    return 'partner.required';
  }
  for (final name in [
    'saturdayService',
    'sundayService',
    'publicHolidayService',
    'emergencyService',
    'wearUniform',
  ]) {
    if (fields[name] != 0 && fields[name] != 1) return 'partner.required';
  }
  if (!individual &&
      fields['otherCommunityOnboarded'] == 1 &&
      '${fields['applyRenmark'] ?? ''}'.trim().isEmpty) {
    return 'partner.communityNote';
  }
  for (final name in [
    if (!individual) 'applyRenmark',
    'expectedServiceRemark',
  ]) {
    if ('${fields[name] ?? ''}'.length > 512) return 'partner.required';
  }
  return null;
}

DateTime? _applicationDate(dynamic value) {
  final parts = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch('$value');
  if (parts == null) return null;
  final year = int.parse(parts[1]!);
  final month = int.parse(parts[2]!);
  final day = int.parse(parts[3]!);
  if (year < 1) return null;
  final date = DateTime(year, month, day);
  return date.year == year && date.month == month && date.day == day
      ? date
      : null;
}
