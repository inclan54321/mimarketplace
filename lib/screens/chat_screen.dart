import 'package:flutter/material.dart';
import '../l10n/generated/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/cupertino.dart';
import '../widgets/boton_grabacion.dart';
import '../services/chat_websocket_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:math' as math;
import 'dart:async';
import 'package:animated_emoji/animated_emoji.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import '../models/producto.dart';
import 'detalle_producto_screen.dart';
import 'perfil_vendedor_screen.dart';
import 'portafolio_vendedor_screen.dart'; // 🔥 NUEVO
import '../widgets/conversation_status_indicator.dart';
import 'image_viewer_screen.dart';
import 'seleccionar_lugar_mapa_screen.dart';
import 'ver_mapa_propuesta_screen.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:flutter_sound/flutter_sound.dart' hide PlayerState;
import 'package:logger/logger.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:audioplayers/audioplayers.dart';
import '../services/chat_resources_service.dart';
import '../widgets/escudo_seguridad_widget.dart'; // 🔥 NUEVO
import '../widgets/modal_escudo_uber.dart'; // 🔥 NUEVO
import '../services/chat_service.dart';        // 🔥 NUEVO
import '../widgets/calificacion_widget.dart';    
import 'package:shared_preferences/shared_preferences.dart';       // 🔥 NUEVO
// 🔥 NUEVO
import 'package:intl/intl.dart';                                    // 🔥 NUEVO
import 'dart:ui' as ui;
import 'dart:io';
import 'package:path_provider/path_provider.dart';


class ChatScreen extends StatefulWidget {
  static String textoMensajeRevision(
    AppLocalizations l10n,
    String texto,
    String? remitenteId,
    String otroUsuarioId,
  ) {
    return _ChatScreenState.textoMensajeRevision(
      l10n,
      texto,
      remitenteId,
      otroUsuarioId,
    );
  }

  final String conversacionId;
  final String otroUsuario;
  final String otroUsuarioId;
  final String nombreProducto;
  final String productoImagen;
    final String productoId; // ← NUEVO
  final String productoPrecio; // ← NUEVO
   final String productoCategoria;
  final String productoDescripcion;
  final String productoDireccion;
   final String productoImagenDestacada;
  final String productoImagenesReales;
  final String fotoPerfil;
  final bool cierrePendienteInicial;
  

  const ChatScreen({
    super.key,
    required this.conversacionId,
    required this.otroUsuario,
    required this.otroUsuarioId,
    required this.nombreProducto,
    this.productoImagen = '',
     this.productoId = '', // ← NUEVO
    this.productoPrecio = '0', // ← NUEVO
     this.productoCategoria = '',
  this.productoDescripcion = '',
  this.productoDireccion = '',
  this.productoImagenDestacada = '',
  this.productoImagenesReales = '',
  required this.fotoPerfil, // ← NUEVO
  this.cierrePendienteInicial = false,
  });

  static Future<void> descartarCacheDemo(
    String uid,
    String conversacionId,
  ) async {
    _ChatScreenState._mensajesDemoEnMemoria.remove(conversacionId);
    _ChatScreenState._propuestasDemoEnMemoria.remove(conversacionId);

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('estado_bloqueo_${uid}_$conversacionId');
    await prefs.remove('chat_cache_${uid}_$conversacionId');
    await prefs.remove('propuestas_cache_${uid}_$conversacionId');
  }

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _comentarioController = TextEditingController(); // 🔥 NUEVO
  final List<Map<String, String>> _mensajes = [];
  bool _isLoading = true;
  bool _enviandoImagen = false;
  final bool _mostrarPanelEmojis = false; // 🔥 NUEVO: panel de emojis
  String _conversacionIdActual = '';
  Timer? _timer;
  String _fotoVendedorReal = '';

  // 🔥 NUEVO: Si el otro usuario está en línea
  bool _otroUsuarioEnLinea = false;
  bool _otroUsuarioVerificado = false;
  Timer? _presenciaTimer;
  String? _ultimaConexion;

  // 🔥 NUEVO: LISTA DE PRODUCTOS DEL VENDEDOR (para el header)
  List<Map<String, dynamic>> _productosDelVendedor = [];

  // 🔥 NUEVO: CACHÉ DE FOTOS DE PERFIL EN MEMORIA
  final Map<String, String> _cacheFotosPerfil = {};

  final Set<String> _fotosPerfilActualizadas = {};
  final Map<String, Future<String>> _fotosPerfilEnCurso = {};
  int _calificacionSeleccionada = 0;
  ConversationStatus _conversationStatus = ConversationStatus.neutral;
  final Set<int> _mensajesTachados = {};
  String? _mensajeSeleccionadoId;
  bool _iaActiva = false;
  String? _analisisIA;

  // 🔥 VARIABLES PARA CALIFICACIÓN PENDIENTE
  bool _calificacionPendiente = false;
  bool _calificacionRealizada = false;
  String _vendedorId = '';
  int _productoId = 0;

  // 🔥 NUEVO: Si el panel de análisis del chat está abierto
  bool _panelAnalisisAbierto = false;

    // 🔥 NUEVO: Header de productos expandido/colapsado
  bool _headerExpandido = false;

  // 🔥 CACHÉ DE PROPUESTAS DE ENCUENTRO
  final Map<String, Map<String, dynamic>> _cachePropuestas = {};
  final bool _escudoCargado = false; // 🔥 NUEVO
  Timer? _timerVentanaGrabacion; // 🔥 Polling de ventana de grabación (red de seguridad)
  Timer? _timerCierreVentana;    // 🔥 Timer único que dispara exacto al cierre
  bool _interfazEncuentroMostrada = false; // 🔥 NUEVO: para no mostrar dos veces
  bool _ultimoQuiereEncuentroProcesado = false; // 🔥 Para no disparar con análisis viejo
  String? _ultimoMensajeEncuentroId; // 🔥 Último mensaje que ya abrió el formulario
  bool _propuestaEncuentroPendiente = false; // 🔥 NUEVO
  bool _chatBloqueado = false; // 🔥 NUEVO
  bool _productoEliminado = false;
  bool _chatDesbloqueadoPorVerificacion = false; // 🔥 Si ya pasó la verificación cruzada
  bool _mostrarBotonesConfirmar = false; // 🔥 NUEVO
  bool _esperandoRespuestaOtro = false; // 🔥 NUEVO
  bool _usuarioDecidioSeguirConversando = false; // 🔥 NUEVO
  bool _quiereCerrarTrato = false; // 🔥 NUEVO
  bool _mostrarBotonesCerrarTrato = false; // 🔥 NUEVO
  bool _usuarioConfirmoCerrarTrato = false; // 🔥 NUEVO
  bool _otroUsuarioConfirmoCerrarTrato = false; // 🔥 NUEVO
  bool _esperandoConfirmacionCerrarTrato = false; // 🔥 NUEVO
  bool _esperaCerrarTratoCache = false;
  bool _requiereNuevaPropuesta = false;
  bool _mostrarAvisoNuevaPropuesta = false;
  bool _avisoRenovacionEnCurso = false;
  Completer<void>? _finAvisoRenovacion;
  bool _cierreEsperandoRenovacion = false;
  final Set<String> _avisosRenovacionMostrados = {};
  bool _inputLibreCache = false;
  bool _bloqueoInicialCache = false;

  final Stopwatch _relojDebugCartel = Stopwatch()..start();
  String _ultimoDebugBuild = '';

  void _debugCartel(String evento) {
    print(
      '>>> [DEBUG CELESTE] '
      '${_relojDebugCartel.elapsedMilliseconds}ms | '
      'instancia=${identityHashCode(this)} | '
      'conv=${widget.conversacionId} | '
      '$evento | '
      'cache=$_esperaCerrarTratoCache | '
      'cargado=$_estadoCargado | '
      'yo=$_usuarioConfirmoCerrarTrato | '
      'otro=$_otroUsuarioConfirmoCerrarTrato | '
      'esperando=$_esperandoConfirmacionCerrarTrato | '
      'esperandoOtro=$_esperandoRespuestaOtro | '
      'seguir=$_usuarioDecidioSeguirConversando | '
      'bloqueado=$_chatBloqueado | '
      'propuesta=$_propuestaEncuentroPendiente | '
      'consentimiento=$_consentimientoGrabacionPendiente | '
      'loading=$_isLoading | '
      'mounted=$mounted | '
      'inputCache=$_inputLibreCache | '
      'nuevaPropuesta=$_requiereNuevaPropuesta | '
      'botonesCerrar=$_mostrarBotonesCerrarTrato'
    );
  }
  late final Future<void> _restauracionBloqueoInicial;
  bool _estadoCargado = false; // 🔥 El input no se muestra hasta conocer el estado de bloqueo
  bool _cerrarTratoForzado = false; // 🔥 Modal de cerrar trato abierto por el escudo o por el otro usuario (la IA no lo apaga)
  bool _yoAbriCerrarTrato = false;  // 🔥 true SOLO si YO pulsé "Cerrar trato" en el menú del escudo
  bool _viendoMensajesEnTratoCerrado = false; // 🔥 Ver historial cuando el trato está cerrado
  bool _encuentroNoPresentado = false; // 🔥 Chat cerrado porque el encuentro no se realizó
  // 🔥 ESCUDO MUTUO (aceptar/rechazar por el otro usuario)
  String? _escudoActivadoPor;
  bool _escudoYoAcepte = false;
  bool _escudoOtroRechazo = false;
  bool _escudoConfirmado = false;
  bool _mostrarModalEscudo = false; // 🔥 Para no abrir el modal dos veces
  bool _escudoYoViModal = false;    // 🔥 Ya vio el modal, no volver a mostrarlo
  bool _escudoResuelto = false;     // 🔥 Ya no hay que consultar más
  bool _estadoEscudoCargado = false; // 🔥 Ya sabemos el estado del escudo (para no pintar apagado)

  // 🔥 GRABACIÓN DE VOZ POR SEGURIDAD
  bool _consentimientoGrabacionPendiente = false;
  bool _grabacionHabilitada = false;
  bool _grabacionBloqueadaPorRechazo = false;
  bool _encuentroCanceladoPorRechazo = false;
  bool _modalConsentimientoMostrado = false;

  FlutterSoundRecorder? _recorderConsentimiento;
  bool _grabandoChunks = false;
  Timer? _timerChunks;
  int _chunkNumero = 0;
  DateTime? _chunkInicio;
  String? _chunkPathActual;

   // 🔥 AUDIO
  FlutterSoundRecorder? _audioRecorder;
  bool _isRecording = false;
  String? _audioPath;

  // 🛡️ Evita solicitar un token nuevo en cada repintado del chat.
  late Future<String?> _tokenImagenesFuture;
  // ============ 🔥 NUEVO: AUDIO REPRODUCCIÓN ============
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _audioPlayingId;
  bool _isAudioPlaying = false;

  // 🔥 NUEVO: REPRODUCTOR PARA SONIDOS DE UI (botón de grabación)


  // 🚨 REPRODUCTOR PARA SONIDO DE EMERGENCIA
  final AudioPlayer _emergencySoundPlayer = AudioPlayer();

  // ============ 🔥 NUEVO: GRABACIÓN CON PRESIÓN LARGA ============
  double _micScale = 1.0;              // Para animación del botón
  bool _isSwipedToCancel = false;      // Para detectar deslizamiento
  Timer? _recordingTimer;              // Timer para mostrar tiempo
  String _recordingTime = '00:00';     // Tiempo de grabación
  final Offset _startPosition = Offset.zero;  // 🔥 NUEVO: Posición donde se presionó
  bool _isDraggingOut = false;          // 🔥 NUEVO: Si el dedo está fuera del botón
  bool _mostrarMensajeCancelar = false; // 🔥 NUEVO: Mostrar texto verde de cancelar

  // 🔥 NUEVO: OVERLAY DEL CÍRCULO ROJO
  final GlobalKey _audioButtonKey = GlobalKey();
  OverlayEntry? _overlayEntry;

  // 🔥 NUEVO: ANIMACIÓN DEL CÍRCULO OSCILANTE
  late AnimationController _oscilacionController;
  late Animation<double> _oscilacionAnim;

  // 🔥 ANIMACIÓN DEL BORDE PUNTEADO DE LA PROPUESTA
  late AnimationController _bordeController;

