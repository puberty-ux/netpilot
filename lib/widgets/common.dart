import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

class NPCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;
  const NPCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? NP.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(text.toUpperCase(),
                style: const TextStyle(
                    color: NP.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const IconBadge(this.icon, {super.key, this.color = NP.accent, this.size = 44});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(icon, color: color, size: size * 0.52),
    );
  }
}

class StatusDot extends StatelessWidget {
  final Color color;
  const StatusDot(this.color, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 6)],
        ),
      );
}

class InfoNote extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color color;
  const InfoNote(this.text, {super.key, this.icon = Icons.info_outline_rounded, this.color = NP.accent2});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(color: NP.text, fontSize: 13, height: 1.35))),
        ],
      ),
    );
  }
}

/// Two-line live traffic chart.
class TrafficChart extends StatelessWidget {
  final List<double> down;
  final List<double> up;
  const TrafficChart({super.key, required this.down, required this.up});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 120,
      width: double.infinity,
      child: CustomPaint(painter: _ChartPainter(List.of(down), List.of(up))),
    );
  }
}

class _ChartPainter extends CustomPainter {
  final List<double> down, up;
  _ChartPainter(this.down, this.up);

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = NP.line
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final maxV = [...down, ...up, 1.0].reduce(math.max) * 1.15;
    _series(canvas, size, down, NP.download, maxV);
    _series(canvas, size, up, NP.upload, maxV);
  }

  void _series(Canvas canvas, Size size, List<double> v, Color c, double maxV) {
    if (v.length < 2) return;
    const slots = 60;
    final dx = size.width / (slots - 1);
    final startX = size.width - dx * (v.length - 1);
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final x = startX + dx * i;
      final y = size.height - (v[i] / maxV) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(startX, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c.withValues(alpha: 0.30), c.withValues(alpha: 0.0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = c
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => true;
}
