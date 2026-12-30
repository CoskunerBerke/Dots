import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';
import 'privacy_policy_sheet.dart';
import 'tactile_button.dart';

/// Concise visual-first "Nasıl Oynanır" sheet inspired by the reference
/// mockup's two mini illustrations ("Sayıları sırayla birleştir" &
/// "Tüm kareleri doldur").
class HowToPlaySheet extends StatelessWidget {
  const HowToPlaySheet({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.min(MediaQuery.sizeOf(context).height * 0.86, 680.0),
        ),
        child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 40,
                height: 4.5,
                decoration: BoxDecoration(
                  color: DotsColors.boardFrameLip,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              DotsCopy.howToPlayTitle,
              textAlign: TextAlign.center,
              style: DotsTypography.display(
                fontSize: 24,
                color: DotsColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 18),

            // Two core visual rule cards matching the mockup's visual clarity
            Row(
              children: <Widget>[
                Expanded(
                  child: _VisualRuleTile(
                    caption: 'Sayıları sırayla birleştir',
                    painter: _ConnectOrderIllustration(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _VisualRuleTile(
                    caption: 'Tüm kareleri doldur',
                    painter: _FillEveryCellIllustration(),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),
            const _RuleBullet(
              index: 1,
              text: "Sayıları 1'den başlayarak sırayla birleştir.",
            ),
            const SizedBox(height: 10),
            const _RuleBullet(
              index: 2,
              text:
                  'Çizgi kendi üzerinden geçemez; geri çekerek düzeltebilirsin.',
            ),
            const SizedBox(height: 10),
            const _RuleBullet(
              index: 3,
              text: 'Son sayıya ulaştığında boş kare kalmamalı.',
            ),

            const SizedBox(height: 22),
            TactileKeycapButton(
              key: const ValueKey<String>('how_to_play_close_btn'),
              height: 50,
              borderRadius: 16,
              lipHeight: 4.0,
              faceColor: DotsColors.primaryCtaFace,
              lipColor: DotsColors.primaryCtaLip,
              borderColor: null,
              onPressed: () {
                Navigator.of(context)
                    .popUntil((Route<dynamic> route) => route.isFirst);
              },
              child: Text(
                DotsCopy.understoodCta,
                style: DotsTypography.body(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: TextButton(
                key: const ValueKey<String>('how_to_play_privacy_btn'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: const Size(44, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    constraints: const BoxConstraints(maxWidth: 560),
                    backgroundColor: DotsColors.sheetSurface,
                    barrierColor: DotsColors.modalScrim,
                    builder: (BuildContext sheetContext) =>
                        const PrivacyPolicySheet(),
                  );
                },
                child: Text(
                  DotsCopy.privacyPolicyTitle,
                  style: DotsTypography.body(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: DotsColors.inkSecondary,
                  ).copyWith(
                    decoration: TextDecoration.underline,
                    decorationColor: DotsColors.inkMuted,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              DotsCopy.studioSignature,
              textAlign: TextAlign.center,
              style: DotsTypography.body(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: DotsColors.inkMuted,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _VisualRuleTile extends StatelessWidget {
  const _VisualRuleTile({
    required this.caption,
    required this.painter,
  });

  final String caption;
  final CustomPainter painter;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
      decoration: BoxDecoration(
        color: DotsColors.pillSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: DotsColors.pillBorder, width: 1.3),
      ),
      child: Column(
        children: <Widget>[
          SizedBox(
            height: 68,
            width: double.infinity,
            child: CustomPaint(painter: painter),
          ),
          const SizedBox(height: 10),
          Text(
            caption,
            textAlign: TextAlign.center,
            style: DotsTypography.body(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: DotsColors.inkPrimary,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }
}

class _RuleBullet extends StatelessWidget {
  const _RuleBullet({
    required this.index,
    required this.text,
  });

  final int index;
  final String text;

  @override
  Widget build(BuildContext context) {
    final CheckpointColorSet colors = DotsColors.checkpoint(index);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 24,
          height: 24,
          margin: const EdgeInsets.only(top: 1),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.face,
            borderRadius: BorderRadius.circular(8),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$index',
              style: DotsTypography.tileNumeral(fontSize: 13),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: DotsTypography.body(
              fontSize: 13.5,
              color: DotsColors.inkSecondary,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

class _ConnectOrderIllustration extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double cy = size.height / 2.0;
    final List<Offset> centers = <Offset>[
      Offset(size.width * 0.20, cy),
      Offset(size.width * 0.50, cy),
      Offset(size.width * 0.80, cy),
    ];

    final Paint ribbonPaint = Paint()
      ..shader = ui.Gradient.linear(
        centers.first,
        centers.last,
        <Color>[
          DotsColors.checkpoint(1).face,
          DotsColors.checkpoint(2).face,
          DotsColors.checkpoint(3).face,
        ],
        const <double>[0.0, 0.5, 1.0],
      )
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(centers.first, centers.last, ribbonPaint);

    for (var i = 0; i < 3; i++) {
      final CheckpointColorSet c = DotsColors.checkpoint(i + 1);
      final Rect rect = Rect.fromCenter(center: centers[i], width: 28, height: 28);
      final RRect rRect = RRect.fromRectAndRadius(rect, const Radius.circular(8));
      canvas.drawRRect(rRect.shift(const Offset(0, 2.5)), Paint()..color = c.lip);
      canvas.drawRRect(rRect, Paint()..color = c.face);

      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: DotsTypography.tileNumeral(fontSize: 15),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          rect.center.dx - tp.width / 2,
          rect.center.dy - tp.height / 2,
        ),
      );
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FillEveryCellIllustration extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const double boardSide = 60.0;
    const double cell = boardSide / 3.0;
    final Offset origin = Offset(
      (size.width - boardSide) / 2.0,
      (size.height - boardSide) / 2.0,
    );
    final Rect rect = Rect.fromLTWH(origin.dx, origin.dy, boardSide, boardSide);
    final RRect rRect = RRect.fromRectAndRadius(rect, const Radius.circular(10));

    canvas.save();
    canvas.clipRRect(rRect);
    canvas.drawRect(rect, Paint()..color = DotsColors.cellEmpty);

    // Mini 3x3 Hamiltonian S-path with pastel fills
    const List<({int r, int c})> cells = <({int r, int c})>[
      (r: 0, c: 0),
      (r: 1, c: 0),
      (r: 2, c: 0),
      (r: 2, c: 1),
      (r: 1, c: 1),
      (r: 0, c: 1),
      (r: 0, c: 2),
      (r: 1, c: 2),
      (r: 2, c: 2),
    ];

    for (var i = 0; i < cells.length; i++) {
      final Color hue = Color.lerp(
            DotsColors.checkpoint(2).face,
            DotsColors.checkpoint(5).face,
            i / (cells.length - 1),
          ) ??
          DotsColors.checkpoint(2).face;
      canvas.drawRect(
        Rect.fromLTWH(
          origin.dx + cells[i].c * cell,
          origin.dy + cells[i].r * cell,
          cell,
          cell,
        ),
        Paint()..color = DotsColors.cellTintFromFace(hue),
      );
    }

    final Paint gridPaint = Paint()
      ..color = DotsColors.gridLine
      ..strokeWidth = 1.0;
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(
        Offset(origin.dx + i * cell, origin.dy),
        Offset(origin.dx + i * cell, origin.dy + boardSide),
        gridPaint,
      );
      canvas.drawLine(
        Offset(origin.dx, origin.dy + i * cell),
        Offset(origin.dx + boardSide, origin.dy + i * cell),
        gridPaint,
      );
    }

    final Path path = Path();
    for (var i = 0; i < cells.length; i++) {
      final Offset p = Offset(
        origin.dx + (cells[i].c + 0.5) * cell,
        origin.dy + (cells[i].r + 0.5) * cell,
      );
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomRight,
          <Color>[
            DotsColors.checkpoint(2).face,
            DotsColors.checkpoint(4).face,
            DotsColors.checkpoint(5).face,
          ],
          const <double>[0.0, 0.55, 1.0],
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();

    canvas.drawRRect(
      rRect,
      Paint()
        ..color = DotsColors.boardFrameLip
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
