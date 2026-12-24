import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/orders/package_order_visit.dart';

const _scheduledBackground = Color(0xFFEEF4FB);
const _scheduledForeground = Color(0xFF245C86);
const _completedForeground = Color(0xFF086B58);
const _partialForeground = Color(0xFF6B563A);

class PackageVisitProgress extends StatelessWidget {
  const PackageVisitProgress({
    super.key,
    required this.total,
    required this.states,
    this.summary,
    this.showTimeline = true,
    this.nextVisit,
    this.onSchedule,
    this.busy = false,
    this.unavailable = false,
    this.showScheduleAction = true,
  });

  final int total;
  final String? summary;
  final bool showTimeline;
  final Map<int, PackageVisitState> states;
  final int? nextVisit;
  final VoidCallback? onSchedule;
  final bool busy;
  final bool unavailable;
  final bool showScheduleAction;

  @override
  Widget build(BuildContext context) {
    final number = MaterialLocalizations.of(context).formatDecimal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (total > 0) ...[
          Text(
            (total == 1
                    ? 'fulfillment.includedVisit'
                    : 'fulfillment.includedVisits')
                .trParams({'count': number(total)}),
            style: AppText.body.copyWith(fontSize: 13),
          ),
        ],
        if (summary case final text?) ...[
          if (total > 0) const SizedBox(height: 6),
          Text(text, style: AppText.body.copyWith(fontSize: 13)),
        ],
        // Aggregate counts cannot tell us which specific visits were cancelled.
        if (total > 0 && showTimeline) ...[
          const SizedBox(height: 14),
          _VisitTimeline(
            count: total,
            states: states,
            nextVisit: nextVisit,
            unavailable: unavailable,
          ),
        ],
        if (nextVisit case final next? when showScheduleAction) ...[
          const SizedBox(height: 16),
          HourxButton(
            key: const ValueKey('package-visit-schedule'),
            label: 'fulfillment.scheduleVisit'.trParams({
              'count': number(next),
            }),
            onPressed: onSchedule,
            busy: busy,
          ),
        ],
      ],
    );
  }
}

class _VisitTimeline extends StatelessWidget {
  const _VisitTimeline({
    required this.count,
    required this.states,
    required this.nextVisit,
    required this.unavailable,
  });

  final int count;
  final Map<int, PackageVisitState> states;
  final int? nextVisit;
  final bool unavailable;

  @override
  Widget build(BuildContext context) {
    final number = MaterialLocalizations.of(context).formatDecimal;
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = constraints.maxWidth;
        final textScale = MediaQuery.textScalerOf(context);
        final minimumWidth = math.min(
          viewport,
          math.max(
            count <= 4 ? 64.0 : 82.0,
            textScale.scale(count <= 4 ? 58 : 72),
          ),
        );
        final fits = minimumWidth * count <= viewport;
        final width = fits ? viewport / count : minimumWidth;
        final marker = math.min(
          width,
          math.max(30.0, textScale.scale(13) * count.toString().length + 8),
        );

        final timeline = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var visit = 1; visit <= count; visit++)
              SizedBox(
                width: width,
                child: _VisitStep(
                  number: number(visit),
                  state: states[visit],
                  markerSize: marker,
                  next: nextVisit == visit,
                  unavailable: unavailable,
                  before: visit == 1
                      ? Colors.transparent
                      : _lineColor(states[visit - 1]),
                  after: visit == count
                      ? Colors.transparent
                      : _lineColor(states[visit]),
                ),
              ),
          ],
        );
        if (fits) return timeline;
        final center = ((nextVisit ?? 1) - .5) * width;
        final offset = (center - viewport / 2).clamp(
          0.0,
          count * width - viewport,
        );
        return _ScrollableVisits(
          key: ValueKey((count, nextVisit, width, viewport)),
          initialOffset: offset,
          child: timeline,
        );
      },
    );
  }

  Color _lineColor(PackageVisitState? state) =>
      state == PackageVisitState.completed ? AppColors.success : AppColors.line;
}

class _ScrollableVisits extends StatefulWidget {
  const _ScrollableVisits({
    super.key,
    required this.initialOffset,
    required this.child,
  });

  final double initialOffset;
  final Widget child;

  @override
  State<_ScrollableVisits> createState() => _ScrollableVisitsState();
}

class _ScrollableVisitsState extends State<_ScrollableVisits> {
  late final _scroll = ScrollController(
    initialScrollOffset: widget.initialOffset,
    keepScrollOffset: false,
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: _scroll,
    thumbVisibility: true,
    child: SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(bottom: 12),
      child: widget.child,
    ),
  );
}

class _VisitStep extends StatelessWidget {
  const _VisitStep({
    required this.number,
    required this.state,
    required this.markerSize,
    required this.next,
    required this.unavailable,
    required this.before,
    required this.after,
  });

  final String number;
  final PackageVisitState? state;
  final double markerSize;
  final bool next;
  final bool unavailable;
  final Color before;
  final Color after;

  @override
  Widget build(BuildContext context) {
    final (status, fill, outline, foreground) = switch (state) {
      PackageVisitState.completed => (
        'orders.status2',
        AppColors.success,
        AppColors.success,
        AppColors.paper,
      ),
      PackageVisitState.scheduled => (
        'fulfillment.scheduled',
        _scheduledBackground,
        _scheduledForeground,
        _scheduledForeground,
      ),
      PackageVisitState.cancelled => (
        'orders.status3',
        const Color(0xFFF8E8E6),
        Color(0xFFB42318),
        Color(0xFFB42318),
      ),
      PackageVisitState.partial => (
        'fulfillment.partiallyScheduled',
        AppColors.sandSoft,
        _partialForeground,
        _partialForeground,
      ),
      _ when next => (
        'fulfillment.toBeScheduled',
        AppColors.paper,
        AppColors.ink,
        AppColors.ink,
      ),
      _ => (
        unavailable
            ? 'flow.unavailable'
            : state == PackageVisitState.pending
            ? 'fulfillment.unscheduled'
            : 'fulfillment.available',
        AppColors.surface,
        AppColors.line,
        AppColors.mist,
      ),
    };
    final statusColor = state == PackageVisitState.completed
        ? _completedForeground
        : foreground;
    return MergeSemantics(
      child: Column(
        children: [
          ExcludeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: ColoredBox(
                    color: before,
                    child: const SizedBox(height: 2),
                  ),
                ),
                Container(
                  width: markerSize,
                  height: markerSize,
                  decoration: BoxDecoration(
                    color: fill,
                    shape: BoxShape.circle,
                    border: Border.all(color: outline, width: 1.4),
                  ),
                  alignment: Alignment.center,
                  child: state == PackageVisitState.completed
                      ? const Icon(
                          Icons.check,
                          color: AppColors.paper,
                          size: 17,
                        )
                      : Text(
                          number,
                          style: AppText.label.copyWith(
                            fontSize: 13,
                            color: foreground,
                          ),
                        ),
                ),
                Expanded(
                  child: ColoredBox(
                    color: after,
                    child: const SizedBox(height: 2),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 6, 3, 0),
            child: Column(
              children: [
                Text(
                  'fulfillment.visit'.trParams({'count': number}),
                  textAlign: TextAlign.center,
                  style: AppText.label.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  status.tr,
                  textAlign: TextAlign.center,
                  style: AppText.body.copyWith(
                    fontSize: 11,
                    height: 1.32,
                    color: statusColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
