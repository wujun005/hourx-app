import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';

class AddressListPage extends StatefulWidget {
  const AddressListPage({super.key});

  @override
  State<AddressListPage> createState() => _AddressListPageState();
}

class _AddressListPageState extends State<AddressListPage> {
  @override
  void initState() {
    super.initState();
    Get.find<AddressBook>().ensureFresh();
  }

  @override
  Widget build(BuildContext context) {
    final book = Get.find<AddressBook>();
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        backgroundColor: AppColors.paper,
        actions: [
          TextButton(
            onPressed: () => Get.toNamed(AppRoutes.addressForm),
            child: Text('addr.add'.tr),
          ),
        ],
      ),
      body: Obx(() {
        final items = book.saved.toList(growable: false);
        final selected = book.selectedId.value;
        return RefreshIndicator(
          onRefresh: book.syncRemote,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: [
              Text('addr.yours'.tr, style: AppText.screen),
              const SizedBox(height: 6),
              Text('addr.choose'.tr, style: AppText.body),
              const SizedBox(height: 18),
              if (book.loading.value) const LinearProgressIndicator(),
              if (book.error.value != null)
                Text(
                  book.error.value!,
                  style: AppText.body.copyWith(color: AppColors.danger),
                ),
              if (items.isEmpty && !book.loading.value)
                Text('addr.empty'.tr, style: AppText.body)
              else
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      color: AppColors.paper,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: item.id == selected
                              ? AppColors.ink
                              : AppColors.line,
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsetsDirectional.only(
                          start: 16,
                          end: 4,
                        ),
                        minLeadingWidth: 24,
                        horizontalTitleGap: 8,
                        leading: Icon(
                          item.id == selected
                              ? Icons.check_circle
                              : Icons.circle_outlined,
                          color: AppColors.ink,
                        ),
                        title: Text(item.title, style: AppText.label),
                        subtitle: Text(item.line, style: AppText.body),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              onPressed: () => Get.toNamed(
                                AppRoutes.addressForm,
                                arguments: item,
                              ),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              onPressed: book.deleting.contains(item.id)
                                  ? null
                                  : () => _confirmAddressRemoval(
                                      context,
                                      item.id,
                                    ),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                        onTap: () => book.select(item.id),
                      ),
                    ),
                  ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Get.toNamed(AppRoutes.addressForm),
                icon: const Icon(Icons.add),
                label: Text('confirm.addAddress'.tr),
              ),
              const SizedBox(height: 16),
              HourxButton(
                label: 'addr.use'.tr,
                onPressed: items.isEmpty ? null : () => Get.back(),
              ),
            ],
          ),
        );
      }),
    );
  }
}

Future<void> _confirmAddressRemoval(BuildContext context, String id) async {
  final auth = Get.find<AuthController>();
  final revision = auth.revision;
  final approved = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text('addr.deleteTitle'.tr),
      content: Text('addr.deleteBody'.tr),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text('addr.cancel'.tr),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text('addr.delete'.tr),
        ),
      ],
    ),
  );
  if (approved != true || !context.mounted || revision != auth.revision) return;
  try {
    await Get.find<AddressBook>().remove(id);
  } on ApiException catch (exception) {
    if (context.mounted) showToast(exception.message);
  } catch (_) {
    if (context.mounted) showToast('addr.deleteFailed'.tr);
  }
}

/// The same saved contacts shown in the H5 account accordion.
class SavedAddressesPanel extends StatefulWidget {
  const SavedAddressesPanel({super.key});

  @override
  State<SavedAddressesPanel> createState() => _SavedAddressesPanelState();
}

class _SavedAddressesPanelState extends State<SavedAddressesPanel> {
  @override
  void initState() {
    super.initState();
    Get.find<AddressBook>().ensureFresh();
  }

  @override
  Widget build(BuildContext context) {
    final book = Get.find<AddressBook>();
    return Obx(() {
      final items = book.saved.toList(growable: false);
      final selected = book.selectedId.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                'addr.managerTitle'.tr,
                style: AppText.title.copyWith(fontSize: 17),
              ),
              FilledButton.icon(
                onPressed: () => Get.toNamed(AppRoutes.addressForm),
                icon: const Icon(Icons.add, size: 17),
                label: Text('addr.add'.tr),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
          Text(
            'addr.managerLead'.tr,
            style: AppText.body.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 12),
          if (book.loading.value)
            const LinearProgressIndicator()
          else if (book.error.value case final error?) ...[
            Text(error, style: AppText.body.copyWith(color: AppColors.danger)),
            TextButton(
              onPressed: book.syncRemote,
              child: Text('common.retry'.tr),
            ),
          ] else if (items.isEmpty)
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.line),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(
                      'addr.managerEmpty'.tr,
                      style: AppText.label,
                      textAlign: TextAlign.center,
                    ),
                    Text(
                      'addr.managerEmptyHelp'.tr,
                      style: AppText.body.copyWith(fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.paper,
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _AddressChip(
                            label: 'addr.${item.category}'.tr,
                            color: const Color(0xFF1769C2),
                            surface: const Color(0xFFEFF6FF),
                          ),
                          if (selected == item.id)
                            _AddressChip(
                              label: 'account.default'.tr,
                              color: AppColors.success,
                              surface: AppColors.successSoft,
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(item.contactName, style: AppText.label),
                      if (item.phoneLabel.isNotEmpty)
                        Text(
                          item.phoneLabel,
                          style: AppText.body.copyWith(fontSize: 13),
                        ),
                      Text(
                        item.formattedLine,
                        style: AppText.body.copyWith(
                          fontSize: 13,
                          color: AppColors.ink,
                        ),
                      ),
                      if (item.access.isNotEmpty)
                        Text(
                          item.access,
                          style: AppText.body.copyWith(fontSize: 12),
                        ),
                      const SizedBox(height: 12),
                      const Divider(),
                      const SizedBox(height: 12),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: () => Get.toNamed(
                                AppRoutes.addressForm,
                                arguments: item,
                              ),
                              child: Text('account.edit'.tr),
                            ),
                            OutlinedButton(
                              onPressed: book.deleting.contains(item.id)
                                  ? null
                                  : () => _confirmAddressRemoval(
                                      context,
                                      item.id,
                                    ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.danger,
                              ),
                              child: Text('addr.delete'.tr),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          TextButton(
            onPressed: () => Get.toNamed(AppRoutes.addresses),
            child: Text(
              'account.manageAddresses'.tr,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    });
  }
}

class _AddressChip extends StatelessWidget {
  const _AddressChip({
    required this.label,
    required this.color,
    required this.surface,
  });

  final String label;
  final Color color;
  final Color surface;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(
        label,
        style: AppText.label.copyWith(color: color, fontSize: 10),
      ),
    ),
  );
}