  Future<Uint8List> _crearIconoPin(Color color, {double size = 128}) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final painter = TextPainter(textDirection: ui.TextDirection.ltr);
    painter.text = TextSpan(
      text: String.fromCharCode(Icons.place.codePoint),
      style: TextStyle(
        fontSize: size,
        fontFamily: Icons.place.fontFamily,
        package: Icons.place.fontPackage,
        color: color,
        shadows: const [
          Shadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
    );
    painter.layout();
    painter.paint(
      canvas,
      Offset((size - painter.width) / 2, (size - painter.height) / 2),
    );
    final image =
        await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  // ⚡ Caché de miniaturas de mapas.
  final Map<String, Future<File>> _archivosMiniaturasMapa = {};
  final Map<String, MapLibreMapController> _controladoresMiniaturas = {};
  final Set<String> _capturandoMiniaturas = {};

  Future<File> _obtenerArchivoMiniatura(String clave) async {
    final directorio = await getApplicationCacheDirectory();

    final carpeta = Directory(
      '${directorio.path}/miniaturas_encuentros',
    );

    if (!await carpeta.exists()) {
      await carpeta.create(recursive: true);
    }

    return File('${carpeta.path}/$clave.png');
  }

  Future<void> _guardarMiniaturaMapa(
    String clave,
    double lat,
    double lng,
    File archivo,
  ) async {
    if (!mounted) return;

    if (!_capturandoMiniaturas.add(clave)) return;

    try {
      final controlador = _controladoresMiniaturas[clave];

      if (controlador == null) return;

      final bytesPin = await _crearIconoPin(Colors.red);

      if (!mounted) return;

      await controlador.addImage('pin_mini', bytesPin);

      await controlador.addSymbol(
        SymbolOptions(
          geometry: LatLng(lat, lng),
          iconImage: 'pin_mini',
          iconSize: 0.35,
          iconAnchor: 'bottom',
        ),
      );

      // Dar tiempo al mapa para terminar de dibujarse.
      await Future.delayed(const Duration(seconds: 2));

      if (!mounted ||
          _controladoresMiniaturas[clave] != controlador) {
        return;
      }

      final captura = await controlador.takeSnapshot(
        width: 720,
        height: 300,
      ).timeout(const Duration(seconds: 10));

      if (!mounted || captura.isEmpty) return;

      final temporal = File('${archivo.path}.tmp');

      await temporal.writeAsBytes(captura, flush: true);
      await temporal.rename(archivo.path);

      print(
        '>>> 🗺️ [CACHE MAPA] Guardado: '
        '${captura.length} bytes',
      );

      if (mounted) {
        setState(() {});
      }

    } catch (e) {
      print('>>> ❌ [CACHE MAPA] Error: $e');
    } finally {
      _capturandoMiniaturas.remove(clave);
    }
  }

  // 🚨 ANIMACIÓN DE REBOTE DEL BOTÓN DE EMERGENCIA
  late AnimationController _emergencyReboteController;
  late Animation<double> _emergencyReboteAnim;

  // 🔥 WEBSOCKET
  ChatWebSocketService? _wsService;
    

  final List<AnimatedEmoji> _emociones = const [
    AnimatedEmoji(AnimatedEmojis.joy, size: 40, repeat: true),
    AnimatedEmoji(AnimatedEmojis.heartEyes, size: 40, repeat: true),
    AnimatedEmoji(AnimatedEmojis.smile, size: 40, repeat: true),
    AnimatedEmoji(AnimatedEmojis.sad, size: 40, repeat: true),
    AnimatedEmoji(AnimatedEmojis.angry, size: 40, repeat: true),
    AnimatedEmoji(AnimatedEmojis.sleep, size: 40, repeat: true),
  ];
  final int _indiceEmocion = 0;
  late Timer _timerEmociones;

  // 🔥 EL EMOJI DEPENDE DEL ESTADO DE LA IA
  AnimatedEmoji get _emojiActual {
    switch (_conversationStatus) {
      case ConversationStatus.good:
        return _emociones[0]; // 😂 joy
      case ConversationStatus.warning:
        return _emociones[3]; // 😢 sad
      case ConversationStatus.danger:
        return _emociones[4]; // 😡 angry
      case ConversationStatus.neutral:
      default:
        return _emociones[2]; // 🙂 smile
    }
  }
  // 🔥 GUARDAR ESTADO DEL ESCUDO (local + backend)
  Future<void> _guardarEstadoEscudo(bool activo) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || _conversacionIdActual.isEmpty) return;

      // 1. GUARDAR EN LOCAL (rápido)
      final prefs = await SharedPreferences.getInstance();
      final key = 'escudo_activo_${widget.conversacionId}';
      await prefs.setBool(key, activo);
      print('>>> 💾 Escudo local guardado: $activo');

      // 2. GUARDAR EN BACKEND (persistente)
      // 🔥 El escudo solo se activa. Nunca se desactiva.
      if (activo == true) {
        final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
        final response = await http.post(
          Uri.parse(
              'https://mimarketplace-production.up.railway.app/api/escudo/activar'),
          headers: {
            'Content-Type': 'application/json',
            if (idToken != null) 'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({
            'conversacion_id': int.tryParse(_conversacionIdActual) ?? 0,
            'usuario_id': user.uid,
            'activo': true,
          }),
        );

        if (response.statusCode == 200) {
          print('>>> 💾 Escudo backend activado para AMBOS');
        } else {
          print('>>> ⚠️ Error al activar en backend: ${response.statusCode}');
        }
      }
    } catch (e) {
      print('Error al guardar escudo: $e');
    }
  }

  // 🔥 MODAL DEL ESCUDO ACTIVADO POR EL OTRO USUARIO (ESTILO UBER)
  Future<void> _mostrarModalEscudoActivado() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    String nombreQuienActivo = AppLocalizations.of(context)!.chatOtherUser;
    try {
      final r = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/usuarios/$_escudoActivadoPor'),
      );
      if (r.statusCode == 200) {
        final data = jsonDecode(r.body);
        nombreQuienActivo = data['nombre'] ?? AppLocalizations.of(context)!.chatOtherUser;
      }
    } catch (e) {
      print('Error al obtener nombre de quien activó: $e');
    }

    if (!mounted) return;
    if (_chatBloqueado ||
        _escudoYoAcepte ||
        _escudoOtroRechazo ||
        _escudoActivadoPor != widget.otroUsuarioId) {
      _mostrarModalEscudo = false;
      return;
    }

    ModalEscudoUber.mostrar(
      context,
      nombreQuienActivo: nombreQuienActivo,
      onAceptar: () => _aceptarEscudo(),
      onRechazar: () => _rechazarEscudo(),
    );
  }

  Future<void> _marcarModalVisto() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/escudo/modal-visto'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'conversacion_id': int.tryParse(_conversacionIdActual) ?? 0,
          'usuario_id': user.uid,
        }),
      );
      if (mounted) {
        setState(() {
          _escudoYoViModal = true;
        });
      }
      print('>>> 🛡️ Modal marcado como visto en el backend');
    } catch (e) {
      print('Error al marcar modal visto: $e');
    }
  }

  Future<void> _aceptarEscudo() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/escudo/aceptar'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'conversacion_id': int.tryParse(_conversacionIdActual) ?? 0,
          'usuario_id': user.uid,
        }),
      );
      if (r.statusCode == 200) {
        final data = jsonDecode(r.body);
        final confirmado = data['escudo_confirmado'] == true;
        setState(() {
          _escudoYoAcepte = true;
          _escudoYoViModal = true;
          _iaActiva = true;   // 🔥 activa YA en local
          if (confirmado) _escudoResuelto = true;
        });
        await _cargarEstadoEscudo();   // 🔥 sincroniza con el backend
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.chatShieldAccepted),
              backgroundColor: Color(0xFF00E676),
            ),
          );
        }
      }
    } catch (e) {
      print('Error al aceptar escudo: $e');
    }
  }

  Future<void> _rechazarEscudo() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/escudo/rechazar'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'conversacion_id': int.tryParse(_conversacionIdActual) ?? 0,
          'usuario_id': user.uid,
        }),
      );
      if (r.statusCode == 200) {
        if (!mounted) return;

        setState(() {
          _escudoOtroRechazo = true;
          _chatBloqueado = true;
          _escudoResuelto = true;
          _escudoYoViModal = true;
          _encuentroNoPresentado = true;
          _mostrarBotonesConfirmar = false;
          _mostrarBotonesCerrarTrato = false;
          _esperandoConfirmacionCerrarTrato = false;
          _esperandoRespuestaOtro = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.chatShieldRejected),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      print('Error al rechazar escudo: $e');
    }
  }

  Future<void> _marcarComoLeida() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || _conversacionIdActual.isEmpty) return;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      await http.put(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/conversaciones/$_conversacionIdActual/leer'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({'usuario_id': user.uid}),
      );
      print('>>> ✅ Conversación marcada como leída');
    } catch (e) {
      print('Error al marcar como leída: $e');
    }
  }

  // 🔥 CARGAR ESTADO DEL ESCUDO (local + backend)
  Future<void> _cargarEstadoEscudo() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || _conversacionIdActual.isEmpty) return;

      // 1. LEER DE LOCAL PRIMERO (rápido)
      final prefs = await SharedPreferences.getInstance();
      final key = 'escudo_activo_${widget.conversacionId}';
      final activoLocal = prefs.getBool(key) ?? false;

      if (mounted &&
          !_esChatInversoDemo(user.uid) &&
          _iaActiva != activoLocal) {
        setState(() {
          _iaActiva = activoLocal;
        });
      }
      print('>>> 💾 Escudo local: $activoLocal');

      // 2. CONSULTAR AL BACKEND (por si cambió en otro lado)
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/escudo/estado/$_conversacionIdActual/${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final activoBackend = data['escudo_activo'] == true;
        final activadoPor = data['activado_por']?.toString();
        final yoAcepte = data['yo_acepte'] == true;
        final otroRechazo = data['otro_rechazo'] == true;
        final escudoConfirmado = data['escudo_confirmado'] == true;
        final yoViModal = data['yo_vi_modal'] == true;

        if (activoBackend != activoLocal) {
          await prefs.setBool(key, activoBackend);
        }
        // 🔥 Si el backend dice que el escudo no está activo, borrar la caché local
        if (!activoBackend) {
          await prefs.remove(key);
        }
        if (mounted) {
          setState(() {
            // 🔥 El escudo solo se ve activo si YO acepté (o si yo lo activé)
            final esRevisor =
                user.email?.trim().toLowerCase() == 'universo3dcr@gmail.com';
            final pendienteDemo = _esChatInversoDemo(user.uid) &&
                activoBackend &&
                activadoPor == widget.otroUsuarioId &&
                !yoAcepte &&
                !otroRechazo;
            _iaActiva = activoBackend &&
                (yoAcepte || activadoPor == user.uid || (esRevisor && !pendienteDemo));
            if (_chatDesbloqueadoPorVerificacion) {
              _detenerGrabacionDeChunks();
            }
            _escudoActivadoPor = activoBackend ? activadoPor : null;
            _escudoYoAcepte = activoBackend && yoAcepte;
            _escudoOtroRechazo = otroRechazo;
            _escudoConfirmado = activoBackend && escudoConfirmado;
            _escudoYoViModal = activoBackend && yoViModal;

            if (!activoBackend) {
              _mostrarModalEscudo = false;
              _escudoResuelto = otroRechazo;
              _panelAnalisisAbierto = false;
            }

            // 🔥 Si el OTRO rechazó el escudo, el chat queda cerrado para AMBOS.
            if (otroRechazo) {
              _chatBloqueado = true;
              _mostrarBotonesConfirmar = false;
              _mostrarBotonesCerrarTrato = false;
              _esperandoConfirmacionCerrarTrato = false;
              _esperandoRespuestaOtro = false;
            }

            // 🔥 Si ya está resuelto (confirmado o rechazado o modal ya visto),
            // 🔥 dejamos de consultar en cada ciclo.
            if (escudoConfirmado || otroRechazo || yoViModal) {
              _escudoResuelto = true;
            }
          });
        }
        print('>>> 🛡️ Escudo backend: activo=$activoBackend, activadoPor=$activadoPor, yoAcepte=$yoAcepte, otroRechazo=$otroRechazo, confirmado=$escudoConfirmado');
        if (mounted) {
          setState(() {
            _estadoEscudoCargado = true; // 🔥 ya sabemos el estado
          });
        }
      }
    } catch (e) {
      print('Error al cargar escudo: $e');
      if (mounted) {
        setState(() {
          _estadoEscudoCargado = true; // 🔥 aunque falle, salimos del placeholder
        });
      }
    }
  }

  // 🔥 GUARDAR ESTADO DE BLOQUEO (para restaurarlo al instante al volver a entrar)
  Future<void> _guardarEstadoBloqueo() async {
    _debugCartel('GUARDAR CACHE - INICIO');
    print('>>> [DEBUG CELESTE] Origen guardado: '
        '${StackTrace.current.toString().split('\n').take(4).join(' | ')}');
    try {
      if (!mounted || _conversacionIdActual.isEmpty) {
        _debugCartel('GUARDADO CANCELADO - CHAT CERRADO');
        return;
      }

      final prefs = await SharedPreferences.getInstance();

      if (!mounted) {
        _debugCartel('GUARDADO CANCELADO - CHAT CERRADO DURANTE ESPERA');
        return;
      }

      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final k = 'estado_bloqueo_${uid}_$_conversacionIdActual';
      await prefs.setString(k, jsonEncode({
        'chatBloqueado': _chatBloqueado,
        'mostrarBotonesConfirmar': _mostrarBotonesConfirmar,
        'esperandoConfirmacion': _esperandoConfirmacionCerrarTrato,
        'esperandoRespuestaOtro': _esperandoRespuestaOtro,
        'usuarioConfirmo': _usuarioConfirmoCerrarTrato,
        'otroConfirmo': _otroUsuarioConfirmoCerrarTrato,
        'propuestaPendiente': _propuestaEncuentroPendiente,
        'quiereCerrarTrato': _quiereCerrarTrato,
        'mostrarBotonesCerrarTrato': _mostrarBotonesCerrarTrato,
        'noPresentado': _encuentroNoPresentado,
        'inputLibre': (_estadoCargado ||
            _inputLibreCache) &&
            !_chatBloqueado &&
            !_esperaCerrarTratoCache &&
            !_esperandoConfirmacionCerrarTrato &&
            !_esperandoRespuestaOtro &&
            !_mostrarBotonesCerrarTrato &&
            !_propuestaEncuentroPendiente &&
            !_consentimientoGrabacionPendiente &&
            (_usuarioConfirmoCerrarTrato ==
                _otroUsuarioConfirmoCerrarTrato),
      }));
      _debugCartel('GUARDAR CACHE - FIN');

      final guardado = prefs.getString(k);

      print(
        '>>> [DEBUG CELESTE] CACHE ESCRITA | '
        'instancia=${identityHashCode(this)} | '
        '$guardado'
      );
    } catch (e) {
      print('Error al guardar estado de bloqueo: $e');
    }
  }

  // 🔥 RESTAURAR ESCUDO Y VERIFICACIÓN DESDE CACHÉ LOCAL (antes del primer frame)
  bool _esChatInversoDemo(String? uid) {
    return uid == 'EZMe6wgaX2W0D7sGUxHowHz5wDA2' &&
        widget.otroUsuarioId == 'oJyBfNlBeeeQ4BzfUvGuAuAUQJ43' &&
        widget.productoId.toString() == '44';
  }

  bool _hayEscudoActivoDemo(String uid) {
    return _esChatInversoDemo(uid) &&
        _escudoActivadoPor == widget.otroUsuarioId &&
        !_escudoOtroRechazo;
  }

  Future<void> _restaurarEstadoEscudo() async {
    if (_esChatInversoDemo(FirebaseAuth.instance.currentUser?.uid)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final activo = prefs.getBool('escudo_activo_${widget.conversacionId}') ?? false;
      final verificado = prefs.getBool('chat_verificado_${widget.conversacionId}') ?? false;
      if (mounted && (activo != _iaActiva || verificado != _chatDesbloqueadoPorVerificacion)) {
        setState(() {
          _iaActiva = activo;
          _chatDesbloqueadoPorVerificacion = verificado;
        });
      }
      print('>>> 💾 Escudo restaurado desde caché: activo=$activo, verificado=$verificado');
    } catch (e) {
      print('Error al restaurar escudo: $e');
    }
  }

  // 🔥 RESTAURAR ESTADO DE BLOQUEO (instantáneo, antes de consultar al servidor)
  Future<void> _restaurarEstadoBloqueo() async {
    _debugCartel('RESTAURAR CACHE - INICIO');
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final raw = prefs.getString('estado_bloqueo_${uid}_${widget.conversacionId}');

      _debugCartel('RESTAURAR CACHE - LECTURA');
      print('>>> [DEBUG CELESTE] Contenido cache: $raw');

      if (raw == null || !mounted) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      setState(() {
        _chatBloqueado = m['chatBloqueado'] == true;
        _bloqueoInicialCache = _chatBloqueado;

        _inputLibreCache =
            m['inputLibre'] == true &&
            !_chatBloqueado;

        print('>>> ⚡ [CACHE INPUT] Input libre recuperado: $_inputLibreCache');
        _mostrarBotonesConfirmar = m['mostrarBotonesConfirmar'] == true;

        // 🔥 Recuperar inmediatamente el cartel celeste desde la caché.
        _esperaCerrarTratoCache =
            m['usuarioConfirmo'] == true &&
            m['otroConfirmo'] != true &&
            m['esperandoConfirmacion'] == true &&
            m['chatBloqueado'] != true;

        print('>>> 💾 Cartel de espera recuperado: $_esperaCerrarTratoCache');


        _esperandoConfirmacionCerrarTrato = false;
        _esperandoRespuestaOtro = false;
        // 🔥 NO restaurar las confirmaciones del caché.
        // 🔥 Siempre vienen de la BD en _cargarMensajes.
        // 🔥 Así el cartel azul solo aparece para el que confirmó de verdad.
        _usuarioConfirmoCerrarTrato = false;
        _otroUsuarioConfirmoCerrarTrato = false;
        // 🔥 NO restaurar "decidioSeguir" del caché: ese estado se consulta a la BD.
        // Si se restaura, queda pegado para siempre y apaga el modal de cerrar trato.
        _usuarioDecidioSeguirConversando = false;
        _propuestaEncuentroPendiente = m['propuestaPendiente'] == true;
        _quiereCerrarTrato = m['quiereCerrarTrato'] == true;
        _encuentroNoPresentado = m['noPresentado'] == true;
        // 🔥 NO restaurar el modal de cerrar trato del caché: lo decide el servidor.
        // Si se restaura, aparece unos segundos y luego se apaga.
        final cierreInicial =
            widget.cierrePendienteInicial &&
            !_chatBloqueado &&
            !_encuentroNoPresentado;

        _mostrarBotonesCerrarTrato = cierreInicial;

        if (cierreInicial) {
          _otroUsuarioConfirmoCerrarTrato = true;
          _usuarioConfirmoCerrarTrato = false;
          _cerrarTratoForzado = true;
          _yoAbriCerrarTrato = false;
          _mostrarBotonesConfirmar = false;
          _esperaCerrarTratoCache = false;
          _inputLibreCache = false;
        }

        _estadoCargado = false;
      });

      _debugCartel('RESTAURAR CACHE - FIN');
    } catch (e) {
      print('Error al restaurar estado de bloqueo: $e');
    }
  }

  // 🔥 Reiniciar el escudo después de cancelar el encuentro.
  Future<void> _reiniciarEscudoPorCancelacion() async {
    if (!mounted) return;

    _timerCierreVentana?.cancel();

    setState(() {
      _iaActiva = false;
      _escudoActivadoPor = null;
      _escudoYoAcepte = false;
      _escudoOtroRechazo = false;
      _escudoConfirmado = false;
      _mostrarModalEscudo = false;
      _escudoYoViModal = false;
      _escudoResuelto = false;
      _estadoEscudoCargado = true;
      _chatDesbloqueadoPorVerificacion = false;
    });

    try {
      final prefs = await SharedPreferences.getInstance();

      await prefs.remove(
        'escudo_activo_${widget.conversacionId}',
      );

      await prefs.remove(
        'chat_verificado_${widget.conversacionId}',
      );

      print('>>> 🛡️ Escudo reiniciado por cancelación');

    } catch (e) {
      print('>>> Error limpiando caché del escudo: $e');
    }
  }

  // 🔥 CONECTAR WEBSOCKET
  void _conectarWebSocket() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _conversacionIdActual.isEmpty) return;

    _wsService?.desconectar();
    _wsService = ChatWebSocketService(
      conversacionId: _conversacionIdActual,
      usuarioId: user.uid,
      onNuevoMensaje: (data) {
        print('>>> 📩 WS nuevo mensaje');
        if (mounted) {
          _cargarMensajes(_conversacionIdActual, esMensajeNuevo: true);

          // 🔥 Reintentar el análisis a los 5s (DeepSeek tarda)
          Timer(const Duration(seconds: 5), () {
            if (mounted) {
              final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
              _analizarMensajeConIA('', uid, esMensajeNuevo: true);
            }
          });
        }
      },
      onEstadoCambio: (data) {
        print('>>> 🔄 WS cambio de estado: ${data['estado']}');
        if (!mounted) return;

        if (data['estado'] == 'producto_eliminado') {
          setState(() {
            _productoEliminado = true;
            _mostrarBotonesCerrarTrato = false;
            _panelAnalisisAbierto = false;
          });
          _cargarMensajes(_conversacionIdActual, forzar: true);
          return;
        }

        // 🔥 Mostrar inmediatamente el cuadro de cerrar trato.
        if (data['estado'] == 'cerrar_trato' &&
            data['usuario_id'] == widget.otroUsuarioId &&
            !_usuarioConfirmoCerrarTrato &&
            !_chatBloqueado &&
            !_encuentroNoPresentado &&
            !_escudoOtroRechazo) {

          setState(() {
            _otroUsuarioConfirmoCerrarTrato = true;
            _mostrarBotonesCerrarTrato = true;
            _cerrarTratoForzado = true;
            _yoAbriCerrarTrato = false;
            _mostrarBotonesConfirmar = false;
            _usuarioDecidioSeguirConversando = false;
            _inputLibreCache = false;
          });

          debugPrint('>>> ⚡ CERRAR TRATO RECIBIDO EN VIVO');
        }

        if (data['estado'] == 'chat_desbloqueado') {
          setState(() {
            _chatBloqueado = false;
            _chatDesbloqueadoPorVerificacion = true;
            _iaActiva = false;
            _esperaCerrarTratoCache = false;
            _esperandoConfirmacionCerrarTrato = false;
            _esperandoRespuestaOtro = false;
            _mostrarBotonesCerrarTrato = false;
            _inputLibreCache = true;
          });
        }

        // 🔥 CUANDO AMBOS VERIFICAN Y EL CHAT SE LIBERA → modal de grabación
        if (data['estado'] == 'chat_desbloqueado' ||
            data['estado'] == 'escudo_verificado' ||
            data['estado'] == 'verificacion_completa') {
          _verificarConsentimientoGrabacion();
          _cargarMensajes(_conversacionIdActual, forzar: true);
          return;
        }

        // 🔥 Se aceptó una propuesta: las demás quedan ANULADAS al instante
        // y el input se libera (igual que cuando solo hay una propuesta).
        if (data['estado'] == 'propuesta_aceptada') {
          final anuladas = (data['anuladas'] is List)
              ? (data['anuladas'] as List).map((e) => e.toString()).toSet()
              : <String>{};
          final aceptadaId = data['propuesta_id']?.toString();
          print('>>> ✅ WS propuesta_aceptada: aceptada=$aceptadaId, anuladas=$anuladas');
          setState(() {
            for (final id in anuladas) {
              final p = _cachePropuestas[id];
              if (p != null) p['estado'] = 'rechazada';
            }
            if (aceptadaId != null) {
              final p = _cachePropuestas[aceptadaId];
              if (p != null) p['estado'] = 'aceptada';
            }
            // Cualquier "pendiente" que quede en caché está vieja: se vuelve a pedir
            _cachePropuestas.removeWhere(
                (k, v) => (v['estado'] ?? 'pendiente') == 'pendiente');
            _propuestaEncuentroPendiente = false;
          });
        }
        if (data['estado'] == 'trato_cancelado') {
          setState(() {
            _cachePropuestas.clear();
            _chatBloqueado = false;
            _usuarioConfirmoCerrarTrato = false;
            _otroUsuarioConfirmoCerrarTrato = false;
            _esperandoConfirmacionCerrarTrato = false;
            _esperandoRespuestaOtro = false;
            _mostrarBotonesCerrarTrato = false;
            _mostrarBotonesConfirmar = false;
            _cerrarTratoForzado = false;
            _yoAbriCerrarTrato = false;
            _quiereCerrarTrato = false;
            _requiereNuevaPropuesta = false;
            _mostrarAvisoNuevaPropuesta = false;
            _esperaCerrarTratoCache = false;
            _propuestaEncuentroPendiente = false;
            _usuarioDecidioSeguirConversando = false;
            _viendoMensajesEnTratoCerrado = false;
          });
          unawaited(_reiniciarEscudoPorCancelacion());
        }
        if (data['estado'] == 'analisis_listo') {
          // 🔥 El servidor terminó de analizar: consultar al instante
          final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
          _analizarMensajeConIA('', uid, esMensajeNuevo: true);
        } else {
          _cargarMensajes(_conversacionIdActual, forzar: true);
        }
      },
      onConectado: () {
        print('>>> ✅ WS conectado');
        _sincronizarChatVisible();
      },
      onDesconectado: () {
        print('>>> ❌ WS desconectado');
      },
    );
    _wsService!.conectar();
  }

  // 🔥 FUNCIÓN DE PRUEBA - SOLO PRINTS
  void _prueba() {
  print('>>> 🔥 ====== _prueba() EJECUTADA ======');
  print('>>> 🔥 _vendedorId ANTES: "$_vendedorId"');
  print('>>> 🔥 widget.conversacionId: ${widget.conversacionId}');
  print('>>> 🔥 widget.otroUsuarioId: ${widget.otroUsuarioId}');
  print('>>> 🔥 user.uid: ${FirebaseAuth.instance.currentUser?.uid}');
  print('>>> 🔥 _prueba() TERMINÓ');
}
Future<void> _verificarCalificacion() async {
  print('>>> 🔥 ====== _verificarCalificacion() INICIO ======');
  try {
    final user = FirebaseAuth.instance.currentUser;
    print('>>> 🔥 1. user: ${user?.uid ?? "NULL"}');
    
    if (user == null) {
      print('>>> 🔥 2. user es NULL, retornando');
      return;
    }

    print('>>> 🔥 3. widget.conversacionId: ${widget.conversacionId}');
    
    final chatService = ChatService();
    print('>>> 🔥 4. ChatService creado, llamando a verificarCalificacionPendiente...');
    
    final result = await chatService.verificarCalificacionPendiente(
      widget.conversacionId,
      user.uid,
    );
    
    print('>>> 🔥 5. RESULTADO COMPLETO: $result');
    print('>>> 🔥 6. result["pendiente"]: ${result['pendiente']}');
    print('>>> 🔥 7. result["vendedor_id"]: "${result['vendedor_id']}"');
    print('>>> 🔥 8. result["producto_id"]: ${result['producto_id']}');
    
    print('>>> 🔥 9. ANTES DE SETSTATE - _vendedorId: "$_vendedorId"');
    
    final nuevoPendiente = result['pendiente'] ?? false;
    final nuevoVendedorId = result['vendedor_id'] ?? '';
    final nuevoProductoId = int.tryParse(result['producto_id']?.toString() ?? '0') ?? 0;

    // 🔥 Solo setState si algo cambió de verdad, para no repintar el AppBar
    final huboCambio = _calificacionPendiente != nuevoPendiente ||
        _vendedorId != nuevoVendedorId ||
        _productoId != nuevoProductoId;

    if (huboCambio) {
      setState(() {
        _calificacionPendiente = nuevoPendiente;
        _vendedorId = nuevoVendedorId;
        _productoId = nuevoProductoId;
      });
    } else {
      _calificacionPendiente = nuevoPendiente;
      _vendedorId = nuevoVendedorId;
      _productoId = nuevoProductoId;
    }
    
    print('>>> 🔥 10. DESPUÉS DE SETSTATE - _vendedorId: "$_vendedorId"');
    print('>>> 🔥 11. _vendedorId ES VACÍO? ${_vendedorId.isEmpty}');
    print('>>> 🔥 12. _calificacionPendiente: $_calificacionPendiente');
    print('>>> 🔥 13. _productoId: $_productoId');
    

    
    print('>>> 🔥 17. _verificarCalificacion() TERMINÓ');
    
  } catch (e) {
    print('>>> 🔥 18. ERROR EN _verificarCalificacion: $e');
    print('>>> 🔥 19. Stack trace: ${StackTrace.current}');
  }
}
@override
void initState() {
  super.initState();
  WidgetsBinding.instance.addObserver(this);

  // 🛡️ Mantener estable el Future de las imágenes privadas.
  _tokenImagenesFuture =
      FirebaseAuth.instance.currentUser?.getIdToken() ??
      Future<String?>.value(null);

  print('>>> 🔥 ====== INITSTATE - CHATSCREEN ======');
  print('>>> 🔥 widget.conversacionId: ${widget.conversacionId}');
  _verificarCalificacion();
  // 🔥 INICIALIZAR GRABADOR DE AUDIO
  _audioRecorder = FlutterSoundRecorder(
    logLevel: Level.error,
  );
  _audioRecorder!.openRecorder();

  // 🔥 INICIALIZAR ANIMACIÓN DEL CÍRCULO OSCILANTE
  _oscilacionController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200), // velocidad del recorrido
  );

  // 🔥 Curva oscilante: 0 → 1 → 0 (ida y vuelta continua)
  _oscilacionAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
    CurvedAnimation(
      parent: _oscilacionController,
      curve: Curves.easeInOut,
    ),
  );

  // 🔥 Ya no gira todo el tiempo: se inicia solo al grabar

  // 🔥 Borde punteado de la tarjeta de propuesta (loop continuo)
  _bordeController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  // 🚨 Controller de rebote del botón de emergencia
  _emergencyReboteController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );
  _emergencyReboteAnim = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.25), weight: 40),
    TweenSequenceItem(tween: Tween(begin: 1.25, end: 0.92), weight: 30),
    TweenSequenceItem(tween: Tween(begin: 0.92, end: 1.0), weight: 30),
  ]).animate(CurvedAnimation(
    parent: _emergencyReboteController,
    curve: Curves.easeOut,
  ));
  
  // 🔥 CONFIGURAR REPRODUCTOR DE AUDIO
  _audioPlayer.onPlayerComplete.listen((event) {
    if (mounted) {
      setState(() {
        _isAudioPlaying = false;
        _audioPlayingId = null;
      });
    }
  });
  
  // 🔥 EL EMOJI YA NO CAMBIA SOLO - DEPENDE DEL ESTADO DE LA IA
  // (se eliminó el Timer que cambiaba el emoji cada 3 segundos)
  _conversacionIdActual = widget.conversacionId;

  // 🔥 INICIAR WEBSOCKET
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _conectarWebSocket();
  });
  // 🔥 Precargar la plantilla de la tarjeta de encuentro
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      precacheImage(
        const AssetImage('assets/images/escudo/plantilla_encuentro.png'),
        context,
      );
    }
  });
  if (widget.cierrePendienteInicial) {
    _otroUsuarioConfirmoCerrarTrato = true;
    _usuarioConfirmoCerrarTrato = false;
    _mostrarBotonesCerrarTrato = true;
    _cerrarTratoForzado = true;
    _yoAbriCerrarTrato = false;
    _inputLibreCache = false;
  }

  _restaurarEstadoEscudo();
  _restauracionBloqueoInicial = _restaurarEstadoBloqueo();

  // 🔥 Al abrir el chat, consultar si la ventana de grabación ya se cerró.
  // Si pasaron >20 min del encuentro, el backend hará el DELETE del escudo
  // y el Flutter recargará el estado → escudo vuelve a "sin activar".
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    if (mounted && _conversacionIdActual.isNotEmpty) {
      await _verificarConsentimientoGrabacion();
    }
  });
  _obtenerOCrearConversacion();
  _marcarComoLeida(); // 🔥 NUEVO
  _obtenerFotoVendedorReal();
  _consultarVerificacionOtroUsuario();
  _cargarProductosDelVendedor(); // 🔥 NUEVO

  // 🔥 NUEVO: Consultar presencia del otro usuario
  _consultarPresencia();
  _presenciaTimer = Timer.periodic(
    const Duration(seconds: 30),
    (_) => _consultarPresencia(),
  );

  // 🔥 Polling cada 60s para detectar si la ventana de grabación se cerró
  _timerVentanaGrabacion = Timer.periodic(
    const Duration(seconds: 60),
    (_) async {
      if (mounted && _conversacionIdActual.isNotEmpty) {
        await _verificarConsentimientoGrabacion();
      }
    },
  );
  print('>>> DESPUÉS de llamar _obtenerFotoVendedorReal()');
  print('>>> _fotoVendedorReal: $_fotoVendedorReal');
    // 🔥 POLLING DESACTIVADO: ahora usa WebSocket
    // _timer = Timer.periodic(const Duration(seconds: 5), (timer) {
    //   if (_conversacionIdActual.isNotEmpty && !_interfazEncuentroMostrada) {
    //     _cargarMensajes(_conversacionIdActual);
    //   }
    // });

  // 🔥 (Eliminado) _verificarCalificacion() ya se llama arriba en initState.
  // Llamarla dos veces solo provocaba setState duplicados y repintados del AppBar.

  // 🔥 (Eliminado el timer aleatorio - ahora el estado lo determina la IA)
}


  void _sincronizarChatVisible() {
    if (!mounted ||
        _conversacionIdActual.isEmpty ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    _cargarMensajes(_conversacionIdActual, forzar: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sincronizarChatVisible();
    }
  }

@override
void dispose() {
  WidgetsBinding.instance.removeObserver(this);
  _debugCartel('DISPOSE - SALIENDO DEL CHAT');
  _wsService?.desconectar(); // 🔥 CERRAR WEBSOCKET
  _ocultarCirculoGrabacion(); // 🔥 ELIMINAR OVERLAY
  _oscilacionController.dispose(); // 🔥 LIBERAR ANIMACIÓN
  _bordeController.dispose();
  _emergencyReboteController.dispose();
  // _timerEmociones.cancel(); // 🔥 Ya no se usa
  _timer?.cancel();
  _controller.dispose();
  _audioRecorder?.closeRecorder();
  _audioPlayer.dispose();

  _emergencySoundPlayer.dispose();  // 🚨 LIBERAR REPRODUCTOR DE EMERGENCIA
  _recordingTimer?.cancel();  // 🔥 NUEVO
  _presenciaTimer?.cancel();  // 🔥 NUEVO
  _timerVentanaGrabacion?.cancel();  // 🔥 NUEVO
  _timerCierreVentana?.cancel();     // 🔥 NUEVO
  super.dispose();
}

  Future<void> _obtenerOCrearConversacion() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() => _isLoading = false);
      return;
    }

    if (widget.conversacionId.isNotEmpty) {
      setState(() {
        _conversacionIdActual = widget.conversacionId;
      });
      _cargarMensajes(widget.conversacionId);
      return;
    }

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/conversaciones'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'usuario1_id': user.uid,
          'usuario2_id': widget.otroUsuarioId,
          'producto_nombre': widget.nombreProducto,
          'producto_id': widget.productoId, // ← AGREGA ESTO
  'producto_imagen': widget.productoImagen, // ← Y ESTO
        }),
      );

      if (response.statusCode == 201) {
        final data = jsonDecode(response.body);
        setState(() {
          _conversacionIdActual = data['id'].toString();
        });
        _cargarMensajes(_conversacionIdActual);
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  String _claveFotoPerfil(String uid, String usuarioId) =>
      'chat_foto_perfil_${uid}_$usuarioId';

  Future<String> _getFotoPerfil(String usuarioId) async {
    if (_fotosPerfilActualizadas.contains(usuarioId)) {
      return _cacheFotosPerfil[usuarioId] ?? '';
    }

    final existente = _fotosPerfilEnCurso[usuarioId];

    if (existente != null) {
      return existente;
    }

    final futuro = _consultarFotoPerfil(usuarioId);
    _fotosPerfilEnCurso[usuarioId] = futuro;

    try {
      return await futuro;
    } finally {
      _fotosPerfilEnCurso.remove(usuarioId);
    }
  }

  Future<String> _consultarFotoPerfil(String usuarioId) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null) return '';

    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token == null) return '';

      final response = await http.get(
        Uri.parse(
          'https://mimarketplace-production.up.railway.app/api/perfil/foto/$usuarioId',
        ),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));

      if (!mounted ||
          FirebaseAuth.instance.currentUser?.uid != uid) {
        return '';
      }

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final foto = data['foto_perfil']?.toString() ?? '';

        _cacheFotosPerfil[usuarioId] = foto;
        _fotosPerfilActualizadas.add(usuarioId);

        final prefs = await SharedPreferences.getInstance();

        if (mounted &&
            FirebaseAuth.instance.currentUser?.uid == uid) {
          await prefs.setString(
            _claveFotoPerfil(uid, usuarioId),
            foto,
          );
        }

        return foto;
      }
    } catch (e) {
      debugPrint('>>> [CACHE AVATAR] Error: $e');
    }

    return _cacheFotosPerfil[usuarioId] ?? '';
  }
  // ============ 🔥 NUEVO: CACHÉ DE MENSAJES ============
  Future<void> _guardarMensajesEnCache(
    String conversacionId,
    List<Map<String, String>> mensajes,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final key = 'chat_cache_${uid}_$conversacionId';
      final jsonString = jsonEncode(mensajes);
      await prefs.setString(key, jsonString);
      print('>>> 💾 Caché guardada: ${mensajes.length} mensajes');
    } catch (e) {
      print('Error al guardar caché: $e');
    }
  }

  Future<List<Map<String, String>>> _cargarMensajesDesdeCache(
    String conversacionId,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final key = 'chat_cache_${uid}_$conversacionId';
      final jsonString = prefs.getString(key);
      if (jsonString == null || jsonString.isEmpty) return [];

      final List data = jsonDecode(jsonString);
      return data.map((item) {
        return {
          'id': item['id']?.toString() ?? '',
          'texto': item['texto']?.toString() ?? '',
          'usuario_id': item['usuario_id']?.toString() ?? '',
          'hora': item['hora']?.toString() ?? '',
          'foto_perfil': item['foto_perfil']?.toString() ?? '',
          'imagen': item['imagen']?.toString() ?? '',
        };
      }).toList();
    } catch (e) {
      print('Error al cargar caché: $e');
      return [];
    }
  }

  Future<void> _limpiarCache(String conversacionId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      await prefs.remove('chat_cache_${uid}_$conversacionId');
    } catch (e) {
      print('Error al limpiar caché: $e');
    }
  }

  // 🔥 GUARDAR PROPUESTAS EN CACHÉ LOCAL (solo las CERRADAS)
  Future<void> _guardarPropuestasEnCache() async {
    try {
      if (!mounted) return;

      // ⚡ Guardar todas las propuestas.
      final cerradas = <String, Map<String, dynamic>>{};
      _cachePropuestas.forEach((key, prop) {
        cerradas[key] = Map<String, dynamic>.from(prop);
      });

      final prefs = await SharedPreferences.getInstance();
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final cacheKey = 'propuestas_cache_${uid}_$_conversacionIdActual';

      if (!mounted) return;

      if (cerradas.isEmpty) {
        await prefs.remove(cacheKey);
        return;
      }

      await prefs.setString(cacheKey, jsonEncode(cerradas));
      print('>>> 💾 Propuestas CERRADAS cacheadas: ${cerradas.length}');
    } catch (e) {
      print('Error al guardar propuestas en caché: $e');
    }
  }

  // 🔥 CARGAR PROPUESTAS DESDE CACHÉ LOCAL (solo las CERRADAS)
  Future<void> _cargarPropuestasDesdeCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final cacheKey = 'propuestas_cache_${uid}_$_conversacionIdActual';
      final raw = prefs.getString(cacheKey);
      if (raw == null || raw.isEmpty) return;

      if (!mounted) return;

      final Map<String, dynamic> data = jsonDecode(raw);
      _cachePropuestas.clear();

      data.forEach((key, value) {
        _cachePropuestas[key] =
            Map<String, dynamic>.from(value);
      });
      print('>>> 💾 Propuestas CERRADAS cargadas desde caché: ${_cachePropuestas.length}');

      if (mounted) setState(() {});
    } catch (e) {
      print('Error al cargar propuestas desde caché: $e');
    }
  }

  Future<void> _actualizarFotosMensajes(Set<String> ids) async {
    await Future.wait(ids.map(_getFotoPerfil));

    if (!mounted) return;

    bool cambio = false;

    for (final mensaje in _mensajes) {
      final foto = _cacheFotosPerfil[mensaje['usuario_id']];

      if (foto != null &&
          mensaje['foto_perfil'] != foto) {
        mensaje['foto_perfil'] = foto;
        cambio = true;
      }
    }

    if (cambio) setState(() {});
  }

  Future<void>? _cargaEnCurso;
  bool _recargaPendiente = false;
  bool _recargaForzada = false;
  bool _recargaMensajeNuevo = false;

  // Si ya hay una carga corriendo, no lanza otra: pide UNA repetición al final
  Future<void> _cargarMensajes(
    String conversacionId, {
    bool esMensajeNuevo = false,
    bool forzar = false,
  }) {
    if (_cargaEnCurso != null) {
      _recargaPendiente = true;
      _recargaForzada = _recargaForzada || forzar;
      _recargaMensajeNuevo = _recargaMensajeNuevo || esMensajeNuevo;
      return _cargaEnCurso!;
    }

    final f = () async {
      try {
        await _cargarMensajesInterno(conversacionId,
            esMensajeNuevo: esMensajeNuevo, forzar: forzar);
        while (_recargaPendiente && mounted) {
          final f2 = _recargaForzada;
          final n2 = _recargaMensajeNuevo;
          _recargaPendiente = false;
          _recargaForzada = false;
          _recargaMensajeNuevo = false;
          await _cargarMensajesInterno(conversacionId,
              esMensajeNuevo: n2, forzar: f2);
        }
      } finally {
        _recargaPendiente = false;
        _recargaForzada = false;
        _recargaMensajeNuevo = false;
        _cargaEnCurso = null;
      }
    }();
    _cargaEnCurso = f;
    return f;
  }

  static final _mensajesDemoEnMemoria =
      <String, List<Map<String, String>>>{};
  static final _propuestasDemoEnMemoria =
      <String, Map<String, Map<String, dynamic>>>{};

  Future<void> _cargarMensajesInterno(
    String conversacionId, {
    bool esMensajeNuevo = false,
    bool forzar = false,
  }) async {
  await _restauracionBloqueoInicial;
  if (!mounted) return;

  if (conversacionId.isEmpty) {
    setState(() => _isLoading = false);
    return;
  }

  // 🔥 SOLO mostrar el loading la primera vez
  final bool esPrimeraCarga = _mensajes.isEmpty;

  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    setState(() => _isLoading = false);
    return;
  }

  final esDemo = _esChatInversoDemo(user.uid);

  if (esPrimeraCarga && esDemo) {
    final mensajesGuardados = _mensajesDemoEnMemoria[conversacionId];
    final propuestasGuardadas = _propuestasDemoEnMemoria[conversacionId];

    if (mensajesGuardados != null) {
      setState(() {
        _mensajes.addAll(
          mensajesGuardados.map((mensaje) => Map<String, String>.of(mensaje)),
        );

        if (propuestasGuardadas != null) {
          _cachePropuestas.addAll(
            propuestasGuardadas.map(
              (id, propuesta) => MapEntry(id, Map<String, dynamic>.of(propuesta)),
            ),
          );
        }

        _isLoading = false;
      });
    }
  }

  if (esPrimeraCarga && !esDemo) {
    await _cargarPropuestasDesdeCache();

    final cacheados =
        await _cargarMensajesDesdeCache(conversacionId);

    if (!mounted) return;

    final prefsFotos = await SharedPreferences.getInstance();

    if (!mounted ||
        FirebaseAuth.instance.currentUser?.uid != user.uid) {
      return;
    }

    final idsFotos = <String>{
      widget.otroUsuarioId,
      ...cacheados.map((m) => m['usuario_id'] ?? ''),
    };

    for (final id in idsFotos) {
      if (id.isEmpty || id == 'SYSTEM') continue;

      final foto = prefsFotos.getString(
        _claveFotoPerfil(user.uid, id),
      );

      if (foto != null) {
        _cacheFotosPerfil[id] = foto;
      }
    }

    for (final mensaje in cacheados) {
      final id = mensaje['usuario_id'] ?? '';
      final foto = _cacheFotosPerfil[id];

      if (foto != null) {
        mensaje['foto_perfil'] = foto;
      }
    }

    debugPrint(
      '>>> [CACHE AVATAR] ${_cacheFotosPerfil.length} URLs recuperadas',
    );

    if (cacheados.isNotEmpty && _mensajes.isEmpty) {
      setState(() {
        _mensajes.addAll(cacheados);
        _isLoading = false;
      });

      print('>>> ⚡ [CACHE CHAT] '
          '${cacheados.length} mensajes y '
          '${_cachePropuestas.length} propuestas recuperadas');
    }
  }

  // ⚡ Consultar el escudo y el bloqueo simultáneamente.
  final relojCarga = Stopwatch()..start();
  final futuroEscudo = _cargarEstadoEscudo();

  bool desbloqueoConfirmadoBD = false;

  try {
    final tokenBloqueo = await user.getIdToken();

    final futuroBloqueo = http.get(
      Uri.parse('https://mimarketplace-production.up.railway.app/api/conversaciones/$_conversacionIdActual/estado-bloqueo'),
      headers: {
        'Authorization': 'Bearer $tokenBloqueo',
      },
    );

    final rBloqueo = await futuroBloqueo;
    await futuroEscudo;

    if (!mounted) return;

    print('>>> ⚡ [CARGA CHAT] Escudo y bloqueo: ${relojCarga.elapsedMilliseconds}ms');
    if (rBloqueo.statusCode == 200) {
      final dataBloqueo = jsonDecode(rBloqueo.body);
      if (dataBloqueo['producto_eliminado'] == true && !_productoEliminado) {
        setState(() {
          _productoEliminado = true;
          _mostrarBotonesCerrarTrato = false;
          _panelAnalisisAbierto = false;
        });
      }
      final chatBloqueadoBD = dataBloqueo['chat_bloqueado'] == true;
      final cerradoPorEscudoBD = dataBloqueo['cerrado_por_escudo'] == true;
      final noPresentadoBD = dataBloqueo['no_presentado'] == true;

      desbloqueoConfirmadoBD =
          dataBloqueo['chat_bloqueado'] == false &&
          dataBloqueo['cerrado_por_escudo'] == false &&
          dataBloqueo['no_presentado'] == false;

      print('>>> 🔒 Estado de bloqueo BD: chat_bloqueado=$chatBloqueadoBD, cerrado_por_escudo=$cerradoPorEscudoBD');

      // 🔥 Consultar el encuentro ANTES del setState, para no repintar el AppBar
      // con el escudo y medio segundo después con el botón de emergencia.
      bool escudoVerificado = false;
      if (!chatBloqueadoBD) {
        try {
          final tokenEncuentro = await FirebaseAuth.instance.currentUser?.getIdToken();

          final rEnc = await http.get(
            Uri.parse('https://mimarketplace-production.up.railway.app/api/encuentro/agendado/$_conversacionIdActual'),
            headers: {
              if (tokenEncuentro != null)
                'Authorization': 'Bearer $tokenEncuentro',
            },
          );
          if (rEnc.statusCode == 200) {
            final dataEnc = jsonDecode(rEnc.body);
            final enc = dataEnc['encuentro'];
            final escudoDemoActivo = _hayEscudoActivoDemo(user.uid);
            escudoVerificado =
                !escudoDemoActivo && enc != null && enc['escudo_verificado'] == true;
            final estadoEncuentro = enc?['estado'];
            final fechaEncuentro = enc?['fecha_encuentro'];
            if (!escudoDemoActivo &&
                (estadoEncuentro == 'agendado' || estadoEncuentro == 'tarde') &&
                fechaEncuentro != null) {
              _programarCierreVentana(fechaEncuentro.toString());
            } else {
              _timerCierreVentana?.cancel();
            }
          }
        } catch (e) {
          debugPrint('>>> Error verificando escudo: $e');
        }
      }

      if (mounted) {
        // 🔥 Un solo setState con TODO el estado nuevo:
        // bloqueo + escudo rechazado + botón de emergencia.
        // Así el AppBar se pinta una sola vez con el botón correcto.
        setState(() {
          if (chatBloqueadoBD && !_chatBloqueado) {
            _chatBloqueado = true;
            if (cerradoPorEscudoBD) {
              _escudoOtroRechazo = true;
              _escudoResuelto = true;
            }
          } else if (!chatBloqueadoBD && _chatBloqueado) {
            _chatBloqueado = false;
            _escudoOtroRechazo = false;
          }

          _chatDesbloqueadoPorVerificacion = escudoVerificado;
          _encuentroNoPresentado =
              noPresentadoBD || (chatBloqueadoBD && cerradoPorEscudoBD);
        });
      }
    }
  } catch (e) {
    print('Error al consultar estado de bloqueo: $e');
  }

  // 🔥 SI EL CHAT ESTÁ LIBERADO POR VERIFICACIÓN → verificar el consentimiento
  // 🔥 de grabación. Esto corre SIEMPRE que se libere el chat, venga de donde venga.
  if (_chatDesbloqueadoPorVerificacion && !_consentimientoGrabacionPendiente && !_grabacionHabilitada && !_grabacionBloqueadaPorRechazo) {
    await _verificarConsentimientoGrabacion();
  }

  // 🔥 MOSTRAR MODAL DEL ESCUDO SI EL OTRO LO ACTIVÓ Y YO NO HE RESPONDIDO
  // 🔥 Y SOLO si todavía no lo vi (para no mostrarlo cada vez que entra al chat)
  print('>>> 🛡️ MODAL CHECK: yoAcepte=$_escudoYoAcepte, otroRechazo=$_escudoOtroRechazo, activadoPor=$_escudoActivadoPor, user.uid=${user.uid}, mostrarModal=$_mostrarModalEscudo, yoViModal=$_escudoYoViModal, bloqueado=$_chatBloqueado');

  // 🔥 El modal se muestra mientras YO no haya respondido (aceptar/rechazar).
  // 🔥 modal_visto ya NO bloquea: se marca solo al responder (aceptar/rechazar).
  if (!_escudoYoAcepte &&
      !_escudoOtroRechazo &&
      _escudoActivadoPor == widget.otroUsuarioId &&
      !_mostrarModalEscudo &&
      mounted &&
      !_chatBloqueado) {
    _mostrarModalEscudo = true;
    // 🔥 NO llamar _marcarModalVisto() acá: se marca al aceptar/rechazar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _mostrarModalEscudoActivado();
    });
  }



  try {
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    final urlMsgs = (_chatBloqueado || _productoEliminado)
        ? 'https://mimarketplace-production.up.railway.app/api/mensajes/$conversacionId?usuario_id=${user.uid}&ver_historial=1'
        : 'https://mimarketplace-production.up.railway.app/api/mensajes/$conversacionId?usuario_id=${user.uid}';
    final response = await http.get(
      Uri.parse(urlMsgs),
      headers: {
        if (idToken != null) 'Authorization': 'Bearer $idToken',
      },
    );

    if (response.statusCode == 200) {
      final List data = jsonDecode(response.body);

      // 🔥 Pedir TODAS las fotos en paralelo (una por usuario único)
      final idsUnicos = data
          .map((i) => (i['usuario_id'] ?? '').toString())
          .where((id) => id.isNotEmpty && id != 'SYSTEM')
          .toSet();
      final fotosLocales = <String, String>{};

      for (final mensaje in _mensajes) {
        final uid = mensaje['usuario_id'] ?? '';
        final foto = mensaje['foto_perfil'] ?? '';

        if (uid.isNotEmpty && foto.isNotEmpty) {
          fotosLocales[uid] = foto;
        }
      }

      unawaited(_actualizarFotosMensajes(idsUnicos));

      List<Map<String, String>> mensajesConFotos = [];
      for (var item in data) {
        final usuarioId = item['usuario_id'] ?? '';
        final fotoPerfil =
            _cacheFotosPerfil[usuarioId] ??
            fotosLocales[usuarioId] ??
            '';
        mensajesConFotos.add({
          'id': item['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
          'texto': item['texto'] ?? '',
          'usuario_id': usuarioId,
          'hora': item['fecha'] != null
              ? DateFormat('HH:mm').format(
                  DateTime.parse(item['fecha']).toLocal(),
                )
              : '',
          'foto_perfil': fotoPerfil,
          'imagen': item['imagen'] ?? '',
        });
      }
      // 🔥 SOLO ACTUALIZAR SI HAY CAMBIOS
      final hayCambios = _mensajes.length != mensajesConFotos.length ||
          (_mensajes.isNotEmpty &&
              mensajesConFotos.isNotEmpty &&
              _mensajes.last['id'] != mensajesConFotos.last['id']);

      if (hayCambios) {
        setState(() {
          _mensajes.clear();
          _mensajes.addAll(mensajesConFotos);
          _isLoading = false;
        });
        print('>>> 🔄 Mensajes actualizados (${mensajesConFotos.length})');
      } else {
        // 🔥 No hay cambios, solo actualizar `_isLoading` si es necesario
        if (_isLoading) {
          setState(() => _isLoading = false);
        }
      }

      // 🔥 SI NO HAY CAMBIOS, no hace falta consultar nada más.
      // 🔥 Esto ahorra 5 requests cada 3 segundos cuando el chat está quieto.
      if (!hayCambios && _estadoCargado && !forzar && !esPrimeraCarga) {
        // 🔥 Si el input está bloqueado por "propuesta pendiente" (el dato puede venir
        // de la caché local y estar viejo), revalidarlo contra el servidor.
        if (_propuestaEncuentroPendiente) {
          await _verificarPropuestaPendiente();
          _guardarEstadoBloqueo();
        }
        // 🔥 El análisis de la IA llega después del mensaje: seguir consultándolo
        await _analizarMensajeConIA('', user.uid, esMensajeNuevo: esMensajeNuevo);
        return;
      }

      // 🔥 El bloque "seguir-conversando desde mensajes" se eliminó.
      // 🔥 El backend ya borra los ||SEGUIR_CONVERSANDO|| cuando DeepSeek detecta cierre.


      // ⚡ Consultas de cierre de trato en paralelo.
      Future<http.Response> consultarEstadoTrato(String ruta) async {
        try {
          final token = await user.getIdToken();

          return await http.get(
            Uri.parse(
              'https://mimarketplace-production.up.railway.app/api/conversaciones/$_conversacionIdActual/$ruta'
            ),
            headers: {
              if (token != null) 'Authorization': 'Bearer $token',
            },
          ).timeout(const Duration(seconds: 12));
        } catch (e) {
          print('>>> [CARGA CHAT] Error en $ruta: $e');
          return http.Response('', 503);
        }
      }

      final futuroCerrar = consultarEstadoTrato('cerrar-trato');
      final futuroSeguir = consultarEstadoTrato('seguir-conversando');

      // ⚡ Verificar las propuestas mientras Railway
      // responde las consultas de cierre de trato.
      await _verificarPropuestaPendiente();

      if (!mounted) return;

      if (esDemo) {
        _mensajesDemoEnMemoria[conversacionId] = mensajesConFotos
            .map((mensaje) => Map<String, String>.of(mensaje))
            .toList();

        _propuestasDemoEnMemoria[conversacionId] = _cachePropuestas.map(
          (id, propuesta) => MapEntry(id, Map<String, dynamic>.of(propuesta)),
        );
      } else {
        await _guardarMensajesEnCache(
          conversacionId,
          mensajesConFotos,
        );
      }

      if (!mounted) return;

      try {
        _debugCartel('CONSULTA CERRAR TRATO - INICIO');
        final r = await futuroCerrar;
        if (r.statusCode == 200) {
          final data = jsonDecode(r.body);
          final ambos = data['ambos_confirmaron'] == true;
          final List usuarios = data['usuarios'] ?? [];
          final yoConfirme = usuarios.contains(user.uid);
          final otroConfirme = usuarios.any((u) => u != user.uid);

          print('>>> 🟢 CERRAR TRATO (DB): ambos=$ambos, yoConfirme=$yoConfirme, otroConfirme=$otroConfirme');

          _debugCartel(
            'RESPUESTA BD: ambos=$ambos yo=$yoConfirme otro=$otroConfirme'
          );

          if (mounted) {
            setState(() {
              _esperaCerrarTratoCache = false;

              _requiereNuevaPropuesta =
                  data['requiere_nueva_propuesta'] == true;

              _mostrarAvisoNuevaPropuesta =
                  _requiereNuevaPropuesta &&
                  data['mostrar_aviso_nueva_propuesta'] == true;

              if (_requiereNuevaPropuesta) {
                if (!_yoAbriCerrarTrato || !_mostrarBotonesCerrarTrato) {
                  _activarRenovacionLocal();
                }
              } else if (ambos) {
                _usuarioConfirmoCerrarTrato = yoConfirme;
                _otroUsuarioConfirmoCerrarTrato = otroConfirme;
                _mostrarBotonesCerrarTrato = false;
                _esperandoConfirmacionCerrarTrato = false;
                _cerrarTratoForzado = false;

                if (!desbloqueoConfirmadoBD) {
                  _chatBloqueado = true;
                } else {
                  debugPrint(
                    '>>> [CHAT] Respetando desbloqueo confirmado por BD',
                  );
                }
              } else if (yoConfirme && !otroConfirme) {
                _usuarioConfirmoCerrarTrato = true;
                _otroUsuarioConfirmoCerrarTrato = false;
                _esperandoConfirmacionCerrarTrato = true;
                _usuarioDecidioSeguirConversando = false;
                // 🔥 Si el modal está abierto manualmente, NO lo cerramos
                if (!_cerrarTratoForzado) {
                  _mostrarBotonesCerrarTrato = false;
                }
              } else {
                _usuarioConfirmoCerrarTrato = yoConfirme;
                _otroUsuarioConfirmoCerrarTrato = otroConfirme;

                if (yoConfirme || otroConfirme) {
                  _mostrarBotonesConfirmar = false;
                  _usuarioDecidioSeguirConversando = false;
                }

                if (otroConfirme && !yoConfirme && !_chatBloqueado) {
                  _mostrarBotonesCerrarTrato = true;
                  _cerrarTratoForzado = true;
                  _yoAbriCerrarTrato = false; // 🔥 lo disparó el OTRO
                }

                // 🔥 Si nadie confirmó y el modal NO fue forzado por el usuario,
                // no lo abrimos. Si ya estaba forzado, lo respetamos.
                if (!yoConfirme && !otroConfirme) {
                  _esperandoConfirmacionCerrarTrato = false;

                  if (widget.cierrePendienteInicial &&
                      !_yoAbriCerrarTrato) {
                    _mostrarBotonesCerrarTrato = false;
                    _cerrarTratoForzado = false;
                  }
                }
              }
            });

            if (data['renovacion'] is Map) {
              unawaited(
                _mostrarAvisoRenovacion(
                  Map<String, dynamic>.from(
                    data['renovacion'] as Map,
                  ),
                ),
              );
            }

            await _guardarEstadoBloqueo();
            _debugCartel('ESTADO CERRAR TRATO GUARDADO INMEDIATAMENTE');
          }
        }
      } catch (e) {
        print('Error al consultar cerrar-trato: $e');
      }
      if (!mounted) {
        _debugCartel('CARGA CANCELADA - CHAT CERRADO');
        return;
      }

      // 🔥 Recuperar la consulta iniciada anteriormente.
      try {
        final r = await futuroSeguir;
        if (r.statusCode == 200) {
          final data = jsonDecode(r.body);
          final List usuarios = data['usuarios'] ?? [];
          final alguienDijoSeguir = usuarios.isNotEmpty;
          print('>>> 🟢 SEGUIR CONVERSANDO (DB): usuarios=$usuarios, alguienDijoSeguir=$alguienDijoSeguir');

          if (mounted && !alguienDijoSeguir && _usuarioDecidioSeguirConversando) {
            setState(() => _usuarioDecidioSeguirConversando = false);
          }

          // 🔥 Si alguien ya confirmó cerrar trato, un "seguir conversando" viejo no debe pisarlo
          if (mounted &&
              alguienDijoSeguir &&
              !_usuarioConfirmoCerrarTrato &&
              !_otroUsuarioConfirmoCerrarTrato) {
            setState(() {
              _usuarioDecidioSeguirConversando = true;
              _esperandoRespuestaOtro = false;
              _mostrarBotonesConfirmar = false;
              // 🔥 Si el usuario abrió el modal a mano desde el escudo, no lo apagamos
              if (!_cerrarTratoForzado) _mostrarBotonesCerrarTrato = false;
              _usuarioConfirmoCerrarTrato = false;
              _otroUsuarioConfirmoCerrarTrato = false;
              _esperandoConfirmacionCerrarTrato = false;
              _quiereCerrarTrato = false;
            });
          }
        }
      } catch (e) {
        print('Error al consultar seguir-conversando: $e');
      }

      if (!mounted) return;

      // 🔥 CONSULTAR EL ANÁLISIS AL FINAL, cuando ya se actualizaron
      // 🔥 todos los estados (cerrar-trato y seguir-conversando).
      if (mounted &&
          desbloqueoConfirmadoBD &&
          _usuarioConfirmoCerrarTrato &&
          _otroUsuarioConfirmoCerrarTrato &&
          !_chatBloqueado &&
          !_escudoOtroRechazo &&
          !_encuentroNoPresentado &&
          !_requiereNuevaPropuesta &&
          !_propuestaEncuentroPendiente &&
          !_consentimientoGrabacionPendiente &&
          !_esperaCerrarTratoCache &&
          !_esperandoConfirmacionCerrarTrato &&
          !_esperandoRespuestaOtro &&
          !_mostrarBotonesCerrarTrato) {
        setState(() {
          _estadoCargado = true;
        });

        unawaited(_guardarEstadoBloqueo());

        debugPrint('>>> ⚡ [CHAT] Input habilitado antes del análisis IA');
      }

      await _analizarMensajeConIA('', user.uid, esMensajeNuevo: esMensajeNuevo);

      if (!mounted) return;

      // 🔥 AHORA SÍ: verificar los botones de confirmar.
      await _verificarBotonConfirmar(user.uid);

      if (!mounted) {
        _debugCartel('CARGA CANCELADA - ANTES DEL GUARDADO FINAL');
        return;
      }

      // 🔥 Ya se conoce el estado real: mostrar input y guardarlo para la próxima vez
      if (mounted && !_estadoCargado) {
        _debugCartel('ANTES DE HABILITAR INPUT');
        setState(() => _estadoCargado = true);
        _debugCartel('DESPUES DE HABILITAR INPUT');
      }

      print('>>> 🔒 [ESTADO CHAT] '
          'yoConfirme=$_usuarioConfirmoCerrarTrato | '
          'otroConfirme=$_otroUsuarioConfirmoCerrarTrato | '
          'esperando=$_esperandoConfirmacionCerrarTrato | '
          'bloqueado=$_chatBloqueado');

      _guardarEstadoBloqueo();

    } else {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  } catch (e) {
    print('Error al cargar mensajes: $e');
    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }
}
  bool _esSolicitudCalificacion(String texto) {
    if (!texto.contains('EL_COMPRADOR_YA_PUEDE_CALIFICARTE')) return false;
    
    // 🔥 SI YA CALIFICÓ, NO MOSTRAR
    if (_calificacionRealizada) return false;
    
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    
    return user.uid != _vendedorId;
  }

  bool _esConfirmacionCalificacion(String texto) {
    return texto.startsWith('||CALIFICACION_REALIZADA||');
  }

  String _extraerCalificadorId(String texto) {
    return texto.replaceAll('||CALIFICACION_REALIZADA||', '').trim();
  }

   Future<void> _verificarPropuestaPendiente() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // ⚡ Actualizar sin retirar los recuadros de la pantalla.
    await _asegurarPropuestas(actualizarPendientes: true);

    if (!mounted) return;

    final esDemo = _esChatInversoDemo(user.uid);
    final mensajes = esDemo ? _mensajes.reversed : _mensajes;

    bool hayPendiente = false;
    for (final m in mensajes) {
      final texto = m['texto'] ?? '';
      if (!_esPropuestaEncuentro(texto)) continue;
      final prop = _cachePropuestas[_extraerPropuestaId(texto)];
      final estado = prop?['estado'] ?? 'pendiente';

      if (estado == 'pendiente') {
        hayPendiente = true;
        break;
      }

      if (esDemo && (estado == 'aceptada' || estado == 'confirmada')) {
        break;
      }
    }

    if (mounted &&
        _propuestaEncuentroPendiente != hayPendiente) {
      setState(() {
        _propuestaEncuentroPendiente = hayPendiente;
      });
    }
    if (mounted) {
      unawaited(_guardarPropuestasEnCache());
    }
  }

    Future<void> _verificarBotonConfirmar(String miUid) async {
    // Los botones verdes de Confirmar/Seguir están desactivados (siempre false)
    if (mounted && _mostrarBotonesConfirmar) {
      setState(() => _mostrarBotonesConfirmar = false);
    }
    _guardarPropuestasEnCache();
  }

  // 🔥 DETECTAR SI ES UN MENSAJE DE PROPUESTA DE ENCUENTRO
  bool _esPropuestaEncuentro(String texto) {
    return texto.startsWith('||ENCUENTRO_PROPUESTA||');
  }

  // 🔥 EXTRAER EL ID DE LA PROPUESTA
  String _extraerPropuestaId(String texto) {
    return texto.replaceAll('||ENCUENTRO_PROPUESTA||', '').trim();
  }

  // 🔥 DETECTAR ACEPTACIÓN DE ENCUENTRO
  bool _esEncuentroAceptado(String texto) {
    return texto.startsWith('||ENCUENTRO_ACEPTADO||');
  }

  // 🔥 DETECTAR RECHAZO DE ENCUENTRO
  bool _esEncuentroRechazado(String texto) {
    return texto.startsWith('||ENCUENTRO_RECHAZADO||');
  }

  // 🔥 DETECTAR CONTRAPROPUESTA
  bool _esEncuentroContrapropuesta(String texto) {
    return texto.startsWith('||ENCUENTRO_CONTRAPROPUESTA||');
  }

  Future<void> _enviarCalificacion(int puntuacion) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/calificaciones/from-chat'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'conversacion_id': _conversacionIdActual,
          'calificador_id': user.uid,
          'calificado_id': widget.otroUsuarioId,
          'puntuacion': puntuacion,
          'comentario': 'Calificación desde el chat',
        }),
      );

      if (response.statusCode == 201) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatRatingSent),
            backgroundColor: Colors.green,
          ),
        );
        setState(() {
          _calificacionSeleccionada = 0;
        });
        // 🔥 NO recargar mensajes al calificar
        // _cargarMensajes(_conversacionIdActual);
      } else {
        throw Exception('Error al calificar');
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.chatGenericError(e.toString())),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

     Widget _buildCalificacionButton() {
    final user = FirebaseAuth.instance.currentUser;
    
    // 🔥 SI EL USUARIO ACTUAL ES EL VENDEDOR → NO MOSTRAR NADA
    if (user != null && user.uid == _vendedorId) {
      return const SizedBox.shrink();
    }

    return CalificacionWidget(
      vendedorId: _vendedorId,
      vendedorNombre: widget.otroUsuario,
      productoId: _productoId.toString(),
      nombreProducto: widget.nombreProducto,
      onCalificacionEnviada: () {
        setState(() {
          _calificacionPendiente = false;
          _calificacionRealizada = true;
        });
        // 🔥 NO recargamos mensajes para evitar disparar análisis
      },
    );
  }
  // ============ 🔥 NUEVO: CARGAR TODOS LOS PRODUCTOS DEL VENDEDOR ============
  Future<void> _cargarProductosDelVendedor() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse(
          'https://mimarketplace-production.up.railway.app/api/conversaciones/${user.uid}',
        ),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode != 200) return;

      final List data = jsonDecode(response.body);

      final delVendedor = data.where((c) {
        final usuario1 = c['usuario1_id'] ?? '';
        final usuario2 = c['usuario2_id'] ?? '';
        final otroId = usuario1 == user.uid ? usuario2 : usuario1;
        return otroId == widget.otroUsuarioId;
      }).toList();

      final Map<String, Map<String, dynamic>> unicos = {};
      for (final c in delVendedor) {
        final productoId = c['producto_id']?.toString() ?? '';
        if (productoId.isEmpty) continue;
        if (unicos.containsKey(productoId)) continue;

        unicos[productoId] = {
          'productoId': productoId,
          'productoNombre': c['producto_nombre'] ?? 'Producto',
          'productoImagen': c['producto_imagen'] ?? '',
          'productoImagenMiniatura': c['producto_imagen_miniatura'] ?? '',
          'productoPrecio': c['producto_precio']?.toString() ?? '0',
          'productoCategoria': c['productoCategoria'] ?? '',
          'productoDescripcion': c['productoDescripcion'] ?? '',
          'productoDireccion': c['productoDireccion'] ?? '',
          'productoImagenesReales': c['producto_imagenes_reales'] ?? '',
          'conversacionId': c['id'].toString(),
        };
      }

      if (mounted) {
        setState(() {
          _productosDelVendedor = unicos.values.toList();
        });
      }

      print('>>> 🔥 Productos del vendedor: ${_productosDelVendedor.length}');
    } catch (e) {
      print('Error al cargar productos del vendedor: $e');
    }
  }

  // 🔥 CONSULTAR SI EL OTRO USUARIO ESTÁ EN LÍNEA
  Future<void> _consultarPresencia() async {
    if (widget.otroUsuarioId.isEmpty) return;
    try {
      final r = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/usuarios/${widget.otroUsuarioId}/en-linea'),
      );
      if (r.statusCode == 200 && mounted) {
        final data = jsonDecode(r.body);
        final enLinea = data['en_linea'] == true;
        if (enLinea != _otroUsuarioEnLinea) {
          setState(() => _otroUsuarioEnLinea = enLinea);
        }

        // 🔥 SI ESTÁ OFFLINE, CONSULTAR ÚLTIMA CONEXIÓN
        if (!enLinea) {
          await _consultarUltimaConexion();
        }
      }
    } catch (e) {
      print('Error al consultar presencia: $e');
    }
  }

  // 🔥 CONSULTAR ÚLTIMA CONEXIÓN DEL OTRO USUARIO
  Future<void> _consultarUltimaConexion() async {
    try {
      final r = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/usuarios/${widget.otroUsuarioId}/ultima-conexion'),
      );
      if (r.statusCode == 200 && mounted) {
        final data = jsonDecode(r.body);
        final fecha = data['ultima_conexion']?.toString();
        if (fecha != null && fecha.isNotEmpty) {
          setState(() => _ultimaConexion = fecha);
        }
      }
    } catch (e) {
      print('Error al consultar última conexión: $e');
    }
  }

  // 🔥 FORMATEAR TEXTO DE ÚLTIMA CONEXIÓN (corto: sin "hace X min")
  String _formatearUltimaConexion() {
    final l10n = AppLocalizations.of(context)!;

    if (_otroUsuarioEnLinea) return l10n.chatOnline;
    if (_ultimaConexion == null) return l10n.chatLastSeen;

    try {
      final fecha = DateTime.parse(_ultimaConexion!).toLocal();
      final ahora = DateTime.now();
      final diferencia = ahora.difference(fecha);

      if (diferencia.inHours < 24 && ahora.day == fecha.day) {
        return l10n.chatLastSeenToday;
      } else if (diferencia.inDays < 2) {
        return l10n.chatLastSeenYesterday;
      } else {
        final dia = DateFormat('dd/MM/yyyy').format(fecha);
        return l10n.chatLastSeenOn(dia);
      }
    } catch (e) {
      return l10n.chatLastSeen;
    }
  }
  // 🔥 FORMATEAR SOLO LA HORA DE ÚLTIMA CONEXIÓN
  String _formatearHoraConexion() {
    if (_ultimaConexion == null) return '';
    try {
      final fecha = DateTime.parse(_ultimaConexion!).toLocal();
      return DateFormat('h:mm a').format(fecha);
    } catch (e) {
      return '';
    }
  }
