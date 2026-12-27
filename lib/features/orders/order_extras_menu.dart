import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/orders/order_addons.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

const _warmCanvas = AppColors.canvas;

String _money(int cents) => 'AED ${(cents / 100).toStringAsFixed(2)}';

class OrderExtrasMenu extends StatelessWidget {
  const OrderExtrasMenu({
    super.key,
    required this.order,
    required this.raw,
    required this.groups,
    required this.quantities,
    required this.search,
    required this.selectedGroup,
    required this.onGroupChanged,
    required this.onSearch,
    required this.onQuantity,
    required this.onReset,
    this.locked = false,
    this.error,
    this.onRetry,
  });
  final RemoteOrder order;
  final Map<String, dynamic> raw;
  final List<AddonGroup> groups;
  final Map<String, int> quantities;
  final TextEditingController search;
  final String? selectedGroup;
  final ValueChanged<String?> onGroupChanged;
  final ValueChanged<String> onSearch;
  final void Function(String, int) onQuantity;
  final VoidCallback onReset;
  final bool locked;
  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final query = search.text.trim().toLowerCase();
    final categories = {
      for (final group in groups)
        if (group.label.trim().isNotEmpty && group.label != group.id)
          group.id: group.label,
    };
    final filter =
        categories.length > 1 && categories.containsKey(selectedGroup)
        ? selectedGroup
        : null;
    final visible = [
      for (final group in groups)
        if (filter == null || group.id == filter)
          for (final option in group.options)
            if (query.isEmpty || option.label.toLowerCase().contains(query))
              (group, option),
    ];
    final included = bookingOptionLabels(raw, addOns: true);
    final heroTitle = 'extras.heroTitle'.tr;
    final moduleTitle = '${raw['attachModuleTitle'] ?? ''}'.trim();
    final description = '${raw['attachModuleDesc'] ?? ''}'.trim();
    final showDescription =
        description.isNotEmpty && description != 'extras.heroLead'.tr;
    return ListView(
      key: const ValueKey('extras-menu-scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Text(
          heroTitle,
          style: AppText.screen.copyWith(fontSize: 28, height: 1.25),
        ),
        const SizedBox(height: 6),
        Text('extras.heroLead'.tr, style: AppText.body),
        const SizedBox(height: 16),
        _BookingContext(order: order),
        if (included.isNotEmpty) ...[
          const SizedBox(height: 8),
          _PurchasedExtras(raw: raw, count: included.length),
        ],
        const SizedBox(height: 15),
        const _Progress(),
        const SizedBox(height: 22),
        if (moduleTitle.isNotEmpty && moduleTitle != heroTitle)
          Padding(
            padding: EdgeInsets.only(bottom: showDescription ? 5 : 12),
            child: Text(
              moduleTitle,
              style: AppText.label.copyWith(fontSize: 15),
            ),
          ),
        if (showDescription)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(description, style: AppText.body),
          ),
        if (groups.isNotEmpty) ...[
          if (categories.length > 1)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final category in <String?, String>{
                  null: 'extras.allItems'.tr,
                  ...categories,
                }.entries)
                  ChoiceChip(
                    label: Text(category.value, textAlign: TextAlign.center),
                    showCheckmark: false,
                    selected: category.key == filter,
                    selectedColor: AppColors.ink,
                    labelStyle: AppText.label.copyWith(
                      color: category.key == filter
                          ? AppColors.paper
                          : AppColors.ink,
                    ),
                    onSelected: locked
                        ? null
                        : (selected) =>
                              onGroupChanged(selected ? category.key : null),
                  ),
              ],
            )
          else
            Text(
              'extras.allItems'.tr,
              style: AppText.label.copyWith(fontSize: 16),
            ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('extras-search'),
            controller: search,
            enabled: !locked,
            onChanged: onSearch,
            style: AppText.body.copyWith(color: AppColors.ink, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'extras.search'.tr,
              prefixIcon: const Icon(Icons.search, size: 21),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'extras.clearSearch'.tr,
                      onPressed: locked
                          ? null
                          : () {
                              search.clear();
                              onSearch('');
                            },
                      icon: const Icon(Icons.close, size: 18),
                    ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: const BorderSide(color: AppColors.line),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (error != null) ...[
          _MenuNotice(text: error!, error: true),
          if (groups.isEmpty && onRetry != null)
            TextButton(onPressed: onRetry, child: Text('common.retry'.tr)),
          const SizedBox(height: 12),
        ],
        if (groups.isEmpty && error == null)
          _MenuNotice(text: 'extras.empty'.tr),
        if (groups.isNotEmpty && visible.isEmpty) ...[
          _MenuNotice(text: 'extras.noMatches'.tr),
          TextButton(
            onPressed: locked ? null : onReset,
            child: Text('extras.resetSearch'.tr),
          ),
        ],
        for (final (group, option) in visible)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _OptionCard(
              group: group,
              option: option,
              quantity: quantities[option.id] ?? 0,
              locked: locked,
              onQuantity: (quantity) => onQuantity(option.id, quantity),
            ),
          ),
      ],
    );
  }
}

