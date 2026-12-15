import 'package:material_ui/material_ui.dart';

/// Canlı gövde eğim açısı (Pitch) grafiği (±30° devrilme sınırı çizgileriyle).
class PitchChart extends StatelessWidget {
  const PitchChart({
    super.key,
    required this.samples,
  });

  final List<double> samples;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 120,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Canlı Eğim Açısı Grafiği (Pitch °)',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              Text(
                'Sınır: ±30°',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.error,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: CustomPaint(
              size: Size.infinite,
              painter: _PitchChartPainter(
                samples: samples,
                lineColor: scheme.primary,
                centerLineColor: scheme.outline,
                dangerColor: scheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PitchChartPainter extends CustomPainter {
  _PitchChartPainter({
    required this.samples,
    required this.lineColor,
    required this.centerLineColor,
    required this.dangerColor,
  });

  final List<double> samples;
  final Color lineColor;
  final Color centerLineColor;
  final Color dangerColor;

  static const double _maxRangeDeg = 35.0;

  @override
  void paint(Canvas canvas, Size size) {
    double yForDeg(double deg) {
      final clamped = deg.clamp(-_maxRangeDeg, _maxRangeDeg);
      final normalized = (clamped + _maxRangeDeg) / (2 * _maxRangeDeg);
      return size.height * (1.0 - normalized);
    }

    // 0° denge çizgisi
    final centerPaint = Paint()
      ..color = centerLineColor.withValues(alpha: 0.4)
      ..strokeWidth = 1;
    final yZero = yForDeg(0);
    canvas.drawLine(Offset(0, yZero), Offset(size.width, yZero), centerPaint);

    // ±30° devrilme sınırı çizgileri
    final dangerPaint = Paint()
      ..color = dangerColor.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    final yTopDanger = yForDeg(30);
    final yBotDanger = yForDeg(-30);
    canvas.drawLine(
      Offset(0, yTopDanger),
      Offset(size.width, yTopDanger),
      dangerPaint,
    );
    canvas.drawLine(
      Offset(0, yBotDanger),
      Offset(size.width, yBotDanger),
      dangerPaint,
    );

    if (samples.isEmpty) return;

    final path = Path();
    final stepX =
        samples.length > 1 ? size.width / (samples.length - 1) : size.width;

    for (var i = 0; i < samples.length; i++) {
      final x = samples.length == 1 ? size.width / 2 : i * stepX;
      final y = yForDeg(samples[i]);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final linePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    // Son değer noktası
    final lastX = samples.length == 1 ? size.width / 2 : size.width;
    final lastY = yForDeg(samples.last);
    final dotColor = samples.last.abs() > 30 ? dangerColor : lineColor;
    canvas.drawCircle(Offset(lastX, lastY), 4, Paint()..color = dotColor);
  }

  @override
  bool shouldRepaint(covariant _PitchChartPainter oldDelegate) => true;
}