Future<void> _consultarVerificacionOtroUsuario() async {
  try {
    if (!mounted || _otroUsuarioVerificado) return;

    final user = FirebaseAuth.instance.currentUser;

    if (user == null || widget.otroUsuarioId.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();

    if (!mounted) return;

    final cacheKey =
        'usuario_verificado_${user.uid}_${widget.otroUsuarioId}';

    // ⚡ Si ya fue verificado, recuperar desde caché y terminar.
    if (prefs.getBool(cacheKey) == true) {
      if (!_otroUsuarioVerificado) {
        setState(() {
          _otroUsuarioVerificado = true;
        });
      }

      debugPrint(
        '>>> ⚡ [CACHE VERIFICADO] Recuperado sin consultar Railway',
      );

      return;
    }

    // 🔄 Consultar únicamente usuarios todavía no verificados.
    final idToken = await user.getIdToken();

    if (!mounted || idToken == null) return;

    final response = await http.get(
      Uri.parse(
        'https://mimarketplace-production.up.railway.app/api/usuarios/${widget.otroUsuarioId}/verificado',
      ),
      headers: {
        'Authorization': 'Bearer $idToken',
      },
    ).timeout(const Duration(seconds: 10));

    if (!mounted) return;

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);

      // 💾 Guardar únicamente verificaciones positivas.
      if (data['verificado'] == true) {
        if (!_otroUsuarioVerificado) {
          setState(() {
            _otroUsuarioVerificado = true;
          });
        }

        if (data['verificado_demo'] != true) {
          await prefs.setBool(cacheKey, true);

          debugPrint(
            '>>> 💾 [CACHE VERIFICADO] Guardado permanentemente',
          );
        }
      }
    } else {
      debugPrint(
        '>>> ⚠️ [CHAT] Error consultando verificación: ${response.statusCode}',
      );
    }
  } catch (e) {
    debugPrint('>>> ⚠️ [CHAT] Error de verificación: $e');
  }
}

Future<void> _obtenerFotoVendedorReal() async {
  try {
    print('>>> 1. ENTRE A _obtenerFotoVendedorReal()');
    print('>>> 2. widget.productoId: ${widget.productoId}');
    
    final url = 'https://mimarketplace-production.up.railway.app/api/productos/${widget.productoId}';
    print('>>> 3. URL COMPLETA: $url');
    
    final response = await http.get(Uri.parse(url));
    print('>>> 4. STATUS CODE: ${response.statusCode}');
    print('>>> 5. RESPONSE BODY: ${response.body}');
    
    if (response.statusCode == 200) {
      print('>>> 6. STATUS 200 OK');
      final data = jsonDecode(response.body);
      print('>>> 7. PRODUCTO COMPLETO: $data');
      
      final vendedorId = data['vendedor_id'] ?? '';
      print('>>> 8. VENDEDOR ID: $vendedorId');
      
      if (vendedorId.isNotEmpty) {
        final token = await FirebaseAuth.instance.currentUser?.getIdToken();
        if (token == null) return;

        final fotoResponse = await http.get(
          Uri.parse('https://mimarketplace-production.up.railway.app/api/perfil/foto/$vendedorId'),
          headers: {'Authorization': 'Bearer $token'},
        );
        print('>>> 9. FOTO STATUS: ${fotoResponse.statusCode}');
        if (fotoResponse.statusCode == 200) {
          final fotoData = jsonDecode(fotoResponse.body);
          print('>>> 10. FOTO DEL VENDEDOR: ${fotoData['foto_perfil']}');
          setState(() {
            _fotoVendedorReal = fotoData['foto_perfil'] ?? '';
          });
        }
      }
    } else {
      print('>>> 6. ERROR: STATUS CODE NO ES 200');
    }
  } catch (e) {
    print('>>> ERROR EN _obtenerFotoVendedorReal: $e');
  }
}
  // 🔥 DETECTAR NÚMEROS DE TELÉFONO DE COSTA RICA
  bool _contieneNumeroTelefono(String texto) {
    // 🔥 Patrones de números de Costa Rica (6, 7, 8 como primer dígito)
    final patrones = [
      RegExp(r'\b[678]\d{3}[- ]?\d{4}\b'),   // 8888-8888, 8888 8888
      RegExp(r'\b[678]\d{7}\b'),               // 88888888
      RegExp(r'\+506[- ]?\d{4}[- ]?\d{4}'),    // +506 8888-8888
      RegExp(r'00506[- ]?\d{4}[- ]?\d{4}'),    // 00506 8888-8888
      RegExp(r'\b506[- ]?\d{4}[- ]?\d{4}\b'),  // 506 8888-8888
    ];

    return patrones.any((p) => p.hasMatch(texto));
  }

  void _enviarMensaje() async {
    if (_chatBloqueado ||
        _propuestaEncuentroPendiente ||
        _consentimientoGrabacionPendiente ||
        _esperaCerrarTratoCache ||
        _esperandoConfirmacionCerrarTrato ||
        _esperandoRespuestaOtro ||
        _mostrarBotonesCerrarTrato) {
      return;
    }
    if (_controller.text.trim().isEmpty) return;
    if (_conversacionIdActual.isEmpty) return;

    final user = FirebaseAuth.instance.currentUser;
    final mensaje = _controller.text;

    // 🔥 VERIFICAR SI EL ESCUDO ESTÁ ACTIVO Y EL MENSAJE TIENE UN NÚMERO
    if (_iaActiva && _contieneNumeroTelefono(mensaje)) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.shield, color: Colors.blue),
              const SizedBox(width: 8),
              Text(AppLocalizations.of(context)!.chatMessageBlocked),
            ],
          ),
          content: Text(
            AppLocalizations.of(context)!.chatPhoneBlocked,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(AppLocalizations.of(context)!.chatUnderstood),
            ),
          ],
        ),
      );
      return; // 🔥 No enviar
    }

    // 🔥 Mostrar el mensaje al instante (optimista) y limpiar el campo
    final tmpId = 'tmp_${DateTime.now().millisecondsSinceEpoch}';
    _controller.clear();
    setState(() {
      _mensajes.add({
        'id': tmpId,
        'texto': mensaje,
        'usuario_id': user?.uid ?? '',
        'hora': DateFormat('HH:mm').format(DateTime.now()),
        'foto_perfil': '',
        'imagen': '',
      });
    });

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      print('>>> 📤 Enviando mensaje. Token: ${idToken != null ? "SÍ (${idToken.length} chars)" : "NO"}');
      final response = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/mensajes'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'conversacion_id': int.parse(_conversacionIdActual),
          'usuario_id': user?.uid ?? '',
          'texto': mensaje,
        }),
      );
      print('>>> 📤 Respuesta: ${response.statusCode}');
      if (response.statusCode != 201) {
        print('>>> ❌ Error body: ${response.body}');
      }

      if (response.statusCode == 201) {
        // 🔥 Sin await: no bloquea la UI mientras se sincroniza
        _cargarMensajes(_conversacionIdActual);

        // 🔥 Reintentar el análisis a los 5s (DeepSeek tarda en analizar)
        Timer(const Duration(seconds: 5), () {
          if (mounted) {
            _analizarMensajeConIA('', user?.uid ?? '', esMensajeNuevo: true);
          }
        });
      } else if (mounted) {
        // 🔥 Falló: quitar el mensaje temporal y devolver el texto
        setState(() => _mensajes.removeWhere((m) => m['id'] == tmpId));
        _controller.text = mensaje;
      }
    } catch (e) {
      if (mounted) {
        setState(() => _mensajes.removeWhere((m) => m['id'] == tmpId));
        _controller.text = mensaje;
      }
    }
  }

  // 🔥 CONSULTAR EL ANÁLISIS GUARDADO EN EL BACKEND
  Future<void> _analizarMensajeConIA(
    String mensaje,
    String usuarioId, {
    bool esMensajeNuevo = false,
  }) async {
    if (_conversacionIdActual.isEmpty) return;

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final tokenAnalisis = await user.getIdToken();

      final response = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/conversaciones/$_conversacionIdActual/analisis'),
        headers: {
          'Authorization': 'Bearer $tokenAnalisis',
        },
      );

      if (!mounted) {
        _debugCartel('ANALISIS DESCARTADO - CHAT CERRADO');
        return;
      }

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        print('>>> 🟡 ANÁLISIS COMPLETO: $data');
        final estado = data['estado_ia'] ?? 'neutral';
        final analisis = data['analisis_ia'] ?? '';

        if (analisis.isEmpty || analisis == null) {
          // Todavía no hay análisis
          setState(() {
            _analisisIA = AppLocalizations.of(context)!.chatAnalyzingConversation;
          });
          return;
        }

        final quiereEncuentro = data['quiere_encuentro'] == true;
        final quiereCerrarTrato = data['quiere_cerrar_trato'] == true;

        print('>>> 🟡 quiere_cerrar_trato=$quiereCerrarTrato | usuarioConfirmo=$_usuarioConfirmoCerrarTrato');

        setState(() {
          _analisisIA = analisis;
          _quiereCerrarTrato = quiereCerrarTrato;
          switch (estado) {
            case 'good':
              _conversationStatus = ConversationStatus.good;
              break;
            case 'warning':
              _conversationStatus = ConversationStatus.warning;
              break;
            case 'danger':
              _conversationStatus = ConversationStatus.danger;
              break;
            default:
              _conversationStatus = ConversationStatus.neutral;
          }

          // 🔥 SI LA IA DETECTA QUE QUIEREN CERRAR EL TRATO
          // 🔥 PERO solo si NO hay que proponer encuentro primero.
          // 🔥 Si hay que proponer encuentro, el modal de cerrar trato se activa DESPUÉS.
          if (!_requiereNuevaPropuesta && quiereCerrarTrato &&
              !_usuarioConfirmoCerrarTrato &&
              !_usuarioDecidioSeguirConversando &&
              !_chatBloqueado &&
              !quiereEncuentro) {
            _mostrarBotonesCerrarTrato = true;
            _mostrarBotonesConfirmar = false;
            print('>>> 🟩 MODAL CERRAR TRATO activado por IA');
          } else {
            // 🔥 Solo apagamos el modal si NO está forzado por el usuario.
            // Si el usuario lo abrió manualmente desde el escudo, lo respetamos.
            if (!quiereCerrarTrato && !_cerrarTratoForzado && !_quiereCerrarTrato) {
              _mostrarBotonesCerrarTrato = false;
            }
            print('>>> ⬜ IA no activó modal cerrar trato: quiereCerrarTrato=$quiereCerrarTrato, quiereEncuentro=$quiereEncuentro, forzado=$_cerrarTratoForzado');
          }
        });

        // 🔥 SI LA IA DETECTA QUE QUIEREN UN ENCUENTRO Y EL ESCUDO ESTÁ ACTIVO
        // (FUERA del setState, porque abre un modal)
        // 🔥 SOLO ABRIR SI:
        //   - El mensaje es NUEVO (no al abrir el chat)
        //   - No está abierto ya
        //   - No había ya una propuesta pendiente/aceptada
        //   - El valor de quiere_encuentro CAMBIÓ de false a true
        if (quiereEncuentro &&
            esMensajeNuevo &&
            _iaActiva &&
            _mensajes.isNotEmpty &&
            _mensajes.last['usuario_id'] == FirebaseAuth.instance.currentUser?.uid &&
            !_interfazEncuentroMostrada &&
            !(_mensajes.last['id'] ?? '').startsWith('tmp_') &&
            _mensajes.last['id'] != _ultimoMensajeEncuentroId) {
          _ultimoMensajeEncuentroId = _mensajes.last['id'];
          // 🔥 Marcar la bandera ANTES del await para bloquear dobles disparos
          // (Timer de 5s + WebSocket que llegan casi juntos).
          _interfazEncuentroMostrada = true;
          final yaHayPropuesta = await _hayPropuestaEncuentroPendienteOAceptada();
          if (!yaHayPropuesta && mounted) {
            _mostrarInterfazEncuentro();
          } else {
            // 🔥 Si no se abrió (ya hay propuesta o el widget se desmontó),
            // liberar la bandera para permitir futuros disparos.
            _interfazEncuentroMostrada = false;
          }
        }
        // 🔥 SOLO actualizar el último valor procesado si es un mensaje NUEVO.
        // 🔥 Si es la carga inicial del chat (esMensajeNuevo: false), NO actualizar,
        // 🔥 para que un análisis viejo con quiere_encuentro=true no bloquee
        // 🔥 el formulario cuando llegue un mensaje nuevo real.
        if (esMensajeNuevo) {
          _ultimoQuiereEncuentroProcesado = quiereEncuentro;
        }

        // 🔥 Si había que proponer encuentro Y ADEMÁS cerrar trato,
        // 🔥 activar el modal de cerrar trato AHORA (después del encuentro).
        if (!_requiereNuevaPropuesta && quiereCerrarTrato &&
            quiereEncuentro &&
            !_usuarioConfirmoCerrarTrato &&
            !_usuarioDecidioSeguirConversando &&
            !_chatBloqueado &&
            mounted) {
          setState(() {
            _mostrarBotonesCerrarTrato = true;
            _mostrarBotonesConfirmar = false; // 🔥 instantáneo: apagar botones verdes
          });
          print('>>> 🟩 MODAL CERRAR TRATO activado DESPUÉS de proponer encuentro');
        }
      }
    } catch (e) {
      print('Error al consultar análisis: $e');
    }
  }

  Widget _envolverEscudo(Widget escudo) {
    if (_productoEliminado) return const SizedBox.shrink();
    if (!_encuentroNoPresentado) return escudo;
    return Stack(
      children: [
        escudo,
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _avisoNoPresentado,
          ),
        ),
      ],
    );
  }

  void _avisoNoPresentado() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.chatMeetingNotHeld),
        backgroundColor: Colors.orange,
        duration: Duration(seconds: 4),
      ),
    );
  }

  void _mostrarOpcionesImagen() {
    // 🔥 SOLO EL VENDEDOR PUEDE COMPARTIR SU PORTAFOLIO
    final user = FirebaseAuth.instance.currentUser;
    final esVendedor = user != null && user.uid == _vendedorId;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library, color: Colors.blue),
              title: Text(AppLocalizations.of(context)!.chatGallery),
              onTap: () {
                Navigator.pop(context);
                _seleccionarImagen(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt, color: Colors.black),
              title: Text(AppLocalizations.of(context)!.chatCamera),
              onTap: () {
                Navigator.pop(context);
                _seleccionarImagen(ImageSource.camera);
              },
            ),
            // 🔥 COMPARTIR UBICACIÓN SOLO SI EL ESCUDO ESTÁ APAGADO
            if (!_iaActiva)
              ListTile(
                leading: const Icon(Icons.location_on, color: Colors.red),
                title: Text(AppLocalizations.of(context)!.chatShareLocation),
                onTap: () {
                  Navigator.pop(context);
                  _enviarUbicacion();
                },
              ),
            // 🔥 SOLO SI SOS EL VENDEDOR
            if (esVendedor)
              ListTile(
                leading: const Icon(Icons.storefront, color: Colors.amber),
                title: Text(AppLocalizations.of(context)!.chatSharePortfolio),
                onTap: () {
                  Navigator.pop(context);
                  _enviarPortafolio();
                },
              ),
          ],
        ),
      ),
    );
  }

  // 📍 ENVIAR UBICACIÓN ACTUAL AL CHAT
  Future<void> _enviarUbicacion() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _conversacionIdActual.isEmpty) return;

    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.chatEnableGps),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }

      var permiso = await Geolocator.checkPermission();
      if (permiso == LocationPermission.denied) {
        permiso = await Geolocator.requestPermission();
      }
      if (permiso == LocationPermission.denied ||
          permiso == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.chatLocationPermission),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatGettingLocation),
            duration: Duration(seconds: 2),
          ),
        );
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );

      // 🔥 5 decimales (~1 m). Así no se confunde con un número de teléfono.
      final lat = pos.latitude.toStringAsFixed(5);
      final lng = pos.longitude.toStringAsFixed(5);

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/mensajes'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'conversacion_id': int.parse(_conversacionIdActual),
          'usuario_id': user.uid,
          'texto': '||UBICACION||$lat,$lng',
        }),
      );

      if (response.statusCode == 201) {
        await _cargarMensajes(_conversacionIdActual);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatLocationSendError(response.statusCode.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatLocationGetError(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // 📍 ABRIR UNA URL EN LA APP EXTERNA
  Future<void> _abrirEnlaceExterno(String url) async {
    try {
      final ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatCannotOpenApp),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } catch (e) {
      debugPrint('Error al abrir enlace: $e');
    }
  }

  // 📍 MENÚ: ABRIR UBICACIÓN EN GOOGLE MAPS / WAZE / UBER
  void _mostrarOpcionesNavegacion(String lat, String lng) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              AppLocalizations.of(context)!.chatOpenLocationWith,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.map, color: Color(0xFF34A853), size: 28),
              title: const Text('Google Maps'),
              onTap: () {
                Navigator.pop(ctx);
                _abrirEnlaceExterno(
                    'https://www.google.com/maps/search/?api=1&query=$lat,$lng');
              },
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.navigation, color: Color(0xFF33CCFF), size: 28),
              title: const Text('Waze'),
              onTap: () {
                Navigator.pop(ctx);
                _abrirEnlaceExterno(
                    'https://waze.com/ul?ll=$lat,$lng&navigate=yes');
              },
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.local_taxi, color: Colors.black, size: 28),
              title: const Text('Uber'),
              onTap: () {
                Navigator.pop(ctx);
                _abrirEnlaceExterno(
                    'https://m.uber.com/ul/?action=setPref&dropoff[latitude]=$lat&dropoff[longitude]=$lng');
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  // 🔥 ENVIAR PORTAFOLIO AL CHAT
  Future<void> _enviarPortafolio() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _conversacionIdActual.isEmpty) return;

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.post(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/mensajes'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'conversacion_id': int.parse(_conversacionIdActual),
          'usuario_id': user.uid,
          'texto': '||PORTAFOLIO||${user.uid}',
        }),
      );

      if (response.statusCode == 201) {
        await _cargarMensajes(_conversacionIdActual);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.chatPortfolioShared),
              backgroundColor: Colors.green,
              duration: Duration(seconds: 1),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.chatMeetingCancelError(e.toString())), backgroundColor: Colors.red),
        );
      }
    }
  }

  // 🔥 DETECTAR PORTAFOLIO
  bool _esPortafolio(String texto) {
    return texto.startsWith('||PORTAFOLIO||');
  }

  // 🔥 EXTRAER EL UID DEL VENDEDOR
  String _extraerPortafolioUid(String texto) {
    return texto.replaceAll('||PORTAFOLIO||', '').trim();
  }

  // 🔥 TARJETA DE PORTAFOLIO
  Widget _buildTarjetaPortafolio(String vendedorId) {
    // 🔥 SI EL QUE COMPARTIÓ SOY YO, EL NOMBRE ES MI NOMBRE.
    // 🔥 SI ES EL OTRO, ES EL NOMBRE DEL OTRO.
    final user = FirebaseAuth.instance.currentUser;
    final esMio = vendedorId == user?.uid;
    final nombreMostrar = esMio
        ? AppLocalizations.of(context)!.chatYourPortfolio
        : widget.otroUsuario;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF087FE8), width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.2),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF087FE8).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.storefront,
              color: Color(0xFF087FE8),
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  esMio
                      ? AppLocalizations.of(context)!.chatPortfolioSharedByYou
                      : AppLocalizations.of(context)!.chatPortfolioOfUser(nombreMostrar),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF087FE8),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  AppLocalizations.of(context)!.chatTapToViewProducts,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: () {
              if (!mounted) return;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => PortafolioVendedorScreen(
                    vendedorId: vendedorId,
                    vendedorNombre: esMio
                        ? (user?.displayName ?? AppLocalizations.of(context)!.chatYou)
                        : widget.otroUsuario,
                    vendedorFoto: _fotoVendedorReal,
                  ),
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF087FE8),
              foregroundColor: Colors.white,
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            child: Text(
              AppLocalizations.of(context)!.chatView,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  // 🛡️ Devuelve null si el aviso está oculto, true si el usuario aceptó, false si canceló
  Future<bool?> _mostrarAvisoEscudo({required bool esAudio}) async {
    final prefs = await SharedPreferences.getInstance();
    final key = esAudio ? 'aviso_audio_escudo_oculto' : 'aviso_imagen_escudo_oculto';
    if (prefs.getBool(key) ?? false) return null;
    if (!mounted) return false;

    bool noMostrar = false;
    final r = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.shield, color: Colors.blue),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  esAudio
                      ? AppLocalizations.of(context)!.chatShieldAudioTitle
                      : AppLocalizations.of(context)!.chatShieldImageTitle,
                  style: const TextStyle(fontSize: 18),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                esAudio
                    ? AppLocalizations.of(context)!.chatShieldAudioInstructions(widget.nombreProducto)
                    : AppLocalizations.of(context)!.chatShieldImageInstructions(widget.nombreProducto),
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () => setD(() => noMostrar = !noMostrar),
                child: Row(
                  children: [
                    Checkbox(
                      value: noMostrar,
                      onChanged: (v) => setD(() => noMostrar = v ?? false),
                    ),
                    Expanded(child: Text(AppLocalizations.of(context)!.chatDontShowAgain)),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            if (!esAudio)
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(AppLocalizations.of(context)!.chatCancel),
              ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(esAudio ? AppLocalizations.of(context)!.chatUnderstood : AppLocalizations.of(context)!.chatContinue),
            ),
          ],
        ),
      ),
    );

    if (r == true && noMostrar) await prefs.setBool(key, true);
    return r ?? false;
  }

  // 🛡️ Ventana cuando la IA rechaza el audio o la imagen
  Future<void> _mostrarRechazoModeracion(String titulo, String motivo) async {
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.gpp_bad, color: Colors.red),
            const SizedBox(width: 8),
            Expanded(child: Text(titulo, style: const TextStyle(fontSize: 18))),
          ],
        ),
        content: Text(motivo),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(AppLocalizations.of(context)!.chatUnderstood),
          ),
        ],
      ),
    );
  }

  // 🛡️ ¿Ya envié una imagen en este chat? (el servidor también lo valida)
  bool _yaEnvieImagenEnChat() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return _mensajes.any((m) {
      final img = (m['imagen'] ?? '').toString();
      return m['usuario_id'] == uid && img.isNotEmpty && !img.endsWith('.m4a');
    });
  }

  Future<void> _seleccionarImagen(ImageSource source) async {
    // 🛡️ Escudo activo: máximo 1 imagen + aviso previo
    if (_iaActiva) {
      if (_yaEnvieImagenEnChat()) {
        await _mostrarRechazoModeracion(
          AppLocalizations.of(context)!.chatImageLimitTitle,
          AppLocalizations.of(context)!.chatImageLimitBody,
        );
        return;
      }
      final aviso = await _mostrarAvisoEscudo(esAudio: false);
      if (aviso == false) return;
    }
    final picker = ImagePicker();
    
    // 1️⃣ Elegir imagen
    final XFile? imagen = await picker.pickImage(source: source);
    if (imagen == null) return;

    // 2️⃣ Abrir pantalla de recorte
    final CroppedFile? imagenRecortada = await ImageCropper().cropImage(
      sourcePath: imagen.path,
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: 90,
      uiSettings: [
        // 🔥 Configuración Android
        AndroidUiSettings(
          toolbarTitle: AppLocalizations.of(context)!.chatCropImage,
          toolbarColor: Colors.blue.shade700,   // igual que tu AppBar
          toolbarWidgetColor: Colors.white,
          initAspectRatio: CropAspectRatioPreset.original,
          lockAspectRatio: false,               // permitir recorte libre
          hideBottomControls: false,            // mostrar rotar, proporciones, etc.
        ),
        // 🔥 Configuración iOS
        IOSUiSettings(
          title: AppLocalizations.of(context)!.chatCropImage,
          cancelButtonTitle: AppLocalizations.of(context)!.chatCancel,
          doneButtonTitle: AppLocalizations.of(context)!.chatDone,
          aspectRatioLockEnabled: false,
        ),
      ],
    );

    // Si el usuario cancela el recorte, no enviamos nada
    if (imagenRecortada == null) return;

    // 3️⃣ Enviar la imagen recortada
    setState(() => _enviandoImagen = true);
    try {
      var request = http.MultipartRequest(
        'POST',
        Uri.parse('https://mimarketplace-production.up.railway.app/api/mensajes'),
      );

      // 🔥 Mandar el token de Firebase para autenticar la subida
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken != null) {
        request.headers['Authorization'] = 'Bearer $idToken';
      }

      request.fields['conversacion_id'] = _conversacionIdActual;
      request.fields['usuario_id'] = FirebaseAuth.instance.currentUser?.uid ?? '';
      request.fields['texto'] = '📷 Imagen';
      request.files.add(
        await http.MultipartFile.fromPath('imagen', imagenRecortada.path),
      );
      final response = await request.send();
      if (response.statusCode == 201) {
        await _cargarMensajes(_conversacionIdActual);
      } else {
        final bodyErr = await response.stream.bytesToString();
        String? motivo;
        try {
          motivo = (jsonDecode(bodyErr) as Map)['motivo']?.toString();
        } catch (_) {}
        if ((response.statusCode == 403 || response.statusCode == 500) &&
            motivo != null &&
            motivo.isNotEmpty) {
          await _mostrarRechazoModeracion(
            AppLocalizations.of(context)!.chatImageRejected,
            motivo,
          );
          return;
        }
        throw Exception('Error al enviar (status ${response.statusCode})');
      }
    } catch (e) {
      print('Error al enviar imagen: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatImageSendError(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      setState(() => _enviandoImagen = false);
    }
  }
   Future<void> _toggleRecording() async {
  // Pedir permisos
  final status = await Permission.microphone.request();
  if (status != PermissionStatus.granted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.chatAudioPermissionRequired)),
    );
    return;
  }

  if (_isRecording) {
    // Detener grabación
    final path = await _audioRecorder?.stopRecorder();
    setState(() {
      _isRecording = false;
      _audioPath = path;
    });
    print('>>> Audio guardado en: $path');
    
    if (path != null && path.isNotEmpty) {
      // 🔥 ENVIAR AUDIO AL BACKEND
      await _enviarAudio(path);
    }
  } else {
    // Iniciar grabación
    try {
      await _audioRecorder?.startRecorder(
        toFile: 'audio_${DateTime.now().millisecondsSinceEpoch}.m4a',
        codec: Codec.aacMP4,
      );
      setState(() {
        _isRecording = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.chatRecordingTapToStop),
          backgroundColor: Colors.orange,
          duration: Duration(seconds: 1),
        ),
      );
    } catch (e) {
      print('Error al grabar: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.chatRecordingError(e.toString())), backgroundColor: Colors.red),
      );
    }
  }
}
Future<void> _enviarAudio(String audioPath) async {
  try {
    // Esperar la sincronización si todavía está en curso.
    if (!_estadoCargado) {
      await _cargaEnCurso;
    }

    if (!mounted) return;

    if (!_estadoCargado ||
        _chatBloqueado ||
        _propuestaEncuentroPendiente ||
        _consentimientoGrabacionPendiente ||
        _esperaCerrarTratoCache ||
        _esperandoConfirmacionCerrarTrato ||
        _esperandoRespuestaOtro ||
        _mostrarBotonesCerrarTrato) {
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    print('>>> Enviando audio: $audioPath');
    if (_iaActiva) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.chatVerifyingAudio),
          duration: Duration(seconds: 30),
        ),
      );
    }

    var request = http.MultipartRequest(
      'POST',
      Uri.parse('https://mimarketplace-production.up.railway.app/api/mensajes/audio'),
    );

    // 🔥 Mandar el token de Firebase para autenticar la subida
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (idToken != null) {
      request.headers['Authorization'] = 'Bearer $idToken';
    }

    request.fields['conversacion_id'] = _conversacionIdActual;
    request.fields['usuario_id'] = user.uid;
    request.fields['texto'] = '🎤 Mensaje de voz';

    request.files.add(
      await http.MultipartFile.fromPath('audio', audioPath),
    );

    final response = await request.send();

    if (response.statusCode == 201) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      print('>>> Audio enviado correctamente');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.chatAudioSent),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 1),
        ),
      );
      // Recargar mensajes para mostrar el audio
      await _cargarMensajes(_conversacionIdActual);
    } else {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      final bodyErr = await response.stream.bytesToString();
      String? motivo;
      try {
        motivo = (jsonDecode(bodyErr) as Map)['motivo']?.toString();
      } catch (_) {}
      if ((response.statusCode == 403 || response.statusCode == 500) &&
          motivo != null &&
          motivo.isNotEmpty) {
        await _mostrarRechazoModeracion(
          AppLocalizations.of(context)!.chatAudioRejected,
          motivo,
        );
        return;
      }
      throw Exception('Error al enviar audio');
    }
  } catch (e) {
    print('Error al enviar audio: $e');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.chatAudioSendError(e.toString())),
        backgroundColor: Colors.red,
      ),
    );
  }
}
// ============ 🔥 NUEVO: INICIAR GRABACIÓN CON PRESIÓN LARGA ============
Future<void> _startRecording() async {
  final relojAudio = Stopwatch()..start();

  print('>>> 🎙️ [RENDIMIENTO AUDIO] Botón presionado');

  // Pedir permisos
  final status = await Permission.microphone.request();

  print(
    '>>> 🎙️ [RENDIMIENTO AUDIO] Permisos: '
    '${relojAudio.elapsedMilliseconds}ms',
  );

  if (!mounted) return;
  if (status != PermissionStatus.granted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.chatAudioPermissionRequired)),
    );
    return;
  }

  // 🛡️ Escudo activo: aviso de 25 segundos + moderación. Si se muestra, NO se graba
  // (el usuario ya soltó el botón); tiene que volver a mantener presionado.
  if (_iaActiva) {
    final aviso = await _mostrarAvisoEscudo(esAudio: true);
    if (aviso != null) return;
  }

  // Verificar que no se esté grabando ya
  if (_isRecording) return;

  try {
    // Iniciar grabación
    await _audioRecorder?.startRecorder(
      toFile: 'audio_${DateTime.now().millisecondsSinceEpoch}.m4a',
      codec: Codec.aacMP4,
    );
    
    // 🔥 SONIDO AL PRESIONAR
    _reproducirSonidoUI('sounds/start_record.wav');
    
    setState(() {
      _isRecording = true;
      _isSwipedToCancel = false;
      _micScale = 1.3;  // Agrandar el botón
      _recordingTime = '00:00';
    });

    // 🔥 MOSTRAR CÍRCULO EN EL CENTRO DEL BOTÓN
    _mostrarCirculoGrabacion();
    _oscilacionController.repeat(reverse: true);

    print(
      '>>> 🎙️ [RENDIMIENTO AUDIO] Animación iniciada: '
      '${relojAudio.elapsedMilliseconds}ms',
    );

    // 🔥 Iniciar timer para mostrar el tiempo
    _recordingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final seconds = timer.tick;
      // 🛡️ Con escudo activo el audio dura máximo 25 segundos
      if (_iaActiva && seconds >= 25) {
        timer.cancel();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatRecordingLimitReached),
            duration: Duration(seconds: 2),
          ),
        );
        _stopRecordingAndSend();
        return;
      }
      final minutes = (seconds / 60).floor();
      final remainingSeconds = seconds % 60;
      setState(() {
        _recordingTime = '${minutes.toString().padLeft(2, '0')}:${remainingSeconds.toString().padLeft(2, '0')}';
      });
    });


  } catch (e) {
    print('Error al iniciar grabación: $e');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.chatRecordingError(e.toString())),
        backgroundColor: Colors.red,
      ),
    );
  }
}
// ============ 🔥 NUEVO: DETENER GRABACIÓN Y ENVIAR ============
Future<void> _stopRecordingAndSend() async {
  if (!_isRecording) return;
  
  // 🔥 ELIMINAR CÍRCULO
  _ocultarCirculoGrabacion();
  
  // 🔥 RESETEAR MENSAJE DE CANCELAR
  _mostrarMensajeCancelar = false;
  
  // 🔥 SONIDO AL SOLTAR
  _reproducirSonidoUI('sounds/stop_record.wav');
  
// 🔥 Cerrar cualquier SnackBar pendiente
  ScaffoldMessenger.of(context).hideCurrentSnackBar();

  try {
    // Cerrar el SnackBar de grabación
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    
    // Detener el timer
    _recordingTimer?.cancel();
    
    // Detener grabación
    final path = await _audioRecorder?.stopRecorder();
    
    setState(() {
      _isRecording = false;
      _micScale = 1.0;
      _recordingTime = '00:00';
    });
    
    print('>>> Audio guardado en: $path');
    
    // 🔥 Si se deslizó para cancelar, NO enviar
    if (_isSwipedToCancel) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.chatRecordingCancelled),
          backgroundColor: Colors.grey,
          duration: Duration(seconds: 1),
        ),
      );
      setState(() {
        _isSwipedToCancel = false;
      });
      return;
    }
    
    // Si hay audio, enviarlo
    if (path != null && path.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.chatSendingAudio),
          backgroundColor: Colors.blue,
          duration: Duration(seconds: 1),
        ),
      );
      
      await _enviarAudio(path);
    }
  } catch (e) {
    print('Error al detener grabación: $e');
    setState(() {
      _isRecording = false;
      _micScale = 1.0;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.chatStopRecordingError(e.toString())),
        backgroundColor: Colors.red,
      ),
    );
  }
}

