import 'package:flutter/material.dart';
import 'package:sinaliza_app_libras/theme/app_colors.dart';

class PrivacyPolicyDialog extends StatelessWidget {
  const PrivacyPolicyDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (context) => const PrivacyPolicyDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.darkBG2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: AppColors.neonGreen.withValues(alpha: 0.3),
        ),
      ),
      title: const Row(
        children: [
          Icon(Icons.privacy_tip_outlined, color: AppColors.neonGreen, size: 24),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Privacidade e Proteção de Dados (LGPD)',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      content: const SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _PrivacySection(
              icon: Icons.videocam_outlined,
              title: 'Processamento Local da Câmera (100% no Dispositivo)',
              description:
                  'O reconhecimento de sinais em tempo real utiliza modelos de Inteligência Artificial executados localmente no seu celular. Nenhum vídeo ou foto da sua câmera é gravado ou enviado automaticamente para servidores.',
            ),
            SizedBox(height: 14),
            _PrivacySection(
              icon: Icons.analytics_outlined,
              title: 'Envio Opcional de Amostras (Coleta Colaborativa)',
              description:
                  'Ao clicar em "Enviar Sinal para Revisão", você opta voluntariamente por enviar apenas coordenadas numéricas dos movimentos das mãos e postura (landmarks) para ajudar professores a aprimorar o reconhecimento em Libras, sem envio de imagens do seu rosto.',
            ),
            SizedBox(height: 14),
            _PrivacySection(
              icon: Icons.shield_outlined,
              title: 'Dados Cadastrais e Seus Direitos (Lei nº 13.709/2018)',
              description:
                  'Nome, e-mail e progresso de aprendizagem são utilizados exclusivamente para autenticação e acompanhamento pedagógico. Você pode editar seu nome ou excluir permanentemente sua conta e dados a qualquer momento em Meu Perfil > Excluir Conta Permanentemente.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'ENTENDI',
            style: TextStyle(
              color: AppColors.neonGreen,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
            ),
          ),
        ),
      ],
    );
  }
}

class _PrivacySection extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const _PrivacySection({
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.neonGreen, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12.5,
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
