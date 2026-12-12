import 'dart:math' as math;
import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart';
import 'package:onnxruntime/onnxruntime.dart';

class LibrasInferenceService {
  static final LibrasInferenceService _instance = LibrasInferenceService._internal();
  factory LibrasInferenceService() => _instance;
  LibrasInferenceService._internal();

  OrtSession? _sessionLstm;
  OrtSession? _sessionMlp;
  List<String> _classMapLstm = [];
  List<String> _classMapMlp = [];
  bool _isInitialized = false;

  bool get isInitialized => _isInitialized;

  /// Inicializa os modelos ONNX e dicionários de sinais.
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      OrtEnv.instance.init();
      final sessionOptions = OrtSessionOptions();

      // --- CARREGA LSTM (Palavras) ---
      final rawLstm = await rootBundle.load('assets/models/modelo_lstm_libras.onnx');
      _sessionLstm = OrtSession.fromBuffer(
        rawLstm.buffer.asUint8List(rawLstm.offsetInBytes, rawLstm.lengthInBytes), 
        sessionOptions,
      );
      final jsonLstm = await rootBundle.loadString('assets/models/class_map_lstm.json');
      final mapLstm = json.decode(jsonLstm) as Map<String, dynamic>;
      _classMapLstm = List<String>.filled(mapLstm.length, '');
      mapLstm.forEach((k, v) { if (int.tryParse(k) != null) _classMapLstm[int.parse(k)] = v.toString(); });

      // --- CARREGA MLP (Alfabeto) ---
      final rawMlp = await rootBundle.load('assets/models/modelo_mlp_alfabeto.onnx');
      _sessionMlp = OrtSession.fromBuffer(
        rawMlp.buffer.asUint8List(rawMlp.offsetInBytes, rawMlp.lengthInBytes), 
        sessionOptions,
      );
      final jsonMlp = await rootBundle.loadString('assets/models/class_map_alfabeto.json');
      final decodedMlp = json.decode(jsonMlp);
      if (decodedMlp is List) {
        _classMapMlp = decodedMlp.map((e) => e.toString()).toList();
      } else if (decodedMlp is Map) {
        _classMapMlp = List<String>.filled(decodedMlp.length, '');
        decodedMlp.forEach((k, v) { if (int.tryParse(k.toString()) != null) _classMapMlp[int.parse(k.toString())] = v.toString(); });
      }

