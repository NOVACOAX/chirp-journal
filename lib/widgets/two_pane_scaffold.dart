import 'package:flutter/material.dart';
import 'package:get/get.dart';

class TwoPaneScaffold extends StatefulWidget {
  final Widget mainPane; // * The page view or list of settings.
  final Widget Function(
    BuildContext,
    VoidCallback clearDetail,
    BoxConstraints constraints,
  )?
  detailBuilder;
  final Widget Function(BuildContext, VoidCallback clearDetail)?
  defaultDetailBuilder;
  final double minWidth;
  final bool hideSecondaryPane;
  final bool showDetail;
  final Function(bool) setShowDetail;
  // * The detailBuilder returns the detail widget when an item is selected.
  // * clearDetail should be called to "close" the detail pane (e.g. on back).

  /// Single-pane only: awaited when back is pressed on the detail, before it
  /// closes (the new-entry mood prompt). One PopScope handles back for the
  /// detail: when any PopScope on a route can't pop, Flutter calls every
  /// onPopInvoked, so the detail mustn't add its own.
  final Future<void> Function()? beforeCloseDetail;

  const TwoPaneScaffold({
    super.key,
    required this.mainPane,
    this.detailBuilder,
    this.defaultDetailBuilder,
    this.minWidth = 800,
    this.hideSecondaryPane = false,
    required this.showDetail,
    required this.setShowDetail,
    this.beforeCloseDetail,
  });

  @override
  State<TwoPaneScaffold> createState() => _TwoPaneScaffoldState();
}

class _TwoPaneScaffoldState extends State<TwoPaneScaffold> {
  /// True while [TwoPaneScaffold.beforeCloseDetail] runs, so a second back
  /// doesn't ask again.
  bool _closing = false;

  void _clearDetail() {
    widget.setShowDetail(false);
  }

  Future<void> _closeDetailOnBack() async {
    final before = widget.beforeCloseDetail;
    if (!widget.showDetail || before == null) {
      _clearDetail();
      return;
    }
    if (_closing) return;
    _closing = true;
    try {
      await before();
    } finally {
      _closing = false;
      if (mounted) _clearDetail();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <= widget.minWidth) {
          // * Single-pane mode
          return PopScope(
            canPop: !widget.showDetail,
            onPopInvokedWithResult: (bool didPop, _) {
              if (!didPop) _closeDetailOnBack();
            },
            child: IndexedStack(
              index: widget.showDetail ? 1 : 0,
              children: [
                widget.mainPane,
                if (widget.showDetail && widget.detailBuilder != null)
                  widget.detailBuilder!(context, _clearDetail, constraints),
              ],
            ),
          );
        } else {
          // * Two-pane mode: main pane always visible, detail pane on the right.
          return PopScope(
            canPop: !widget.showDetail,
            onPopInvokedWithResult: (bool didPop, _) {
              if (!didPop) _clearDetail();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              child: Row(
                children: [
                  // * Main pane takes, say, 40% of the width:
                  SizedBox(
                    width: widget.hideSecondaryPane
                        ? constraints.maxWidth
                        : constraints.maxWidth * 0.4,
                    height: double.infinity,
                    child: widget.mainPane,
                  ),
                  // * Vertical divider:
                  if (!widget.hideSecondaryPane) const SizedBox(width: 12),
                  // * Detail pane takes the rest:
                  if (!widget.hideSecondaryPane)
                    Expanded(
                      child: ClipRRect(
                        borderRadius: constraints.maxWidth > 600
                            ? BorderRadius.circular(12)
                            : BorderRadius.zero,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Get.theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.5),
                          ),
                          child: widget.showDetail
                              ? (widget.detailBuilder != null
                                    ? widget.detailBuilder!(
                                        context,
                                        _clearDetail,
                                        constraints,
                                      )
                                    : const SizedBox())
                              : (widget.defaultDetailBuilder != null
                                    ? widget.defaultDetailBuilder!(
                                        context,
                                        _clearDetail,
                                      )
                                    : const SizedBox()), // * empty when no detail is selected
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        }
      },
    );
  }
}
