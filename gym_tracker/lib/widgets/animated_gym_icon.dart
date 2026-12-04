import 'dart:math' as math;
import 'package:flutter/material.dart';

enum GymAnimationType {
  flame,
  heartbeat,
  sparkle,
  float,
}

class AnimatedGymIcon extends StatefulWidget {
  final IconData icon;
  final Color color;
  final double size;
  final GymAnimationType type;
  final bool animate;

  const AnimatedGymIcon({
    super.key,
    required this.icon,
    required this.color,
    this.size = 22.0,
    this.type = GymAnimationType.flame,
    this.animate = true,
  });

  @override
  State<AnimatedGymIcon> createState() => _AnimatedGymIconState();
}

class _AnimatedGymIconState extends State<AnimatedGymIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _getDuration(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimationState();
  }

  @override
  void didUpdateWidget(covariant AnimatedGymIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate || oldWidget.type != widget.type) {
      _controller.duration = _getDuration();
      _syncAnimationState();
    }
  }

  void _syncAnimationState() {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (widget.animate && !reduceMotion) {
      if (!_controller.isAnimating) {
        _controller.repeat(reverse: widget.type != GymAnimationType.heartbeat);
      }
    } else {
      _controller.stop();
      _controller.value = 0.0;
    }
  }

  Duration _getDuration() {
    switch (widget.type) {
      case GymAnimationType.flame:
        return const Duration(milliseconds: 1200);
      case GymAnimationType.heartbeat:
        return const Duration(milliseconds: 1600);
      case GymAnimationType.sparkle:
        return const Duration(milliseconds: 2200);
      case GymAnimationType.float:
        return const Duration(milliseconds: 2400);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final Widget iconWidget = Icon(widget.icon, color: widget.color, size: widget.size);

    if (!widget.animate || reduceMotion) {
      return iconWidget;
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final double t = _controller.value;
        double scale = 1.0;
        double angle = 0.0;
        double dy = 0.0;

        switch (widget.type) {
          case GymAnimationType.flame:
            scale = 1.0 + (0.10 * math.sin(t * math.pi));
            break;
          case GymAnimationType.heartbeat:
            if (t < 0.14) {
              scale = 1.0 + (t / 0.14) * 0.16;
            } else if (t < 0.28) {
              scale = 1.16 - ((t - 0.14) / 0.14) * 0.10;
            } else if (t < 0.42) {
              scale = 1.06 + ((t - 0.28) / 0.14) * 0.14;
            } else if (t < 0.62) {
              scale = 1.20 - ((t - 0.42) / 0.20) * 0.20;
            }
            break;
          case GymAnimationType.sparkle:
            scale = 0.96 + (0.10 * math.sin(t * math.pi));
            angle = 0.10 * math.sin(t * math.pi);
            break;
          case GymAnimationType.float:
            dy = -2.0 * math.sin(t * math.pi);
            break;
        }

        return Transform.translate(
          offset: Offset(0, dy),
          child: Transform.rotate(
            angle: angle,
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
      child: iconWidget,
    );
  }
}