      _isInitialized = true;
      debugPrint("🧠 LibrasInferenceService inicializado com sucesso (LSTM + MLP)");
    } catch (e) {
      debugPrint("❌ Erro ao inicializar LibrasInferenceService: $e");
      rethrow;
    }
  }

  /// Retorna o nome do sinal predito com base no index
  String getSignName(int index) {
    if (index >= 0 && index < _classMapLstm.length) {
      return _classMapLstm[index];
    }
    return 'Desconhecido';
  }

  /// Aplica a função Softmax em um array de logits
  List<double> _softmax(List<double> logits) {
    final double maxLogit = logits.reduce((curr, next) => curr > next ? curr : next);
    double sumExp = 0.0;
    final List<double> exps = logits.map((e) {
      final double exp = math.exp(e - maxLogit);
      sumExp += exp;
      return exp;
    }).toList();
    return exps.map((e) => e / sumExp).toList();
  }

  static String normalizeSymbol(String text) {
    String s = text.toLowerCase().trim();
    s = s
        .replaceAll('c-cedilha', 'c_cedilha')
        .replaceAll('c cedilha', 'c_cedilha')
        .replaceAll('ç', 'c_cedilha');
    s = s.replaceAll(RegExp(r'[?!.,;:()\[\]{}]'), '');
    return s
        .replaceAll(RegExp(r'[áàâãä]'), 'a')
        .replaceAll(RegExp(r'[éèêë]'), 'e')
        .replaceAll(RegExp(r'[íìîï]'), 'i')
        .replaceAll(RegExp(r'[óòôõö]'), 'o')
        .replaceAll(RegExp(r'[úùûü]'), 'u')
        .replaceAll(RegExp(r'[\s/|-]+'), '_')
        .trim();
  }

  static String formatSignDisplayLabel(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed == 'Nenhum' ||
        trimmed == 'Aguardando...') {
      return trimmed;
    }
    final String lower = trimmed.toLowerCase();
    if (lower == 'c_cedilha' ||
        lower == 'c-cedilha' ||
        lower == 'c cedilha') {
      return 'Ç';
    }
    if (trimmed.length == 1) {
      return trimmed.toUpperCase();
    }
    const Map<String, String> specialLabels = {
      'bem_vindo': 'Bem-vindo',
      'boa_noite': 'Boa noite',
      'boa_tarde': 'Boa tarde',
      'bom_dia': 'Bom dia',
      'brincar_jogar': 'Brincar / Jogar',
      'pedir_ajuda': 'Pedir ajuda',
      'tudo_bem': 'Tudo bem',
    };
    if (specialLabels.containsKey(lower)) {
      return specialLabels[lower]!;
    }
    final String spaced = trimmed.replaceAll('_', ' ').trim();
    if (spaced.isEmpty) return trimmed;
    return spaced[0].toUpperCase() + spaced.substring(1);
  }

  static const List<List<int>> _poseSymmetricPairs = [
    [1, 4],
    [2, 5],
    [3, 6],
    [7, 8],
    [9, 10],
    [11, 12],
    [13, 14],
    [15, 16],
    [17, 18],
    [19, 20],
    [21, 22],
    [23, 24],
    [25, 26],
    [27, 28],
    [29, 30],
    [31, 32],
  ];

  bool _areAllHandsZero(List<List<double>> sequence) {
    for (final frame in sequence) {
      if (frame.length < 258) continue;
      for (int i = 132; i < 258; i++) {
        if (frame[i] != 0.0) return false;
      }
    }
    return true;
  }

  List<double> _mirrorFrameX(
    List<double> frame, {
    required bool swapHands,
    bool mirrorPose = false,
  }) {
    final List<double> out = List<double>.from(frame);

    if (mirrorPose && out.length >= 132) {
      for (int i = 0; i < 33; i++) {
        final int xIdx = i * 4;
        if (out[xIdx] != 0.0) {
          out[xIdx] = -out[xIdx];
        }
      }
      for (final List<int> pair in _poseSymmetricPairs) {
        final int lBase = pair[0] * 4;
        final int rBase = pair[1] * 4;
        for (int k = 0; k < 4; k++) {
          final double tmp = out[lBase + k];
          out[lBase + k] = out[rBase + k];
          out[rBase + k] = tmp;
        }
      }
    }

    if (out.length >= 258) {
      for (int i = 0; i < 21; i++) {
        final int leftX = 132 + i * 3;
        final int rightX = 195 + i * 3;
        if (out[leftX] != 0.0) out[leftX] = -out[leftX];
        if (out[rightX] != 0.0) out[rightX] = -out[rightX];
      }

      if (swapHands) {
        for (int i = 0; i < 63; i++) {
          final double tmp = out[132 + i];
          out[132 + i] = out[195 + i];
          out[195 + i] = tmp;
        }
      }
    }

    return out;
  }

  List<List<double>> _mirrorSequenceX(
    List<List<double>> sequence, {
    required bool swapHands,
  }) {
    return sequence
        .map((frame) => _mirrorFrameX(frame, swapHands: swapHands, mirrorPose: true))
        .toList();
  }

  /// Inferência para Palavras (Modelo LSTM)
  Future<Map<String, dynamic>> predict(
    List<List<double>> sequence30x258, {
    String? targetSign,
  }) async {
    if (_sessionLstm == null || sequence30x258.length != 30) {
      return {'prediction': 'Nenhum', 'confidence': 0.0};
    }
    if (_areAllHandsZero(sequence30x258)) {
      return {'prediction': 'Nenhum', 'confidence': 0.0};
    }
    
    try {
      final res1 = await _runLstmInternal(sequence30x258);

      // O Candidato 2 (Invertido) funciona como redundância para canhotos
      final swappedSeq = sequence30x258.map((frame) {
        final swappedFrame = List<double>.from(frame);
        for (int i = 0; i < 63; i++) {
          final tmp = swappedFrame[132 + i];
          swappedFrame[132 + i] = swappedFrame[195 + i];
          swappedFrame[195 + i] = tmp;
        }
        return swappedFrame;
      }).toList();

      final res2 = await _runLstmInternal(swappedSeq);

      final String pred1 = (res1['prediction'] as String?) ?? '';
      final double conf1 = (res1['confidence'] as num?)?.toDouble() ?? 0.0;

      final String pred2 = (res2['prediction'] as String?) ?? '';
      final double conf2 = (res2['confidence'] as num?)?.toDouble() ?? 0.0;

      // Se há um alvo esperado (da lição atual), prioriza o candidato que valida o alvo
      if (targetSign != null && targetSign.isNotEmpty) {
        final normTarget = normalizeSymbol(targetSign);
        final match1 = normalizeSymbol(pred1) == normTarget && conf1 >= 0.25;
        final match2 = normalizeSymbol(pred2) == normTarget && conf2 >= 0.25;

        if (match1 && match2) {
          return conf1 >= conf2 ? res1 : res2;
        } else if (match1) {
          return res1;
        } else if (match2) {
          return res2;
        }

        // Fallback espelhado em X (-x) apenas quando há targetSign e res1/res2 não validaram o alvo
        final res3 = await _runLstmInternal(
          _mirrorSequenceX(sequence30x258, swapHands: false),
        );
        final res4 = await _runLstmInternal(
          _mirrorSequenceX(sequence30x258, swapHands: true),
        );

        final String pred3 = (res3['prediction'] as String?) ?? '';
        final double conf3 = (res3['confidence'] as num?)?.toDouble() ?? 0.0;
        final String pred4 = (res4['prediction'] as String?) ?? '';
        final double conf4 = (res4['confidence'] as num?)?.toDouble() ?? 0.0;

        final bool match3 = normalizeSymbol(pred3) == normTarget && conf3 >= 0.25;
        final bool match4 = normalizeSymbol(pred4) == normTarget && conf4 >= 0.25;

        if (match3 && match4) {
          return conf3 >= conf4 ? res3 : res4;
        } else if (match3) {
          return res3;
        } else if (match4) {
          return res4;
        }
      }

      return conf2 > conf1 ? res2 : res1;
    } catch (e) { 
      debugPrint("❌ Erro no ONNX (LSTM): $e");
      return {'prediction': 'Nenhum', 'confidence': 0.0}; 
    }
  }

  Future<Map<String, dynamic>> _runLstmInternal(List<List<double>> seq) async {
    final flatList = seq.expand((row) => row).toList();
    final inputOrt = OrtValueTensor.createTensorWithDataList(Float32List.fromList(flatList), [1, 30, 258]);
    final runOptions = OrtRunOptions();
    List<OrtValue?>? outputs;
    
    try {
      outputs = await _sessionLstm!.runAsync(runOptions, {'input': inputOrt});
      final rawProbs = outputs?.first?.value as List<dynamic>?;
      if (rawProbs == null) return {'prediction': 'Nenhum', 'confidence': 0.0};

      final logits = (rawProbs[0] as List).map((e) => (e as num).toDouble()).toList();
      final probs = _softmax(logits);

      double maxProb = -1.0;
      int maxIdx = -1;
      for (int i = 0; i < probs.length; i++) {
        if (probs[i] > maxProb) { maxProb = probs[i]; maxIdx = i; }
      }
      return {'prediction': _classMapLstm[maxIdx], 'confidence': maxProb};
    } finally {
      inputOrt.release();
      runOptions.release();
      if (outputs != null) {
        for (final o in outputs) {
          o?.release();
        }
      }
    }
  }

  /// Inferência para Alfabeto (Modelo MLP)
  Future<Map<String, dynamic>> predictAlphabet(
    List<double> features258, {
    String? targetSign,
  }) async {
    if (_sessionMlp == null) return {'prediction': 'Nenhum', 'confidence': 0.0};
    
    if (features258.length < 258 || _areAllHandsZero([features258])) {
      return {'prediction': 'Nenhum', 'confidence': 0.0};
    }
    
    try {
      final res1 = await _runMlpInternal(features258);

      final candidate2 = List<double>.from(features258);
      for (int i = 0; i < 63; i++) {
        final tmp = candidate2[132 + i];
        candidate2[132 + i] = candidate2[195 + i];
        candidate2[195 + i] = tmp;
      }
      final res2 = await _runMlpInternal(candidate2);

      final String pred1 = (res1['prediction'] as String?) ?? '';
      final double conf1 = (res1['confidence'] as num?)?.toDouble() ?? 0.0;

      final String pred2 = (res2['prediction'] as String?) ?? '';
      final double conf2 = (res2['confidence'] as num?)?.toDouble() ?? 0.0;

      // Se há um alvo esperado (da lição atual), prioriza o candidato que valida o alvo
      if (targetSign != null && targetSign.isNotEmpty) {
        final normTarget = normalizeSymbol(targetSign);
        final match1 = normalizeSymbol(pred1) == normTarget && conf1 >= 0.25;
        final match2 = normalizeSymbol(pred2) == normTarget && conf2 >= 0.25;

        if (match1 && match2) {
          return conf1 >= conf2 ? res1 : res2;
        } else if (match1) {
          return res1;
        } else if (match2) {
          return res2;
        }

        // Fallback espelhado em X (-x) apenas quando há targetSign e res1/res2 não validaram o alvo
        final res3 = await _runMlpInternal(
          _mirrorFrameX(features258, swapHands: false),
        );
        final res4 = await _runMlpInternal(
          _mirrorFrameX(features258, swapHands: true),
        );

        final String pred3 = (res3['prediction'] as String?) ?? '';
        final double conf3 = (res3['confidence'] as num?)?.toDouble() ?? 0.0;
        final String pred4 = (res4['prediction'] as String?) ?? '';
        final double conf4 = (res4['confidence'] as num?)?.toDouble() ?? 0.0;

        final bool match3 = normalizeSymbol(pred3) == normTarget && conf3 >= 0.25;
        final bool match4 = normalizeSymbol(pred4) == normTarget && conf4 >= 0.25;

        if (match3 && match4) {
          return conf3 >= conf4 ? res3 : res4;
        } else if (match3) {
          return res3;
        } else if (match4) {
          return res4;
        }
      }

      return conf2 > conf1 ? res2 : res1;
    } catch (e) {
      debugPrint("❌ Erro no ONNX (MLP): $e");
      return {'prediction': 'Nenhum', 'confidence': 0.0};
    }
  }

  Future<Map<String, dynamic>> _runMlpInternal(List<double> feat) async {
    final inputOrt = OrtValueTensor.createTensorWithDataList(Float32List.fromList(feat), [1, 258]);
    final runOptions = OrtRunOptions();
    List<OrtValue?>? outputs;
    
    try {
      outputs = await _sessionMlp!.runAsync(runOptions, {'input': inputOrt});
      final rawProbs = outputs?.first?.value as List<dynamic>?;
      if (rawProbs == null) return {'prediction': 'Nenhum', 'confidence': 0.0};

      final logits = (rawProbs[0] as List).map((e) => (e as num).toDouble()).toList();
      final probs = _softmax(logits);

      double maxProb = -1.0;
      int maxIdx = -1;
      for (int i = 0; i < probs.length; i++) {
        if (probs[i] > maxProb) { maxProb = probs[i]; maxIdx = i; }
      }
      return {'prediction': _classMapMlp[maxIdx], 'confidence': maxProb};
    } finally {
      inputOrt.release();
      runOptions.release();
      if (outputs != null) {
        for (final o in outputs) {
          o?.release();
        }
      }
    }
  }

  void dispose() {
    _sessionLstm?.release();
    _sessionMlp?.release();
    _sessionLstm = null;
    _sessionMlp = null;
    OrtEnv.instance.release();
    _isInitialized = false;
  }
}