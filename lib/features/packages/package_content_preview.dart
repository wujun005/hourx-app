import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';

/// Measures the rendered section so wrapping and rich content share one limit.
class PackageContentPreview extends StatefulWidget {
  const PackageContentPreview({super.key, required this.child});

  final Widget child;

  @override
  State<PackageContentPreview> createState() => _PackageContentPreviewState();
}

class _PackageContentPreviewState extends State<PackageContentPreview> {
  bool _overflows = false;
  bool _expanded = false;

  void _updateOverflow(bool overflows) {
    if (!mounted || overflows == _overflows) return;
    setState(() {
      _overflows = overflows;
      if (!overflows) _expanded = false;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ClipRect(
        child: _PreviewHeight(
          expanded: _expanded,
          onOverflowChanged: _updateOverflow,
          child: widget.child,
        ),
      ),
      if (_overflows)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            expanded: _expanded,
            child: TextButton.icon(
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
              label: Text(
                (_expanded ? 'pkg.collapseSection' : 'pkg.expandSection').tr,
              ),
            ),
          ),
        ),
    ],
  );
}

class _PreviewHeight extends SingleChildRenderObjectWidget {
  const _PreviewHeight({
    required this.expanded,
    required this.onOverflowChanged,
    required super.child,
  });

  final bool expanded;
  final ValueChanged<bool> onOverflowChanged;

  @override
  _RenderPreviewHeight createRenderObject(BuildContext context) =>
      _RenderPreviewHeight(expanded, onOverflowChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPreviewHeight renderObject,
  ) {
    renderObject
      ..expanded = expanded
      ..onOverflowChanged = onOverflowChanged;
  }
}

class _RenderPreviewHeight extends RenderProxyBox {
  _RenderPreviewHeight(this._expanded, this.onOverflowChanged);

  static const _previewHeight = 180.0;
  ValueChanged<bool> onOverflowChanged;
  bool _expanded;
  bool _overflows = false;

  set expanded(bool value) {
    if (value == _expanded) return;
    _expanded = value;
    markNeedsLayout();
  }

  BoxConstraints _contentConstraints(BoxConstraints constraints) =>
      constraints.copyWith(minHeight: 0, maxHeight: double.infinity);

  Size _viewport(Size content, BoxConstraints constraints) =>
      constraints.constrain(
        Size(
          content.width,
          !_expanded && content.height > _previewHeight
              ? _previewHeight
              : content.height,
        ),
      );

  @override
  Size computeDryLayout(BoxConstraints constraints) => _viewport(
    child?.getDryLayout(_contentConstraints(constraints)) ?? Size.zero,
    constraints,
  );

  @override
  void performLayout() {
    final content = child;
    content?.layout(_contentConstraints(constraints), parentUsesSize: true);
    final contentSize = content?.size ?? Size.zero;
    size = _viewport(contentSize, constraints);
    final overflows = contentSize.height > _previewHeight;
    if (overflows == _overflows) return;
    _overflows = overflows;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && _overflows == overflows) onOverflowChanged(overflows);
    });
  }
}
