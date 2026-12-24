import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';

/// Identity is taken from product dictionaries, never inferred across services
/// from translated labels alone.
class PackageSpecPart {
  const PackageSpecPart({
    required this.typeKey,
    required this.typeLabel,
    required this.valueKey,
    required this.valueLabel,
    this.typeId,
    this.valueId,
  });
  final String typeKey;
  final String typeLabel;
  final String valueKey;
  final String valueLabel;
  final String? typeId;
  final String? valueId;
}

class PackageSku {
  const PackageSku(this.id, this.label, {this.parts = const []});
  final String id;
  final String label;
  final List<PackageSpecPart> parts;
}

class PackageSpecItem {
  const PackageSpecItem(this.id, this.choices);
  final String id;
  final List<PackageSku> choices;
}

class PackageSharedSpec {
  const PackageSharedSpec({
    required this.id,
    required this.label,
    required this.itemIds,
    required this.options,
  });
  final String id;
  final String label;
  final List<String> itemIds;
  final List<({String id, String label})> options;
}

PackageSpecPart? _part(PackageSku? choice, String type) =>
    choice?.parts.where((part) => part.typeKey == type).firstOrNull;

String? packagePositiveId(dynamic value) {
  final text = value?.toString().trim() ?? '';
  final number = int.tryParse(text);
  return RegExp(r'^[1-9]\d*$').hasMatch(text) &&
          number != null &&
          number <= 9007199254740991
      ? text
      : null;
}

Map<String, String>? _solve(
  List<PackageSpecItem> items,
  List<PackageSharedSpec> definitions,
  Map<String, String> current,
  Map<String, String> constraints,
  bool preserveLocal,
) {
  final related = items
      .where(
        (item) => definitions.any((group) => group.itemIds.contains(item.id)),
      )
      .toList();
  final candidates = <String, List<PackageSku>>{};
  for (final item in related) {
    final groups = definitions
        .where((group) => group.itemIds.contains(item.id))
        .toList();
    final sharedKeys = groups.map((group) => group.id).toSet();
    final selected = item.choices
        .where((choice) => choice.id == current[item.id])
        .firstOrNull;
    final local = preserveLocal
        ? selected?.parts.where((part) => !sharedKeys.contains(part.typeKey)) ??
              const <PackageSpecPart>[]
        : const <PackageSpecPart>[];
    final choices = item.choices.where((choice) {
      return local.every(
            (part) => _part(choice, part.typeKey)?.valueKey == part.valueKey,
          ) &&
          groups.every((group) {
            final value = _part(choice, group.id)?.valueKey;
            return group.options.any((option) => option.id == value) &&
                (constraints[group.id] == null ||
                    constraints[group.id] == value);
          });
    }).toList();
    choices.sort(
      (a, b) => (b.id == current[item.id] ? 1 : 0).compareTo(
        a.id == current[item.id] ? 1 : 0,
      ),
    );
    final seen = <String>{};
    candidates[item.id] = choices.where((choice) {
      final tuple = groups
          .map((group) => _part(choice, group.id)?.valueKey)
          .join('|');
      return seen.add(tuple);
    }).toList();
  }
  Map<String, String>? search(
    List<PackageSpecItem> remaining,
    Map<String, String> values,
    Map<String, String> result,
  ) {
    if (remaining.isEmpty) return result;
    final rows = remaining.map((item) {
      final groups = definitions
          .where((group) => group.itemIds.contains(item.id))
          .toList();
      final choices = (candidates[item.id] ?? const <PackageSku>[])
          .where(
            (choice) => groups.every(
              (group) =>
                  values[group.id] == null ||
                  _part(choice, group.id)?.valueKey == values[group.id],
            ),
          )
          .toList();
      return (item: item, groups: groups, choices: choices);
    }).toList()..sort((a, b) => a.choices.length.compareTo(b.choices.length));
    final row = rows.first;
    for (final choice in row.choices) {
      final next = search(
        remaining.where((item) => item.id != row.item.id).toList(),
        {
          ...values,
          for (final group in row.groups)
            group.id: _part(choice, group.id)!.valueKey,
        },
        {...result, row.item.id: choice.id},
      );
      if (next != null) return next;
    }
    return null;
  }

  return search(related, constraints, {...current});
}

