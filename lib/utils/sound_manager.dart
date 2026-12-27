import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/foundation.dart';

/// Centraliza la reproducción de audio y permite que el juego siga funcionando
/// cuando el sistema no puede reproducir sonido (por ejemplo, Linux sin los
/// plugins de GStreamer instalados).
class SoundManager {
  bool enabled = true;
  bool _initialized = false;

  Future<void> initialize() async {
    // En Linux, audioplayers envía los errores de GStreamer por el event stream
    // y los imprime a través de AudioLogger aunque los Futures terminen con
    // éxito. Silenciar el logger evita el ruido en consola en esa plataforma.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
      AudioLogger.logLevel = AudioLogLevel.none;
    }

    if (_initialized || !enabled) {
      return;
    }

    try {
      await FlameAudio.bgm.initialize();
      _initialized = true;
    } catch (error) {
      _disable(error);
    }
  }

  Future<void> playBgm(String fileName, {double volume = 0.1}) async {
    if (!enabled) {
      return;
    }

    await initialize();
    if (!enabled) {
      return;
    }

    try {
      await FlameAudio.bgm.play(fileName, volume: volume);
    } catch (error) {
      _disable(error);
    }
  }

  Future<AudioPlayer?> loopSfx(String fileName, {double volume = 1.0}) async {
    if (!enabled) {
      return null;
    }

    try {
      return await FlameAudio.loop(fileName, volume: volume);
    } catch (error) {
      _disable(error);
      return null;
    }
  }

  Future<void> playSfx(String fileName, {double volume = 1.0}) async {
    if (!enabled) {
      return;
    }

    try {
      await FlameAudio.play(fileName, volume: volume);
    } catch (error) {
      _disable(error);
    }
  }

  Future<void> stopBgm() async {
    if (!_initialized) {
      return;
    }

    try {
      await FlameAudio.bgm.stop();
    } catch (_) {
      // El audio ya no está disponible; no afecta al juego.
    }
  }

  Future<void> setEnabled(bool value) async {
    enabled = value;
    if (!enabled) {
      await stopBgm();
      return;
    }
    await initialize();
  }

  void _disable(Object error) {
    enabled = false;
    if (kDebugMode) {
      debugPrint('Audio desactivado: $error');
    }
  }
}