class OrderExtrasBasket extends StatelessWidget {
  const OrderExtrasBasket({
    super.key,
    required this.lines,
    required this.onReview,
    this.busy = false,
    this.enabled = true,
  });
  final List<OrderAddonCharge> lines;
  final VoidCallback onReview;
  final bool busy;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    final count = lines.fold(0, (sum, line) => sum + line.quantity);
    final total = lines.fold(0, (sum, line) => sum + line.totalCents);
    final compact =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(16) > 19;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.line)),
        boxShadow: [
          BoxShadow(
            color: Color(0x080B223E),
            blurRadius: 15,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              if (!compact) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.mintSoft,
                  ),
                  child: const Icon(
                    Icons.shopping_bag_outlined,
                    color: AppColors.mintInk,
                    size: 23,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'extras.selectedCount'.trParams({'count': '$count'}),
                      key: const ValueKey('extras-basket-count'),
                      style: AppText.body.copyWith(fontSize: 10),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _money(total),
                      key: const ValueKey('extras-basket-total'),
                      textDirection: TextDirection.ltr,
                      style: AppText.label.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 142),
                child: ElevatedButton(
                  key: const ValueKey('extras-open-review'),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 46),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: AppText.label.copyWith(fontSize: 12),
                  ),
                  onPressed: !enabled || lines.isEmpty || total < 1 || busy
                      ? null
                      : onReview,
                  child: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'extras.reviewAction'.tr,
                          textAlign: TextAlign.center,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OrderExtrasReview extends StatefulWidget {
  const OrderExtrasReview({
    super.key,
    required this.groups,
    required this.quantities,
    required this.onQuantity,
    required this.onConfirm,
  });
  final List<AddonGroup> groups;
  final Map<String, int> quantities;
  final void Function(String, int) onQuantity;
  final VoidCallback onConfirm;
  @override
  State<OrderExtrasReview> createState() => _OrderExtrasReviewState();
}

