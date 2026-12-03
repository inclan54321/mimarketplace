import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:camera/camera.dart';
import 'package:smart_liveliness_detection/smart_liveliness_detection.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart' as mlkit;
import 'package:http/http.dart' as http;
import 'dart:convert';

import 'pantalla_verificar_identidad_otro.dart';

class PantallaVerificacionEncuentro extends StatefulWidget {
  final int encuentroId;

  const PantallaVerificacionEncuentro({super.key, required this.encuentroId});

  @override
  State<PantallaVerificacionEncuentro> createState() =>
      _PantallaVerificacionEncuentroState();
}

class _PantallaVerificacionEncuentroState
    extends State<PantallaVerificacionEncuentro> {
  static const String _baseUrl =
      'https://mimarketplace-production.up.railway.app';

  bool _cargando = true;
  String? _error;
  String _mensajeEstado = 'Iniciando...';

  Map<String, dynamic>? _encuentro;
  bool _enLugar = false;
  int _distanciaMetros = 0;
  double? _userLat;
  double? _userLng;
  double? _lugarLat;
  double? _lugarLng;
  bool _verificadoFacial = false;
  bool _ambosPresentes = false;

  Timer? _polling;
  StreamSubscription<Position>? _posicionStream;

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  @override
  void dispose() {
    _polling?.cancel();
    _posicionStream?.cancel();
    super.dispose();
  }

  Future<void> _iniciar() async {
    setState(() {
      _cargando = true;
      _error = null;
      _mensajeEstado = 'Cargando encuentro...';
    });

    try {
      // 1. Cargar datos del encuentro
      final enc = await _cargarEncuentro();
      if (enc == null) {
        setState(() {
          _error = 'No se encontró el encuentro';
          _cargando = false;
        });
        return;
      }
      _encuentro = enc;
      _lugarLat = (enc['lugar_lat'] as num?)?.toDouble();
      _lugarLng = (enc['lugar_lng'] as num?)?.toDouble();

      // 2. Verificar ubicación (primera vez)
      setState(() => _mensajeEstado = 'Verificando ubicación...');
      final ubicacion = await _verificarUbicacion();
      if (ubicacion == null) {
        setState(() {
          _error = 'No se pudo obtener tu ubicación. Verificá los permisos.';
          _cargando = false;
        });
        return;
      }

      _enLugar = ubicacion['en_lugar'] == true;
      _distanciaMetros = (ubicacion['distancia_metros'] ?? 0) as int;

      if (!_enLugar) {
        setState(() {
          _mensajeEstado = 'Estás a $_distanciaMetros metros del lugar';
          _cargando = false;
        });
        // 🔥 Arrancar el stream para actualizar en tiempo real
        _iniciarStreamUbicacion();
        return;
      }

      // 3. Verificar estado inicial (¿ya verifiqué antes?)
      final tokenEstado =
          await FirebaseAuth.instance.currentUser?.getIdToken();

      final respuestaEstado = await http.get(
        Uri.parse(
          '$_baseUrl/api/encuentro/${widget.encuentroId}/mi-estado-verificacion',
        ),
        headers: {
          if (tokenEstado != null)
            'Authorization': 'Bearer $tokenEstado',
        },
      ).timeout(const Duration(seconds: 15));

      if (!mounted) return;

      if (respuestaEstado.statusCode != 200) {
        throw Exception('No se pudo consultar la verificación');
      }

      final estadoFacial = jsonDecode(respuestaEstado.body);

      _verificadoFacial =
          estadoFacial['mi_selfie_existe'] == true;

      await _consultarEstado();

      if (!mounted) return;

      if (_verificadoFacial) {
        setState(() {
          _mensajeEstado = 'Ya verificaste tu identidad';
          _cargando = false;
        });
        _empezarPolling();
        return;
      }

      setState(() {
        _mensajeEstado = 'Estás en el lugar. Iniciá el reconocimiento facial.';
        _cargando = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Error: $e';
        _cargando = false;
      });
    }
  }

  Future<Map<String, dynamic>?> _cargarEncuentro() async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.get(
        Uri.parse('$_baseUrl/api/encuentro/${widget.encuentroId}/datos'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      debugPrint('>>> cargarEncuentro status: ${r.statusCode} body: ${r.body}');
      if (r.statusCode == 200) {
        return jsonDecode(r.body) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('>>> Error cargando encuentro: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>?> _verificarUbicacion() async {
    try {
      // Permisos
      LocationPermission permiso = await Geolocator.checkPermission();
      if (permiso == LocationPermission.denied) {
        permiso = await Geolocator.requestPermission();
        if (permiso == LocationPermission.denied) return null;
      }
      if (permiso == LocationPermission.deniedForever) return null;

      // Ubicación actual
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return null;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.post(
        Uri.parse(
            '$_baseUrl/api/encuentro/${widget.encuentroId}/verificar-ubicacion'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'usuario_id': user.uid,
          'lat': pos.latitude,
          'lng': pos.longitude,
        }),
      );

      if (r.statusCode == 200) {
        // 🔥 Guardar coordenadas del usuario para el mapa
        if (mounted) {
          setState(() {
            _userLat = pos.latitude;
            _userLng = pos.longitude;
          });
        }
        return jsonDecode(r.body) as Map<String, dynamic>;
      }
    } catch (e) {
      print('>>> Error verificando ubicación: $e');
    }
    return null;
  }

  /// 🔥 Stream que actualiza la distancia y el mapa en tiempo real
  void _iniciarStreamUbicacion() {
    _posicionStream?.cancel();
    const settings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10, // Actualiza cada 10 metros de movimiento
    );
    _posicionStream = Geolocator.getPositionStream(
      locationSettings: settings,
    ).listen((Position pos) async {
      if (!mounted) return;
      await _procesarPosicionStream(pos);
    }, onError: (e) {
      debugPrint('>>> Error en stream de ubicación: $e');
    });
  }

  Future<void> _procesarPosicionStream(Position pos) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.post(
        Uri.parse(
            '$_baseUrl/api/encuentro/${widget.encuentroId}/verificar-ubicacion'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'usuario_id': user.uid,
          'lat': pos.latitude,
          'lng': pos.longitude,
        }),
      );

      if (r.statusCode == 200 && mounted) {
        final data = jsonDecode(r.body) as Map<String, dynamic>;
        final enLugarNuevo = data['en_lugar'] == true;
        final distanciaNueva = (data['distancia_metros'] ?? 0) as int;

        setState(() {
          _userLat = pos.latitude;
          _userLng = pos.longitude;
          _enLugar = enLugarNuevo;
          _distanciaMetros = distanciaNueva;
          _mensajeEstado = enLugarNuevo
              ? 'Estás en el lugar. Iniciá el reconocimiento facial.'
              : 'Estás a $distanciaNueva metros del lugar';
        });

        // Si llegó al lugar, cancelar el stream
        if (enLugarNuevo) {
          _posicionStream?.cancel();
          _posicionStream = null;
        }
      }
    } catch (e) {
      debugPrint('>>> Error procesando posición del stream: $e');
    }
  }

  static const String _uidRevisorGoogle =
      'EZMe6wgaX2W0D7sGUxHowHz5wDA2';

  bool get _esRevisorGoogle =>
      FirebaseAuth.instance.currentUser?.uid == _uidRevisorGoogle;

  static const bool _mostrarSelfieDemo = false;
  bool _generandoSelfieDemo = false;

  Future<void> _usarSelfieDemostracion() async {
    if (!_esRevisorGoogle || _generandoSelfieDemo) return;

    setState(() => _generandoSelfieDemo = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await user.getIdToken();

      final r = await http.post(
        Uri.parse('$_baseUrl/api/encuentro/verificar-facial-demo'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'encuentro_id': widget.encuentroId,
        }),
      ).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (r.statusCode != 200) {
        throw Exception('Demostración no autorizada o no disponible');
      }

      final data = jsonDecode(r.body);

      if (data['estado_cruzado'] != 'listo_para_verificar') {
        throw Exception('No se pudo completar la demostración');
      }

      debugPrint('>>> 🛡️ Selfie de demostración procesada');

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => PantallaVerificarIdentidadOtro(
            encuentroId: widget.encuentroId,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error en demostración: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _generandoSelfieDemo = false);
      }
    }
  }

  bool _verificandoFacial = false;

  Future<void> _verificarFacial() async {
    if (_verificandoFacial) return;

    setState(() {
      _verificandoFacial = true;
      _mensajeEstado = 'Iniciando reconocimiento facial...';
    });

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _mensajeEstado = 'No hay cámara disponible.');
        return;
      }

      final frontCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      final result = await Navigator.of(context).push<Map<String, dynamic>?>(
        MaterialPageRoute(
          builder: (_) => LivenessDetectionScreen(
            cameras: [frontCamera],
            config: LivenessConfig(
              challengeTypes: [
                ChallengeType.blink,
                ChallengeType.turnLeft,
              ],
            ),
            captureFinalImage: false,
            showCaptureImageButton: true,
            captureButtonText: 'Capturar foto',
            onLivenessCompleted: (sessionId, isSuccessful, metadata) {
              debugPrint('>>> Liveness completado: $isSuccessful');
            },
            onManualImageCaptured: (sessionId, imageFile) {
              debugPrint('>>> Foto capturada manualmente: ${imageFile.path}');
              Navigator.of(context).pop({
                'imageFile': imageFile,
                'metadata': {'sessionId': sessionId},
              });
            },
          ),
        ),
      );

      debugPrint('>>> Resultado liveness: $result');

      if (result == null || result['imageFile'] == null) {
        debugPrint('>>> Resultado nulo, abortando');
        setState(() => _mensajeEstado = 'Reconocimiento fallido. Intentá de nuevo.');
        return;
      }

      debugPrint('>>> Leyendo bytes de la selfie...');
      final XFile imageFile = result['imageFile'] as XFile;
      final selfieBytes = await imageFile.readAsBytes();

      try {
        await File(imageFile.path).delete();
      } catch (_) {}

      if (!mounted) return;

      debugPrint('>>> Selfie bytes: ${selfieBytes.length}');

      // 🔥 VALIDAR QUE LA CARA ESTÉ DENTRO DEL ÓVALO
      final caraValida = await _validarCaraCentrada(selfieBytes);
      if (!caraValida) {
        setState(() => _mensajeEstado = 'Tu cara no estaba centrada. Intentá de nuevo.');
        return;
      }

      if (!mounted) return;

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await user.getIdToken();
      if (!mounted || idToken == null) return;

      final headers = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $idToken',
      };

      // Consultar si el otro usuario ya registró su selfie.
      final estado = await http.get(
        Uri.parse(
          '$_baseUrl/api/encuentro/${widget.encuentroId}/mi-estado-verificacion',
        ),
        headers: headers,
      ).timeout(const Duration(seconds: 15));

      if (!mounted) return;

      if (estado.statusCode != 200) {
        throw Exception('No se pudo consultar el encuentro');
      }

      final datos =
          jsonDecode(estado.body) as Map<String, dynamic>;

      Map<String, dynamic>? decision;

      final selfieBase64 = base64Encode(selfieBytes);

      Future<Map<String, dynamic>?> comparar() async {
        return Navigator.of(context).push<Map<String, dynamic>>(
          MaterialPageRoute(
            builder: (_) => PantallaVerificarIdentidadOtro(
              encuentroId: widget.encuentroId,
              soloDecision: true,
            ),
          ),
        );
      }

      // B debe comparar la selfie de A antes de enviar la suya.
      if (datos['otro_selfie_existe'] == true &&
          !_esRevisorGoogle) {

        decision = await comparar();

        if (!mounted) return;

        if (decision == null) {
          setState(() {
            _mensajeEstado =
                'Comparación cancelada. Tomá una nueva selfie.';
          });

          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Para completar tu verificación debés repetir el reconocimiento facial.',
              ),
              backgroundColor: Colors.orange,
            ),
          );

          return;
        }
      }

      Future<http.Response> enviar() {
        return http.post(
          Uri.parse(
            '$_baseUrl/api/encuentro/verificar-facial',
          ),
          headers: headers,
          body: jsonEncode({
            'encuentro_id': widget.encuentroId,
            'usuario_id': user.uid,
            'aprobado': true,
            'confianza': 1.0,
            'selfie_base64': selfieBase64,

            if (decision != null) ...decision!,
          }),
        ).timeout(const Duration(seconds: 30));
      }

      var r = await enviar();

      if (!mounted) return;

      var data =
          jsonDecode(r.body) as Map<String, dynamic>;

      // Protección si ambos comenzaron simultáneamente.
      if (r.statusCode == 409 &&
          data['codigo'] == 'COMPARACION_REQUERIDA' &&
          decision == null) {

        decision = await comparar();

        if (!mounted) return;

        if (decision == null) {
          setState(() {
            _mensajeEstado =
                'Comparación cancelada. Tomá una nueva selfie.';
          });

          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Debés repetir el reconocimiento facial.',
              ),
              backgroundColor: Colors.orange,
            ),
          );

          return;
        }

        r = await enviar();

        if (!mounted) return;

        data = jsonDecode(r.body) as Map<String, dynamic>;
      }

      if (r.statusCode != 200 &&
          r.statusCode != 201) {
        throw Exception(
          data['error'] ??
              'No se pudo registrar la verificación',
        );
      }

      final estadoCruzado = data['estado_cruzado'];

      // Conservar el flujo anterior cuando corresponda.
      if (estadoCruzado == 'listo_para_verificar' &&
          decision == null) {

        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => PantallaVerificarIdentidadOtro(
              encuentroId: widget.encuentroId,
            ),
          ),
        );

        return;
      }

      if (![
        'identidad_rechazada',
        'comparacion_completada',
        'esperando_al_otro',
      ].contains(estadoCruzado)) {
        throw Exception(
          'No se pudo confirmar el estado de la verificación',
        );
      }

      final mensaje =
          estadoCruzado == 'identidad_rechazada'
              ? 'Identidad rechazada. Trato cancelado.'
              : estadoCruzado == 'comparacion_completada'
                  ? 'Tu selfie y comparación fueron registradas. Esperando al otro usuario.'
                  : 'Tu selfie fue registrada. Esperando al otro usuario.';

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Verificación del encuentro'),
          content: Text(mensaje),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Ir a Alertas'),
            ),
          ],
        ),
      );

      if (mounted) {
        Navigator.pop(context);
      }

    } catch (e) {
      if (!mounted) return;

      setState(() {
        _mensajeEstado = 'Error en reconocimiento: $e';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_mensajeEstado),
          backgroundColor: Colors.red,
        ),
      );

    } finally {
      if (mounted) {
        setState(() => _verificandoFacial = false);
      }
    }
  }


  Future<bool> _validarCaraCentrada(Uint8List imageBytes) async {
    debugPrint('>>> >>> Entré a _validarCaraCentrada');
    try {
      // 🔥 Guardar en archivo temporal para que ML Kit lea el formato real (JPEG)
      final tempDir = await getTemporaryDirectory();
      final tempFile = File('${tempDir.path}/selfie_temp.jpg');
      await tempFile.writeAsBytes(imageBytes);
      final inputImage = mlkit.InputImage.fromFilePath(tempFile.path);

      final faceDetector = mlkit.FaceDetector(
        options: mlkit.FaceDetectorOptions(performanceMode: mlkit.FaceDetectorMode.fast),
      );

      debugPrint('>>> Procesando imagen con ML Kit...');
      final faces = await faceDetector.processImage(inputImage);
      await faceDetector.close();

      try {
        await tempFile.delete();
      } catch (_) {}

      debugPrint('>>> Caras detectadas: ${faces.length}');

      if (faces.isEmpty) {
        debugPrint('>>> Sin caras, retornando false');
        return false;
      }

      final boundingBox = faces.first.boundingBox;
      final imageCenterX = 300.0;
      final imageCenterY = 400.0;
      final toleranceX = 120.0;
      final toleranceY = 160.0;

      final distanciaX = (boundingBox.center.dx - imageCenterX).abs();
      final distanciaY = (boundingBox.center.dy - imageCenterY).abs();
      debugPrint('>>> boundingBox center: ${boundingBox.center}');
      debugPrint('>>> distanciaX: $distanciaX (tolerance: $toleranceX)');
      debugPrint('>>> distanciaY: $distanciaY (tolerance: $toleranceY)');

      final resultado = distanciaX < toleranceX && distanciaY < toleranceY;
      debugPrint('>>> resultado: $resultado');
      return resultado;
    } catch (e) {
      debugPrint('>>> ❌ Error en _validarCaraCentrada: $e');
      return true;
    }
  }

  // 🔥 OBTENER DATOS COMPLETOS PARA ABRIR EL CHAT
  Future<Map<String, dynamic>?> _obtenerDatosParaChat() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return null;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.get(
        Uri.parse(
            '$_baseUrl/api/encuentro/${widget.encuentroId}/datos?usuario_id=${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      if (r.statusCode != 200) return null;

      return jsonDecode(r.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('>>> Error obteniendo datos para chat: $e');
      return null;
    }
  }

  // 🔥 OBTENER FOTO DE PERFIL DEL OTRO USUARIO
  // ignore: unused_element
  Future<String?> _obtenerFotoPerfilOtroUsuario() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return null;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.get(
        Uri.parse('$_baseUrl/api/encuentro/${widget.encuentroId}/datos?usuario_id=${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      if (r.statusCode != 200) return null;

      final data = jsonDecode(r.body) as Map<String, dynamic>;
      return data['otro_usuario_foto'] as String?;
    } catch (e) {
      print('>>> Error obteniendo foto de perfil: $e');
      return null;
    }
  }

  Future<void> _consultarEstado() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await user.getIdToken();

      final r = await http.get(
        Uri.parse('$_baseUrl/api/encuentro/${widget.encuentroId}/estado'),
        headers: {
          'Authorization': 'Bearer $idToken',
        },
      );
      if (r.statusCode == 200) {
        final data = jsonDecode(r.body) as Map<String, dynamic>;

        setState(() {
          _ambosPresentes = data['ambos_presentes'] == true &&
              data['chat_desbloqueado'] == true;
          if (_ambosPresentes) {
            _mensajeEstado = '✅ Ambos están presentes. Chat desbloqueado.';
          }
        });
      }
    } catch (_) {}
  }

  void _empezarPolling() {
    _polling?.cancel();
    _polling = Timer.periodic(const Duration(seconds: 5), (_) async {
      await _consultarEstado();
      if (_ambosPresentes) {
        _polling?.cancel();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Verificación del encuentro'),
        backgroundColor: const Color(0xFF087FE8),
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: _cargando
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(_mensajeEstado, textAlign: TextAlign.center),
                  ],
                )
              : _error != null
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.error, color: Colors.red, size: 64),
                        const SizedBox(height: 16),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: _iniciar,
                          child: const Text('Reintentar'),
                        ),
                      ],
                    )
                  : _construirContenido(),
        ),
      ),
    );
  }

  Widget _construirContenido() {
    // Si ambos están presentes
    if (_ambosPresentes) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.check_circle, color: Colors.green, size: 96),
          const SizedBox(height: 16),
          const Text(
            '¡Ambos están presentes!',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'El chat ha sido desbloqueado.',
            style: TextStyle(fontSize: 16, color: Colors.grey),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.check),
            label: const Text('Cerrar'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              foregroundColor: Colors.white,
              padding:
                  const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
            ),
          ),
        ],
      );
    }

    // Si ya verifiqué pero el otro no
    if (_verificadoFacial) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 24),
          const Text(
            '✅ Tu identidad fue verificada',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Esperando a que la otra persona también verifique...',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey),
          ),
        ],
      );
    }

    // Si no estoy en el lugar → mostrar mapa con la distancia superpuesta
    if (!_enLugar) {
      return Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                // 🔥 Mapa de fondo
                if (_userLat != null && _userLng != null &&
                    _lugarLat != null && _lugarLng != null)
                  FlutterMap(
                    options: MapOptions(
                      initialCenter: LatLng(_lugarLat!, _lugarLng!),
                      initialZoom: 16,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.example.mimarketplace',
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: LatLng(_lugarLat!, _lugarLng!),
                            width: 44,
                            height: 44,
                            child: const Icon(
                              Icons.location_on,
                              color: Colors.red,
                              size: 44,
                            ),
                          ),
                          Marker(
                            point: LatLng(_userLat!, _userLng!),
                            width: 44,
                            height: 44,
                            child: const Icon(
                              Icons.person_pin_circle,
                              color: Colors.blue,
                              size: 44,
                            ),
                          ),
                        ],
                      ),
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: [
                              LatLng(_userLat!, _userLng!),
                              LatLng(_lugarLat!, _lugarLng!),
                            ],
                            strokeWidth: 3,
                            color: Colors.blueAccent,
                          ),
                        ],
                      ),
                    ],
                  )
                else
                  const Center(child: CircularProgressIndicator()),

                // 🔥 Tarjeta superpuesta con la distancia
                Positioned(
                  top: 16,
                  left: 16,
                  right: 16,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Estás a $_distanciaMetros m del lugar',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Acercate al punto de encuentro para continuar.',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: ElevatedButton.icon(
              onPressed: () {
                _iniciarStreamUbicacion();
                _iniciar();
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Volver a verificar'),
            ),
          ),
        ],
      );
    }

    // Si estoy en el lugar y no verifiqué
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.location_on, color: Colors.green, size: 96),
        const SizedBox(height: 16),
        const Text(
          '✅ Estás en el lugar',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          _encuentro?['lugar_nombre'] ?? '',
          style: const TextStyle(fontSize: 16, color: Colors.grey),
        ),
        const SizedBox(height: 40),
        ElevatedButton.icon(
          onPressed: _generandoSelfieDemo || _verificandoFacial
              ? null
              : _verificarFacial,
          icon: const Icon(Icons.face),
          label: const Text('Iniciar reconocimiento facial'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF087FE8),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
          ),
        ),

        if (_esRevisorGoogle && _mostrarSelfieDemo) ...[
          const SizedBox(height: 16),

          OutlinedButton.icon(
            onPressed: _generandoSelfieDemo
                ? null
                : _usarSelfieDemostracion,
            icon: const Icon(Icons.face_retouching_natural),
            label: Text(
              _generandoSelfieDemo
                  ? 'Procesando demostración...'
                  : 'Usar selfie de demostración',
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Modo de demostración para revisión de Google Play. '
            'No requiere capturar tu rostro.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey,
            ),
          ),
        ],
      ],
    );
  }
}