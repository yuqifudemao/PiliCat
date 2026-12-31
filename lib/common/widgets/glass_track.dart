import 'dart:ui' show ImageFilter;

import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:material_ui/material_ui.dart';

/// A single sliding lens behind the destinations. The parent owns selection:
/// moving through an intermediate tab must not load or refresh that page.
class GlassTrack extends StatefulWidget {
  const GlassTrack({
    super.key,
    required this.index,
    required this.count,
    required this.child,
    required this.canSelect,
    required this.onSelect,
    this.image,
    this.color,
    this.tint,
    this.shadow,
  });
  final int index, count;
  final Widget child;
  final bool Function(int) canSelect;
  final ValueChanged<int>? onSelect;
  final DecorationImage? image;
  final Color? color, tint, shadow;
  @override
  State<GlassTrack> createState() => _GlassTrackState();
}

class _GlassTrackState extends State<GlassTrack> with TickerProviderStateMixin {
  late final _position = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
  );
  late final _pressure = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 110),
    reverseDuration: const Duration(milliseconds: 200),
  );
  late final _motion = Listenable.merge([_position, _pressure]);
  bool _dragging = false;
  bool get _reduce => MediaQuery.disableAnimationsOf(context);
  double get _last => (widget.count - 1).toDouble();

  @override
  void didUpdateWidget(GlassTrack old) {
    super.didUpdateWidget(old);
    if (old.count != widget.count || old.index != widget.index) {
      _dragging = false;
      _pressure.reverse();
      if (old.count != widget.count) {
        _position.value = widget.index.toDouble();
      } else {
        _settle(widget.index);
      }
    }
  }

  void _settle(int target) {
    if (_reduce || (_position.value - target).abs() < 0.001) {
      _position.value = target.toDouble();
    } else {
      _position.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 430, damping: 34),
          _position.value,
          target.toDouble(),
          0,
          snapToEnd: true,
        ),
      );
    }
  }

  void _finish(bool commit) {
    if (!_dragging) return;
    _dragging = false;
    _pressure.reverse();
    final index = _position.value.round().clamp(0, widget.count - 1);
    _settle(widget.index);
    if (commit && index != widget.index && widget.canSelect(index)) {
      widget.onSelect?.call(index);
    }
  }

  @override
  void dispose() {
    _position.dispose();
    _pressure.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final high = MediaQuery.highContrastOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final glass = widget.color ?? scheme.surface;
    const radius = BorderRadius.all(Radius.circular(100));
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        color: glass.withValues(
          alpha: high
              ? 1
              : dark
              ? 0.73
              : 0.59,
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: dark ? 0.24 : 0.86),
        ),
        image: high ? null : widget.image,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final step = (box.maxWidth - 8) / widget.count;
          double unit(double x) {
            final v = (x - 4) / step - 0.5;
            return (rtl ? _last - v : v).clamp(0.0, _last);
          }

          // A cancelled pointer can still end a recognized horizontal drag.
          return Listener(
            onPointerCancel: (_) => _finish(false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onHorizontalDragStart: widget.onSelect == null
                  ? null
                  : (d) {
                      _position.stop();
                      final here = unit(d.localPosition.dx);
                      _dragging = true;
                      _position.value = here;
                      if (!_reduce) _pressure.forward();
                    },
              onHorizontalDragUpdate: (d) {
                if (_dragging) _position.value = unit(d.localPosition.dx);
              },
              onHorizontalDragEnd: (_) => _finish(true),
              onHorizontalDragCancel: () => _finish(false),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _motion,
                      builder: (context, _) {
                        final p = _position.value.clamp(0.0, _last);
                        final press = _pressure.value;
                        final cross = (p - p.round()).abs() * 2;
                        final width =
                            step *
                            (1 + 0.055 * press + (_reduce ? 0 : 0.12 * cross));
                        final center = 4 + step * ((rtl ? _last - p : p) + 0.5);
                        final left = (center - width / 2).clamp(
                          1.0,
                          box.maxWidth - width - 1,
                        );
                        final tint = widget.tint ?? scheme.primary;
                        return Stack(
                          children: [
                            Positioned(
                              left: left,
                              width: width,
                              top: 4 - press * 2,
                              bottom: 4 - press * 2,
                              child: DecoratedBox(
                                key: const ValueKey('glass-lens'),
                                decoration: BoxDecoration(
                                  borderRadius: radius,
                                  border: Border.all(
                                    color: Colors.white.withValues(
                                      alpha: dark ? 0.4 : 0.94,
                                    ),
                                    width: 1.25,
                                  ),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Colors.white.withValues(
                                        alpha: dark ? 0.17 : 0.66,
                                      ),
                                      tint.withValues(
                                        alpha:
                                            (high ? 0.33 : 0.18) + press * 0.11,
                                      ),
                                      tint.withValues(
                                        alpha: 0.27 + press * 0.10,
                                      ),
                                    ],
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: tint.withValues(alpha: 0.13),
                                      blurRadius: 6 + press * 5,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  widget.child,
                ],
              ),
            ),
          );
        },
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: widget.shadow ?? const Color(0x29123558),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: high
            ? surface
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
                child: surface,
              ),
      ),
    );
  }
}
