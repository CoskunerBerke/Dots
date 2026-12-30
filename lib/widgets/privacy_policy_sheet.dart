import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';
import 'tactile_button.dart';

/// Offline sunlit-parchment in-app Privacy Policy sheet for Connect Games — Nokto
/// satisfying Apple Guideline 5.1.1 and Google Play User Data Policy.
class PrivacyPolicySheet extends StatefulWidget {
  const PrivacyPolicySheet({super.key});

  @override
  State<PrivacyPolicySheet> createState() => _PrivacyPolicySheetState();
}

class _PrivacyPolicySheetState extends State<PrivacyPolicySheet> {
  bool _closing = false;

  void _safeClose() {
    if (_closing) return;
    _closing = true;
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    if (route != null && !route.isFirst && route.isCurrent) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.min(MediaQuery.sizeOf(context).height * 0.84, 680.0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 6),
              child: Center(
                child: Container(
                  width: 40,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: DotsColors.boardFrameLip,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      DotsCopy.privacyPolicyTitle,
                      key: const ValueKey<String>('privacy_policy_title'),
                      textAlign: TextAlign.center,
                      style: DotsTypography.display(
                        fontSize: 23,
                        color: DotsColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      DotsCopy.studioSignature,
                      textAlign: TextAlign.center,
                      style: DotsTypography.body(
                        fontSize: 12.5,
                        color: DotsColors.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const _PrivacySectionCard(
                      icon: Icons.verified_user_outlined,
                      title: 'Kişisel Veri Toplanmaz',
                      body:
                          'Nokto, hiçbir kişisel verinizi (ad, e-posta, konum, cihaz kimliği veya kullanım analitiği) toplamaz, işlemez ve harici sunuculara göndermez.',
                    ),
                    const SizedBox(height: 10),
                    const _PrivacySectionCard(
                      icon: Icons.phonelink_lock_rounded,
                      title: 'Yalnızca Cihaz İçi Kayıt',
                      body:
                          'Tamamladığınız bölümler, en iyi süreleriniz ile ses ve titreşim tercihleriniz yalnızca cihazınızdaki yerel SQLite veritabanında (nokto.db) saklanır. Uygulamayı cihazınızdan kaldırdığınızda bu yerel kayıtlar otomatik olarak silinir; işletim sisteminizin yedekleme ayarlarına (iCloud veya Android Otomatik Yedekleme) bağlı olarak cihaz yedeğinize dahil edilebilir.',
                    ),
                    const SizedBox(height: 10),
                    const _PrivacySectionCard(
                      icon: Icons.block_rounded,
                      title: 'Reklam ve Takip Yok',
                      body:
                          'Uygulamada üçüncü taraf reklam ağı, çapraz uygulama takibi (ATT) veya izleme SDK’sı bulunmaz. Oyun internet bağlantısı olmadan tamamen çevrimdışı çalışır.',
                    ),
                    const SizedBox(height: 10),
                    const _PrivacySectionCard(
                      icon: Icons.mail_outline_rounded,
                      title: 'İletişim',
                      body:
                          'Gizlilikle ilgili sorularınız için bize ulaşabilirsiniz:\n${DotsCopy.supportEmail}\n\nTam Gizlilik Politikası:\n${DotsCopy.privacyPolicyUrl}',
                    ),
                    const SizedBox(height: 18),
                    TactileKeycapButton(
                      key: const ValueKey<String>('privacy_policy_close_btn'),
                      height: 48,
                      borderRadius: 16,
                      lipHeight: 3.5,
                      faceColor: DotsColors.primaryCtaFace,
                      lipColor: DotsColors.primaryCtaLip,
                      borderColor: null,
                      onPressed: _safeClose,
                      child: Text(
                        DotsCopy.closeCta,
                        style: DotsTypography.body(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivacySectionCard extends StatelessWidget {
  const _PrivacySectionCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: DotsColors.pillSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DotsColors.pillBorder, width: 1.2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 19, color: DotsColors.primaryCtaFace),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: DotsTypography.body(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: DotsColors.inkPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: DotsTypography.body(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: DotsColors.inkSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