List<PackageSharedSpec> findPackageSharedSpecs(List<PackageSpecItem> items) {
  final typeIds = {
    for (final item in items)
      for (final choice in item.choices)
        for (final part in choice.parts)
          if (packagePositiveId(part.typeId) != null &&
              packagePositiveId(part.valueId) != null)
            part.typeId!,
  };
  final candidates = <PackageSharedSpec>[];
  for (final typeId in typeIds) {
    final complete = items.where((item) {
      return item.choices.isNotEmpty &&
          item.choices.every((choice) {
            final parts = choice.parts
                .where((part) => part.typeId == typeId)
                .toList();
            return parts.length == 1 &&
                packagePositiveId(parts.single.valueId) != null;
          });
    }).toList();
    if (complete.length < 2) continue;
    final first = complete.first.choices
        .expand((choice) => choice.parts.where((part) => part.typeId == typeId))
        .toList();
    final values = first.map((part) => part.valueId).toSet();
    if (!complete.every((item) {
      final set = item.choices
          .expand(
            (choice) => choice.parts.where((part) => part.typeId == typeId),
          )
          .map((part) => part.valueId)
          .toSet();
      return set.length == values.length && set.containsAll(values);
    })) {
      continue;
    }
    final seen = <String>{};
    candidates.add(
      PackageSharedSpec(
        id: first.first.typeKey,
        label: first.first.typeLabel,
        itemIds: complete.map((item) => item.id).toList(),
        options: [
          for (final part in first)
            if (seen.add(part.valueKey))
              (id: part.valueKey, label: part.valueLabel),
        ],
      ),
    );
  }
  final pending = [...candidates];
  final result = <PackageSharedSpec>[];
  while (pending.isNotEmpty) {
    final component = [pending.removeAt(0)];
    final itemIds = component.first.itemIds.toSet();
    var expanded = true;
    while (expanded) {
      expanded = false;
      for (var index = pending.length - 1; index >= 0; index--) {
        if (!pending[index].itemIds.any(itemIds.contains)) continue;
        final group = pending.removeAt(index);
        component.add(group);
        itemIds.addAll(group.itemIds);
        expanded = true;
      }
    }
    if (_solve(items, component, {}, {}, false) != null) {
      result.addAll(component);
    }
  }
  return result;
}

Map<String, String>? resolvePackageSharedSpecs(
  List<PackageSpecItem> items,
  List<PackageSharedSpec> definitions,
  Map<String, String> current, {
  Map<String, String> patch = const {},
  bool preserveLocal = true,
}) {
  if (patch.entries.any(
    (entry) => !definitions.any(
      (group) =>
          group.id == entry.key &&
          group.options.any((option) => option.id == entry.value),
    ),
  )) {
    return null;
  }
  final constraints = <String, String>{};
  if (preserveLocal) {
    for (final group in definitions) {
      final values = group.itemIds.map((id) {
        final item = items.where((item) => item.id == id).firstOrNull;
        final choice = item?.choices
            .where((choice) => choice.id == current[id])
            .firstOrNull;
        return _part(choice, group.id)?.valueKey;
      }).toList();
      if (values.isNotEmpty &&
          values.first != null &&
          values.every((value) => value == values.first)) {
        constraints[group.id] = values.first!;
      }
    }
  }
  return _solve(items, definitions, current, {
    ...constraints,
    ...patch,
  }, preserveLocal);
}

