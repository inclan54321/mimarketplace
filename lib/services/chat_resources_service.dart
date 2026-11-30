import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

class ChatResourcesService {
  static final ChatResourcesService instance =
      ChatResourcesService._();

  ChatResourcesService._();

  final AudioPlayer _inicio = AudioPlayer();
  final AudioPlayer _fin = AudioPlayer();

  Future<void>? _precarga;

  Future<void> precargar() {
    return _precarga ??= _preparar();
  }

  Future<void> _preparar() async {
    try {
      await Future.wait([
        _prepararSonido(
          _inicio,
          'sounds/start_record.wav',
        ),
        _prepararSonido(
          _fin,
          'sounds/stop_record.wav',
        ),
      ]);

      debugPrint('>>> [RECURSOS CHAT] Sonidos preparados');
    } catch (e) {
      _precarga = null;
      debugPrint('>>> [RECURSOS CHAT] Error: $e');
    }
  }

  Future<void> _prepararSonido(
    AudioPlayer player,
    String asset,
  ) async {
    await player.setReleaseMode(ReleaseMode.stop);
    await player.setSource(AssetSource(asset));
  }

  Future<void> reproducirSonido(String assetPath) async {
    try {
      await precargar();

      final esInicio = assetPath == 'sounds/start_record.wav';
      final player = esInicio ? _inicio : _fin;
      final otro = esInicio ? _fin : _inicio;

      await otro.stop();
      await player.stop();
      await player.resume();
    } catch (e) {
      debugPrint('>>> Error reproduciendo sonido UI: $e');
    }
  }
}