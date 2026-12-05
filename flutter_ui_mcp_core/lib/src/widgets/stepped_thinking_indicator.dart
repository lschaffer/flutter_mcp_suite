import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A low-FPS (~3.3 FPS) stepped circular arc indicator driven by a
/// [Timer.periodic] rather than a 60 FPS [AnimationController].
///
/// Designed for desktop/ANGLE D3D11 platforms where 60 FPS spinners cause
/// full-screen swapchain compositing on every frame during idle LLM waits.
class SteppedThinkingSpinner extends StatefulWidget {
  final double size;
  final double strokeWidth;
  final Color? color;
  final Duration stepInterval;
  final int steps;

  const SteppedThinkingSpinner({
    super.key,
    this.size = 14.0,
    this.strokeWidth = 2.0,
    this.color,
    this.stepInterval = const Duration(milliseconds: 300),
    this.steps = 8,
  });

  @override
  State<SteppedThinkingSpinner> createState() => _SteppedThinkingSpinnerState();
}

class _SteppedThinkingSpinnerState extends State<SteppedThinkingSpinner> {
  Timer? _timer;
  int _step = 0;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant SteppedThinkingSpinner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stepInterval != widget.stepInterval ||
        oldWidget.steps != widget.steps) {
      _timer?.cancel();
      _step = widget.steps > 0 ? _step % widget.steps : 0;
      _startTimer();
    }
  }

  void _startTimer() {
    final safeSteps = widget.steps < 1 ? 1 : widget.steps;
    _timer = Timer.periodic(widget.stepInterval, (_) {
      if (!mounted) return;
      setState(() {
        _step = (_step + 1) % safeSteps;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final resolvedColor = widget.color ?? Theme.of(context).colorScheme.primary;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _SteppedArcPainter(
            step: _step,
            steps: widget.steps < 1 ? 1 : widget.steps,
            color: resolvedColor,
            strokeWidth: widget.strokeWidth,
          ),
        ),
      ),
    );
  }
}

class _SteppedArcPainter extends CustomPainter {
  final int step;
  final int steps;
  final Color color;
  final double strokeWidth;

  const _SteppedArcPainter({
    required this.step,
    required this.steps,
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.max(0.0, (math.min(size.width, size.height) - strokeWidth) / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = color.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final startAngle = -math.pi / 2 + (2 * math.pi * step / steps);
    const sweepAngle = math.pi * 1.25;
    canvas.drawArc(rect, startAngle, sweepAngle, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _SteppedArcPainter oldDelegate) {
    return oldDelegate.step != step ||
        oldDelegate.steps != steps ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

/// A low-FPS (~3.3 FPS) stepped 3-dot typing indicator driven by a [Timer.periodic]
/// instead of a 60 FPS [AnimationController].
class SteppedTypingIndicator extends StatefulWidget {
  final Color color;
  final double dotSize;
  final Duration stepInterval;

  const SteppedTypingIndicator({
    super.key,
    this.color = const Color(0xFF7C3AED),
    this.dotSize = 6.0,
    this.stepInterval = const Duration(milliseconds: 300),
  });

  @override
  State<SteppedTypingIndicator> createState() => _SteppedTypingIndicatorState();
}

class _SteppedTypingIndicatorState extends State<SteppedTypingIndicator> {
  Timer? _timer;
  int _step = 0;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant SteppedTypingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stepInterval != widget.stepInterval) {
      _timer?.cancel();
      _startTimer();
    }
  }

  void _startTimer() {
    _timer = Timer.periodic(widget.stepInterval, (_) {
      if (!mounted) return;
      setState(() {
        _step = (_step + 1) % 3;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(3, (index) {
          final isActive = index == _step;
          return Opacity(
            opacity: isActive ? 1.0 : 0.35,
            child: Transform.scale(
              scale: isActive ? 1.25 : 1.0,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2.0),
                width: widget.dotSize,
                height: widget.dotSize,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
