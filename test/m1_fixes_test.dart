import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sinaliza_app_libras/helpers/media_url_helper.dart';
import 'package:sinaliza_app_libras/services/libras_inference_service.dart';
import 'package:sinaliza_app_libras/views/challenge_sequence_screen.dart';
import 'package:sinaliza_app_libras/views/lesson_detail_screen.dart';
import 'package:sinaliza_app_libras/views/lesson_instruction_screen.dart';
import 'package:sinaliza_app_libras/views/profile_screen.dart';
import 'package:sinaliza_app_libras/widgets/privacy_policy_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('R1-CB2 firstNonEmptyMediaUrl', () {
    test('skips null, empty, whitespace, and literal "null" strings', () {
      expect(
        firstNonEmptyMediaUrl([
          null,
          '',
          '   ',
          'null',
          ' NULL ',
          '  https://cdn.example.com/a.png  ',
          'https://cdn.example.com/b.png',
        ]),
        equals('https://cdn.example.com/a.png'),
      );
    });

    test('returns null when all candidates are empty or invalid', () {
      expect(
        firstNonEmptyMediaUrl([null, '', '  \t ', 'null', 'Null']),
        isNull,
      );
    });

    test('skips non-String entries rather than coercing via toString()', () {
      expect(
        firstNonEmptyMediaUrl([123, 'https://cdn.example.com/a.png']),
        equals('https://cdn.example.com/a.png'),
      );
      expect(
        firstNonEmptyMediaUrl([123, true, {'url': 'https://cdn.example.com/b.png'}]),
        isNull,
      );
    });
  });

  group('R1-CB3-M sign formatting and normalization', () {
    test('formatSignDisplayLabel formats C_CEDILHA variants and snake_case labels', () {
      expect(LibrasInferenceService.formatSignDisplayLabel('C_CEDILHA'), equals('Ç'));
      expect(LibrasInferenceService.formatSignDisplayLabel('c_cedilha'), equals('Ç'));
      expect(LibrasInferenceService.formatSignDisplayLabel('c-cedilha'), equals('Ç'));
      expect(LibrasInferenceService.formatSignDisplayLabel('c cedilha'), equals('Ç'));
      expect(LibrasInferenceService.formatSignDisplayLabel('bom_dia'), equals('Bom dia'));
      expect(LibrasInferenceService.formatSignDisplayLabel('bem_vindo'), equals('Bem-vindo'));
      expect(LibrasInferenceService.formatSignDisplayLabel('Nenhum'), equals('Nenhum'));
      expect(
        LibrasInferenceService.formatSignDisplayLabel('Aguardando...'),
        equals('Aguardando...'),
      );
    });

    test('normalizeSymbol preserves Ç -> c_cedilha for model matching', () {
      expect(LibrasInferenceService.normalizeSymbol('Ç'), equals('c_cedilha'));
      expect(LibrasInferenceService.normalizeSymbol('ç'), equals('c_cedilha'));
      expect(
        LibrasInferenceService.normalizeSymbol('C_CEDILHA'),
        equals('c_cedilha'),
      );
      expect(
        LibrasInferenceService.normalizeSymbol('c-cedilha'),
        equals('c_cedilha'),
      );
      expect(
        LibrasInferenceService.normalizeSymbol('c cedilha'),
        equals('c_cedilha'),
      );
    });
  });

  group('R1-CB8 ONNX scoped X-mirroring and LSTM zero guard', () {
    late LibrasInferenceService service;
    late Map<String, dynamic> alphabetData;

    setUpAll(() async {
      service = LibrasInferenceService();
      await service.initialize();
      final file = File('test/reconstructed_alphabet.json');
      final jsonContent = await file.readAsString();
      alphabetData = json.decode(jsonContent) as Map<String, dynamic>;
    });

    test('predictAlphabet matches X-mirrored (-x) hands in both 132..194 and 195..257 when targetSign is provided', () async {
      int matchedPrimarySlot = 0;
      int matchedSecondarySlot = 0;

      for (final entry in alphabetData.entries) {
        final String letter = entry.key;
        final List<dynamic> rawPoints = entry.value as List<dynamic>;

        final List<double> mirroredIn132 = List<double>.filled(258, 0.0);
        final List<double> mirroredIn195 = List<double>.filled(258, 0.0);
        for (int i = 0; i < 21; i++) {
          final List<dynamic> pt = rawPoints[i] as List<dynamic>;
          final double negX = -(pt[0] as num).toDouble();
          final double y = (pt[1] as num).toDouble();
          final double z = (pt[2] as num).toDouble();

          mirroredIn132[132 + i * 3] = negX;
          mirroredIn132[132 + i * 3 + 1] = y;
          mirroredIn132[132 + i * 3 + 2] = z;

          mirroredIn195[195 + i * 3] = negX;
          mirroredIn195[195 + i * 3 + 1] = y;
          mirroredIn195[195 + i * 3 + 2] = z;
        }

        final resPrimary = await service.predictAlphabet(
          mirroredIn132,
          targetSign: letter,
        );
        if (LibrasInferenceService.normalizeSymbol(
              (resPrimary['prediction'] as String?) ?? '',
            ) ==
            LibrasInferenceService.normalizeSymbol(letter)) {
          matchedPrimarySlot++;
        }

        final resSecondary = await service.predictAlphabet(
          mirroredIn195,
          targetSign: letter,
        );
        if (LibrasInferenceService.normalizeSymbol(
              (resSecondary['prediction'] as String?) ?? '',
            ) ==
            LibrasInferenceService.normalizeSymbol(letter)) {
          matchedSecondarySlot++;
        }
      }

      expect(matchedPrimarySlot, equals(alphabetData.length));
      expect(matchedSecondarySlot, equals(alphabetData.length));
    });

    test('predict returns Nenhum with 0.0 confidence for all-zero 30x258 sequence', () async {
      final List<List<double>> zeros30x258 = List<List<double>>.generate(
        30,
        (_) => List<double>.filled(258, 0.0),
      );

      final result = await service.predict(zeros30x258);
      expect(result['prediction'], equals('Nenhum'));
      expect(result['confidence'], equals(0.0));
    });

    test('predict returns Nenhum when pose is non-zero but both hands are all zero', () async {
      final List<List<double>> poseOnly = List<List<double>>.generate(30, (f) {
        final List<double> frame = List<double>.filled(258, 0.0);
        frame[11 * 4] = -0.5;
        frame[12 * 4] = 0.5;
        frame[15 * 4] = 0.1 * f / 30.0;
        return frame;
      });

      final result = await service.predict(poseOnly, targetSign: 'bom_dia');
      expect(result['prediction'], equals('Nenhum'));
      expect(result['confidence'], equals(0.0));
    });

    test('predictAlphabet returns Nenhum with 0.0 confidence when pose is non-zero but hands (132..257) are all zero', () async {
      final List<double> poseOnly258 = List<double>.filled(258, 0.0);
      poseOnly258[11 * 4] = -0.5;
      poseOnly258[12 * 4] = 0.5;
      poseOnly258[15 * 4] = 0.2;

      final result = await service.predictAlphabet(poseOnly258);
      expect(result['prediction'], equals('Nenhum'));
      expect(result['confidence'], equals(0.0));
    });
  });

  group('Proactive UI overflow check (360x640)', () {
    testWidgets('PrivacyPolicyDialog renders without overflow on 360x640 screen', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PrivacyPolicyDialog(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Privacidade e Proteção de Dados (LGPD)'), findsOneWidget);
      expect(find.text('ENTENDI'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('LessonInstructionScreen with long title renders without overflow on 360x640 at textScale 1.3', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: const LessonInstructionScreen(
            lesson: {
              'id': 1,
              'title': 'Letra A — Alfabeto Manual Completo',
              'description': 'Feche os dedos formando um punho com o polegar apoiado ao lado.',
              'gif_url': 'assets/tutorials/letra_a.png',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('INSTRUÇÕES DA LIÇÃO'), findsOneWidget);
      expect(find.text('Letra A — Alfabeto Manual Completo'), findsOneWidget);
      expect(find.text('PRATICAR AGORA'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ProfileScreen renders without overflow on 360x640 at textScale 1.3', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: const ProfileScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sou Professor / Educador'), findsOneWidget);
      expect(find.text('Ou continue com'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ChallengeSequenceScreen intro renders without overflow on 360x640 at textScale 1.3', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: const ChallengeSequenceScreen(
            lessons: [
              {'id': 1, 'title': 'Letra A', 'type': 'estatico'},
              {'id': 2, 'title': 'Letra B', 'type': 'estatico'},
            ],
            moduleId: 1,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.text('Começar Desafio'), findsOneWidget);
      expect(find.text('Sustente o sinal por 1 segundo'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Verify clean disposal while async initialization may still be pending
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    });

    testWidgets('LessonDetailScreen renders without overflow on 360x640 at textScale 1.3 and disposes cleanly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: const LessonDetailScreen(
            lesson: {
              'id': 1,
              'title': 'Letra A — Alfabeto Manual Completo',
              'type': 'estatico',
              'gif_url': 'assets/tutorials/letra_a.png',
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Acerte o sinal para liberar'), findsOneWidget);
      expect(find.text('Enviar Sinal para Revisão'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Verify clean disposal mid-async initialization
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    });
  });
}
