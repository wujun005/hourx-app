import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/widgets/booking_detail_widgets.dart';

class BookingDetailSection {
  const BookingDetailSection({
    required this.label,
    required this.child,
    this.tabLabel,
  });

  final String label;
  final Widget child;
  final String? tabLabel;
}

/// One continuous document with navigation pinned below the page header.
class BookingDetailSections extends StatefulWidget {
  const BookingDetailSections({
    super.key,
    required this.tabKeyPrefix,
    required this.gallery,
    required this.intro,
    required this.sections,
    this.physics,
    this.footer,
  }) : assert(sections.length > 0);

  final String tabKeyPrefix;
  final Widget gallery;
  final List<Widget> intro;
  final List<BookingDetailSection> sections;
  final ScrollPhysics? physics;
  final Widget? footer;

  @override
  State<BookingDetailSections> createState() => _BookingDetailSectionsState();
}

class _BookingDetailSectionsState extends State<BookingDetailSections> {
  static const _anchorGap = 8.0;
  static const _labelSize = 13.0;
  final _scroll = ScrollController();
  final _gallery = GlobalKey();
  final _anchors = <int, GlobalKey>{};
  final _tabs = <int, GlobalKey>{};
  bool _showNavigation = false;
  bool _syncScheduled = false;
  int _selected = 0;
  int _jumpRevision = 0;
  int? _jumpTarget;
  double _barHeight = 48;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_scheduleSync);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  RenderBox? _box(GlobalKey? key) {
    final render = key?.currentContext?.findRenderObject();
    return render is RenderBox && render.attached && render.hasSize
        ? render
        : null;
  }

  double? _offsetOf(RenderBox box) =>
      RenderAbstractViewport.maybeOf(box)?.getOffsetToReveal(box, 0).offset;

  void _scheduleSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (mounted) _syncNavigation();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _syncNavigation() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final gallery = _box(_gallery);
    if (gallery == null) return;
    final galleryTop = _offsetOf(gallery);
    if (galleryTop == null) return;

    final offset = _scroll.position.pixels;
    final visible = offset >= galleryTop + gallery.size.height - 1;
    var selected = _jumpTarget ?? 0;
    if (_jumpTarget == null && visible) {
      final readingLine = offset + _barHeight + _anchorGap + 1;
      for (var i = 0; i < widget.sections.length; i++) {
        final anchor = _box(_anchors[i]);
        if (anchor == null) continue;
        final start = _offsetOf(anchor);
        if (start != null && start <= readingLine) selected = i;
      }
    }

    if (visible == _showNavigation && selected == _selected) return;
    setState(() {
      _showNavigation = visible;
      _selected = selected;
    });
    if (visible) _revealTab(selected);
  }

  void _revealTab(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_showNavigation || _selected != index) return;
      final tab = _tabs[index]?.currentContext;
      if (tab != null) {
        // The tab row is outside the vertical scroll view.
        Scrollable.ensureVisible(tab, alignment: .5);
      }
    });
  }

  Future<void> _openSection(int index) async {
    if (!_scroll.hasClients) return;
    final anchor = _box(_anchors[index]);
    if (anchor == null) return;
    final start = _offsetOf(anchor);
    if (start == null) return;

    final position = _scroll.position;
    final offset = (start - _barHeight - _anchorGap)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    final revision = ++_jumpRevision;
    _jumpTarget = index;
    setState(() => _selected = index);
    _revealTab(index);

    try {
      if (MediaQuery.disableAnimationsOf(context)) {
        position.jumpTo(offset);
      } else {
        await position.animateTo(
          offset,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    } finally {
      if (mounted && revision == _jumpRevision) {
        _jumpTarget = null;
        _scheduleSync();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    _barHeight = math.max(
      48,
      20 + MediaQuery.textScalerOf(context).scale(_labelSize) * 1.3,
    );
    _scheduleSync();

    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          NotificationListener<ScrollMetricsNotification>(
            onNotification: (_) {
              _scheduleSync();
              return false;
            },
            child: SingleChildScrollView(
              key: ValueKey('${widget.tabKeyPrefix}-scroll'),
              controller: _scroll,
              physics: widget.physics,
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: bookingDetailContentWidth,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      KeyedSubtree(key: _gallery, child: widget.gallery),
                      ...widget.intro,
                      for (var i = 0; i < widget.sections.length - 1; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _section(i),
                        ),
                      // Even a short final section can reach the header.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: math.max(
                            0,
                            constraints.maxHeight - _barHeight - _anchorGap,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _section(widget.sections.length - 1),
                            if (widget.footer != null) widget.footer!,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_showNavigation)
            Positioned(top: 0, left: 0, right: 0, child: _navigation()),
        ],
      ),
    );
  }

  Widget _section(int index) {
    final section = widget.sections[index];
    return KeyedSubtree(
      key: _anchors.putIfAbsent(index, GlobalKey.new),
      child: BookingDetailCard(
        key: ValueKey('${widget.tabKeyPrefix}-section-$index'),
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                section.label,
                style: AppText.title.copyWith(fontSize: 18),
              ),
            ),
            const SizedBox(height: 10),
            section.child,
          ],
        ),
      ),
    );
  }

  Widget _navigation() => Material(
    key: ValueKey('${widget.tabKeyPrefix}-navigation'),
    color: AppColors.paper,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: bookingDetailContentWidth,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (var i = 0; i < widget.sections.length; i++)
                      KeyedSubtree(
                        key: _tabs.putIfAbsent(i, GlobalKey.new),
                        child: _tab(i),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _tab(int index) {
    final active = _selected == index;
    final section = widget.sections[index];
    return Semantics(
      selected: active,
      button: true,
      child: InkWell(
        key: ValueKey('${widget.tabKeyPrefix}-$index'),
        onTap: () => _openSection(index),
        child: Container(
          height: _barHeight,
          constraints: const BoxConstraints(minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                section.tabLabel ?? section.label,
                maxLines: 1,
                style: AppText.label.copyWith(
                  color: active ? AppColors.ink : AppColors.mist,
                  fontSize: _labelSize,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (active)
                const Positioned(
                  bottom: 1,
                  child: SizedBox(
                    width: 23,
                    height: 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.sand,
                        borderRadius: BorderRadius.all(Radius.circular(3)),
                      ),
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