// ============ 🔥 NUEVO: CANCELAR GRABACIÓN ============
void _cancelRecording() {
  if (!_isRecording) return;
  
  // 🔥 ELIMINAR CÍRCULO
  _ocultarCirculoGrabacion();
  
  // 🔥 RESETEAR MENSAJE DE CANCELAR
  _mostrarMensajeCancelar = false;
  
  // 🔥 SONIDO AL CANCELAR
  _reproducirSonidoUI('sounds/stop_record.wav');
  
  _recordingTimer?.cancel();
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  
  setState(() {
    _isRecording = false;
    _isSwipedToCancel = false;
    _micScale = 1.0;
    _recordingTime = '00:00';
    _isDraggingOut = false;
  });
}
// ============ 🔥 NUEVO: REPRODUCIR SONIDO DE UI ============
Future<void> _reproducirSonidoUI(String assetPath) async {
  await ChatResourcesService.instance.reproducirSonido(
    assetPath,
  );
}

// 🚨 REPRODUCIR SONIDO DE EMERGENCIA
Future<void> _reproducirSonidoEmergencia() async {
  try {
    await _emergencySoundPlayer.stop();
    await _emergencySoundPlayer.play(AssetSource('sounds/click.wav'));
  } catch (e) {
    debugPrint('Error al reproducir sonido de emergencia: $e');
  }
}

// ============ 🔥 NUEVO: MOSTRAR CÍRCULO EN EL BOTÓN (CON ANIMACIÓN) ============
void _mostrarCirculoGrabacion() {
  final RenderBox? buttonBox =
      _audioButtonKey.currentContext?.findRenderObject() as RenderBox?;
  if (buttonBox == null) return;

  // 🔥 Centro del botón en coordenadas globales
  final Offset buttonCenter = buttonBox.localToGlobal(
    Offset(buttonBox.size.width / 2, buttonBox.size.height / 2),
  );

  _overlayEntry = OverlayEntry(
    builder: (context) => Positioned(
      left: buttonCenter.dx - 80,
      top: buttonCenter.dy - 80,
      child: IgnorePointer(
        child: Material(
          color: Colors.transparent,
          // 🔥 ANIMACIÓN DE ENTRADA
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.0, end: 1.0),
            duration: const Duration(milliseconds: 600),
            // 🔥 Curva personalizada: primer 20% rápido, resto suave
            curve: const Cubic(0.05, 0.9, 0.1, 1.0),
            builder: (context, value, child) {
              return Transform.scale(
                scale: value,
                child: Opacity(
                  opacity: value.clamp(0.0, 1.0),
                  child: child,
                ),
              );
            },
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.red.withValues(alpha: 0.4),
                    blurRadius: 30,
                    spreadRadius: 10,
                  ),
                ],
              ),
              child: const Center(
                child: Icon(Icons.mic, color: Colors.red, size: 40),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Overlay.of(context).insert(_overlayEntry!);
}

// ============ 🔥 NUEVO: OCULTAR CÍRCULO ============
void _ocultarCirculoGrabacion() {
  _overlayEntry?.remove();
  _overlayEntry = null;
  _oscilacionController.stop();
}



 // ============ 🔥 REPRODUCIR AUDIO PRIVADO CON FIREBASE ============
Future<void> _reproducirAudio(String audioUrl, String mensajeId) async {
  try {
    // Si el audio está reproduciéndose, pausarlo.
    if (_audioPlayingId == mensajeId && _isAudioPlaying) {
      await _audioPlayer.pause();

      if (mounted) {
        setState(() => _isAudioPlaying = false);
      }
      return;
    }

    // Si el mismo audio estaba pausado, reanudarlo.
    if (_audioPlayingId == mensajeId &&
        !_isAudioPlaying &&
        _audioPlayer.state == PlayerState.paused) {
      await _audioPlayer.resume();

      if (mounted) {
        setState(() => _isAudioPlaying = true);
      }
      return;
    }

    // Detener cualquier reproducción anterior.
    await _audioPlayer.stop();

    if (!mounted) return;

    setState(() {
      _audioPlayingId = mensajeId;
      _isAudioPlaying = false;
    });

    // 🛡️ Obtener token de Firebase.
    final token =
        await FirebaseAuth.instance.currentUser?.getIdToken();

    if (token == null || token.isEmpty) {
      throw Exception('No se pudo obtener el token de Firebase');
    }

    // 🛡️ Extraer solamente el nombre del archivo.
    final nombreArchivo = Uri.parse(audioUrl).pathSegments.last;

    if (!RegExp(r'^[a-zA-Z0-9._-]+\.m4a$')
        .hasMatch(nombreArchivo)) {
      throw Exception('Nombre de audio inválido');
    }

    // 🛡️ Ruta privada del backend.
    final urlPrivada = Uri.parse(
      'https://mimarketplace-production.up.railway.app'
      '/api/chat/audio/${Uri.encodeComponent(nombreArchivo)}',
    );

    print('>>> 🛡️ [AUDIO] Descargando audio autenticado');

    // 🛡️ Descargar enviando el token Firebase.
    final client = http.Client();
    late final http.Response response;

    try {
      final request = http.Request('GET', urlPrivada);
      request.headers['Authorization'] = 'Bearer $token';

      final streamed = await client.send(request);

      print(
        '>>> 🛡️ [AUDIO] Respuesta del servidor: '
        '${streamed.statusCode}',
      );

      if (streamed.statusCode != 200) {
        throw Exception(
          'Servidor rechazó el audio '
          '(HTTP ${streamed.statusCode})',
        );
      }

      // Limitar la descarga a 20 MB.
      const maxBytes = 20 * 1024 * 1024;
      final bytes = <int>[];

      await for (final chunk in streamed.stream) {
        if (bytes.length + chunk.length > maxBytes) {
          throw Exception('El audio supera los 20 MB');
        }
        bytes.addAll(chunk);
      }

      if (bytes.isEmpty) {
        throw Exception('El servidor devolvió un audio vacío');
      }

      response = http.Response.bytes(bytes, 200);
    } finally {
      client.close();
    }

    // Guardar en carpeta temporal privada de la aplicación.
    final directorio = await getTemporaryDirectory();

    final archivo = File(
      '${directorio.path}/chat_audio_$nombreArchivo',
    );

    await archivo.writeAsBytes(
      response.bodyBytes,
      flush: true,
    );

    if (!mounted) return;

    print('>>> ✅ [AUDIO] Descargado correctamente');

    // Reproducir desde el archivo local.
    await _audioPlayer.play(
      DeviceFileSource(archivo.path),
    );

    if (!mounted) return;

    setState(() {
      _audioPlayingId = mensajeId;
      _isAudioPlaying = true;
    });

    print('>>> ▶️ [AUDIO] Reproducción iniciada');
  } catch (e) {
    print('>>> ❌ [AUDIO] Error: $e');

    if (!mounted) return;

    setState(() {
      _isAudioPlaying = false;
      _audioPlayingId = null;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.chatAudioPlaybackError(e.toString())),
        backgroundColor: Colors.red,
      ),
    );
  }
}


