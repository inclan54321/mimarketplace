import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../services/chat_resources_service.dart';
import '../widgets/rewarded_ad_prueba.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  late VideoPlayerController _controller;
  bool _videoListo = false;
  bool _navegando = false;

  @override
  void initState() {
    super.initState();

    // ⚡ Preparar sonidos del chat durante el splash.
    ChatResourcesService.instance.precargar();

    // ⚡ Precargar anuncio sin bloquear el splash.
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (!RewardedAdManager.isAdLoaded) {
        debugPrint('>>> [ADMOB SPLASH] Iniciando precarga');
        RewardedAdManager.loadRewardedAd();
      }
    });
    _iniciarVideo();
  }

  Future<void> _iniciarVideo() async {
    _controller = VideoPlayerController.asset('assets/videos/inicio.mp4');

    try {
      await _controller.initialize();
      await _controller.setLooping(false);
      await _controller.setVolume(0); // sin sonido
      await _controller.play();

      setState(() => _videoListo = true);

      // 🔥 Cuando termina el video, navega al AuthGate
      _controller.addListener(() {
        if (_controller.value.position >= _controller.value.duration) {
          _irAlLogin();
        }
      });
    } catch (e) {
      print('>>> ❌ Error al cargar el video: $e');
      // Si falla el video, va directo al login después de 1 segundo
      await Future.delayed(const Duration(seconds: 1));
      _irAlLogin();
    }
  }

  void _irAlLogin() {
    if (!mounted || _navegando) return;

    _navegando = true;
    Navigator.of(context).pushReplacementNamed('/auth');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimatedOpacity(
        opacity: _videoListo ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 800),
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: _videoListo
                ? AspectRatio(
                    aspectRatio: _controller.value.aspectRatio,
                    child: VideoPlayer(_controller),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}