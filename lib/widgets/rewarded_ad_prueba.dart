import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'dart:async';

class RewardedAdManager {
  static RewardedAd? _rewardedAd;
  static bool _mostrandoAnuncio = false;

  static Completer<bool>? _loadCompleter;
  static DateTime? _fechaCarga;

  // Margen de seguridad antes de la caducidad.
  static const Duration _vigencia =
      Duration(minutes: 55);

  // ID de prueba.
  static const String _adUnitId =
      'ca-app-pub-3940256099942544/5224354917';

  // ⚡ Comprobar si ya existe un anuncio válido.
  static bool get isAdLoaded {
    return _rewardedAd != null &&
        _fechaCarga != null &&
        !_mostrandoAnuncio &&
        DateTime.now().difference(_fechaCarga!) <
            _vigencia;
  }

  // ⚡ Precargar únicamente si es necesario.
  static void loadRewardedAd() {
    if (_mostrandoAnuncio) return;

    // Si ya tenemos uno válido, no consultar AdMob.
    if (isAdLoaded) {
      return;
    }

    // Evitar cargas simultáneas.
    if (_loadCompleter != null &&
        !_loadCompleter!.isCompleted) {
      return;
    }

    // Liberar un anuncio anterior caducado.
    final anterior = _rewardedAd;

    _rewardedAd = null;
    _fechaCarga = null;

    if (anterior != null) {
      unawaited(_liberarAnuncio(anterior));
    }

    final completer = Completer<bool>();
    _loadCompleter = completer;

    unawaited(_cargarAnuncio(completer));
  }

  static Future<void> _cargarAnuncio(
    Completer<bool> completer,
  ) async {
    try {
      debugPrint(
        '>>> 📢 [ADMOB] Iniciando carga de anuncio',
      );

      await RewardedAd.load(
        adUnitId: _adUnitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            _rewardedAd = ad;
            _fechaCarga = DateTime.now();

            if (!completer.isCompleted) {
              completer.complete(true);
            }

            debugPrint(
              '>>> ✅ [ADMOB] Anuncio guardado en memoria',
            );
          },
          onAdFailedToLoad: (error) {
            _rewardedAd = null;
            _fechaCarga = null;

            if (!completer.isCompleted) {
              completer.complete(false);
            }

            debugPrint(
              '>>> ❌ [ADMOB] Error de carga: $error',
            );
          },
        ),
      );
    } catch (e) {
      if (!completer.isCompleted) {
        completer.complete(false);
      }

      debugPrint(
        '>>> ❌ [ADMOB] Error: $e',
      );
    }
  }

  static Future<bool> waitForAdLoaded({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    // ⚡ Utilizar directamente el anuncio cacheado.
    if (isAdLoaded) return true;

    if (_mostrandoAnuncio) return false;

    loadRewardedAd();

    final completer = _loadCompleter;

    if (completer == null) return false;

    try {
      await completer.future.timeout(timeout);
      return isAdLoaded;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> showRewardedAd({
    required VoidCallback onRewarded,
    required VoidCallback onDismissed,
  }) async {
    if (_mostrandoAnuncio) return false;

    if (!isAdLoaded) {
      loadRewardedAd();
      return false;
    }

    final anuncio = _rewardedAd!;

    // Retirar de la caché antes de mostrarlo.
    _rewardedAd = null;
    _fechaCarga = null;
    _mostrandoAnuncio = true;

    bool rewarded = false;
    bool finalizado = false;

    final resultado = Completer<bool>();

    void finalizar() {
      if (finalizado) return;

      finalizado = true;
      _mostrandoAnuncio = false;

      unawaited(_liberarAnuncio(anuncio));

      if (!resultado.isCompleted) {
        resultado.complete(rewarded);
      }
    }

    // Registrar callbacks ANTES de mostrar.
    anuncio.fullScreenContentCallback =
        FullScreenContentCallback(
      onAdShowedFullScreenContent: (ad) {
        debugPrint(
          '>>> 📢 [ADMOB] Mostrando anuncio cacheado',
        );
      },
      onAdDismissedFullScreenContent: (ad) {
        debugPrint(
          '>>> 📢 [ADMOB] Anuncio cerrado',
        );

        finalizar();

        if (!rewarded) {
          try {
            onDismissed();
          } catch (e) {
            debugPrint('>>> [ADMOB] Error callback: $e');
          }
        }
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint(
          '>>> ❌ [ADMOB] Error mostrando: $error',
        );

        finalizar();
      },
    );

    try {
      await anuncio.show(
        onUserEarnedReward: (ad, reward) {
          if (rewarded) return;

          rewarded = true;

          debugPrint('>>> ✅ [ADMOB] Recompensa recibida correctamente');

          try {
            onRewarded();
          } catch (e) {
            debugPrint(
              '>>> [ADMOB] Error recompensa: $e',
            );
          }
        },
      );
    } catch (e) {
      debugPrint(
        '>>> ❌ [ADMOB] Error show: $e',
      );

      finalizar();
    }

    return resultado.future;
  }

  static Future<void> _liberarAnuncio(
    RewardedAd anuncio,
  ) async {
    try {
      await anuncio.dispose();
    } catch (e) {
      debugPrint(
        '>>> ⚠️ [ADMOB] Error liberando anuncio: $e',
      );
    }
  }
}