// ============ 🔥 NUEVO: WIDGET DE AUDIO (CORREGIDO) ============
Widget _buildAudioMessage({
  required String mensajeId,
  required String audioUrl,
  required bool esMio,
}) {
  final isThisAudioPlaying = _audioPlayingId == mensajeId && _isAudioPlaying;
  
  return GestureDetector(
    onTap: () => _reproducirAudio(audioUrl, mensajeId),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: esMio ? Colors.blue.shade700 : Colors.grey.shade400,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isThisAudioPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled,
            color: esMio ? Colors.white : Colors.black,
            size: 28,
          ),
          const SizedBox(width: 8),
          
          // 🔥 Barra de progreso animada (CORREGIDA)
          Container(
            width: 80,
            height: 4,
            decoration: BoxDecoration(
              color: (esMio ? Colors.white : Colors.black).withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(2),
            ),
            child: isThisAudioPlaying
                ? StreamBuilder<Duration>(
                    stream: _audioPlayer.onPositionChanged,
                    builder: (context, positionSnapshot) {
                      final position = positionSnapshot.data ?? Duration.zero;
                      return StreamBuilder<Duration>(
                        stream: _audioPlayer.onDurationChanged,
                        builder: (context, durationSnapshot) {
                          final duration = durationSnapshot.data ?? Duration.zero;
                          final progress = duration.inMilliseconds > 0
                              ? position.inMilliseconds / duration.inMilliseconds
                              : 0.0;
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              width: 80 * progress.clamp(0.0, 1.0),
                              height: 4,
                              decoration: BoxDecoration(
                                color: esMio ? Colors.white : Colors.black,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  )
                : Container(
                    width: 80,
                    height: 4,
                    decoration: BoxDecoration(
                      color: (esMio ? Colors.white : Colors.black).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          
          Text(
            isThisAudioPlaying ? '▶️ Reproduciendo...' : '🎤 Mensaje de voz',
            style: TextStyle(
              color: esMio ? Colors.white : Colors.black,
              fontSize: 12,
              fontWeight: isThisAudioPlaying ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    ),
  );
}
  // 🔥 BOTÓN PARA EXPANDIR/COLAPSAR EL HEADER DE PRODUCTOS
  Widget _buildBotonExpandirHeader() {
    return GestureDetector(
      onTap: () {
        setState(() {
          _headerExpandido = !_headerExpandido;
        });
      },
      child: Container(
        margin: const EdgeInsets.only(top: 8, left: 12, right: 12, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE3EEFF)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _headerExpandido
                  ? Icons.keyboard_arrow_up
                  : Icons.keyboard_arrow_down,
              color: const Color(0xFF0A5BE0),
              size: 20,
            ),
            const SizedBox(width: 6),
            Text(
              _headerExpandido
    ? AppLocalizations.of(context)!.chatHideProducts
    : AppLocalizations.of(context)!.chatViewProducts,
              style: const TextStyle(
                color: Color(0xFF0A5BE0),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
  // ============ 🔥 HEADER CON CARRUSEL DE PRODUCTOS ============
  Widget _buildProductoHeader({Key? key}) {
    // 🔥 Si hay varios productos, mostrar carrusel. Si no, el header clásico.
    final mostrarCarrusel = _productosDelVendedor.length > 1;

    return Container(
      key: key,
      margin: const EdgeInsets.only(top: 0, left: 12, right: 12, bottom: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade100),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 🔥 TÍTULO SI HAY VARIOS PRODUCTOS
          if (mostrarCarrusel) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 2), // 👈 era 8
              child: Row(
                children: [
                  const Icon(Icons.shopping_bag, size: 14, color: Colors.blue), // 👈 era 16
                  const SizedBox(width: 4),
                  Text(
                    '${_productosDelVendedor.length} productos consultados',
                    style: TextStyle(
                      fontSize: 11, // 👈 era 12
                      fontWeight: FontWeight.bold,
                      color: Colors.blue.shade700,
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 🔥 CARRUSEL HORIZONTAL O HEADER CLÁSICO
          if (mostrarCarrusel)
            SizedBox(
              height: 82, // 👈 era 90
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _productosDelVendedor.length,
                itemBuilder: (context, i) {
                  final p = _productosDelVendedor[i];
                  final productoId = p['productoId']?.toString() ?? '';
                  final esSeleccionado = productoId == widget.productoId;

                  return GestureDetector(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => DetalleProductoScreen(
                            producto: Producto(
                              id: int.tryParse(productoId) ?? 0,
                              nombre: p['productoNombre'] ?? 'Producto',
                              categoria: p['productoCategoria'] ?? '',
                              precio: double.tryParse(
                                      p['productoPrecio']?.toString() ?? '0') ??
                                  0,
                              imagenUrl: p['productoImagen'] ?? '',
                              descripcion: p['productoDescripcion'] ?? '',
                              direccion: p['productoDireccion'] ?? '',
                              // 🔥 SI YO SOY EL VENDEDOR, el vendedor SOY YO
                              vendedorNombre: _esMiPropioProducto
                                  ? (FirebaseAuth.instance.currentUser?.displayName ?? widget.otroUsuario)
                                  : widget.otroUsuario,
                              vendedorId: _esMiPropioProducto
                                  ? (FirebaseAuth.instance.currentUser?.uid ?? widget.otroUsuarioId)
                                  : widget.otroUsuarioId,
                              vendedorFoto: _esMiPropioProducto
                                  ? _fotoVendedorReal
                                  : widget.fotoPerfil,
                              provincia: '',
                              imagenDestacada: '',
                              imagenesReales: p['productoImagenesReales'] ?? '',
                            ),
                          ),
                        ),
                      );
                    },
                    child: Container(
                      width: 80,
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: esSeleccionado
                            ? Colors.blue.shade50
                            : Colors.grey.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: esSeleccionado
                              ? Colors.blue.shade400
                              : Colors.grey.shade300,
                          width: esSeleccionado ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: (p['productoImagenMiniatura'] ?? '')
                                    .toString()
                                    .isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl:
                                        'https://mimarketplace-production.up.railway.app${p['productoImagenMiniatura']}',
                                    width: 50,
                                    height: 50,
                                    fit: BoxFit.cover,
                                    placeholder: (_, _) => Container(
                                      width: 50,
                                      height: 50,
                                      color: Colors.grey.shade200,
                                      child: const Icon(Icons.image,
                                          size: 20, color: Colors.grey),
                                    ),
                                    errorWidget: (_, _, _) => Container(
                                      width: 50,
                                      height: 50,
                                      color: Colors.grey.shade200,
                                      child: const Icon(Icons.broken_image,
                                          size: 20, color: Colors.grey),
                                    ),
                                  )
                                : (p['productoImagen'] ?? '')
                                        .toString()
                                        .isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl:
                                            'https://mimarketplace-production.up.railway.app${p['productoImagen']}',
                                        width: 50,
                                        height: 50,
                                        fit: BoxFit.cover,
                                        placeholder: (_, _) => Container(
                                          width: 50,
                                          height: 50,
                                          color: Colors.grey.shade200,
                                          child: const Icon(Icons.image,
                                              size: 20, color: Colors.grey),
                                        ),
                                        errorWidget: (_, _, _) => Container(
                                          width: 50,
                                          height: 50,
                                          color: Colors.grey.shade200,
                                          child: const Icon(Icons.broken_image,
                                              size: 20, color: Colors.grey),
                                        ),
                                      )
                                    : Container(
                                        width: 50,
                                        height: 50,
                                        color: Colors.grey.shade200,
                                        child: const Icon(Icons.image,
                                            size: 20, color: Colors.grey),
                                      ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            p['productoNombre'] ?? 'Producto',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: esSeleccionado
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: esSeleccionado
                                  ? Colors.blue.shade700
                                  : Colors.black87,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            )
          else
            // 🔥 HEADER CLÁSICO (cuando solo hay 1 producto)
            Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(8),
                    image: widget.productoImagen.isNotEmpty
                        ? DecorationImage(
                            image: NetworkImage(
                                'https://mimarketplace-production.up.railway.app${widget.productoImagen}'),
                            fit: BoxFit.cover,
                          )
                        : null,
                  ),
                  child: widget.productoImagen.isEmpty
                      ? const Icon(Icons.image, color: Colors.grey, size: 24)
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.nombreProducto,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '₡${widget.productoPrecio}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.blue.shade700,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => DetalleProductoScreen(
                          producto: Producto(
                            id: int.tryParse(widget.productoId) ?? 0,
                            nombre: widget.nombreProducto,
                            categoria: widget.productoCategoria,
                            precio: double.tryParse(widget.productoPrecio) ?? 0,
                            imagenUrl: widget.productoImagen,
                            descripcion: widget.productoDescripcion,
                            direccion: widget.productoDireccion,
                            // 🔥 SI YO SOY EL VENDEDOR, el vendedor SOY YO
                            vendedorNombre: _esMiPropioProducto
                                ? (FirebaseAuth.instance.currentUser?.displayName ?? widget.otroUsuario)
                                : widget.otroUsuario,
                            vendedorId: _esMiPropioProducto
                                ? (FirebaseAuth.instance.currentUser?.uid ?? widget.otroUsuarioId)
                                : widget.otroUsuarioId,
                            vendedorFoto: _esMiPropioProducto
                                ? _fotoVendedorReal
                                : widget.fotoPerfil,
                            provincia: '',
                            imagenDestacada: widget.productoImagenDestacada,
                            imagenesReales: widget.productoImagenesReales,
                          ),
                        ),
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
  AppLocalizations.of(context)!.chatViewProduct,
                      style: TextStyle(
                        color: Color(0xFF3B82F6),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

    // ============ 🔥 FUNCIONES PARA OPCIONES DEL VENDEDOR ============

  Future<bool> _verificarBloqueo(String vendedorId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/bloquear/verificar/${user.uid}/$vendedorId'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['bloqueado'] ?? false;
      }
      return false;
    } catch (e) {
      print('Error al verificar bloqueo: $e');
      return false;
    }
  }

  Future<void> _bloquearVendedor(String vendedorId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final response = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/bloquear'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'usuario_bloquea': user.uid,
          'usuario_bloqueado': vendedorId,
        }),
      );

      if (response.statusCode == 201) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatSellerBlocked),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context);
      } else {
        final error = jsonDecode(response.body);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error['error'] ?? AppLocalizations.of(context)!.chatSellerBlockError),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.chatSellerBlockException(e.toString())),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _desbloquearVendedor(String vendedorId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final response = await http.delete(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/bloquear'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'usuario_bloquea': user.uid,
          'usuario_bloqueado': vendedorId,
        }),
      );

      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatSellerUnblocked),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context);
      } else {
        final error = jsonDecode(response.body);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error['error'] ?? AppLocalizations.of(context)!.chatSellerUnblockError),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.chatSellerUnblockException(e.toString())),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _mostrarDialogoDenuncia() {
    String motivoSeleccionado = 'Producto sospechoso';
    final List<String> motivos = [
      'Producto sospechoso',
      'Publicación de productos prohibidos',
      'Estafa o fraude',
      'Acoso o maltrato',
      'Información falsa o engañosa',
      'Otro motivo',
    ];

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Text('⚠️ ${AppLocalizations.of(context)!.chatReportSeller}'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppLocalizations.of(context)!.chatSelectReportReason,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  ...motivos.map((motivo) => RadioListTile<String>(
                    title: Text(
                      switch (motivo) {
                        'Producto sospechoso' => AppLocalizations.of(context)!.chatReportSuspiciousProduct,
                        'Publicación de productos prohibidos' => AppLocalizations.of(context)!.chatReportProhibitedProducts,
                        'Estafa o fraude' => AppLocalizations.of(context)!.chatReportFraud,
                        'Acoso o maltrato' => AppLocalizations.of(context)!.chatReportHarassment,
                        'Información falsa o engañosa' => AppLocalizations.of(context)!.chatReportMisleadingInfo,
                        'Otro motivo' => AppLocalizations.of(context)!.chatReportOtherReason,
                        _ => motivo,
                      },
                    ),
                    value: motivo,
                    groupValue: motivoSeleccionado,
                    onChanged: (value) {
                      setState(() {
                        motivoSeleccionado = value!;
                      });
                    },
                    activeColor: Colors.red,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  )),
                  const SizedBox(height: 8),
                  Text(
                    AppLocalizations.of(context)!.chatReportModerationNotice,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(AppLocalizations.of(context)!.chatCancel),
                ),
                ElevatedButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    await _enviarDenuncia(motivoSeleccionado);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                  child: Text(AppLocalizations.of(context)!.chatReport),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _enviarDenuncia(String motivo) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatReportLoginRequired),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/denuncias'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'denunciante_id': user.uid,
          'denunciado_id': widget.otroUsuarioId,
          'producto_id': widget.productoId,
          'motivo': motivo,
        }),
      );

      if (response.statusCode == 201) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ ${AppLocalizations.of(context)!.chatReportSent}'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        throw Exception('Error al enviar denuncia');
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.chatReportSendError(e.toString())),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _mostrarOpcionesVendedor(BuildContext context) {
    final vendedorId = widget.otroUsuarioId;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext context) {
        return SafeArea(
          child: FutureBuilder<bool>(
            future: _verificarBloqueo(vendedorId),
            builder: (context, snapshot) {
              final bool estaBloqueado = snapshot.data ?? false;

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 12),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      AppLocalizations.of(context)!.chatSellerOptions,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    leading: Icon(
                      estaBloqueado ? Icons.check_circle : Icons.block,
                      color: estaBloqueado ? Colors.green : Colors.red,
                      size: 28,
                    ),
                    title: Text(
                      estaBloqueado
                          ? AppLocalizations.of(context)!.chatUnblock
                          : AppLocalizations.of(context)!.chatBlock,
                      style: const TextStyle(fontSize: 16),
                    ),
                    subtitle: Text(
                      estaBloqueado
                          ? AppLocalizations.of(context)!.chatUnblockUser(widget.otroUsuario)
                          : AppLocalizations.of(context)!.chatBlockUser(widget.otroUsuario),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    onTap: () async {
                      Navigator.pop(context);
                      if (estaBloqueado) {
                        await _desbloquearVendedor(vendedorId);
                      } else {
                        await _bloquearVendedor(vendedorId);
                      }
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.person_outline,
                      color: Colors.green,
                      size: 28,
                    ),
                    title: Text(
                      AppLocalizations.of(context)!.chatViewProfileInfo,
                      style: const TextStyle(fontSize: 16),
                    ),
                    subtitle: Text(
                      AppLocalizations.of(context)!.chatViewUserDetails(widget.otroUsuario),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => PerfilVendedorScreen(
                            vendedorId: widget.otroUsuarioId,
                            vendedorNombre: widget.otroUsuario,
                            vendedorFoto: widget.fotoPerfil,
                          ),
                        ),
                      );
                    },
                  ),
                 const Divider(height: 1),
ListTile(
  leading: const Icon(
    Icons.storefront,
    color: Colors.blue,
    size: 28,
  ),
  title: Text(
    AppLocalizations.of(context)!.chatViewPortfolio,
    style: const TextStyle(fontSize: 16),
  ),
  subtitle: Text(
    AppLocalizations.of(context)!.chatViewUserProducts(widget.otroUsuario),
    style: const TextStyle(fontSize: 12, color: Colors.grey),
  ),
  onTap: () {
    Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PortafolioVendedorScreen(
          vendedorId: widget.otroUsuarioId,
          vendedorNombre: widget.otroUsuario,
          vendedorFoto: _fotoVendedorReal,
        ),
      ),
    );
  },
),
const Divider(height: 1),
ListTile(
  leading: const Icon(
    Icons.flag,
    color: Colors.red,
    size: 28,
  ),
  title: Text(
    AppLocalizations.of(context)!.chatReportSeller,
    style: const TextStyle(fontSize: 16),
  ),
  subtitle: Text(
    AppLocalizations.of(context)!.chatReportUserRules(widget.otroUsuario),
    style: const TextStyle(fontSize: 12, color: Colors.grey),
  ),
  onTap: () {
    Navigator.pop(context);
    _mostrarDialogoDenuncia();
  },
),
                  const SizedBox(height: 20),
                ],
              );
            },
          ),
        );
      },
    );
  }
    void _mostrarMenuMensaje(BuildContext context, String mensajeId, String mensajeTexto) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              // 🔥 OPCIÓN 1: TACHAR MENSAJE
              ListTile(
                leading: const Icon(
                  Icons.format_strikethrough,
                  color: Colors.orange,
                ),
                title: Text(
                  AppLocalizations.of(context)!.chatStrikeMessage,
                  style: const TextStyle(fontSize: 16),
                ),
                subtitle: Text(
                  AppLocalizations.of(context)!.chatStrikeMessageDescription,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                onTap: () {
                  Navigator.pop(context);
                  setState(() {
                    final id = int.tryParse(mensajeId);
                    if (id != null) {
                      if (_mensajesTachados.contains(id)) {
                        _mensajesTachados.remove(id);
                      } else {
                        _mensajesTachados.add(id);
                      }
                    }
                    _mensajeSeleccionadoId = null; // 🔥 Limpiar borde
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        _mensajesTachados.contains(int.tryParse(mensajeId))
                            ? '✅ ${AppLocalizations.of(context)!.chatMessageStruck}'
                            : '❌ ${AppLocalizations.of(context)!.chatStrikeRemoved}',
                      ),
                      backgroundColor: Colors.green,
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
              ),
              const Divider(height: 1),
              // 🔥 OPCIÓN 2: BUSCAR EN INTERNET
              ListTile(
                leading: const Icon(
                  Icons.search,
                  color: Colors.blue,
                ),
                title: Text(
                  AppLocalizations.of(context)!.chatSearchInternet,
                  style: const TextStyle(fontSize: 16),
                ),
                subtitle: Text(
                  AppLocalizations.of(context)!.chatSearchMessageGoogle,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                onTap: () {
                  Navigator.pop(context);
                  setState(() {
                    _mensajeSeleccionadoId = null; // 🔥 Limpiar borde
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('🔍 ${AppLocalizations.of(context)!.chatInternetSearchComingSoon}'),
                      backgroundColor: Colors.blue,
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
              ),
              const Divider(height: 1),
              // 🔥 OPCIÓN 3: SELECCIONAR TEXTO
              ListTile(
                leading: const Icon(
                  Icons.select_all,
                  color: Colors.purple,
                ),
              title: Text(
  AppLocalizations.of(context)!.chatSelectText,
                  style: TextStyle(fontSize: 16),
                ),
                subtitle: Text(
  AppLocalizations.of(context)!.chatSelectMessagePart,
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                onTap: () {
                  Navigator.pop(context);
                  setState(() {
                    _mensajeSeleccionadoId = null; // 🔥 Limpiar borde
                  });
                  _seleccionarTextoMensaje(mensajeTexto);
                },
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  void _seleccionarTextoMensaje(String texto) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text('📝 ${AppLocalizations.of(context)!.chatSelectText}'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.of(context)!.chatSelectTextToCopy,
                  style: TextStyle(fontSize: 14),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: SelectableText(
                    texto,
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(AppLocalizations.of(context)!.chatClose),
            ),
          ],
        );
      },
    );
  }

  // 🔥 PANEL DE ANÁLISIS DEL CHAT (reemplaza al modal)
  Widget _buildPanelAnalisis({Key? key}) {
    String analisisTexto = _analisisIA ?? AppLocalizations.of(context)!.chatAnalysisNotAvailable;

    final l10n = AppLocalizations.of(context)!;

    final Map<ConversationStatus, Map<String, String>> infoEstados = {
      ConversationStatus.neutral: {
        'titulo': '⚪ ${l10n.chatStatusNeutral}',
        'color': '#9E9E9E',
        'descripcion': l10n.chatNeutralDescription,
        'recomendacion': l10n.chatNeutralRecommendation,
        'icono': 'info',
      },
      ConversationStatus.good: {
        'titulo': '✅ ${l10n.chatStatusHealthy}',
        'color': '#4CAF50',
        'descripcion': l10n.chatHealthyDescription,
        'recomendacion': l10n.chatHealthyRecommendation,
        'icono': 'check',
      },
      ConversationStatus.warning: {
        'titulo': '⚠️ ${l10n.chatStatusWarning}',
        'color': '#FF9800',
        'descripcion': l10n.chatWarningDescription,
        'recomendacion': l10n.chatWarningRecommendation,
        'icono': 'warning',
      },
      ConversationStatus.danger: {
        'titulo': '🚨 ${l10n.chatStatusDanger}',
        'color': '#F44336',
        'descripcion': l10n.chatDangerDescription,
        'recomendacion': l10n.chatDangerRecommendation,
        'icono': 'danger',
      },
    };

    final info = infoEstados[_conversationStatus]!;
    final colorEstado = Color(
      int.parse(info['color']!.replaceFirst('#', '0xFF')),
    );

    IconData iconoEstado;
    switch (info['icono']) {
      case 'check':
        iconoEstado = Icons.check_circle;
        break;
      case 'warning':
        iconoEstado = Icons.warning_amber_rounded;
        break;
      case 'danger':
        iconoEstado = Icons.gpp_bad;
        break;
      default:
        iconoEstado = Icons.info;
    }

    return Container(
      key: key,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colorEstado.withValues(alpha: 0.4),
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: colorEstado.withValues(alpha: 0.2),
            blurRadius: 12,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorEstado.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(iconoEstado, color: colorEstado, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  info['titulo']!,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: colorEstado,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.grey),
                onPressed: () {
                  setState(() {
                    _panelAnalisisAbierto = false;
                  });
                },
                tooltip: AppLocalizations.of(context)!.chatClose,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.blue.shade200),
            ),
            child: Row(
              children: [
                const Icon(Icons.auto_awesome, color: Colors.blue, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '🔍 $analisisTexto',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            info['descripcion']!,
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colorEstado.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(Icons.lightbulb, color: colorEstado, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '💡 ${info['recomendacion']!}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 🔥 NUEVO MÉTODO PARA ENVIAR CALIFICACIÓN CON COMENTARIO
  Future<void> _enviarCalificacionConComentario(int puntuacion, String comentario) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      print('❌ No hay usuario autenticado');
      return;
    }

    print('>>> 1. Enviando calificación:');
    print('>>> calificado_id: ${widget.otroUsuarioId}');
    print('>>> calificador_id: ${user.uid}');
    print('>>> producto_id: ${widget.productoId}');
    print('>>> puntuacion: $puntuacion');
    print('>>> comentario: $comentario');

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/calificaciones'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'calificado_id': widget.otroUsuarioId,
          'calificador_id': user.uid,
          'producto_id': widget.productoId,
          'puntuacion': puntuacion,
          'comentario': comentario.isEmpty ? 'Calificación desde el chat' : comentario,
        }),
      );

      print('>>> 2. STATUS CODE: ${response.statusCode}');
      print('>>> 3. RESPONSE BODY: ${response.body}');

      if (response.statusCode == 201) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatRatingSent),
            backgroundColor: Colors.green,
          ),
        );
        setState(() {
          _calificacionSeleccionada = 0;
          _calificacionRealizada = true;
          _calificacionPendiente = false;
        });
        // 🔥 NO recargar mensajes al calificar para evitar disparar análisis
        // _cargarMensajes(_conversacionIdActual);
      } else {
        throw Exception('Error al calificar: ${response.body}');
      }
    } catch (e) {
      print('>>> 4. EXCEPCIÓN: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.chatGenericError(e.toString())),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // 🔥 INTERFAZ DE AGENDAMIENTO DE ENCUENTRO (CON MÚLTIPLES PROPUESTAS)
  void _activarRenovacionLocal() {
    _requiereNuevaPropuesta = true;
    _mostrarAvisoNuevaPropuesta = false;
    _usuarioConfirmoCerrarTrato = false;
    _otroUsuarioConfirmoCerrarTrato = false;
    _mostrarBotonesCerrarTrato = false;
    _mostrarBotonesConfirmar = false;
    _esperaCerrarTratoCache = false;
    _esperandoConfirmacionCerrarTrato = false;
    _esperandoRespuestaOtro = false;
    _cerrarTratoForzado = false;
    _yoAbriCerrarTrato = false;
    _quiereCerrarTrato = false;
    _usuarioDecidioSeguirConversando = false;
  }

  Future<void> _mostrarAvisoRenovacion(
    Map<String, dynamic> renovacion, {
    bool desdeCerrarTrato = false,
  }) async {
    final id = renovacion['id'].toString();
    final avisoYaVisto = renovacion['aviso_pendiente'] != true ||
        _avisosRenovacionMostrados.contains(id);

    if (!mounted ||
        _chatBloqueado ||
        _encuentroNoPresentado ||
        _escudoOtroRechazo ||
        _avisoRenovacionEnCurso ||
        (avisoYaVisto && !desdeCerrarTrato)) {
      return;
    }

    if (ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    final finAviso = Completer<void>();
    _finAvisoRenovacion = finAviso;
    _avisoRenovacionEnCurso = true;
    _avisosRenovacionMostrados.add(id);

    try {
      final continuar = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          icon: const Icon(
            Icons.event_busy,
            color: Color(0xFF0A5BE0),
            size: 48,
          ),
          title: Text(
            AppLocalizations.of(ctx)!.chatNewMeetingRequiredTitle,
            textAlign: TextAlign.center,
          ),
          content: Text(
            AppLocalizations.of(ctx)!.chatNewMeetingRequiredBody,
            textAlign: TextAlign.center,
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0A5BE0),
                foregroundColor: Colors.white,
              ),
              child: const Text('Entendido'),
            ),
          ],
        ),
      );

      if (!mounted) return;

      // Si ya existe una propuesta, mostrar únicamente
      // el aviso y dejar las tarjetas normales del chat.
      if (continuar == true &&
          renovacion['hay_propuesta'] != true &&
          !_propuestaEncuentroPendiente) {
        await _mostrarInterfazEncuentro();
      }

      // Aquí el usuario ya terminó su interacción.
      final token =
          await FirebaseAuth.instance.currentUser?.getIdToken();

      final r = await http.post(
        Uri.parse(
          'https://mimarketplace-production.up.railway.app/api/conversaciones/$_conversacionIdActual/renovacion/finalizar',
        ),
        headers: {
          'Content-Type': 'application/json',
          if (token != null)
            'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'propuesta_id': id,
        }),
      );

      if (r.statusCode != 200) {
        throw Exception('HTTP ${r.statusCode}');
      }

      if (mounted) {
        await _cargarMensajes(
          _conversacionIdActual,
          forzar: true,
        );
      }
    } catch (e) {
      debugPrint('>>> Error procesando renovación: $e');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatRenewalSyncFailed),
          ),
        );
      }
    } finally {
      _avisosRenovacionMostrados.remove(id);
      _avisoRenovacionEnCurso = false;
      _finAvisoRenovacion = null;
      finAviso.complete();
    }
  }

  Future<void> _mostrarInterfazEncuentro() async {
    _interfazEncuentroMostrada = true;
    // 🔥 LISTA TEMPORAL DE PROPUESTAS (máximo 3)
    List<Map<String, dynamic>> propuestasTemporales = [];
    String paso = 'formulario'; // 'formulario' | 'resumen'

    // 🔥 HORARIOS OCUPADOS (entre los dos usuarios)
    Set<String> horariosOcupados = {};

    // 🔥 Cargar horarios ocupados al abrir el modal
    Future<void> cargarHorariosOcupados() async {
      try {
        final otroId = widget.otroUsuarioId;
        final miId = FirebaseAuth.instance.currentUser?.uid ?? '';
        if (otroId.isEmpty || miId.isEmpty) return;

        final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
        final r = await http.get(
          Uri.parse(
              'https://mimarketplace-production.up.railway.app/api/encuentro/horarios-ocupados/$miId/$otroId'),
          headers: {
            if (idToken != null) 'Authorization': 'Bearer $idToken',
          },
        );
        if (r.statusCode == 200) {
          final data = jsonDecode(r.body);
          final List fechas = data['fechas'] ?? [];
          horariosOcupados = fechas.map((f) => _normalizarFechaKey(f.toString())).toSet();
          print('>>> 📅 Horarios ocupados cargados: ${horariosOcupados.length}');
        }
      } catch (e) {
        print('Error al cargar horarios ocupados: $e');
      }
    }

    DateTime? fechaSeleccionada;
    double? lugarLat;
    double? lugarLng;
    String lugarProvincia = '';
    String lugarCanton = '';
    String lugarDistrito = '';
    String lugarCorto = '';
    bool cargando = false;
    bool provinciasYaCargadas = true;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          // 🔥 Cargar horarios ocupados una sola vez al abrir
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            await cargarHorariosOcupados();
            if (context.mounted) setModalState(() {});
          });

          // 🔥 RESET del formulario (para cuando agrega otra propuesta)
          void resetFormulario() {
            fechaSeleccionada = null;
            lugarLat = null;
            lugarLng = null;
            lugarProvincia = '';
            lugarCanton = '';
            lugarDistrito = '';
            lugarCorto = '';
          }

          return Align(
            alignment: Alignment.topCenter,
            child: Container(
              height: MediaQuery.of(context).size.height * 0.85,
              margin: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 20,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              padding: const EdgeInsets.all(20),
              child: cargando
                  ? const Center(child: CircularProgressIndicator())
                  : paso == 'resumen'
                      ? _buildResumenPropuestas(
                          propuestasTemporales: propuestasTemporales,
                          onEliminar: (index) {
                            setModalState(() {
                              propuestasTemporales.removeAt(index);
                              if (propuestasTemporales.isEmpty) {
                                paso = 'formulario';
                              }
                            });
                          },
                          onAgregarOtra: () {
                            setModalState(() {
                              resetFormulario();
                              paso = 'formulario';
                            });
                          },
                          onEnviar: () async {
                            // 🔥 ENVIAR TODAS LAS PROPUESTAS (POST POR CADA UNA)
                            showDialog(
                              context: context,
                              barrierDismissible: false,
                              builder: (context) => const Center(
                                child: CircularProgressIndicator(color: Colors.white),
                              ),
                            );

                            try {
                              final user = FirebaseAuth.instance.currentUser;
                              int enviadas = 0;

                              final idTokenProp = await FirebaseAuth.instance.currentUser?.getIdToken();
                              String? errorHorarioOcupado;
                              for (final prop in propuestasTemporales) {
                                final response = await http.post(
                                  Uri.parse('https://mimarketplace-production.up.railway.app/api/encuentro/proponer'),
                                  headers: {
                                    'Content-Type': 'application/json',
                                    if (idTokenProp != null) 'Authorization': 'Bearer $idTokenProp',
                                  },
                                  body: jsonEncode({
                                    'conversacion_id': int.parse(_conversacionIdActual),
                                    'usuario_propone_id': user?.uid ?? '',
                                    'usuario_recibe_id': widget.otroUsuarioId,
                                    'lugar_nombre': prop['lugar_nombre'],
                                    'lugar_lat': prop['lugar_lat'],
                                    'lugar_lng': prop['lugar_lng'],
                                    'fecha_encuentro': prop['fecha_encuentro'],
                                  }),
                                );

                                debugPrint(
                                  '>>> [PROPUESTA ENCUENTRO] HTTP ${response.statusCode} | ${response.body}',
                                );

                                if (response.statusCode == 201) {
                                  enviadas++;

                                  if (mounted &&
                                      _requiereNuevaPropuesta) {
                                    setState(() {
                                      _mostrarAvisoNuevaPropuesta = false;
                                    });

                                    print('>>> 📅 Nueva propuesta enviada: aviso celeste ocultado');
                                  }
                                } else if (response.statusCode == 409) {
                                  final err = jsonDecode(response.body);

                                  if (err['codigo'] == 'PROPUESTA_DEL_OTRO_PENDIENTE') {
                                    if (!mounted) return;
                                    final navegador = Navigator.of(context);
                                    final avisos = ScaffoldMessenger.of(this.context);

                                    navegador.pop(); // Cerrar carga.
                                    navegador.pop(); // Volver al chat.

                                    avisos.showSnackBar(
                                      SnackBar(
                                        content: Text(err['error'].toString()),
                                        backgroundColor: Colors.orange,
                                        duration: const Duration(seconds: 4),
                                      ),
                                    );

                                    await _cargarMensajes(
                                      _conversacionIdActual,
                                      forzar: true,
                                    );
                                    return;
                                  }

                                  errorHorarioOcupado = err['error'] ??
                                      AppLocalizations.of(context)!.chatMeetingTimeOccupied;
                                }
                              }

                              if (errorHorarioOcupado != null && mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('⛔ $errorHorarioOcupado'),
                                    backgroundColor: Colors.red,
                                    duration: const Duration(seconds: 4),
                                  ),
                                );
                              }

                              if (mounted) Navigator.pop(context); // cerrar loading
                              if (mounted) Navigator.pop(context); // cerrar modal

                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      enviadas == 0
                                          ? 'No se pudo enviar ninguna propuesta'
                                          : '✅ $enviadas propuesta${enviadas == 1 ? '' : 's'} enviada${enviadas == 1 ? '' : 's'}',
                                    ),
                                    backgroundColor: enviadas == 0
                                        ? Colors.red
                                        : Colors.green,
                                  ),
                                );
                              }

                              await _cargarMensajes(_conversacionIdActual);
                            } catch (e) {
                              if (mounted) Navigator.pop(context);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(AppLocalizations.of(context)!.chatMeetingCancelError(e.toString())),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                              }
                            }
                          },
                        )
                      : SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.event, color: Colors.blue, size: 28),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      AppLocalizations.of(context)!.chatProposeMeeting,
                                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.close),
                                    onPressed: () => Navigator.pop(context),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                propuestasTemporales.isEmpty
                                    ? AppLocalizations.of(context)!.chatChooseSafePlace
                                    : AppLocalizations.of(context)!.chatProposalNumber(propuestasTemporales.length + 1),
                                style: const TextStyle(fontSize: 13, color: Colors.grey),
                              ),
                              const SizedBox(height: 20),

                              // 🔥 BOTÓN PARA ELEGIR LUGAR EN EL MAPA
                              InkWell(
                                onTap: () async {
                                  final LatLng? inicial =
                                      (lugarLat != null && lugarLng != null)
                                          ? LatLng(lugarLat!, lugarLng!)
                                          : null;
                                  final result = await Navigator.push<Map<String, dynamic>>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => SeleccionarLugarMapaScreen(
                                        inicial: inicial,
                                      ),
                                    ),
                                  );
                                  if (result != null) {
                                    setModalState(() {
                                      lugarLat = result['lat'];
                                      lugarLng = result['lng'];
                                      lugarProvincia = (result['provincia'] ?? '').toString();
                                      lugarCanton = (result['canton'] ?? '').toString();
                                      lugarDistrito = (result['distrito'] ?? '').toString();
                                      lugarCorto = (result['lugarCorto'] ?? '').toString();
                                    });
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: lugarLat == null
                                        ? Colors.grey.shade50
                                        : Colors.blue.shade50,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: lugarLat == null
                                          ? Colors.grey.shade400
                                          : Colors.blue,
                                      width: 2,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.map,
                                        color: lugarLat == null
                                            ? Colors.grey
                                            : Colors.blue,
                                        size: 28,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              lugarLat == null
                                                  ? AppLocalizations.of(context)!.chatChoosePlaceOnMap
                                                  : AppLocalizations.of(context)!.chatPlaceSelected,
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: lugarLat == null
                                                    ? Colors.black87
                                                    : Colors.blue.shade700,
                                              ),
                                            ),
                                            if (lugarLat != null)
                                              Text(
                                                AppLocalizations.of(context)!.chatMapCoordinates(
                                                  lugarLat!.toStringAsFixed(5),
                                                  lugarLng!.toStringAsFixed(5),
                                                ),
                                                style: const TextStyle(
                                                    fontSize: 12),
                                              )
                                            else
                                              Text(
                                                AppLocalizations.of(context)!.chatTapToOpenMap,
                                                style: const TextStyle(
                                                    fontSize: 12,
                                                    color: Colors.grey),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const Icon(Icons.chevron_right,
                                          color: Colors.grey),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),

                              // FECHA Y HORA
                              InkWell(
                                onTap: () async {
                                  final fecha = await showDatePicker(
                                    context: context,
                                    initialDate: DateTime.now().add(const Duration(days: 1)),
                                    firstDate: DateTime.now(),
                                    lastDate: DateTime.now().add(const Duration(days: 90)),
                                  );
                                  if (fecha == null) return;

                                  // 🔥 SELECTOR CUSTOM: solo horas de 7:00 a 18:00 cada 30 min
                                  final horaElegida = await showModalBottomSheet<TimeOfDay>(
                                    context: context,
                                    isScrollControlled: true,
                                    backgroundColor: Colors.white,
                                    shape: const RoundedRectangleBorder(
                                      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                                    ),
                                    builder: (ctx) {
                                      final opciones = <TimeOfDay>[
                                        for (int minutos = 0; minutos < 24 * 60; minutos += 15)
                                          TimeOfDay(
                                            hour: minutos ~/ 60,
                                            minute: minutos % 60,
                                          ),
                                      ];
                                      // Hora inicial: 10:00 AM.
                                      int indiceInicial = opciones.indexWhere(
                                        (o) => o.hour == 10 && o.minute == 0,
                                      );
                                      if (indiceInicial < 0) indiceInicial = 0;
                                      int indiceActual = indiceInicial;

                                      return StatefulBuilder(
                                        builder: (ctx, setSheetState) {
                                          return SafeArea(
                                            top: false,
                                            bottom: true,
                                            child: Container(
                                            height: 360,
                                            padding: EdgeInsets.only(
                                              top: 12,
                                              bottom: MediaQuery.of(ctx).viewPadding.bottom + 8,
                                            ),
                                            child: Column(
                                              children: [
                                                Container(
                                                  width: 40,
                                                  height: 4,
                                                  decoration: BoxDecoration(
                                                    color: Colors.grey.shade300,
                                                    borderRadius: BorderRadius.circular(2),
                                                  ),
                                                ),
                                                const SizedBox(height: 12),
                                                Text(
                                                  AppLocalizations.of(context)!.chatChooseTime,
                                                  style: const TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                                Expanded(
                                                  child: CupertinoPicker(
                                                    scrollController: FixedExtentScrollController(
                                                      initialItem: indiceInicial,
                                                    ),
                                                    itemExtent: 44,
                                                    onSelectedItemChanged: (index) {
                                                      indiceActual = index;
                                                    },
                                                    children: opciones.map((o) {
                                                      final hora12 = o.hourOfPeriod == 0 ? 12 : o.hourOfPeriod;
                                                      final ampm = o.period == DayPeriod.am ? 'AM' : 'PM';
                                                      final textoHora =
                                                          '${hora12.toString().padLeft(2, '0')}:${o.minute.toString().padLeft(2, '0')} $ampm';

                                                      // 🔥 Ver si esta hora ya está ocupada ese día
                                                      String p(int n) => n.toString().padLeft(2, '0');
                                                      final keyHora =
                                                          '${fecha.year}-${p(fecha.month)}-${p(fecha.day)}T${p(o.hour)}:${p(o.minute)}';
                                                      final ahora = DateTime.now();
final esHoy = fecha.year == ahora.year &&
              fecha.month == ahora.month &&
              fecha.day == ahora.day;
final horaYaPaso = esHoy &&
    (o.hour < ahora.hour ||
     (o.hour == ahora.hour && o.minute <= ahora.minute));
final estaOcupada = horariosOcupados.contains(keyHora);

                                                      return Center(
                                                        child: Text(
                                                          (estaOcupada || horaYaPaso) ? '—' : textoHora,
                                                          style: TextStyle(
                                                            fontSize: 20,
                                                            color: (estaOcupada || horaYaPaso)
                                                                ? Colors.black54
                                                                : Colors.black,
                                                          ),
                                                        ),
                                                      );
                                                    }).toList(),
                                                  ),
                                                ),
                                                Padding(
                                                  padding: const EdgeInsets.all(16),
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        child: OutlinedButton(
                                                          onPressed: () => Navigator.pop(ctx),
                                                          child: Text(AppLocalizations.of(context)!.chatCancel),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 12),
                                                      Expanded(
                                                        child: ElevatedButton(
                                                          onPressed: () {
                                                            final sel = opciones[indiceActual];
                                                            final ah = DateTime.now();
                                                            final esHoySel = fecha.year == ah.year &&
                                                                fecha.month == ah.month &&
                                                                fecha.day == ah.day;
                                                            final yaPaso = esHoySel &&
                                                                (sel.hour < ah.hour ||
                                                                 (sel.hour == ah.hour && sel.minute <= ah.minute));
                                                            if (yaPaso) return;
                                                            Navigator.pop(ctx, sel);
                                                          },
                                                          style: ElevatedButton.styleFrom(
                                                            backgroundColor: Colors.blue,
                                                            foregroundColor: Colors.white,
                                                          ),
                                                          child: Text(AppLocalizations.of(context)!.chatAccept),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                            ),
                                          );
                                        },
                                      );
                                    },
                                  );

                                  if (horaElegida == null) return;

                                  setModalState(() {
                                    fechaSeleccionada = DateTime(
                                      fecha.year, fecha.month, fecha.day,
                                      horaElegida.hour, horaElegida.minute,
                                    );
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.grey),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.calendar_today, color: Colors.blue),
                                      const SizedBox(width: 12),
                                      Text(
                                        fechaSeleccionada == null
                                            ? AppLocalizations.of(context)!.chatSelectDateTime
                                            : DateFormat('dd/MM/yyyy HH:mm').format(fechaSeleccionada!),
                                        style: const TextStyle(fontSize: 16),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),

                              // BOTÓN AGREGAR
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  onPressed: () {
                                    if (lugarLat == null ||
                                        lugarLng == null ||
                                        fechaSeleccionada == null) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                              AppLocalizations.of(context)!.chatSelectPlaceAndDate),
                                          backgroundColor: Colors.orange,
                                        ),
                                      );
                                      return;
                                    }

                                    // 🔥 Verificar que el día/hora elegido no esté ocupado
                                    String p(int n) => n.toString().padLeft(2, '0');
                                    final keyElegida =
                                        '${fechaSeleccionada!.year}-${p(fechaSeleccionada!.month)}-${p(fechaSeleccionada!.day)}T${p(fechaSeleccionada!.hour)}:${p(fechaSeleccionada!.minute)}';
                                    if (horariosOcupados.contains(keyElegida)) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                              AppLocalizations.of(context)!.chatTimeSlotOccupiedChooseAnother),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                      return;
                                    }

                                    setModalState(() {
                                      propuestasTemporales.add({
                                        'lugar_nombre': lugarCorto.isNotEmpty
                                            ? lugarCorto
                                            : 'Punto en el mapa',
                                        'lugar_lat': lugarLat,
                                        'lugar_lng': lugarLng,
                                        'provincia': lugarProvincia,
                                        'canton': lugarCanton,
                                        'distrito': lugarDistrito,
                                        'fecha_encuentro': fechaSeleccionada!.toIso8601String(),
                                      });
                                      paso = 'resumen';
                                    });
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.blue,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 16),
                                  ),
                                  child: Text(
                                    propuestasTemporales.isEmpty
                                        ? AppLocalizations.of(context)!.chatAddProposal
                                        : AppLocalizations.of(context)!.chatAddAndViewSummary,
                                  ),
                                ),
                              ),

                              // 🔥 BOTÓN "VER RESUMEN" SI YA HAY PROPUESTAS
                              if (propuestasTemporales.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                SizedBox(
                                  width: double.infinity,
                                  child: TextButton(
                                    onPressed: () {
                                      setModalState(() => paso = 'resumen');
                                    },
                                    child: Text(
                                      AppLocalizations.of(context)!.chatViewSummaryCount(propuestasTemporales.length),
                                      style: const TextStyle(fontSize: 14),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      // 🔥 Cuando se cierra el formulario (cancelar o enviar),
      // permitir que la IA lo vuelva a abrir si detecta otro encuentro.
      _interfazEncuentroMostrada = false;
    });
  }

  // 🔥 RESUMEN DE PROPUESTAS (pantalla de confirmación)
  Widget _buildResumenPropuestas({
    required List<Map<String, dynamic>> propuestasTemporales,
    required void Function(int) onEliminar,
    required VoidCallback onAgregarOtra,
    required Future<void> Function() onEnviar,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.checklist, color: Colors.blue, size: 28),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                AppLocalizations.of(context)!.chatProposalsSummary,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          AppLocalizations.of(context)!.chatProposalsAddedCount(propuestasTemporales.length),
          style: const TextStyle(fontSize: 13, color: Colors.grey),
        ),
        const SizedBox(height: 20),

        // 🔥 LISTA DE PROPUESTAS
        Expanded(
          child: ListView.builder(
            itemCount: propuestasTemporales.length,
            itemBuilder: (context, index) {
              final prop = propuestasTemporales[index];
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.blue.shade200),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: Colors.blue,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            prop['lugar_nombre'] ?? 'Lugar',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            (() {
                              final nombre = (prop['lugar_nombre'] ?? '').toString().trim();
                              final provincia = (prop['provincia'] ?? '').toString().trim();
                              final nombreValido = nombre.isNotEmpty && nombre != 'Punto en el mapa';
                              final partes = <String>[
                                if (nombreValido) nombre,
                                if (provincia.isNotEmpty) provincia,
                              ];
                              if (partes.isNotEmpty) return partes.join(', ');
                              final lat = double.tryParse(prop['lugar_lat']?.toString() ?? '');
                              final lng = double.tryParse(prop['lugar_lng']?.toString() ?? '');
                              return 'Lat: ${lat?.toStringAsFixed(5) ?? ''}, Lng: ${lng?.toStringAsFixed(5) ?? ''}';
                            })(),
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatearFechaPropuesta(prop['fecha_encuentro']),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      onPressed: () => onEliminar(index),
                    ),
                  ],
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 12),

        // 🔥 BOTÓN AGREGAR OTRA (deshabilitado si ya hay 3)
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: propuestasTemporales.length >= 3 ? null : onAgregarOtra,
            icon: const Icon(Icons.add),
            label: Text(
              propuestasTemporales.length >= 3
                  ? AppLocalizations.of(context)!.chatMaxThreeProposals
                  : AppLocalizations.of(context)!.chatAddAnotherProposal,
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              foregroundColor: Colors.blue,
              side: const BorderSide(color: Colors.blue),
            ),
          ),
        ),
        const SizedBox(height: 8),

        // 🔥 BOTÓN ENVIAR
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: onEnviar,
            icon: const Icon(Icons.send),
            label: Text(
              AppLocalizations.of(context)!.chatSendProposals(propuestasTemporales.length),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
          ),
        ),
      ],
    );
  }

  // 🔥 TARJETA DE PROPUESTA DIRECTA (SIN FUTUREBUILDER)
  Widget _buildTarjetaPropuestaDirecta(Map<String, dynamic> propuesta) {
    final estado = propuesta['estado'] ?? 'pendiente';
    final user = FirebaseAuth.instance.currentUser;
    final yoPropuse = propuesta['usuario_propone_id'] == user?.uid;



    final tarjeta = GestureDetector(
      onTap: () {
        // Abre al instante con lo de la caché y revalida en segundo plano
        final idProp = propuesta['id']?.toString() ?? '';
        if (idProp.isNotEmpty &&
            (propuesta['estado'] ?? 'pendiente') == 'pendiente') {
          unawaited(_obtenerPropuesta(idProp, forzar: true).then((_) {
            if (mounted) setState(() {});
          }));
        }

        _mostrarDetallePropuesta(propuesta);
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.grey.withValues(alpha: 0.2),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                'assets/images/escudo/plantilla_encuentro.png',
                width: double.infinity,
                fit: BoxFit.fitWidth,
              ),
            ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(55, 45, 20, 0),
                child: Stack(
          clipBehavior: Clip.none,
          children: [
            // 🔥 CONTENIDO (LUGAR + FECHA)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3), // 👈 BAJA "universidad..."
                  child: Text(
                    (() {
                      final nombre = (propuesta['lugar_nombre'] ?? '').toString().trim();
                      final provincia = (propuesta['provincia'] ?? '').toString().trim();
                      final nombreValido = nombre.isNotEmpty && nombre != 'Punto en el mapa';
                      final partes = <String>[
                        if (nombreValido) nombre,
                        if (provincia.isNotEmpty) provincia,
                      ];
                      if (partes.isNotEmpty) return partes.join(', ');
                      final lat = double.tryParse(propuesta['lugar_lat']?.toString() ?? '');
                      final lng = double.tryParse(propuesta['lugar_lng']?.toString() ?? '');
                      return 'Lat: ${lat?.toStringAsFixed(5) ?? ''}, Lng: ${lng?.toStringAsFixed(5) ?? ''}';
                    })(),
                    style: const TextStyle(fontSize: 13, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 18),
                Transform.translate(
                  offset: const Offset(0, -16), // 👈 SUBE más la fecha
                  child: Text(
                    _formatearFechaPropuesta(propuesta['fecha_encuentro']),
                    style: const TextStyle(fontSize: 13, color: Colors.white),
                  ),
                ),
              ],
            ),
            // 🔥 ESTADO EN ESQUINA SUPERIOR DERECHA
            Positioned(
              top: -30, // 👈 BAJA más la etiqueta
              right: 10,
              child: Text(
                estado == 'rechazada'
                    ? AppLocalizations.of(context)!.chatProposalCancelled
                    : (estado == 'aceptada' || estado == 'confirmada')
                        ? AppLocalizations.of(context)!.chatProposalAccepted
                        : AppLocalizations.of(context)!.chatProposalPending,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: estado == 'rechazada'
                      ? Colors.red
                      : (estado == 'aceptada' || estado == 'confirmada')
                          ? Colors.green
                          : Colors.orange,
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

    // 🔥 Miniatura del mapa debajo de la tarjeta
    Widget? miniaturaMapa;
    final latP = double.tryParse(propuesta['lugar_lat']?.toString() ?? '');
    final lngP = double.tryParse(propuesta['lugar_lng']?.toString() ?? '');
    if (latP != null && lngP != null) {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final propuestaId = propuesta['id']?.toString() ?? '';

      final claveMapa =
          'v1_${uid}_${_conversacionIdActual}_${propuestaId}_${latP}_${lngP}';

      final archivoMapa = _archivosMiniaturasMapa.putIfAbsent(
        claveMapa,
        () => _obtenerArchivoMiniatura(claveMapa),
      );

      miniaturaMapa = GestureDetector(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => VerMapaPropuestaScreen(
                lat: latP,
                lng: lngP,
                titulo: (propuesta['lugar_nombre'] ?? AppLocalizations.of(context)!.chatLocation).toString(),
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: 140,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // ⚡ Mostrar mapa desde caché cuando esté disponible.
                  FutureBuilder<File>(
                    future: archivoMapa,
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const ColoredBox(
                          color: Color(0xFFE2E8F0),
                          child: Center(
                            child: Icon(
                              Icons.map_outlined,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        );
                      }

                      final archivo = snapshot.data!;

                      if (archivo.existsSync()) {
                        return Image.file(
                          archivo,
                          key: ValueKey(claveMapa),
                          fit: BoxFit.cover,
                          width: double.infinity,
                          height: 140,
                          gaplessPlayback: true,
                          errorBuilder: (context, error, stackTrace) {
                            return const Center(
                              child: Icon(Icons.map_outlined),
                            );
                          },
                        );
                      }

                      // Solo crear MapLibre si no existe una captura.
                      return IgnorePointer(
                        child: MapLibreMap(
                          key: ValueKey('mapa_$claveMapa'),
                          styleString:
                              'https://tiles.openfreemap.org/styles/liberty',
                          initialCameraPosition: CameraPosition(
                            target: LatLng(latP, lngP),
                            zoom: 15,
                          ),
                          gestureRecognizers:
                              const <Factory<OneSequenceGestureRecognizer>>{},
                          onMapCreated: (c) {
                            _controladoresMiniaturas[claveMapa] = c;
                            print('>>> 🗺️ [CACHE MAPA] Generando miniatura');
                          },
                          onStyleLoadedCallback: () async {
                            await _guardarMiniaturaMapa(
                              claveMapa,
                              latP,
                              lngP,
                              archivo,
                            );
                          },
                        ),
                      );
                    },
                  ),

                  // Atribución visible también en la imagen estática.
                  const Positioned(
                    right: 4,
                    bottom: 3,
                    child: IgnorePointer(
                      child: Text(
                        '© OpenStreetMap contributors · OpenFreeMap',
                        style: TextStyle(
                          fontSize: 8,
                          color: Colors.black87,
                          backgroundColor: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                  // 🔥 Capa transparente ENCIMA que recibe el toque
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => VerMapaPropuestaScreen(
                              lat: latP,
                              lng: lngP,
                              titulo: (propuesta['lugar_nombre'] ?? AppLocalizations.of(context)!.chatLocation)
                                  .toString(),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final tarjetaConMapa = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tarjeta,
        ?miniaturaMapa,
      ],
    );

    // 🔥 Fondo del color elegido alrededor de la tarjeta + miniatura
    final contenido = Container(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0A5BE0), Color(0xFF1E9BF0), Color(0xFF0A5BE0)],
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: RepaintBoundary(
        child: tarjetaConMapa,
      ),
    );

    return TweenAnimationBuilder<double>(
      key: ValueKey('entrada-propuesta-${propuesta['id']}'),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      child: contenido,
      builder: (context, opacidad, child) {
        return Opacity(opacity: opacidad, child: child);
      },
    );
  }
  // 🔥 TARJETA DE PROPUESTA: mismo diseño (imagen del asset) desde el primer frame
  Widget _buildTarjetaPropuesta(String propuestaId) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _obtenerPropuesta(propuestaId),
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data != null) {
          return _buildTarjetaPropuestaDirecta(snapshot.data!);
        }

        return const SizedBox.shrink();
      },
    );
  }
  // 🔥 (DISEÑO VIEJO, YA NO SE USA)
  Widget _buildTarjetaPropuestaVieja(String propuestaId) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _obtenerPropuesta(propuestaId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.blue.shade200),
            ),
            child: const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }

        if (!snapshot.hasData || snapshot.data == null) {
          return const SizedBox.shrink();
        }

        final propuesta = snapshot.data!;
        final estado = propuesta['estado'] ?? 'pendiente';
        final user = FirebaseAuth.instance.currentUser;

        // 🔥 SI YO PROPUSE, ESPERO RESPUESTA DEL OTRO
        final yoPropuse = propuesta['usuario_propone_id'] == user?.uid;

        return GestureDetector(
          onTap: () => _mostrarDetallePropuesta(propuesta),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: estado == 'confirmada'
                    ? Colors.green
                    : estado == 'rechazada'
                        ? Colors.grey.shade400
                        : Colors.blue,
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.grey.withValues(alpha: 0.2),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.event,
                      color: estado == 'confirmada'
                          ? Colors.green
                          : estado == 'rechazada'
                              ? Colors.red
                              : Colors.blue,
                      size: 24,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        AppLocalizations.of(context)!.chatMeetingProposalTitle,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: estado == 'confirmada'
                              ? Colors.green
                              : estado == 'rechazada'
                                  ? Colors.red
                                  : Colors.blue,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: estado == 'confirmada'
                            ? Colors.green.shade50
                            : estado == 'rechazada'
                                ? Colors.grey.shade200
                                : Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        estado == 'rechazada'
                            ? AppLocalizations.of(context)!.chatProposalCancelled
                            : estado.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: estado == 'confirmada'
                              ? Colors.green
                              : estado == 'rechazada'
                                  ? Colors.grey.shade700
                                  : Colors.blue,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.location_on, size: 16, color: Colors.grey),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${propuesta['lugar_nombre'] ?? ''}\n'
                        '${propuesta['distrito'] ?? ''}, ${propuesta['canton'] ?? ''}, ${propuesta['provincia'] ?? ''}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.access_time, size: 16, color: Colors.grey),
                    const SizedBox(width: 6),
                    Text(
                      _formatearFechaPropuesta(propuesta['fecha_encuentro']),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  estado == 'rechazada'
                      ? '🚫 Esta propuesta fue anulada'
                      : estado == 'confirmada'
                          ? '✅ Esta propuesta fue aceptada'
                          : yoPropuse
                             ? AppLocalizations.of(context)!.chatWaitingProposalResponse
                          : AppLocalizations.of(context)!.chatTapProposalDetails,
                  style: TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 🔥 Convierte una fecha (String ISO o Date) a "yyyy-MM-ddTHH:mm" para comparar horarios.
  String _normalizarFechaKey(String fecha) {
    try {
      final limpio = fecha.replaceAll('Z', '').replaceFirst(' ', 'T');
      final dt = DateTime.tryParse(limpio);
      if (dt == null) return limpio;
      String p(int n) => n.toString().padLeft(2, '0');
      return '${dt.year}-${p(dt.month)}-${p(dt.day)}T${p(dt.hour)}:${p(dt.minute)}';
    } catch (_) {
      return fecha;
    }
  }

  // 🔥 FORMATEAR FECHA DE PROPUESTA
  String _formatearFechaPropuesta(String? fecha) {
    if (fecha == null) return '';
    try {
      final date = DateTime.parse(fecha);
      return DateFormat('dd/MM/yyyy HH:mm').format(date);
    } catch (e) {
      return fecha;
    }
  }

  // 🔥 OBTENER PROPUESTA DEL BACKEND (con caché, sin async en la devolución)
  Future<Map<String, dynamic>?> _obtenerPropuesta(
    String propuestaId, {
    bool forzar = false,
  }) {
    if (!forzar && _cachePropuestas.containsKey(propuestaId)) {
      return Future.value(_cachePropuestas[propuestaId]);
    }

    // 🔥 SI NO, PEDIR AL SERVER
    return FirebaseAuth.instance.currentUser!.getIdToken().then((idToken) {
      return http.get(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/encuentro/propuesta/$propuestaId'),
        headers: {
          'Authorization': 'Bearer $idToken',
        },
      );
    }).then<Map<String, dynamic>?>((response) {
      if (!mounted) return null;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        _cachePropuestas[propuestaId] = data;
        return data;
      }
      return null;
    }).catchError((e) {
      print('Error al obtener propuesta: $e');
      return null;
    });
  }

  // ⚡ Actualizar propuestas en paralelo sin eliminar su caché.
  Future<void> _asegurarPropuestas({
    bool actualizarPendientes = false,
  }) async {
    final ids = <String>{};

    for (final m in _mensajes) {
      final t = m['texto'] ?? '';

      if (_esPropuestaEncuentro(t)) {
        ids.add(_extraerPropuestaId(t));
      }
    }

    await Future.wait(ids.map((id) async {
      final estadoAnterior = _cachePropuestas[id]?['estado'];
      final puedeCambiar = estadoAnterior == null ||
          estadoAnterior == 'pendiente' ||
          estadoAnterior == 'aceptada' ||
          estadoAnterior == 'confirmada';

      final propuesta = await _obtenerPropuesta(
        id,
        forzar: actualizarPendientes && puedeCambiar,
      );

      if (mounted &&
          propuesta != null &&
          propuesta['estado'] != estadoAnterior) {
        setState(() {});
      }
    }));
  }

  // 🔥 MOSTRAR DETALLE DE LA PROPUESTA
  void _mostrarDetallePropuesta(Map<String, dynamic> propuesta) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Align(
        alignment: Alignment.topCenter,
        child: Container(
          height: MediaQuery.of(context).size.height * 0.75,
          margin: EdgeInsets.only(
            top: MediaQuery.of(context).padding.top + 20,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.event, color: Colors.blue, size: 28),
                    const SizedBox(width: 8),
                    Text(
                      AppLocalizations.of(context)!.chatMeetingDetails,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // 🔥 DISTRITO (primero) — ahora muestra el nombre del lugar
                _buildInfoRow(Icons.map, AppLocalizations.of(context)!.chatDistrict,
                    propuesta['lugar_nombre'] ?? ''),
                const SizedBox(height: 8),
                // 🔥 LUGAR (después) — ahora muestra distrito, cantón, provincia
                _buildInfoRow(Icons.location_on, AppLocalizations.of(context)!.chatPlace,
                    '${propuesta['distrito'] ?? ''}, ${propuesta['canton'] ?? ''}, ${propuesta['provincia'] ?? ''}'),
                const SizedBox(height: 8),
                _buildInfoRow(Icons.access_time, AppLocalizations.of(context)!.chatDateAndTime,
                    _formatearFechaPropuesta(propuesta['fecha_encuentro'])),
                const SizedBox(height: 8),
                _buildInfoRow(Icons.info, AppLocalizations.of(context)!.chatMeetingStatus, propuesta['estado'] ?? ''),
                const SizedBox(height: 20),

                // 🔥 BOTONES DE ACCIÓN
                if (propuesta['estado'] == 'pendiente' &&
                    propuesta['usuario_recibe_id'] ==
                        FirebaseAuth.instance.currentUser?.uid) ...[
                  Text(
                    AppLocalizations.of(context)!.chatAcceptProposalQuestion,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => _responderPropuesta(
                              propuesta['id'].toString(), 'rechazar'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: Text(AppLocalizations.of(context)!.chatReject),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => _responderPropuesta(
                              propuesta['id'].toString(), 'aceptar'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: Text(AppLocalizations.of(context)!.chatAccept),
                        ),
                      ),
                    ],
                  ),
                ] else if (propuesta['estado'] == 'pendiente') ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.hourglass_top, color: Colors.orange),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            AppLocalizations.of(context)!.chatWaitingOtherResponse,
                            style: const TextStyle(color: Colors.orange),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 🔥 FILA DE INFO
  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Colors.blue),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                value,
                style: const TextStyle(fontSize: 15),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // 🔥 CONFIRMAR ENCUENTRO (BLOQUEA EL CHAT)
  Future<void> _confirmarEncuentro() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.chatConfirmMeetingQuestion),
        content: Text(
          AppLocalizations.of(context)!.chatMeetingConfirmationNotice,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppLocalizations.of(context)!.chatCancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            child: Text(AppLocalizations.of(context)!.chatConfirm),
          ),
        ],
      ),
    );

    if (confirmar != true) return;

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/encuentro/confirmar'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'conversacion_id': _conversacionIdActual,
          'usuario_confirma_id': user.uid,
        }),
      );

      if (r.statusCode == 200) {
        if (mounted) {
          setState(() {
            _chatBloqueado = true;
            _mostrarBotonesConfirmar = false;
            _usuarioConfirmoCerrarTrato = true;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ ${AppLocalizations.of(context)!.chatMeetingConfirmed}'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } else {
        throw Exception('Error ${r.statusCode}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.chatMeetingCancelError(e.toString())), backgroundColor: Colors.red),
        );
      }
    }
  }

  // 🔥 RESPONDER PROPUESTA (ACEPTAR O RECHAZAR)
  bool _respondiendoPropuesta = false;

  bool _hayPropuestaPendienteLocal() {
    return _mensajes.any((m) {
      final t = m['texto'] ?? '';
      if (!_esPropuestaEncuentro(t)) return false;
      final p = _cachePropuestas[_extraerPropuestaId(t)];
      return (p?['estado'] ?? 'pendiente') == 'pendiente';
    });
  }

  Future<void> _responderPropuesta(String propuestaId, String accion) async {
    if (_respondiendoPropuesta) return;

    final propuesta = _cachePropuestas[propuestaId];

    // Si la revalidación ya mostró que dejó de estar pendiente, no insistir
    if (propuesta != null &&
        (propuesta['estado'] ?? 'pendiente') != 'pendiente') {
      if (mounted) {
        Navigator.pop(context);
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatProposalUnavailable),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }

    _respondiendoPropuesta = true;
    final estadoAnterior = propuesta?['estado'];
    final nuevoEstado = accion == 'aceptar' ? 'aceptada' : 'rechazada';

    // ⚡ Reacción inmediata: cerrar el modal y pintar el nuevo estado
    if (mounted) {
      Navigator.pop(context);
      setState(() {
        if (propuesta != null) propuesta['estado'] = nuevoEstado;
        _propuestaEncuentroPendiente =
            accion == 'aceptar' ? false : _hayPropuestaPendienteLocal();
      });
      unawaited(_guardarEstadoBloqueo()); // para que al reentrar no quede bloqueado
    }

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.put(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/encuentro/propuesta/$propuestaId/$accion'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) {
        var mensaje = 'Error ${response.statusCode}';
        try {
          final datos = jsonDecode(response.body);
          if (datos is Map && datos['error'] is String) {
            mensaje = datos['error'] as String;
          }
        } on FormatException {
          // Usar el código HTTP si el servidor no devuelve JSON.
        }
        debugPrint('>>> [RESPONDER PROPUESTA] ${response.statusCode}: ${response.body}');
        throw Exception(mensaje);
      }
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(accion == 'aceptar'
              ? AppLocalizations.of(context)!.chatProposalAcceptedNotice
              : AppLocalizations.of(context)!.chatProposalRejected),
          backgroundColor: accion == 'aceptar' ? Colors.green : Colors.red,
        ),
      );

      // Sincronizar con el servidor en segundo plano, sin bloquear
      unawaited(_guardarPropuestasEnCache());
      unawaited(_obtenerPropuesta(propuestaId, forzar: true).then((_) {
        if (mounted) setState(() {});
      }));
      unawaited(_cargarMensajes(_conversacionIdActual, forzar: true));
    } catch (e) {
      // ↩️ Falló: revertir lo que se pintó y resincronizar con el servidor
      if (propuesta != null) propuesta['estado'] = estadoAnterior;
      if (mounted) {
        setState(() {
          _propuestaEncuentroPendiente = _hayPropuestaPendienteLocal();
        });
        unawaited(_guardarEstadoBloqueo());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!
                .chatMeetingCancelError(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
        unawaited(_cargarMensajes(_conversacionIdActual, forzar: true));
      }
    } finally {
      _respondiendoPropuesta = false;
    }
  }

  // (versión anterior, ya sin uso: bórrala cuando confirmes que todo funciona)
  Future<void> _responderPropuestaVieja(String propuestaId, String accion) async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.put(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/encuentro/propuesta/$propuestaId/$accion'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode == 200) {
        if (mounted) {
          Navigator.pop(context); // Cerrar modal
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
    accion == 'aceptar'
        ? AppLocalizations.of(context)!.chatProposalAcceptedNotice
        : AppLocalizations.of(context)!.chatProposalRejected),
              backgroundColor:
                  accion == 'aceptar' ? Colors.green : Colors.red,
            ),
          );

          // 🔥 LIMPIAR CACHÉ DE ESA PROPUESTA PARA FORZAR REFRESCO
          _cachePropuestas.remove(propuestaId);
          await _guardarPropuestasEnCache();

          await _cargarMensajes(_conversacionIdActual);
          _verificarPropuestaPendiente();
        }
      } else {
        throw Exception('Error ${response.statusCode}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatMeetingCancelError(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // 🔥 SI EL USUARIO ACTUAL ES EL VENDEDOR DE ESTE CHAT
  bool get _esMiPropioProducto {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    return user.uid == _vendedorId;
  }

  // 🔥 TÍTULO DEL MODAL DE CERRAR TRATO
  // - Si YO abrí el modal desde el escudo, o lo disparó la IA → texto genérico
  // - Si el modal lo disparó la confirmación del OTRO        → "{Nombre del otro} desea saber..."
  String get _tituloModalCerrarTrato {
    if (_cerrarTratoForzado && !_yoAbriCerrarTrato) {
      return AppLocalizations.of(context)!.chatOtherUserMeetingReady(widget.otroUsuario);
    }
    return AppLocalizations.of(context)!.chatMeetingEverythingReady;
  }

  // 🔥 SUBTÍTULO DEL MODAL
  // - Si el texto es el del otro → explicación de bloqueo
  // - Si es el genérico          → explicación de acuerdo
  String get _subtituloModalCerrarTrato {
    if (_cerrarTratoForzado && !_yoAbriCerrarTrato) {
      return AppLocalizations.of(context)!.chatMeetingBothConfirmLock;
    }
    return AppLocalizations.of(context)!.chatConversationAgreement;
  }

  // 🔥 SI YA HAY UNA PROPUESTA DE ENCUENTRO ACEPTADA O CONFIRMADA
  // 🔥 (sirve para ocultar "Proponer encuentro" en el menú del escudo)
  bool get _hayPropuestaAceptadaEnCache {
    final esDemo = _esChatInversoDemo(
      FirebaseAuth.instance.currentUser?.uid,
    );

    final propuestas = esDemo
        ? _mensajes
            .map((mensaje) => mensaje['texto'] ?? '')
            .where(_esPropuestaEncuentro)
            .map((texto) => _cachePropuestas[_extraerPropuestaId(texto)])
            .whereType<Map<String, dynamic>>()
        : _cachePropuestas.values;

    return propuestas.any((propuesta) {
      final estado = propuesta['estado'];
      return estado == 'aceptada' || estado == 'confirmada';
    });
  }

  // 🔥 DIÁLOGO: CANCELAR TRATO (con regla de 1 hora mínima)
  Future<void> _mostrarDialogoCancelarTrato() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // Consultar el encuentro agendado para saber la fecha
    Map<String, dynamic>? encuentro;
    try {
      final tokenEncuentro = await user.getIdToken();

      final r = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/encuentro/agendado/$_conversacionIdActual'),
        headers: {
          'Authorization': 'Bearer $tokenEncuentro',
        },
      );
      if (r.statusCode == 200) {
        final data = jsonDecode(r.body);
        encuentro = data['encuentro'];
      }
    } catch (e) {
      debugPrint('Error al consultar encuentro: $e');
    }

    if (encuentro == null || encuentro['id'] == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatMeetingNotFound),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }

    // Verificar cuánto falta
    final fechaStr = encuentro['fecha_encuentro']?.toString();
    DateTime? fecha;
    if (fechaStr != null) {
      fecha = DateTime.tryParse(fechaStr)?.toLocal();
    }
    // Consultar asistencia para aplicar la regla correcta
    bool yoConfirmado = false;
    bool otroConfirmado = false;
    int? minutosRestantesServer;
    try {
      final idTokenAsist = await FirebaseAuth.instance.currentUser?.getIdToken();
      final rAsist = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/encuentro/${encuentro['id']}/asistencia'),
        headers: {
          if (idTokenAsist != null) 'Authorization': 'Bearer $idTokenAsist',
        },
      );
      if (rAsist.statusCode == 200) {
        final d = jsonDecode(rAsist.body);
        yoConfirmado   = d['yo_confirmado']   == true;
        otroConfirmado = d['otro_confirmado'] == true;
        final mr = d['minutos_restantes'];
        if (mr is int) minutosRestantesServer = mr;
      }
    } catch (e) {
      debugPrint('Error consultando asistencia: $e');
    }

    // 🔥 Preferir el valor del server; fallback al cálculo local
    final minutosRestantes = minutosRestantesServer
        ?? fecha?.difference(DateTime.now()).inMinutes;

    debugPrint('>>> CANCELAR DEBUG: yoConfirmado=$yoConfirmado, otroConfirmado=$otroConfirmado, '
        'minutosRestantes=$minutosRestantes (server=$minutosRestantesServer), fecha=$fecha');

    // 🔥 Si minutosRestantes es null o negativo por timezone, tratar como válido
    // para que el botón aparezca y el backend decida (con su mensaje real).
    final int minutosParaMostrar = (minutosRestantes == null || minutosRestantes < 0)
        ? 9999
        : minutosRestantes;

    final bool puedeCancelar;
    final String textoRegla;
    final bool otroConfirmoYNoYo;
    if (yoConfirmado && otroConfirmado) {
      puedeCancelar = false;
      otroConfirmoYNoYo = false;
      textoRegla = AppLocalizations.of(context)!.chatBothConfirmedCannotCancel;
    } else if (!yoConfirmado && otroConfirmado) {
      puedeCancelar = false;
      otroConfirmoYNoYo = true;
      textoRegla = AppLocalizations.of(context)!.chatOnlyOtherCanCancel;
    } else if (yoConfirmado && !otroConfirmado) {
      puedeCancelar = minutosParaMostrar >= 10;
      otroConfirmoYNoYo = false;
      textoRegla = AppLocalizations.of(context)!.chatYouCanCancelUntilTenMinutes;
    } else {
      puedeCancelar = minutosParaMostrar >= 60;
      otroConfirmoYNoYo = false;
      textoRegla = AppLocalizations.of(context)!.chatCancellationDeadlineRule;
    }

    debugPrint('>>> CANCELAR: yo=$yoConfirmado otro=$otroConfirmado '
        'min=$minutosRestantes minParaMostrar=$minutosParaMostrar '
        'puedeCancelar=$puedeCancelar');

    if (!mounted) return;

    final confirmar = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            // 🔥 Gradiente azul profundo (igual familia que el modal de cerrar trato)
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF0A3D91),
                Color(0xFF0A5BE0),
                Color(0xFF1E9BF0),
                Color(0xFF0A5BE0),
              ],
              stops: [0.0, 0.35, 0.7, 1.0],
            ),
            // 🔥 Borde negro fino (armoniza con el otro modal)
            border: Border.all(color: Colors.black, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 30,
                spreadRadius: 2,
              ),
              BoxShadow(
                color: const Color(0xFF1E9BF0).withValues(alpha: 0.25),
                blurRadius: 40,
                spreadRadius: 6,
              ),
            ],
          ),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: 0.14),
                  Colors.white.withValues(alpha: 0.04),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.12),
                width: 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 🔥 ÍCONO CON HALO PULSANTE (azul si puede cancelar, rojo si no)
                _buildIconoHaloCancelar(puedeCancelar: puedeCancelar),

                const SizedBox(height: 14),

                // 🔥 TÍTULO CON DEGRADADO
                ShaderMask(
                  shaderCallback: (bounds) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white,
                      Color(0xFFBFDBFE),
                      Color(0xFF7CC4FF),
                    ],
                  ).createShader(bounds),
                  child: Text(
                    AppLocalizations.of(context)!.chatCancelDealQuestion,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 19,
                      color: Colors.white,
                      height: 1.25,
                      shadows: [
                        Shadow(
                          color: Color(0x660A3D91),
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),

                const SizedBox(height: 6),

                // 🔥 SUBTÍTULO
                Text(
                  AppLocalizations.of(context)!.chatCancelMeetingBoth,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.white70,
                    height: 1.3,
                  ),
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 18),

                // 🔥 CHIP DE FECHA (estilo "cristal")
                if (fecha != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Colors.white.withValues(alpha: 0.12),
                          Colors.white.withValues(alpha: 0.05),
                        ],
                      ),
                      border: Border.all(
                        color: const Color(0xFF7CC4FF).withValues(alpha: 0.4),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF7CC4FF).withValues(alpha: 0.2),
                          ),
                          child: const Icon(
                            Icons.calendar_today,
                            size: 14,
                            color: Color(0xFFBFDBFE),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppLocalizations.of(context)!.chatMeetingLabel,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFBFDBFE),
                                  letterSpacing: 1.2,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                DateFormat('dd/MM/yyyy · h:mm a').format(fecha),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // 🔥 CAJA DE REGLA (siempre visible)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        const Color(0xFF1E9BF0).withValues(alpha: 0.18),
                        const Color(0xFF0A5BE0).withValues(alpha: 0.12),
                      ],
                    ),
                    border: Border.all(
                      color: const Color(0xFF7CC4FF).withValues(alpha: 0.4),
                      width: 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF7CC4FF).withValues(alpha: 0.25),
                            ),
                            child: const Icon(
                              Icons.shield_outlined,
                              size: 14,
                              color: Color(0xFFBFDBFE),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              AppLocalizations.of(context)!.chatCancellationRule,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        textoRegla,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // 🔥 CAJA DE ADVERTENCIA / AVISO (según puedeCancelar)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: puedeCancelar
                        ? Colors.orange.withValues(alpha: 0.18)
                        : Colors.red.withValues(alpha: 0.20),
                    border: Border(
                      left: BorderSide(
                        color: puedeCancelar ? Colors.orange : Colors.red,
                        width: 3,
                      ),
                      top: BorderSide(
                        color: (puedeCancelar ? Colors.orange : Colors.red)
                            .withValues(alpha: 0.3),
                        width: 1,
                      ),
                      right: BorderSide(
                        color: (puedeCancelar ? Colors.orange : Colors.red)
                            .withValues(alpha: 0.3),
                        width: 1,
                      ),
                      bottom: BorderSide(
                        color: (puedeCancelar ? Colors.orange : Colors.red)
                            .withValues(alpha: 0.3),
                        width: 1,
                      ),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        puedeCancelar
                            ? Icons.warning_amber_rounded
                            : Icons.lock_clock,
                        color: puedeCancelar ? Colors.orange : Colors.red,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          puedeCancelar
                              ? AppLocalizations.of(context)!.chatCancellationNotification
                              : otroConfirmoYNoYo
                                  ? AppLocalizations.of(context)!.chatOtherConfirmedCannotCancel
                                  : AppLocalizations.of(context)!.chatCannotCancelWithinHour,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.45,
                            color: puedeCancelar
                                ? const Color(0xFFFFE0B2)
                                : const Color(0xFFFFCDD2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // 🔥 BOTONES estilo app (radio 26, altura 48)
                Row(
                  children: [
                    // VOLVER (outlined tipo cristal)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.pop(ctx, false),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          size: 18,
                          color: Color(0xFFBFDBFE),
                        ),
                        label: Text(
                          AppLocalizations.of(context)!.chatBack,
                          style: TextStyle(
                            color: Color(0xFFBFDBFE),
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          backgroundColor: Colors.white.withValues(alpha: 0.08),
                          side: BorderSide(
                            color: const Color(0xFF7CC4FF).withValues(alpha: 0.55),
                            width: 1.5,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(26),
                          ),
                        ),
                      ),
                    ),
                    if (puedeCancelar) ...[
                      const SizedBox(width: 10),
                      // SÍ, CANCELAR (rojo con glow)
                      Expanded(
                        child: Container(
                          height: 48,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(26),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFFFF6B6B),
                                Color(0xFFE53935),
                                Color(0xFFB71C1C),
                              ],
                              stops: [0.0, 0.5, 1.0],
                            ),
                            border: Border.all(
                              color: Colors.black.withValues(alpha: 0.6),
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFE53935).withValues(alpha: 0.55),
                                blurRadius: 16,
                                spreadRadius: 1,
                              ),
                              BoxShadow(
                                color: const Color(0xFFB71C1C).withValues(alpha: 0.4),
                                blurRadius: 24,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(26),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(26),
                              onTap: () => Navigator.pop(ctx, true),
                              child: Center(
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.event_busy,
                                      size: 18,
                                      color: Colors.white,
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      AppLocalizations.of(context)!.chatYesCancel,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        shadows: [
                                          Shadow(
                                            color: Color(0x66000000),
                                            blurRadius: 4,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (confirmar != true) return;

    // Llamar al backend
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/encuentro/cancelar/${encuentro['id']}'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (r.statusCode == 200) {
        if (mounted) {
          setState(() {
            _chatBloqueado = false;
            _escudoOtroRechazo = false;
            _usuarioConfirmoCerrarTrato = false;
            _otroUsuarioConfirmoCerrarTrato = false;
            _esperandoConfirmacionCerrarTrato = false;
            _mostrarBotonesCerrarTrato = false;
            _quiereCerrarTrato = false;
            _requiereNuevaPropuesta = false;
            _mostrarAvisoNuevaPropuesta = false;
            _esperaCerrarTratoCache = false;
            _propuestaEncuentroPendiente = false;
            _usuarioDecidioSeguirConversando = false;
            _mostrarBotonesConfirmar = false;
            _cerrarTratoForzado = false;
            _yoAbriCerrarTrato = false;
          });
          await _reiniciarEscudoPorCancelacion();

          if (!mounted) return;

          _cachePropuestas.clear();
          unawaited(_asegurarPropuestas()); // arranca ya, en paralelo con la recarga
          _guardarEstadoBloqueo();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('❌ ${AppLocalizations.of(context)!.chatMeetingCancelledReopened}'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        await _cargarMensajes(_conversacionIdActual, forzar: true);
      } else {
        final err = jsonDecode(r.body);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(err['error'] ?? AppLocalizations.of(context)!.chatCannotCancelMeeting),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatMeetingCancelError(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // 🔥 Devuelve true SOLO si hay una propuesta de encuentro ACEPTADA.
  // 🔥 Si solo hay pendiente o rechazada, devuelve false.
  Future<bool> _hayPropuestaEncuentro() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return false;

      final idToken = await user.getIdToken();

      final r = await http.get(
        Uri.https(
          'mimarketplace-production.up.railway.app',
          '/api/encuentro/conversacion/$_conversacionIdActual',
          {'solo_propuesta_aceptada': '1'},
        ),
        headers: {
          'Authorization': 'Bearer $idToken',
        },
      );
      if (r.statusCode == 200) {
        final data = jsonDecode(r.body);
        final encuentro = data['encuentro'];
        if (encuentro == null) return false;
        final estado = encuentro['estado'] ?? '';
        return estado == 'aceptada' || estado == 'confirmada';
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  // 🔥 Devuelve true si hay CUALQUIER propuesta de encuentro en el chat
  // 🔥 (pendiente, aceptada o confirmada). Sirve para NO abrir el formulario
  // 🔥 de proponer encuentro cuando ya hay una propuesta esperando respuesta.
  Future<bool> _hayPropuestaEncuentroPendienteOAceptada() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return false;

      final idToken = await user.getIdToken();

      final r = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/encuentro/conversacion/$_conversacionIdActual'),
        headers: {
          'Authorization': 'Bearer $idToken',
        },
      );
      if (r.statusCode == 200) {
        final data = jsonDecode(r.body);
        final encuentro = data['encuentro'];
        if (encuentro == null) return false;
        final estado = encuentro['estado'] ?? '';
        return estado == 'pendiente' ||
               estado == 'aceptada' ||
               estado == 'confirmada';
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  // 🔥 ÍCONO CON HALO AZUL ANIMADO (pulso lento, NO gira)
  Widget _buildIconoHaloAzul() {
    return SizedBox(
      width: 88,
      height: 88,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _bordeController,
            builder: (context, _) {
              final t = _bordeController.value;
              final pulso = (math.sin(t * 2 * math.pi) + 1) / 2;
              return Container(
                width: 78 + pulso * 8,
                height: 78 + pulso * 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF3B9BFF).withValues(alpha: 0.55 + pulso * 0.15),
                      const Color(0xFF0A5BE0).withValues(alpha: 0.25),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF3B9BFF).withValues(alpha: 0.45 + pulso * 0.2),
                      blurRadius: 20 + pulso * 8,
                      spreadRadius: 2 + pulso * 2,
                    ),
                  ],
                ),
              );
            },
          ),
          Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.12),
              border: Border.all(
                color: const Color(0xFFBFDBFE).withValues(alpha: 0.5),
                width: 1.5,
              ),
            ),
          ),
          ClipOval(
            child: Container(
              width: 56,
              height: 56,
              color: Colors.white.withValues(alpha: 0.95),
              padding: const EdgeInsets.all(6),
              child: Image.asset(
                'assets/icon/icon.png',
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => const Icon(
                  Icons.handshake,
                  color: Color(0xFF0A5BE0),
                  size: 36,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 🔥 ÍCONO CON HALO PULSANTE PARA EL DIÁLOGO DE CANCELAR TRATO
  // 🔥 Azul si se puede cancelar, rojo si ya no se permite.
  Widget _buildIconoHaloCancelar({required bool puedeCancelar}) {
    final colorBase = puedeCancelar ? const Color(0xFF3B9BFF) : const Color(0xFFE53935);
    final colorClaro = puedeCancelar ? const Color(0xFF7CC4FF) : const Color(0xFFFF8A80);

    return SizedBox(
      width: 112,
      height: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Halo pulsante
          AnimatedBuilder(
            animation: _bordeController,
            builder: (context, _) {
              final t = _bordeController.value;
              final pulso = (math.sin(t * 2 * math.pi) + 1) / 2;
              return Container(
                width: 100 + pulso * 10,
                height: 100 + pulso * 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      colorBase.withValues(alpha: 0.55 + pulso * 0.15),
                      colorBase.withValues(alpha: 0.2),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: colorBase.withValues(alpha: 0.5 + pulso * 0.2),
                      blurRadius: 22 + pulso * 10,
                      spreadRadius: 3 + pulso * 2,
                    ),
                  ],
                ),
              );
            },
          ),
          // Anillo interior
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.10),
              border: Border.all(
                color: colorClaro.withValues(alpha: 0.65),
                width: 2,
              ),
            ),
          ),
          // Ícono central
          Icon(
            puedeCancelar ? Icons.event_busy : Icons.lock_clock,
            color: colorClaro,
            size: 46,
            shadows: [
              Shadow(
                color: colorBase.withValues(alpha: 0.8),
                blurRadius: 12,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 🎙️ Botón REC (reemplaza al de EMERGENCIA cuando el chat está liberado)
  //    - Muestra REC / STOP según si está grabando
  //    - Al presionar: si graba, detiene; si no, avisa
  Widget _buildBotonEmergencias() {
    return GestureDetector(
      onTap: () async {
        if (!_grabandoChunks) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.chatRecordingNotActive),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 2),
            ),
          );
          return;
        }

        await _detenerGrabacionDeChunks();
        if (mounted) {
          setState(() {});
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('⏹️ ${AppLocalizations.of(context)!.chatRecordingStopped}'),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 2),
            ),
          );
        }
      },
      child: ScaleTransition(
        scale: _emergencyReboteAnim,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _bordeController,
              builder: (context, _) {
                final t = _bordeController.value;
                final pulso = (math.sin(t * 2 * math.pi) + 1) / 2;

                final activo = _grabandoChunks;
                final color1 = activo ? Colors.red.shade400 : Colors.grey.shade500;
                final color2 = activo ? Colors.red.shade900 : Colors.grey.shade800;

                return Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color.lerp(color1, color2, pulso)!,
                        Color.lerp(color2, Colors.black, pulso * 0.3)!,
                      ],
                    ),
                    boxShadow: activo
                        ? [
                            BoxShadow(
                              color: Colors.red.withValues(alpha: 0.4 + pulso * 0.6),
                              blurRadius: 12 + pulso * 20,
                              spreadRadius: 2 + pulso * 6,
                            ),
                            BoxShadow(
                              color: Colors.red.withValues(alpha: 0.2 + pulso * 0.4),
                              blurRadius: 24 + pulso * 30,
                              spreadRadius: 4 + pulso * 8,
                            ),
                          ]
                        : null,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.85 + pulso * 0.15),
                      width: 2,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      activo ? Icons.stop : Icons.mic,
                      color: Colors.white.withValues(alpha: 0.9 + pulso * 0.1),
                      size: 28,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 2),
            AnimatedBuilder(
              animation: _bordeController,
              builder: (context, _) {
                final t = _bordeController.value;
                final pulso = (math.sin(t * 2 * math.pi) + 1) / 2;
                return Text(
                  _grabandoChunks ? 'STOP' : 'REC',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.0,
                    color: Colors.white.withValues(alpha: 0.6 + pulso * 0.4),
                    shadows: [
                      Shadow(
                        color: (_grabandoChunks ? Colors.red : Colors.grey)
                            .withValues(alpha: 0.3 + pulso * 0.5),
                        blurRadius: 4 + pulso * 4,
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // 🔘 Botón circular estilo "cristal" del app bar
  Widget _botonCircularApp({required Widget child, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, Color(0xFFCFE6FF)],
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Center(child: child),
      ),
    );
  }
  // 🔥 PANTALLA QUE SE MUESTRA CUANDO EL CHAT ESTÁ BLOQUEADO (TRATO CERRADO)
  Widget _buildPantallaTratoCerrado() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 🔥 LOGO DE LA APP
          Image.asset(
            'assets/icon/icon.png',
            width: 72,
            height: 72,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Icon(
              Icons.handshake,
              size: 72,
              color: Color(0xFF0A5BE0),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            AppLocalizations.of(context)!.chatDealClosedTitle,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0A3D91),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            AppLocalizations.of(context)!.chatDealClosedDescription,
            style: TextStyle(fontSize: 14, color: Colors.grey),
            textAlign: TextAlign.center,
          ),

          const SizedBox(height: 24),

          // 🔥 BOTÓN PARA VER LOS MENSAJES DEL CHAT (solo lectura)
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                setState(() {
                  _viendoMensajesEnTratoCerrado = true;
                });
              },
              icon: const Icon(Icons.chat_bubble_outline, size: 22),
              label: Text(
                AppLocalizations.of(context)!.chatViewChatMessages,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0A5BE0),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
            ),
          ),

          const SizedBox(height: 32),

          // 🔥 PASOS DEL PROCESO
          _buildPasoTratoCerrado(
            icono: Icons.notifications_active,
            titulo: AppLocalizations.of(context)!.chatReviewAlertsStep,
            descripcion:
                AppLocalizations.of(context)!.chatReviewAlertsDescription,
          ),
          const SizedBox(height: 14),
          _buildPasoTratoCerrado(
            icono: Icons.face,
            titulo: AppLocalizations.of(context)!.chatFacialRecognitionStep,
            descripcion:
                AppLocalizations.of(context)!.chatFacialRecognitionStepDescription,
          ),
          const SizedBox(height: 14),
          _buildPasoTratoCerrado(
            icono: Icons.location_on,
            titulo: AppLocalizations.of(context)!.chatEnableGpsStep,
            descripcion:
                AppLocalizations.of(context)!.chatEnableGpsStepDescription,
          ),
          const SizedBox(height: 14),
          _buildPasoTratoCerrado(
            icono: Icons.lock_open,
            titulo: AppLocalizations.of(context)!.chatUnlockChatStep,
            descripcion:
                AppLocalizations.of(context)!.chatUnlockChatStepDescription,
          ),
          const SizedBox(height: 32),

          // 🔥 AVISO IMPORTANTE
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.orange.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.orange.shade200),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded,
                    color: Colors.orange, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    AppLocalizations.of(context)!.chatArriveEarlyWarning,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ),
          ),

        ],
      ),
    );
  }

  Widget _buildPasoTratoCerrado({
    required IconData icono,
    required String titulo,
    required String descripcion,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE3EEFF)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF0A5BE0).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icono, color: const Color(0xFF0A5BE0), size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Color(0xFF0A3D91),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  descripcion,
                  style: const TextStyle(fontSize: 12, color: Colors.black87),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final top = MediaQuery.viewPaddingOf(context).top;
    final fotoUrl = widget.fotoPerfil.isNotEmpty ? widget.fotoPerfil : _fotoVendedorReal;

    return PreferredSize(
      preferredSize: Size.fromHeight(top + 124),
      child: ClipPath(
        clipper: _OlaAppBarClipper(),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0A5BE0), Color(0xFF1E9BF0), Color(0xFF0A5BE0)],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, top + 8, 12, 26),
            child: SizedBox(
              height: 78, // 🔥 altura fija de la fila: todos se centran en el mismo eje
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                // ⬅️ Atrás
                _botonCircularApp(
                  onTap: () => Navigator.pop(context),
                  child: const Icon(Icons.arrow_back,
                      color: Color(0xFF0A5BE0), size: 24),
                ),
                const SizedBox(width: 10),

                // 👤 Avatar con borde y punto verde
                GestureDetector(
                  onTap: () => _mostrarOpcionesVendedor(context),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [Colors.white, Color(0xFF7CC4FF)],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: fotoUrl.isNotEmpty
                              ? CachedNetworkImage(
                                  imageUrl:
                                      'https://mimarketplace-production.up.railway.app$fotoUrl',
                                  fit: BoxFit.cover,
                                  placeholder: (_, _) => const Icon(Icons.person,
                                      color: Colors.grey),
                                  errorWidget: (_, _, _) => const Icon(
                                      Icons.person,
                                      color: Colors.grey),
                                )
                              : Container(
                                  color: Colors.grey.shade200,
                                  child: const Icon(Icons.person,
                                      color: Colors.grey),
                                ),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: _otroUsuarioEnLinea
                                ? const Color(0xFF22C55E)
                                : const Color(0xFF9CA3AF),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                            boxShadow: _otroUsuarioEnLinea
                                ? [
                                    BoxShadow(
                                      color: const Color(0xFF22C55E).withValues(alpha: 0.6),
                                      blurRadius: 6,
                                      spreadRadius: 1,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),

                // 📝 Nombre + producto con check
                Expanded(
                  child: GestureDetector(
                    onTap: () => _mostrarOpcionesVendedor(context),
                    child: SizedBox(
                      height: 72, // 🔥 altura fija: no cambia entre "en línea" y "última vez"
                      child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
  text: widget.otroUsuario.characters.take(9).toString(),
),
                              if (_otroUsuarioVerificado)
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 5),
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: const Color(0xFF1DA1F2),
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.verified,
                                        color: Colors.white,
                                        size: 15,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          softWrap: true,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            shadows: [
                              Shadow(
                                color: Colors.black26,
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                widget.nombreProducto.characters.length > 15
                                    ? '${widget.nombreProducto.characters.take(12)}...'
                                    : widget.nombreProducto,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  // 🔥 Cuando aparece el botón de emergencia,
                                  // achicamos un poco la fuente del producto
                                  // para que no se corte tanto
                                  fontSize: _chatDesbloqueadoPorVerificacion ? 12 : 14,
                                ),
                              ),
                            ),

                          ],
                        ),
                        // 🔥 ÚLTIMA CONEXIÓN / EN LÍNEA (siempre 1 línea, no cambia la altura)
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                _otroUsuarioEnLinea
                                    ? AppLocalizations.of(context)!.chatOnline
                                    : (_ultimaConexion == null
                                        ? ''
                                        : _formatearUltimaConexion()),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _otroUsuarioEnLinea
                                      ? const Color(0xFF4ADE80)
                                      : Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            if (!_otroUsuarioEnLinea && _ultimaConexion != null) ...[
                              const SizedBox(width: 4),
                              Text(
                                _formatearHoraConexion(),
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ), // cierra Column
                    ), // cierra SizedBox (altura fija del texto)
                  ),   // cierra GestureDetector
                ),     // cierra Expanded
                    ],
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                // 🚨 Si ya pasó la verificación → botón de emergencias
                // 🛡️ Si no → escudo normal
                if (!_estadoEscudoCargado)
  const SizedBox(width: 52, height: 52)
