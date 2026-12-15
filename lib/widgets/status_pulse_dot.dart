import 'package:material_ui/material_ui.dart';

class StatusPulseDot extends StatefulWidget {
  const StatusPulseDot({
    super.key,
    required this.color,
    this.active = true,
    this.size = 10,
    this.semanticLabel,
  });

  final Color color;
  final bool active;
  final double size;
  final String? semanticLabel;

  @override
  State<StatusPulseDot> createState() => _StatusPulseDotState();
}

class _StatusPulseDotState extends State<StatusPulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant StatusPulseDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldAnimate = widget.active && !reduceMotion;
    if (shouldAnimate && !_animating) {
      _controller.repeat();
      _animating = true;
    } else if (!shouldAnimate && _animating) {
      _controller.stop();
      _controller.value = 0;
      _animating = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dotSize = widget.size;
    final glowSize = dotSize * 2.4;
    return Semantics(
      label: widget.semanticLabel,
      child: SizedBox(
        width: glowSize,
        height: glowSize,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = widget.active && _animating ? _controller.value : 0.0;
            return Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Container(
                  width: glowSize * (0.55 + 0.45 * t),
                  height: glowSize * (0.55 + 0.45 * t),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(
                      alpha: widget.active ? 0.28 * (1 - t) + 0.05 : 0.12,
                    ),
                  ),
                ),
                Container(
                  width: dotSize,
                  height: dotSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color,
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: widget.color.withValues(
                          alpha: widget.active ? 0.35 : 0.15,
                        ),
                        blurRadius: dotSize * 0.8,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
