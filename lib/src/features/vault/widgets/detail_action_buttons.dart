import 'dart:math' as math;

import 'package:core_theme/core_theme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// An entry's main actions: side by side in equal shares when every label
/// fits its share, stacked full-width otherwise. It measures the buttons, so
/// no label is cut off at any screen width or text size.
class DetailActionButtons extends MultiChildRenderObjectWidget {
  const DetailActionButtons({super.key, required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderActions();
}

class _ActionParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderActions extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ActionParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ActionParentData> {
  static const double _gap = AppSpacing.smd;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ActionParentData) {
      child.parentData = _ActionParentData();
    }
  }

  @override
  void performLayout() {
    final buttons = getChildrenAsList();
    final width = constraints.maxWidth;
    final share = (width - _gap * (buttons.length - 1)) / buttons.length;
    final sideBySide =
        buttons.every((b) => b.getMaxIntrinsicWidth(double.infinity) <= share);
    var x = 0.0;
    var y = 0.0;
    var height = 0.0;
    for (final button in buttons) {
      button.layout(
        BoxConstraints.tightFor(width: sideBySide ? share : width),
        parentUsesSize: true,
      );
      (button.parentData! as _ActionParentData).offset = Offset(x, y);
      height = math.max(height, y + button.size.height);
      if (sideBySide) {
        x += share + _gap;
      } else {
        y += button.size.height + _gap;
      }
    }
    size = constraints.constrain(Size(width, height));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