else
  Transform.translate(
    offset: const Offset(0, 15),
    child: _envolverEscudo(EscudoSeguridadWidget(
                    estado: _conversationStatus,
                    isActive: _iaActiva,
                    infoCompacta: true,
                    videoVistoInicial: _iaActiva,
                    emojiDesdeEstado: _conversationStatus,
                    hayPropuestaAceptada:
                        _hayPropuestaAceptadaEnCache &&
                        !_requiereNuevaPropuesta,
                    hayPropuestaPendiente: _propuestaEncuentroPendiente,
                    tratoCerrado: _chatBloqueado && !_encuentroNoPresentado,
                    onCancelarTrato: _mostrarDialogoCancelarTrato,
                    onCerrarTrato: () {
                      if (_propuestaEncuentroPendiente) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              AppLocalizations.of(context)!.chatWaitForProposalResolution,
                            ),
                          ),
                        );
                        return;
                      }

                      setState(() {
                        _mostrarBotonesCerrarTrato = true;
                        _cerrarTratoForzado = true;
                        _yoAbriCerrarTrato = true;
                        _usuarioDecidioSeguirConversando = false;
                        _mostrarBotonesConfirmar = false;
                      });
                    },
                    onProponerEncuentro: () {
                      _mostrarInterfazEncuentro();
                    },
                    onToggle: () {
                      if (_encuentroNoPresentado) {
                        _avisoNoPresentado();
                        return;
                      }
                      if (_iaActiva) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                                AppLocalizations.of(context)!.chatShieldAlreadyActive),
                            backgroundColor: Colors.blue,
                            duration: Duration(seconds: 2),
                          ),
                        );
                        return;
                      }
                      setState(() => _iaActiva = true);
                      _guardarEstadoEscudo(true);
                    },
                    onAdCompleted: () {
                      setState(() {
                        _analisisIA = AppLocalizations.of(context)!.chatShieldAnalyzingMessages;
                        _iaActiva = true;
                        _panelAnalisisAbierto = false;
                      });
                      _guardarEstadoEscudo(true);
                    },
                    onInfoTap: () {
                      if (_encuentroNoPresentado) {
                        _avisoNoPresentado();
                        return;
                      }
                      if (!_iaActiva) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                                AppLocalizations.of(context)!.chatActivateShieldToViewAnalysis),
                            backgroundColor: Colors.orange,
                            duration: Duration(seconds: 2),
                          ),
                        );
                        return;
                      }
                      setState(() => _panelAnalisisAbierto = !_panelAnalisisAbierto);
                    },
                  )),
                ),
                      ],
                    ),
                  ),
                ],
              ),   // cierra Stack
            ),   // cierra SizedBox(height: 70)
          ),     // cierra Padding
        ),       // cierra Container
      ),         // cierra ClipPath
    );           // cierra PreferredSize
  }

  static String textoMensajeRevision(
    AppLocalizations l10n,
    String texto,
    String? remitenteId,
    String otroUsuarioId,
  ) {
    const revisorId = 'EZMe6wgaX2W0D7sGUxHowHz5wDA2';
    const contraparteId = 'oJyBfNlBeeeQ4BzfUvGuAuAUQJ43';

    if (FirebaseAuth.instance.currentUser?.uid != revisorId ||
        otroUsuarioId != contraparteId ||
        remitenteId != contraparteId) {
      return texto;
    }

    return switch (texto) {
      'Hola, quiero comprar este artículo. Podés tocar «Proponer encuentro» o, si preferís que yo lo proponga, esperá cinco minutos sin escribir.' =>
        l10n.reviewBuyerIntro,
      'Hola, quiero comprar este artículo. Activé el Escudo de Seguridad.' =>
        l10n.reviewBuyerShieldIntro,
      'Ya quiero concretar la compra. ¿Podés tocar «Proponer encuentro» y, después, «Cerrar trato», por favor?' =>
        l10n.reviewBuyerReady,
      'Ya acordamos la hora y el lugar. Podés tocar «Cerrar trato». Si preferís que yo lo solicite, esperá cinco minutos.' =>
        l10n.reviewBuyerAgree,
      'Hola, soy quien vende este artículo. Podés tocar «Proponer encuentro» para coordinar cuándo verlo.' =>
        l10n.reviewSellerIntro,
      'Ya acordamos la hora y el lugar. Podés tocar «Cerrar trato» para confirmar el encuentro.' =>
        l10n.reviewSellerAgree,
      '¡Listo! El encuentro quedó agendado. Podés verlo en tu agenda.' =>
        l10n.reviewMeetingScheduled,
      'Ya terminamos la verificación. Ahora podemos hablar por acá.' =>
        l10n.reviewVerificationFinished,
      _ => texto,
    };
  }

  @override
  Widget build(BuildContext context) {

  final user = FirebaseAuth.instance.currentUser;

  final estadoDebugBuild = [
    _esperaCerrarTratoCache,
    _estadoCargado,
    _usuarioConfirmoCerrarTrato,
    _otroUsuarioConfirmoCerrarTrato,
    _usuarioDecidioSeguirConversando,
    _esperandoConfirmacionCerrarTrato,
    _esperandoRespuestaOtro,
    _chatBloqueado,
    _propuestaEncuentroPendiente,
    _consentimientoGrabacionPendiente,
    _isLoading,
  ].join('|');

  if (_ultimoDebugBuild != estadoDebugBuild) {
    _ultimoDebugBuild = estadoDebugBuild;
    _debugCartel('BUILD - CAMBIO DE ESTADO');
  }

    return Scaffold(
 appBar: _buildAppBar(context),
      floatingActionButton: (_chatBloqueado && _viendoMensajesEnTratoCerrado && !_encuentroNoPresentado)
          ? FloatingActionButton.extended(
              onPressed: () {
                setState(() {
                  _viendoMensajesEnTratoCerrado = false;
                });
              },
              backgroundColor: const Color(0xFF0A5BE0),
              icon: const Icon(Icons.info_outline, color: Colors.white),
              label: Text(
                AppLocalizations.of(context)!.chatDealInfo,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            )
          : null,
      body: Column(
        children: [
          // 🔥 LÍNEA DIVISORIA ARRIBA DEL HEADER DEL PRODUCTO
          Container(
            height: 1,
            color: Colors.grey.shade300,
          ),

          // 🔥 BOTÓN DE EXPANDIR HEADER (siempre visible)
          _buildBotonExpandirHeader(),

          // 🔥 PANEL DE ANÁLISIS O HEADER DE PRODUCTOS
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            child: _panelAnalisisAbierto
                ? _buildPanelAnalisis(key: const ValueKey('panel'))
                : _headerExpandido
                    ? _buildProductoHeader(key: const ValueKey('header'))
                    : const SizedBox.shrink(key: ValueKey('vacio')),
          ),
          // 🔥 BOTONES DE CERRAR TRATO (ARRIBA DEL LISTVIEW)
          if (!_productoEliminado && _mostrarBotonesCerrarTrato &&
              (!_usuarioConfirmoCerrarTrato || _yoAbriCerrarTrato))
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF0A3D91),
                    Color(0xFF0A5BE0),
                    Color(0xFF1E9BF0),
                    Color(0xFF0A5BE0),
                  ],
                  stops: [0.0, 0.35, 0.7, 1.0],
                ),
                border: Border.all(
                  color: Colors.black,
                  width: 2.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF1E9BF0).withValues(alpha: 0.45),
                    blurRadius: 30,
                    spreadRadius: 4,
                  ),
                  BoxShadow(
                    color: const Color(0xFF0A5BE0).withValues(alpha: 0.35),
                    blurRadius: 50,
                    spreadRadius: 8,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withValues(alpha: 0.15),
                      Colors.white.withValues(alpha: 0.05),
                    ],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.15),
                    width: 1,
                  ),
                ),
                child: Column(
                  children: [
                    // 🔥 ÍCONO CON HALO AZUL ANIMADO
                    _buildIconoHaloAzul(),
                    const SizedBox(height: 12),
                    // 🔥 TÍTULO CON DEGRADADO AZUL CLARO (VARÍA SEGÚN ORIGEN)
                    ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white,
                          Color(0xFFBFDBFE),
                          Color(0xFF7CC4FF),
                        ],
                      ).createShader(bounds),
                      child: Text(
                        _tituloModalCerrarTrato,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Colors.white,
                          height: 1.3,
                          shadows: [
                            Shadow(
                              color: Color(0x660A3D91),
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 6),
                    // 🔥 SUBTÍTULO (VARÍA SEGÚN ORIGEN)
                    Text(
                      _subtituloModalCerrarTrato,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.75),
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        // 🔥 BOTÓN CONFIRMAR CON DEGRADADO AZUL TIPO INPUT
                        Expanded(
                          child: GestureDetector(
                            onTap: () async {
                              final finAviso = _finAvisoRenovacion;
                              if (finAviso != null) {
                                if (_cierreEsperandoRenovacion) return;
                                _cierreEsperandoRenovacion = true;
                                await finAviso.future;
                                _cierreEsperandoRenovacion = false;
                                if (!mounted) return;
                              }

                              final hayPropuesta = await _hayPropuestaEncuentro();
                              if (!mounted) return;

                              if (!hayPropuesta &&
                                  !_otroUsuarioConfirmoCerrarTrato) {
                                setState(() {
                                  _mostrarBotonesCerrarTrato = false;
                                });

                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        AppLocalizations.of(context)!.chatProposePlaceBeforeClosingDeal,
                                      ),
                                      backgroundColor: Colors.blue,
                                      duration: Duration(seconds: 4),
                                    ),
                                  );
                                }

                                _mostrarInterfazEncuentro();
                                return;
                              }

                              final user = FirebaseAuth.instance.currentUser;
                              if (user == null) return;

                              try {
                                final idTokenCerrar2 = await FirebaseAuth.instance.currentUser?.getIdToken();
                                print('>>> 🔵 cerrar-trato: conv=$_conversacionIdActual uid=${user.uid} token=${idTokenCerrar2 != null}');
                                final r = await http.post(
                                  Uri.parse('https://mimarketplace-production.up.railway.app/api/conversaciones/$_conversacionIdActual/cerrar-trato'),
                                  headers: {
                                    'Content-Type': 'application/json',
                                    if (idTokenCerrar2 != null) 'Authorization': 'Bearer $idTokenCerrar2',
                                  },
                                  body: jsonEncode({'usuario_id': user.uid}),
                                );

                                print('>>> 🟢 cerrar-trato respuesta: ${r.statusCode} body=${r.body}');

                                if (!mounted) return;

                                if (r.statusCode == 409) {
                                  final rechazo = jsonDecode(r.body);
                                  if (rechazo is Map &&
                                      rechazo['codigo'] == 'ENCUENTRO_REQUERIDO') {
                                    setState(() {
                                      _mostrarBotonesCerrarTrato = false;
                                      _cerrarTratoForzado = false;
                                      _yoAbriCerrarTrato = false;
                                    });

                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          AppLocalizations.of(context)!
                                              .chatProposePlaceBeforeClosingDeal,
                                        ),
                                        duration: const Duration(seconds: 4),
                                      ),
                                    );
                                    return;
                                  }
                                }

                                if (r.statusCode == 200) {
                                  final data = jsonDecode(r.body);
                                  final ambos = data['ambos_confirmaron'] == true;

                                  final requiereNueva =
                                      data['requiere_nueva_propuesta'] == true;

                                  if (data['renovacion'] is Map) {
                                    setState(_activarRenovacionLocal);

                                    unawaited(_guardarEstadoBloqueo());

                                    await _mostrarAvisoRenovacion(
                                      Map<String, dynamic>.from(
                                        data['renovacion'] as Map,
                                      ),
                                      desdeCerrarTrato: true,
                                    );

                                    return;
                                  }

                                  if (requiereNueva) {
                                    setState(() {
                                      _requiereNuevaPropuesta = true;
                                      _mostrarAvisoNuevaPropuesta = true;
                                      _usuarioConfirmoCerrarTrato = true;
                                      _otroUsuarioConfirmoCerrarTrato = true;
                                      _esperaCerrarTratoCache = false;
                                      _esperandoConfirmacionCerrarTrato = false;
                                      _esperandoRespuestaOtro = false;
                                      _mostrarBotonesCerrarTrato = false;
                                      _mostrarBotonesConfirmar = false;
                                      _cerrarTratoForzado = false;
                                      _yoAbriCerrarTrato = false;
                                      _usuarioDecidioSeguirConversando = false;
                                    });

                                    await _guardarEstadoBloqueo();

                                    if (!mounted) return;

                                    final continuar = await showDialog<bool>(
                                      context: context,
                                      barrierDismissible: false,
                                      builder: (ctx) => AlertDialog(
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                        icon: const Icon(
                                          Icons.event_busy,
                                          color: Color(0xFF0A5BE0),
                                          size: 48,
                                        ),
                                        title: Text(
                                          AppLocalizations.of(ctx)!.chatNewMeetingRequiredTitle,
                                          textAlign: TextAlign.center,
                                        ),
                                        content: Text(
                                          AppLocalizations.of(ctx)!.chatNewMeetingAfterBothConfirmedBody,
                                          textAlign: TextAlign.center,
                                        ),
                                        actionsAlignment: MainAxisAlignment.center,
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: const Text('Ahora no'),
                                          ),
                                          ElevatedButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFF0A5BE0),
                                              foregroundColor: Colors.white,
                                            ),
                                            child: const Text('Entendido'),
                                          ),
                                        ],
                                      ),
                                    );

                                    if (!mounted) return;

                                    if (continuar == true) {
                                      _mostrarInterfazEncuentro();
                                    }

                                    return;
                                  }

                                  setState(() {
                                    _usuarioConfirmoCerrarTrato = true;
                                    _mostrarBotonesCerrarTrato = false;
                                    _cerrarTratoForzado = false;
                                    _yoAbriCerrarTrato = false; // 🔥 limpiar
                                    _usuarioDecidioSeguirConversando = false;
                                    if (ambos) {
                                      _esperandoConfirmacionCerrarTrato = false;
                                    } else {
                                      _esperandoConfirmacionCerrarTrato = true;
                                    }
                                  });

                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(ambos
                                            ? AppLocalizations.of(context)!.chatDealClosedWaitingMeeting
                                            : AppLocalizations.of(context)!.chatWaitingDealConfirmation),
                                        backgroundColor: ambos ? Colors.green : Colors.blue,
                                      ),
                                    );
                                  }

                                  await _guardarEstadoBloqueo();
                                  await _cargarMensajes(_conversacionIdActual, forzar: true);
                                }
                              } catch (e, st) {
                                print('>>> 🔴 cerrar-trato EXCEPCIÓN: $e');
                                print('>>> 🔴 STACK: $st');
                              }
                            },
                            child: Container(
                              height: 46,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(26),
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0xFF3B9BFF), Color(0xFF0A5BE0)],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF0A5BE0).withValues(alpha: 0.4),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.check_circle, size: 18, color: Colors.white),
                                    SizedBox(width: 6),
                                    Text(
                                      AppLocalizations.of(context)!.chatConfirmDeal,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // 🔥 BOTÓN "TENGO MÁS PREGUNTAS" CON EL MISMO ESTILO QUE "CONFIRMAR"
                        Expanded(
                          child: GestureDetector(
                            onTap: () async {
                              if (!_otroUsuarioConfirmoCerrarTrato) {
                                setState(() {
                                  _mostrarBotonesCerrarTrato = false;
                                  _cerrarTratoForzado = false;
                                  _yoAbriCerrarTrato = false;
                                  _quiereCerrarTrato = false;
                                });

                                _guardarEstadoBloqueo();
                                return;
                              }

                              setState(() {
                                _mostrarBotonesCerrarTrato = false;
                                _cerrarTratoForzado = false;
                                _yoAbriCerrarTrato = false; // 🔥 limpiar
                                _quiereCerrarTrato = false;
                              });

                              try {
                                final idTokenCancelar = await FirebaseAuth.instance.currentUser?.getIdToken();
                                await http.post(
                                  Uri.parse('https://mimarketplace-production.up.railway.app/api/conversaciones/$_conversacionIdActual/cancelar-cierre-trato'),
                                  headers: {
                                    'Content-Type': 'application/json',
                                    if (idTokenCancelar != null) 'Authorization': 'Bearer $idTokenCancelar',
                                  },
                                );

                                final idTokenReset = await FirebaseAuth.instance.currentUser?.getIdToken();
                                await http.post(
                                  Uri.parse('https://mimarketplace-production.up.railway.app/api/conversaciones/$_conversacionIdActual/reset-seguir-conversando'),
                                  headers: {
                                    'Content-Type': 'application/json',
                                    if (idTokenReset != null) 'Authorization': 'Bearer $idTokenReset',
                                  },
                                );

                                // 🔥 Avisar al otro usuario que quieres seguir conversando
                                // (se envía DESPUÉS del reset, porque el reset borra estos mensajes)
                                final uidSeguir = FirebaseAuth.instance.currentUser?.uid;
                                if (uidSeguir != null) {
                                  final idTokenMsg = await FirebaseAuth.instance.currentUser?.getIdToken();
                                  await http.post(
                                    Uri.parse('https://mimarketplace-production.up.railway.app/api/mensajes'),
                                    headers: {
                                      'Content-Type': 'application/json',
                                      if (idTokenMsg != null) 'Authorization': 'Bearer $idTokenMsg',
                                    },
                                    body: jsonEncode({
                                      'conversacion_id': int.parse(_conversacionIdActual),
                                      'usuario_id': uidSeguir,
                                      'texto': '||SEGUIR_CONVERSANDO||$uidSeguir',
                                    }),
                                  );
                                }

                                // 🔥 Guardar el estado ya sin el recuadro, para que no reaparezca desde la caché
                                _guardarEstadoBloqueo();

                                await _cargarMensajes(_conversacionIdActual);
                              } catch (e) {
                                print('Error al cancelar cierre de trato: $e');
                              }
                            },
                            child: Container(
                              height: 46,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(26),
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0xFF3B9BFF), Color(0xFF0A5BE0)],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF0A5BE0).withValues(alpha: 0.4),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.help_outline, size: 15, color: Colors.white),
                                    SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        AppLocalizations.of(context)!.chatMoreQuestions,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : (!_productoEliminado && _chatBloqueado &&
                    !_viendoMensajesEnTratoCerrado && !_encuentroNoPresentado)
                    ? _buildPantallaTratoCerrado()
                    : _mensajes.isEmpty
                        ? Center(
                            child: Text(
                              AppLocalizations.of(context)!.chatNoMessagesYet,
                              style: TextStyle(color: Colors.grey),
                            ),
                          )
                        : RepaintBoundary(
                            child: ListView.builder(
                            reverse: true,
                        padding: EdgeInsets.only(
                          bottom: (_propuestaEncuentroPendiente || _chatBloqueado)
                              ? MediaQuery.of(context).size.height * 0.25
                              : 30,
                          top: 120,
                        ),
                        itemCount: _mensajes.length,
              itemBuilder: (context, index) {
  final mensaje = _mensajes[_mensajes.length - 1 - index];
  final esMio = mensaje['usuario_id'] == user?.uid;
  final fotoPerfil =
      _cacheFotosPerfil[mensaje['usuario_id']] ??
      mensaje['foto_perfil'] ??
      '';

  // 🔥 VERIFICAR SI ES AUDIO (archivo .m4a)
  final bool esAudio = mensaje['imagen'] != null && 
      mensaje['imagen']!.isNotEmpty && 
      mensaje['imagen']!.endsWith('.m4a');

 

  // 🔥 ARTÍCULO VENDIDO
  if ((mensaje['texto'] ?? '').startsWith('||ARTICULO_VENDIDO||')) {
    final nombreProducto = (mensaje['texto'] ?? '')
        .replaceAll('||ARTICULO_VENDIDO||', '')
        .trim();
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade300, width: 2),
      ),
      child: Row(
        children: [
          const Icon(Icons.sell, color: Colors.red, size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.of(context)!.chatItemSold,
                  style: TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  nombreProducto,
                  style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 🔥 PORTAFOLIO COMPARTIDO
  if (_esPortafolio(mensaje['texto'] ?? '')) {
    final vendedorId = _extraerPortafolioUid(mensaje['texto']!);
    return _buildTarjetaPortafolio(vendedorId);
  }

  // 🔥 PROPUESTA DE ENCUENTRO
  if (_esPropuestaEncuentro(mensaje['texto'] ?? '')) {
    final propuestaId = _extraerPropuestaId(mensaje['texto']!);
    // 🔥 SI YA ESTÁ EN CACHÉ, MOSTRAR DIRECTO SIN FUTUREBUILDER
    if (_cachePropuestas.containsKey(propuestaId)) {
      return _buildTarjetaPropuestaDirecta(_cachePropuestas[propuestaId]!);
    }
    return _buildTarjetaPropuesta(propuestaId);
  }

  // 🔥 ACEPTACIÓN DE ENCUENTRO
  if (_esEncuentroAceptado(mensaje['texto'] ?? '')) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.asset(
          'assets/images/escudo/encuentro_aceptado.png',
          width: double.infinity,
          height: 60,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) => Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFDCFCE7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle, color: Color(0xFF166534), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    AppLocalizations.of(context)!.chatMeetingHasBeenAccepted,
                    style: TextStyle(color: Color(0xFF166534), fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 🔥 RECHAZO / ANULACIÓN DE ENCUENTRO
  // 🚫 No se muestra como mensaje separado. La tarjeta de la propuesta
  // se encarga de mostrar el estado "ANULADA".
  if (_esEncuentroRechazado(mensaje['texto'] ?? '')) {
    return const SizedBox.shrink();
  }
  // 🔥 MENSAJE DE "TRATO CERRADO"
  if ((mensaje['texto'] ?? '').startsWith('||TRATO_CERRADO||')) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.shade200, width: 2),
      ),
      child: Row(
        children: [
          const Icon(Icons.handshake, color: Colors.green, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AppLocalizations.of(context)!.chatDealClosedBothConfirmed,
              style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  // 🔥 MENSAJE DE "CERRAR TRATO" CONFIRMADO POR UNO
  if ((mensaje['texto'] ?? '').startsWith('||CERRAR_TRATO||')) {
    return const SizedBox.shrink(); // No mostrar este mensaje directamente
  }

  // 🔥 MENSAJE DE "AMBOS SIGUEN CONVERSANDO"
  if ((mensaje['texto'] ?? '').startsWith('||AMBOS_SEGUIR_CONVERSANDO||')) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.shade200),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: Colors.green),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AppLocalizations.of(context)!.chatBothContinueTalking,
              style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  // 🔥 MENSAJE "SEGUIR CONVERSANDO": solo lo ve el OTRO usuario.
  // 🔥 Se dibuja UNA SOLA VEZ (el último), no por cada mensaje.
  if ((mensaje['texto'] ?? '').startsWith('||SEGUIR_CONVERSANDO||')) {
    final ultimoSeguirIndex = _mensajes.lastIndexWhere(
      (m) => (m['texto'] ?? '').startsWith('||SEGUIR_CONVERSANDO||'),
    );
    if (index != _mensajes.length - 1 - ultimoSeguirIndex) {
      return const SizedBox.shrink();
    }

    final proponenteId = (mensaje['texto'] ?? '')
        .replaceAll('||SEGUIR_CONVERSANDO||', '')
        .trim();
    final yoPropuse = user?.uid == proponenteId;

    // Quien dio "Seguir conversando" no ve nada
    if (yoPropuse) {
      return const SizedBox.shrink();
    }

    // El otro usuario sí ve el aviso
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.asset(
          'assets/images/escudo/seguir_conversando.png',
          width: double.infinity,
          height: 50,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.chat_bubble_outline, color: Color(0xFF92400E), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    AppLocalizations.of(context)!.chatUserWantsToContinueTalking,
                    style: TextStyle(color: Color(0xFF92400E), fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 🔥 CONFIRMACIÓN DE CALIFICACIÓN (solo la ve el que calificó) 🔥
  if (_esConfirmacionCalificacion(mensaje['texto'] ?? '')) {
    final calificadorId = _extraerCalificadorId(mensaje['texto']!);
    final user = FirebaseAuth.instance.currentUser;

    // 🔥 SOLO MOSTRAR SI YO FUI EL QUE CALIFICÓ
    if (user == null || user.uid != calificadorId) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.shade200),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: Colors.green),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AppLocalizations.of(context)!.chatRatingThankYou,
              style: TextStyle(color: Colors.green),
            ),
          ),
        ],
      ),
    );
  }
  // 🔥 SOLICITUD DE CALIFICACIÓN - SOLO PARA EL COMPRADOR
 // 🔥 PRINT 5: ANTES DEL IF




  // 🔥 SOLICITUD DE CALIFICACIÓN - SOLO PARA EL COMPRADOR
if (_esSolicitudCalificacion(mensaje['texto'] ?? '')) {
  final user = FirebaseAuth.instance.currentUser;
  
  if (user != null && user.uid == _vendedorId) {
    return const SizedBox.shrink();
  }
  
  // 🔥 NO MOSTRAR SI YA CALIFICÓ
  if (_calificacionRealizada) {
    return const SizedBox.shrink();
  }
  
  // 🔥 NO MOSTRAR SI YA NO ESTÁ PENDIENTE
  if (!_calificacionPendiente) {
    return const SizedBox.shrink();
  }
  
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _buildCalificacionButton(),
      Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.blue.shade50,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.blue.shade100),
        ),
        child: Row(
          children: [
            const Icon(Icons.schedule, size: 16, color: Colors.blue),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                AppLocalizations.of(context)!.chatRatingVisibleAfterWeek(widget.otroUsuario),
                style: TextStyle(fontSize: 12, color: Colors.blue.shade800),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
  // 📍 UBICACIÓN COMPARTIDA
  // 🔥 SI EL ESCUDO ESTÁ ACTIVO, OCULTAR LA TARJETA DE UBICACIÓN
  if ((mensaje['texto'] ?? '').startsWith('||UBICACION||') && _iaActiva) {
    return const SizedBox.shrink();
  }
  if ((mensaje['texto'] ?? '').startsWith('||UBICACION||')) {
    final partes = (mensaje['texto'] ?? '')
        .replaceAll('||UBICACION||', '')
        .trim()
        .split(',');
    if (partes.length != 2) return const SizedBox.shrink();
    final latU = partes[0];
    final lngU = partes[1];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Align(
        alignment: esMio ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onTap: () => _mostrarOpcionesNavegacion(latU, lngU),
          child: Container(
            width: 240,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0F2447), Color(0xFF0A5BE0)],
              ),
              border: Border.all(
                color: const Color(0xFF00E676).withValues(alpha: 0.6),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF00E676).withValues(alpha: 0.25),
                  blurRadius: 12,
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF00E676).withValues(alpha: 0.15),
                    border: Border.all(color: const Color(0xFF00E676), width: 1.5),
                  ),
                  child: const Icon(Icons.location_on,
                      color: Color(0xFF00E676), size: 26),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        esMio ? AppLocalizations.of(context)!.chatYouSharedLocation : AppLocalizations.of(context)!.chatLocationShared,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        AppLocalizations.of(context)!.chatTapToOpenMaps,
                        style: TextStyle(color: Color(0xFFBBD7FF), fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.white70),
              ],
            ),
          ),
        ),
      ),
    );
  }

  final textoAvisoSeguridad = mensaje['texto'] ?? '';
  final rechazoEscudo =
      mensaje['usuario_id'] == 'SYSTEM' &&
          textoAvisoSeguridad.startsWith('||ESCUDO_RECHAZADO||');

  if (textoAvisoSeguridad.startsWith('||ENCUENTRO_NO_PRESENTADO||') ||
      rechazoEscudo) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF59E0B), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.sentiment_dissatisfied, color: Color(0xFF92400E), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  AppLocalizations.of(context)!.chatMeetingCouldNotTakePlace,
                  style: TextStyle(
                    color: Color(0xFF92400E),
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            AppLocalizations.of(context)!.chatMeetingNotCompletedExplanation,
            style: const TextStyle(
              color: Color(0xFF78350F),
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  // 🔥 TRATO CANCELADO
  if ((mensaje['texto'] ?? '').startsWith('||TRATO_CANCELADO||')) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.shade300, width: 2),
      ),
      child: Row(
        children: [
          const Icon(Icons.event_busy, color: Colors.orange, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AppLocalizations.of(context)!.chatMeetingCancelledChatReopened,
              style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  // 🔥 MENSAJE NORMAL CON MENÚ
  final mensajeId = mensaje['id'] ?? '';
  final mensajeTexto = mensaje['texto'] ?? '';

  return GestureDetector(
    onTap: () {
      // 🔥 Primero: mostrar el borde rojo
      setState(() {
        if (_mensajeSeleccionadoId == mensajeId) {
          _mensajeSeleccionadoId = null;
        } else {
          _mensajeSeleccionadoId = mensajeId;
        }
      });
      // 🔥 Segundo: abrir el menú automáticamente (con un pequeño delay para que se vea el borde)
      Future.delayed(const Duration(milliseconds: 200), () {
        if (mounted) {
          _mostrarMenuMensaje(context, mensajeId, mensajeTexto);
        }
      });
    },
    onLongPress: () {
      // 🔥 Si presiona largo, también mostrar borde y menú
      setState(() {
        _mensajeSeleccionadoId = mensajeId;
      });
      _mostrarMenuMensaje(context, mensajeId, mensajeTexto);
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisAlignment: esMio ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!esMio)
            CircleAvatar(
              radius: 16,
              backgroundColor: Colors.grey.shade200,
              child: ClipOval(
                child: fotoPerfil.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl:
                            'https://mimarketplace-production.up.railway.app$fotoPerfil',
                        width: 32,
                        height: 32,
                        fit: BoxFit.cover,
                        placeholder: (_, _) =>
                            const Icon(Icons.person, size: 16),
                        errorWidget: (_, _, _) =>
                            const Icon(Icons.person, size: 16),
                      )
                    : const Icon(Icons.person, size: 16),
              ),
            ),
          if (!esMio) const SizedBox(width: 8),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: esMio ? const Color(0xFF3B82F6) : Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: esMio ? const Radius.circular(16) : const Radius.circular(4),
                  bottomRight: esMio ? const Radius.circular(4) : const Radius.circular(16),
                ),
                border: _mensajeSeleccionadoId == mensajeId
                    ? Border.all(color: Colors.orange.shade700, width: 3)
                    : null,
                boxShadow: esMio ? [] : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 🔥 SI ES AUDIO, MOSTRAR REPRODUCTOR
                  if (esAudio) ...[
                    _buildAudioMessage(
                      mensajeId: mensaje['id']!,
                      audioUrl: 'https://mimarketplace-production.up.railway.app${mensaje['imagen']}',
                      esMio: esMio,
                    ),
                    const SizedBox(height: 4),
                  ],
                  // 🔥 SI ES IMAGEN (NO AUDIO)
                  if (mensaje['imagen'] != null && 
                      mensaje['imagen']!.isNotEmpty && 
                      !mensaje['imagen']!.endsWith('.m4a'))
                    GestureDetector(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => ImageViewerScreen(
                              imageUrl:
                                  'https://mimarketplace-production.up.railway.app/api/chat/imagen/${mensaje['imagen']!.split('/').last}',
                            ),
                          ),
                        );
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: FutureBuilder<String?>(
                            future: _tokenImagenesFuture,
                            builder: (context, snapshot) {
                              if (snapshot.connectionState != ConnectionState.done) {
                                return const SizedBox(
                                  width: 200,
                                  height: 200,
                                  child: Center(child: CircularProgressIndicator()),
                                );
                              }

                              final token = snapshot.data;
                              if (token == null || token.isEmpty) {
                                return const Icon(Icons.lock, size: 50);
                              }

                              final rutaOriginal = mensaje['imagen']!;
                              final nombreArchivo = rutaOriginal.split('/').last;
                              final urlPrivada =
                                  'https://mimarketplace-production.up.railway.app/api/chat/imagen/$nombreArchivo';

                              return CachedNetworkImage(
                                imageUrl: urlPrivada,
                                httpHeaders: {
                                  'Authorization': 'Bearer $token',
                                },
                            width: 200,
                            height: 200,
                            fit: BoxFit.cover,
                            placeholder: (_, _) => Container(
                              width: 200,
                              height: 200,
                              color: Colors.grey.shade200,
                              child: const Center(
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ),
                            errorWidget: (_, _, _) => Container(
                              width: 200,
                              height: 200,
                              color: Colors.grey.shade200,
                              child: const Icon(Icons.broken_image, size: 50),
                            ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  // 🔥 TEXTO DEL MENSAJE (CON TACHADO)
                  if (mensaje['texto'] != null && mensaje['texto']!.isNotEmpty)
                    Text(
                      textoMensajeRevision(
                        AppLocalizations.of(context)!,
                        mensajeTexto,
                        mensaje['usuario_id'],
                        widget.otroUsuarioId,
                      ),
                      style: TextStyle(
                        color: esMio ? Colors.white : Colors.black,
                        decoration: _mensajesTachados.contains(int.tryParse(mensajeId))
                            ? TextDecoration.lineThrough
                            : TextDecoration.none,
                        decorationColor: esMio ? Colors.white : Colors.black,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    mensaje['hora']!,
                    style: TextStyle(
                      fontSize: 10,
                      color: esMio ? Colors.white70 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (esMio) const SizedBox(width: 32),
        ],
      ),
    ),
  );
},
                      ),
          ),
                ),





         // 🔥 BOTÓN DE CALIFICACIÓN ELIMINADO - AHORA SOLO APARECE EN EL LISTVIEW
              // 🔥 BOTÓN DE CALIFICACIÓN ELIMINADO - AHORA SOLO APARECE EN EL LISTVIEW
         // 🔥 Mostrar el recuadro desde caché sin habilitar el input.
         if (_productoEliminado)
           const SafeArea(
             top: false,
             child: Padding(
               padding: EdgeInsets.all(12),
               child: Text('Publicación eliminada · Chat de solo lectura'),
             ),
           )
         else if (!_chatBloqueado &&
             !_consentimientoGrabacionPendiente &&
             (
               _esperaCerrarTratoCache ||
               (_usuarioConfirmoCerrarTrato &&
                !_otroUsuarioConfirmoCerrarTrato &&
                !_usuarioDecidioSeguirConversando) ||
               (_esperandoRespuestaOtro &&
                !_mostrarBotonesConfirmar) ||
               ((_estadoCargado || _inputLibreCache) &&
                !_propuestaEncuentroPendiente &&
                !_esperandoRespuestaOtro &&
                !_esperandoConfirmacionCerrarTrato &&
                (!_mostrarBotonesCerrarTrato ||
                 _usuarioConfirmoCerrarTrato))
             ))
  SafeArea(
  top: false,
  bottom: true,
  child: Container(
  margin: const EdgeInsets.only(left: 12, right: 12, bottom: 12, top: 8),
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(34),
    boxShadow: [
      BoxShadow(
        color: const Color(0xFF0A5BE0).withValues(alpha: 0.18),
        blurRadius: 18,
        offset: const Offset(0, 4),
      ),
    ],
    border: Border.all(color: const Color(0xFFE3EEFF)),
  ),
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [


      // 🔥 CARTEL: YO CONFIRMÉ CERRAR TRATO, ESPERANDO AL OTRO
      if ((_esperaCerrarTratoCache ||
          (_usuarioConfirmoCerrarTrato &&
           !_otroUsuarioConfirmoCerrarTrato &&
           !_usuarioDecidioSeguirConversando)) &&
          !_chatBloqueado)
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.blue.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.blue.shade200),
          ),
          child: Row(
            children: [
              const Icon(Icons.hourglass_top, color: Colors.blue),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  AppLocalizations.of(context)!.chatConfirmedDealWaitingResponse,
                  style: TextStyle(color: Colors.blue, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      // 🔥 MENSAJE DE ESPERA - CONFIRMÉ CERRAR TRATO
      if (_esperandoRespuestaOtro && !_mostrarBotonesConfirmar)
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.orange.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.orange.shade200),
          ),
          child: Row(
            children: [
              const Icon(Icons.hourglass_top, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  AppLocalizations.of(context)!.chatWaitingOtherDecision,
                  style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),

      // 🔥 INPUT (solo si NO hay botones de cerrar trato ni espera)
      // 🔥 El input se muestra si NO hay modal de decisión pendiente
      if ((_estadoCargado || _inputLibreCache) &&
          !_esperaCerrarTratoCache &&
          !_propuestaEncuentroPendiente &&
          ((!_esperandoRespuestaOtro &&
           (!_mostrarBotonesCerrarTrato || _usuarioConfirmoCerrarTrato) &&
           !_esperandoConfirmacionCerrarTrato) || _chatBloqueado))
      Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
           // 🔥 BOTÓN DE GRABACIÓN CON PRESIÓN LARGA Y DESLIZAR PARA CANCELAR
           // 🔥 BOTÓN DE GRABACIÓN CON ANIMACIÓN (CRECE AL GRABAR)
            // 🔥 BOTÓN DE GRABACIÓN CON PRESIÓN LARGA (VERSIÓN SIMPLE)
          // 🔥 BOTÓN DE GRABACIÓN - DESLIZAR FUERA = CANCELAR CON SNACKBAR
      // 🔥 CHAT BLOQUEADO POR ENCUENTRO CONFIRMADO
      if (_chatBloqueado && !_isRecording)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                (_escudoOtroRechazo || _encuentroNoPresentado) ? Icons.gpp_bad : Icons.lock,
                color: Colors.red,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _encuentroNoPresentado
                      ? AppLocalizations.of(context)!.chatMeetingNotHeld
                      : _escudoOtroRechazo
                          ? AppLocalizations.of(context)!.chatClosedShieldRejected
                          : AppLocalizations.of(context)!.chatLockedForMeeting,
                  style: const TextStyle(color: Colors.red, fontSize: 13),
                ),
              ),
            ],
          ),
        )

      // 🔥 BLOQUEAR TODO EL INPUT SI HAY PROPUESTA PENDIENTE
      else if (_propuestaEncuentroPendiente && !_isRecording)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.hourglass_top, color: Colors.orange, size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  AppLocalizations.of(context)!.chatMeetingProposalPendingWrite,
                  style: TextStyle(color: Colors.orange, fontSize: 13),
                ),
              ),
            ],
          ),
        )
      else ...[
        BotonGrabacion(
          buttonKey: _audioButtonKey,
          isRecording: _isRecording,
          recordingTime: _recordingTime,
          mostrarMensajeCancelar: _mostrarMensajeCancelar,
          onStart: () async {
            if (!_estadoCargado && !_inputLibreCache) return;

            if (_chatBloqueado ||
                _propuestaEncuentroPendiente ||
                _consentimientoGrabacionPendiente) {
              return;
            }

            await _startRecording();
          },
          onStop: _stopRecordingAndSend,
          onCancel: _cancelRecording,
          onDragChange: (mostrar) {
            if (_mostrarMensajeCancelar != mostrar) {
              setState(() {
                _mostrarMensajeCancelar = mostrar;
              });
            }
          },
        ),
        // 🔥 OCULTAR BOTÓN DE IMAGEN SI ESTÁ GRABANDO
        if (!_isRecording) ...[
          // 🖼️ Botón imagen (círculo gris claro)
          GestureDetector(
            onTap: (_enviandoImagen || !_estadoCargado)
                ? null
                : _mostrarOpcionesImagen,
            child: Container(
              width: 44,
              height: 44,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFF1F5FB),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Icon(Icons.image, color: Color(0xFF4B5563), size: 24),
            ),
          ),
          // ✏️ Campo de texto que arranca en 1 línea y crece hasta 5 (como WhatsApp)
          Expanded(
            child: Container(
              constraints: const BoxConstraints(
                minHeight: 40,
                maxHeight: 120,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F9FC),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: const Color(0xFFE3EAF5)),
              ),
              child: TextField(
                enabled: _estadoCargado || _inputLibreCache,
                controller: _controller,
                minLines: 1,
                maxLines: 5,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                style: const TextStyle(fontSize: 15, height: 1.2),
                decoration: InputDecoration(
                  hintText: AppLocalizations.of(context)!.chatWriteMessage,
                  hintStyle: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 15),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                onSubmitted: (_) {},
              ),
            ),
          ),
          // ➤ Botón enviar (círculo azul con degradado)
          GestureDetector(
            onTap: (_enviandoImagen || !_estadoCargado)
                ? null
                : _enviarMensaje,
            child: Container(
              width: 48,
              height: 48,
              margin: const EdgeInsets.only(left: 8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF3B9BFF), Color(0xFF0A5BE0)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0A5BE0).withValues(alpha: 0.4),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: _enviandoImagen
                  ? const Padding(
                      padding: EdgeInsets.all(13),
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send, color: Colors.white, size: 24),
            ),
          ),
        ] else ...[
          // 🔥 MIENTRAS GRABAS: círculo oscilante + texto + tiempo
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 50, right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _oscilacionAnim,
                    builder: (context, child) {
                      final t = _oscilacionAnim.value;
                      final distanciaAlCentro = (t - 0.5).abs() * 2;
                      final tamano = 6.0 + (distanciaAlCentro * 8.0);

                      return Container(
                        width: 120,
                        height: 20,
                        alignment: Alignment.center,
                        child: Align(
                          alignment: Alignment(-1.0 + (t * 2.0), 0.0),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 80),
                            width: tamano,
                            height: tamano,
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.6),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 4),
                  Text(
                    AppLocalizations.of(context)!.chatRecordingSlideToCancel,
                    style: TextStyle(
                      color: Colors.red,
                      fontSize: 13,
                      fontStyle: FontStyle.italic,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _recordingTime,
                    style: const TextStyle(
                      color: Colors.red,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (_mostrarMensajeCancelar)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.delete_outline,
                              color: Colors.green, size: 16),
                          const SizedBox(width: 4),
                          Text(
                            AppLocalizations.of(context)!.chatReleaseToCancel,
                            style: TextStyle(
                              color: Colors.green,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
        ],
      ),
    ],
  ),
),
  ),
        ],
      ),
    );
  }


  // ============================================================
  // 🔥 GRABACIÓN DE VOZ POR SEGURIDAD
  // ============================================================

  Future<Map<String, dynamic>> obtenerEstadoGrabacion(String conversacionId) async {
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    final r = await http.get(
      Uri.parse('https://mimarketplace-production.up.railway.app/api/grabacion/estado/$conversacionId'),
      headers: {
        if (idToken != null) 'Authorization': 'Bearer $idToken',
      },
    );
    if (r.statusCode != 200) throw Exception('Error ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> responderConsentimiento(String conversacionId, bool acepta) async {
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    final r = await http.post(
      Uri.parse('https://mimarketplace-production.up.railway.app/api/grabacion/consentimiento'),
      headers: {
        'Content-Type': 'application/json',
        if (idToken != null) 'Authorization': 'Bearer $idToken',
      },
      body: jsonEncode({
        'conversacion_id': int.parse(conversacionId),
        'acepta': acepta,
      }),
    );
    if (r.statusCode != 200) throw Exception('Error ${r.statusCode}: ${r.body}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  // 🔥 Lee fecha_encuentro de la DB (ya viene en la respuesta), calcula el
  // cierre (+20 min) y:
  //   - Si ya pasó → cierra la ventana YA (caso "volví a entrar horas después")
  //   - Si falta   → programa UN solo Timer que dispara exacto al cierre
  void _programarCierreVentana(String fechaEncuentroStr) {
    _timerCierreVentana?.cancel();

    DateTime? fecha;
    try {
      fecha = DateTime.parse(fechaEncuentroStr.replaceAll('Z', ''));
    } catch (e) {
      debugPrint('>>> ⏰ fecha_encuentro inválida: $fechaEncuentroStr');
      return;
    }

    final cierre = fecha.add(const Duration(minutes: 20));
    final restante = cierre.difference(DateTime.now());

    if (restante <= Duration.zero) {
      debugPrint('>>> ⏰ Ventana ya cerrada al entrar, actuando de inmediato');
      _cerrarVentanaGrabacion();
      return;
    }

    debugPrint('>>> ⏰ Cierre programado en ${restante.inSeconds}s');
    _timerCierreVentana = Timer(restante, () {
      debugPrint('>>> ⏰ Timer de cierre disparado');
      _cerrarVentanaGrabacion();
    });
  }

  Future<void> _cerrarVentanaGrabacion() async {
    if (!mounted) return;

    await _detenerGrabacionDeChunks();
    if (!mounted) return;

    if (_grabacionHabilitada) {
      setState(() => _grabacionHabilitada = false);
    }

    await _cargarEstadoEscudo();
    debugPrint('>>> ⏰ Ventana de grabación cerrada');
  }

  Future<void> _verificarConsentimientoGrabacion() async {
    const grabacionActiva = false; // 🔥 Grabación de voz DESACTIVADA
    if (!grabacionActiva) return;
    if (_conversacionIdActual.isEmpty) return;
    try {
      final estado = await obtenerEstadoGrabacion(_conversacionIdActual);
      if (!mounted) return;

      setState(() {
        _grabacionHabilitada = estado['grabacion_habilitada'] == true;
        _grabacionBloqueadaPorRechazo = estado['bloqueada_por_rechazo'] == true;
        _consentimientoGrabacionPendiente = estado['necesita_responder'] == true;
        _encuentroCanceladoPorRechazo = estado['encuentro_cancelado'] == true;

        if (_grabacionBloqueadaPorRechazo || _encuentroCanceladoPorRechazo) {
          _chatBloqueado = true;
        }
      });

      if (_grabacionBloqueadaPorRechazo || _encuentroCanceladoPorRechazo) {
        await _detenerGrabacionDeChunks();
      }

      // 🔥 Si ya pasó la ventana de 20 min → no grabar
      if (estado['ventana_cerrada'] == true) {
        await _detenerGrabacionDeChunks();
        // 🔥 Volver el escudo al estado "sin activar"
        await _cargarEstadoEscudo();
        if (mounted) setState(() {});
        debugPrint('>>> ⏰ Ventana de grabación cerrada, no se arranca');
        return;
      }

      if (_grabacionHabilitada && !_chatBloqueado) {
        // 🔥 DESACTIVADO: no grabar automáticamente
        // _iniciarGrabacionDeChunks();
      }

      if (_consentimientoGrabacionPendiente &&
          !_modalConsentimientoMostrado &&
          !_grabacionBloqueadaPorRechazo &&
          !_chatBloqueado &&
          mounted) {
        _modalConsentimientoMostrado = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _mostrarModalConsentimientoGrabacion();
        });
      }
    } catch (e) {
      debugPrint('Error al verificar consentimiento: $e');
    }
  }

  Future<void> _confirmarRechazoGrabacion(BuildContext dialogCtx) async {
    final seguro = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Colors.red, size: 28),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                AppLocalizations.of(context)!.chatCancelMeetingQuestion,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          AppLocalizations.of(context)!.chatRecordingRejectionWarning,
          style: const TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppLocalizations.of(context)!.chatGoBack),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: Text(AppLocalizations.of(context)!.chatYesCancelMeeting),
          ),
        ],
      ),
    );

    if (seguro == true && dialogCtx.mounted) {
      Navigator.pop(dialogCtx, false);
    }
  }

  Future<void> _mostrarModalConsentimientoGrabacion() async {
    final acepta = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.75),
      builder: (ctx) => WillPopScope(
        onWillPop: () async => false,
        child: Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0A3D91), Color(0xFF0A5BE0), Color(0xFF1E9BF0)],
              ),
              border: Border.all(color: Colors.black, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.5),
                  blurRadius: 30,
                  spreadRadius: 2,
                ),
              ],
            ),
            padding: const EdgeInsets.all(22),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.red.withValues(alpha: 0.2),
                      border: Border.all(color: Colors.redAccent, width: 2),
                    ),
                    child: const Icon(Icons.mic, color: Colors.redAccent, size: 42),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    AppLocalizations.of(context)!.chatSecurityVoiceRecording,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                    ),
                    child: Text(
                      AppLocalizations.of(context)!.chatSecurityRecordingConsentBody,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _confirmarRechazoGrabacion(ctx),
                          icon: const Icon(Icons.close, color: Colors.redAccent, size: 18),
                          label: Text(
                            AppLocalizations.of(context)!.chatRejectAndCancel,
                            style: const TextStyle(
                              color: Colors.redAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(50),
                            side: BorderSide(
                              color: Colors.redAccent.withValues(alpha: 0.6),
                              width: 1.5,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(26),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => Navigator.pop(ctx, true),
                          icon: const Icon(Icons.check, color: Colors.white, size: 18),
                          label: Text(
                            AppLocalizations.of(context)!.chatAcceptAndContinue,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF22C55E),
                            minimumSize: const Size.fromHeight(50),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(26),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (acepta == null) return;

    try {
      final r = await responderConsentimiento(_conversacionIdActual, acepta);
      if (!mounted) return;

      setState(() {
        _grabacionHabilitada = r['grabacion_habilitada'] == true;
        _grabacionBloqueadaPorRechazo = r['bloqueada_por_rechazo'] == true;
        _consentimientoGrabacionPendiente = false;
        if (r['encuentro_cancelado'] == true) {
          _chatBloqueado = true;
          _encuentroCanceladoPorRechazo = true;
        }
      });

      if (r['encuentro_cancelado'] == true) {
        await _detenerGrabacionDeChunks();
        _cachePropuestas.clear();
        await _guardarPropuestasEnCache();
        await _cargarMensajes(_conversacionIdActual, forzar: true);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.chatRecordingRejectedMeetingCancelled,
              ),
              backgroundColor: Colors.red,
              duration: Duration(seconds: 5),
            ),
          );
        }
      } else if (acepta) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              r['grabacion_habilitada'] == true
                  ? AppLocalizations.of(context)!.chatRecordingEnabledBothAccepted
                  : AppLocalizations.of(context)!.chatRecordingAcceptedWaitingOther,
            ),
            backgroundColor: r['grabacion_habilitada'] == true
                ? Colors.green
                : Colors.blue,
          ),
        );
        if (r['grabacion_habilitada'] == true) {
          // 🔥 DESACTIVADO: no grabar automáticamente
          // _iniciarGrabacionDeChunks();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.chatMeetingCancelError(e.toString())), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _iniciarGrabacionDeChunks() async {
    if (_grabandoChunks || !_grabacionHabilitada) return;

    final permiso = await Permission.microphone.request();
    if (permiso != PermissionStatus.granted) {
      debugPrint('>>> 🎙️ Permiso de micrófono denegado');
      return;
    }

    try {
      _recorderConsentimiento ??= FlutterSoundRecorder();
      await _recorderConsentimiento!.openRecorder();

      _chunkNumero = 0;
      _grabandoChunks = true;
      _iniciarSiguienteChunk();

      debugPrint('>>> 🎙️ Grabación de chunks INICIADA');
    } catch (e) {
      debugPrint('Error al iniciar chunks: $e');
    }
  }

  void _iniciarSiguienteChunk() {
    if (!_grabandoChunks) return;

    _chunkNumero++;
    _chunkInicio = DateTime.now();
    _chunkPathActual =
        'grabacion_${DateTime.now().millisecondsSinceEpoch}_$_chunkNumero.m4a';

    _recorderConsentimiento!
        .startRecorder(
      toFile: _chunkPathActual,
      codec: Codec.aacMP4,
      bitRate: 32000,
      sampleRate: 22050,
    )
        .then((_) {
      _timerChunks = Timer(const Duration(seconds: 10), () async {
        await _detenerYEnviarChunk();
        if (_grabandoChunks) _iniciarSiguienteChunk();
      });
    }).catchError((e) {
      debugPrint('Error iniciando chunk $_chunkNumero: $e');
    });
  }

  Future<void> _detenerYEnviarChunk() async {
    final duracion = _chunkInicio != null
        ? DateTime.now().difference(_chunkInicio!).inMilliseconds
        : 10000;
    _timerChunks?.cancel();

    try {
      final resultPath = await _recorderConsentimiento?.stopRecorder();
      if (resultPath == null || resultPath.isEmpty) return;

      final f = File(resultPath);
      if (await f.exists() && await f.length() > 1024) {
        await _subirChunk(resultPath, duracion);
      }
      try {
        await f.delete();
      } catch (_) {}
    } catch (e) {
      debugPrint('Error cerrando chunk: $e');
    }
  }

  Future<void> _subirChunk(String audioPath, int duracionMs) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await user.getIdToken();
      final request = http.MultipartRequest(
        'POST',
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/grabacion/chunk'),
      );
      if (idToken != null) {
        request.headers['Authorization'] = 'Bearer $idToken';
      }
      request.fields['conversacion_id'] = _conversacionIdActual;
      request.fields['usuario_id'] = user.uid;
      request.fields['chunk_numero'] = _chunkNumero.toString();
      request.fields['duracion_ms'] = duracionMs.toString();
      request.files.add(await http.MultipartFile.fromPath('audio', audioPath));

      final response = await request.send();
      debugPrint('>>> 🎙️ Chunk $_chunkNumero subido: ${response.statusCode}');
    } catch (e) {
      debugPrint('Error subiendo chunk: $e');
    }
  }

  Future<void> _detenerGrabacionDeChunks() async {
    if (!_grabandoChunks) return;
    _grabandoChunks = false;
    _timerChunks?.cancel();
    await _detenerYEnviarChunk();
    await _recorderConsentimiento?.closeRecorder();
    _recorderConsentimiento = null;
    debugPrint('>>> 🎙️ Grabación de chunks DETENIDA');
  }

  Widget _buildPantallaRechazoGrabacion() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            'assets/icon/icon.png',
            width: 72,
            height: 72,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) =>
                const Icon(Icons.mic_off, size: 72, color: Colors.red),
          ),
          const SizedBox(height: 16),
          Text(
            AppLocalizations.of(context)!.chatRecordingMeetingCancelledTitle,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0A3D91),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            AppLocalizations.of(context)!.chatRecordingMeetingCancelledReason,
            style: TextStyle(fontSize: 14, color: Colors.grey),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.red.shade200),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: Colors.red, size: 22),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    AppLocalizations.of(context)!.chatRecordingMandatoryExplanation,
                    style: TextStyle(fontSize: 12, color: Color(0xFF7F1D1D)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                setState(() => _viendoMensajesEnTratoCerrado = true);
              },
              icon: const Icon(Icons.chat_bubble_outline, size: 22),
              label: Text(
                AppLocalizations.of(context)!.chatViewChatMessages,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0A5BE0),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// 🌊 Recorte con ola para la parte baja del app bar