class _OrderExtrasReviewState extends State<OrderExtrasReview> {
  void _change(String id, int quantity) {
    widget.onQuantity(id, quantity);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lines = orderAddonCharges(widget.groups, widget.quantities);
    final subtotal = lines.fold(0, (sum, line) => sum + line.subtotalCents);
    final tax = lines.fold(0, (sum, line) => sum + line.taxCents);
    final compact =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 17;
    return FractionallySizedBox(
      heightFactor: compact || lines.length > 2 ? .88 : .72,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 4, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'extras.review'.tr,
                    style: AppText.title.copyWith(fontSize: 20),
                  ),
                ),
                IconButton(
                  key: const ValueKey('extras-review-close'),
                  tooltip: 'extras.closeReview'.tr,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, size: 22),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
              children: [
                Text(
                  'extras.onlyNewCharges'.tr,
                  style: AppText.body.copyWith(fontSize: 12),
                ),
                const SizedBox(height: 20),
                if (lines.isEmpty) _MenuNotice(text: 'extras.selectOne'.tr),
                for (final line in lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        HourxAmountRow(
                          label: '${line.option.label} × ${line.quantity}',
                          amount: _money(line.totalCents),
                          labelStyle: AppText.label.copyWith(fontSize: 14),
                          amountStyle: AppText.label.copyWith(fontSize: 14),
                        ),
                        const SizedBox(height: 7),
                        OverflowBar(
                          alignment: MainAxisAlignment.spaceBetween,
                          overflowAlignment: OverflowBarAlignment.end,
                          spacing: 6,
                          overflowSpacing: 4,
                          children: [
                            Text(
                              '${'extras.includesVat'.tr}${line.option.unitLabel.isEmpty ? '' : ' · ${line.quantity} × ${line.option.unitLabel}'}',
                              style: AppText.body.copyWith(fontSize: 11),
                            ),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                TextButton(
                                  key: ValueKey(
                                    'review-remove-${line.option.id}',
                                  ),
                                  onPressed: () => _change(line.option.id, 0),
                                  child: Text(
                                    'extras.remove'.tr,
                                    style: AppText.body.copyWith(fontSize: 11),
                                  ),
                                ),
                                _QuantityStepper(
                                  id: line.option.id,
                                  prefix: 'review-',
                                  quantity: line.quantity,
                                  onChanged: (quantity) =>
                                      _change(line.option.id, quantity),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const Divider(height: 22),
                      ],
                    ),
                  ),
                _ReceiptMoney(label: 'confirm.subtotal'.tr, cents: subtotal),
                _ReceiptMoney(label: 'flow.vat'.tr, cents: tax),
                const Divider(height: 24),
                _ReceiptMoney(
                  label: 'extras.newTotal'.tr,
                  cents: subtotal + tax,
                  strong: true,
                ),
                const SizedBox(height: 16),
                Text(
                  (lines.isNotEmpty && subtotal + tax < minimumChargeFils
                          ? 'extras.minAmount'
                          : 'extras.paymentNote')
                      .tr,
                  style: AppText.body.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const ValueKey('extras-confirm-pay'),
                  onPressed: lines.isEmpty || subtotal + tax < minimumChargeFils
                      ? null
                      : widget.onConfirm,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 15,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: AppText.label.copyWith(fontSize: 14),
                  ),
                  child: Text(
                    'extras.confirmPay'.tr,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BookingContext extends StatelessWidget {
  const _BookingContext({required this.order});
  final RemoteOrder order;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.line),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppColors.mintSoft,
            borderRadius: BorderRadius.circular(11),
          ),
          child: const Icon(
            Icons.home_repair_service_outlined,
            color: AppColors.mintInk,
            size: 23,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(order.title, style: AppText.label.copyWith(fontSize: 14)),
              const SizedBox(height: 4),
              Text(
                '#${order.id} · ${order.paymentStatus == 1 ? 'extras.originalPaid'.tr : order.status}',
                style: AppText.body.copyWith(fontSize: 10),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _PurchasedExtras extends StatelessWidget {
  const _PurchasedExtras({required this.raw, required this.count});
  final Map<String, dynamic> raw;
  final int count;
  @override
  Widget build(BuildContext context) {
    final rows = raw['attachSelections'] is List
        ? raw['attachSelections'] as List
        : const [];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ExpansionTile(
        minTileHeight: 44,
        key: const ValueKey('extras-already-booked'),
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        title: Text(
          'extras.includedCount'.trParams({'count': '$count'}),
          style: AppText.label.copyWith(fontSize: 12),
        ),
        children: [
          for (final rawRow in rows)
            if (rawRow is Map)
              Builder(
                builder: (context) {
                  final row = rawRow.cast<String, dynamic>();
                  final labels = bookingOptionLabels({
                    'attachSelections': [row],
                  }, addOns: true);
                  if (labels.isEmpty) return const SizedBox.shrink();
                  final rawAmount =
                      row['amountWithTax'] ?? row['amountWithoutTax'];
                  final amount = rawAmount is num
                      ? rawAmount
                      : num.tryParse('$rawAmount');
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            labels.first,
                            style: AppText.body.copyWith(fontSize: 11),
                          ),
                        ),
                        if (amount != null &&
                            amount.isFinite &&
                            amount >= 0) ...[
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'AED ${amount.toStringAsFixed(2)}',
                                style: AppText.label.copyWith(fontSize: 11),
                              ),
                              Text(
                                (row['amountWithTax'] != null
                                        ? 'extras.includesVat'
                                        : 'extras.beforeVat')
                                    .tr,
                                style: AppText.body.copyWith(fontSize: 9),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.group,
    required this.option,
    required this.quantity,
    required this.locked,
    required this.onQuantity,
  });
  final AddonGroup group;
  final AddonOption option;
  final int quantity;
  final bool locked;
  final ValueChanged<int> onQuantity;
  @override
  Widget build(BuildContext context) {
    final unit = OrderAddonCharge.from(option, 1)!;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: quantity > 0 ? const Color(0xFFF5FCF9) : Colors.white,
        border: Border.all(
          color: quantity > 0 ? AppColors.mint : AppColors.line,
          width: quantity > 0 ? 1.5 : 1,
        ),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.mintSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.add_circle_outline,
                  size: 23,
                  color: AppColors.mintInk,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.label,
                      style: AppText.body.copyWith(fontSize: 10),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      option.label,
                      style: AppText.label.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _money(unit.totalCents),
                      style: AppText.label.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${'extras.includesVat'.tr}${option.unitLabel.isEmpty ? '' : ' / ${option.unitLabel}'}',
                      style: AppText.body.copyWith(fontSize: 10),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (quantity == 0)
                OutlinedButton.icon(
                  key: ValueKey('extra-plus-${option.id}'),
                  onPressed: locked ? null : () => onQuantity(1),
                  icon: const Icon(Icons.add, size: 17),
                  label: Text('extras.add'.tr),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.mintInk,
                    side: const BorderSide(color: AppColors.mint),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    minimumSize: const Size(0, 42),
                    textStyle: AppText.label.copyWith(fontSize: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                )
              else
                _QuantityStepper(
                  id: option.id,
                  quantity: quantity,
                  onChanged: locked ? null : onQuantity,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({
    required this.id,
    required this.quantity,
    required this.onChanged,
    this.prefix = '',
  });
  final String id;
  final String prefix;
  final int quantity;
  final ValueChanged<int>? onChanged;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFB5E5D7)),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: ValueKey('${prefix}extra-minus-$id'),
          tooltip: 'extras.decrease'.tr,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 42),
          padding: const EdgeInsets.all(7),
          onPressed: onChanged == null || quantity == 0
              ? null
              : () => onChanged!(quantity - 1),
          icon: const Icon(Icons.remove, size: 17, color: AppColors.mintInk),
        ),
        Text(
          '$quantity',
          key: ValueKey('${prefix}extra-quantity-$id'),
          style: AppText.label.copyWith(fontSize: 13),
        ),
        IconButton(
          key: ValueKey('${prefix}extra-plus-$id'),
          tooltip: 'extras.increase'.tr,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 42),
          padding: const EdgeInsets.all(7),
          onPressed: onChanged == null || quantity >= 99
              ? null
              : () => onChanged!(quantity + 1),
          icon: const Icon(Icons.add, size: 17, color: AppColors.mintInk),
        ),
      ],
    ),
  );
}

class _ReceiptMoney extends StatelessWidget {
  const _ReceiptMoney({
    required this.label,
    required this.cents,
    this.strong = false,
  });
  final String label;
  final int cents;
  final bool strong;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: HourxAmountRow(
      label: label,
      amount: _money(cents),
      labelStyle: strong
          ? AppText.label.copyWith(fontSize: 15)
          : AppText.body.copyWith(fontSize: 12),
      amountStyle: AppText.label.copyWith(fontSize: strong ? 19 : 13),
    ),
  );
}

class _Progress extends StatelessWidget {
  const _Progress();
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (index, key) in [
        'extras.stepChoose',
        'extras.stepReview',
        'extras.stepPay',
      ].indexed) ...[
        if (index > 0)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Icon(Icons.arrow_forward, size: 13, color: AppColors.mist),
          ),
        Flexible(
          child: Text(
            key.tr,
            style: AppText.label.copyWith(
              fontSize: 10,
              color: index == 0 ? AppColors.mintInk : AppColors.mist,
            ),
          ),
        ),
      ],
    ],
  );
}

class _MenuNotice extends StatelessWidget {
  const _MenuNotice({required this.text, this.error = false});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: error ? const Color(0xFFFFF0ED) : _warmCanvas,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      text,
      style: AppText.body.copyWith(
        color: error ? AppColors.danger : AppColors.mist,
        fontSize: 12,
      ),
    ),
  );
}