/// Compatibility with older package endpoints that omitted spec IDs. Only an
/// unambiguous match in this service's own authoritative bindings may hydrate.
Future<Map<String, dynamic>> hydratePackageSpecIds(
  Map<String, dynamic> card,
  ApiClient client,
) async {
  bool needs(Map<String, dynamic> item) =>
      item['bindType']?.toString() != '2' &&
      packagePositiveId(item['spuId']) != null &&
      mapList(item['skuOptions']).any(
        (option) => mapList(option['specI18n']).any(
          (part) =>
              packagePositiveId(part['specTypeId']) == null ||
              packagePositiveId(part['specValueId']) == null,
        ),
      );
  final pending = <String, Future<Map<String, dynamic>>>{};
  for (final item in mapList(card['items'])) {
    if (!needs(item)) continue;
    final id = '${item['spuId']}';
    pending.putIfAbsent(id, () async {
      try {
        final result = await client.get('/client/product/detail/$id');
        if (result is! Map) return {};
        final data = result.cast<String, dynamic>();
        return packagePositiveId(data['id']) != null && '${data['id']}' != id
            ? {}
            : data;
      } catch (_) {
        return {};
      }
    });
  }
  final items = <Map<String, dynamic>>[];
  for (final item in mapList(card['items'])) {
    final request = pending['${item['spuId']}'];
    if (!needs(item) || request == null) {
      items.add(item);
      continue;
    }
    final metadata = await request;
    items.add({
      ...item,
      'skuOptions': [
        for (final option in mapList(item['skuOptions']))
          {
            ...option,
            'specI18n': [
              for (final part in mapList(option['specI18n']))
                _hydratePart(part, metadata),
            ],
          },
      ],
    });
  }
  return {...card, 'items': items};
}

Map<String, dynamic> _hydratePart(
  Map<String, dynamic> part,
  Map<String, dynamic> metadata,
) {
  if (packagePositiveId(part['specTypeId']) != null &&
      packagePositiveId(part['specValueId']) != null) {
    return part;
  }
  final types = <String, Set<String>>{};
  for (final binding in mapList(metadata['specBindings'])) {
    final id = packagePositiveId(binding['specTypeId']);
    if (id == null) continue;
    types
        .putIfAbsent(id, () => {})
        .addAll(
          (binding['specValueIds'] is List
                  ? binding['specValueIds'] as List
                  : const [])
              .map(packagePositiveId)
              .whereType<String>(),
        );
  }
  final typeNames = metadata['specTypeNameI18n'];
  final valueNames = metadata['specValueNameI18n'];
  final matches = types.entries
      .where(
        (entry) =>
            (packagePositiveId(part['specTypeId']) != null
                ? entry.key == '${part['specTypeId']}'
                : _sameNames(
                    part['specTypeNameI18n'],
                    typeNames is Map ? typeNames[entry.key] : null,
                  )) &&
            (packagePositiveId(part['specValueId']) == null ||
                entry.value.contains('${part['specValueId']}')),
      )
      .toList();
  if (matches.length != 1) return part;
  final match = matches.single;
  final values = match.value
      .where(
        (id) => packagePositiveId(part['specValueId']) != null
            ? id == '${part['specValueId']}'
            : _sameNames(
                part['specValueNameI18n'],
                valueNames is Map ? valueNames[id] : null,
              ),
      )
      .toList();
  return values.length == 1
      ? {...part, 'specTypeId': match.key, 'specValueId': values.single}
      : part;
}

bool _sameNames(dynamic left, dynamic right) {
  Map<String, String> names(dynamic value) => value is Map
      ? {
          for (final entry in value.entries)
            if (RegExp(
                  r'^[a-z]{2,3}(?:[-_][a-z0-9]{2,8})*$',
                  caseSensitive: false,
                ).hasMatch('${entry.key}') &&
                entry.value is String &&
                (entry.value as String).trim().isNotEmpty)
              '${entry.key}'.toLowerCase().replaceAll('_', '-'):
                  (entry.value as String).trim(),
        }
      : {};
  final a = names(left), b = names(right);
  final common = a.keys.where(b.containsKey);
  return common.isNotEmpty && common.every((key) => a[key] == b[key]);
}