class _OlaAppBarClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    // 🔥 Ola más baja: recorta menos, deja más espacio abajo
    path.lineTo(0, size.height - 6);
    path.quadraticBezierTo(
        size.width * 0.25, size.height - 26, size.width * 0.5, size.height - 10);
    path.quadraticBezierTo(
        size.width * 0.78, size.height + 2, size.width, size.height - 14);
    path.lineTo(size.width, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

// ✨ (Eliminado: BordePunteadoAnimado reemplazado por _GlowNeonCeleste)

// ✨ Glow celeste neón que crece y decrece alrededor del widget
class _GlowNeonCeleste extends StatelessWidget {
  final AnimationController controller;
  final Widget child;

  const _GlowNeonCeleste({
    required this.controller,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        // 🔥 Pulso 0..1 que sube y baja suavemente
        final pulso = (math.sin(controller.value * 2 * math.pi) + 1) / 2;

        // 🔥 El glow crece y decrece
        final blur = 10.0 + pulso * 18.0;      // 10 → 28
        final spread = 1.0 + pulso * 5.0;      // 1 → 6
        final opacity = 0.35 + pulso * 0.45;   // 0.35 → 0.80

        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              // Glow exterior fino, celeste del AppBar
              BoxShadow(
                color: const Color.fromARGB(255, 56, 111, 222).withValues(alpha: opacity * 0.80),
                blurRadius: blur * 0.20,
                spreadRadius: spread * 0.06,
              ),
              // Núcleo del neón (celeste claro del AppBar)
              BoxShadow(
                color: const Color.fromARGB(255, 65, 108, 196).withValues(alpha: opacity * 0.60),
                blurRadius: blur * 0.10,
                spreadRadius: spread * 0.02,
              ),
            ],
          ),
          child: child,
        );
      },
      child: child,
    );
  }
}