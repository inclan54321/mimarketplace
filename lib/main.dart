import 'package:flutter/material.dart';
import 'l10n/generated/app_localizations.dart';
import 'package:flutter/services.dart';

import 'package:firebase_core/firebase_core.dart';
// 👈 Agregar para usar kDebugMode
import 'services/notification_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/splash_screen.dart';
import 'screens/home_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/sell_screen.dart';
import 'screens/chat_list_screen.dart';
import 'screens/register_screen.dart';
import 'screens/alertas_screen.dart';
import 'package:flutter_phoenix/flutter_phoenix.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:uuid/uuid.dart';
import 'screens/pantalla_verificacion_encuentro.dart';
import 'screens/pantalla_verificar_identidad_otro.dart';
import 'package:currency_sdk/currency_sdk.dart';

final CurrencyClient currencyClient = CurrencyClient();

// 🔥 HANDLER PARA MENSAJES EN SEGUNDO PLANO
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  print('>>> 📨 MENSAJE EN SEGUNDO PLANO: ${message.notification?.title}');

  // 🔥 Si es una llamada de verificación, mostrar CallKit aunque la app esté cerrada
  if (message.data['tipo'] == 'llamada_verificacion') {
    await _mostrarLlamadaCallkit(message.data);
  }
}

// 🔥 Mostrar pantalla de llamada entrante (CallKit)
Future<void> _mostrarLlamadaCallkit(Map<String, dynamic> data) async {
  final encuentroId = data['encuentro_id']?.toString() ?? '0';
  final params = CallKitParams(
    id: const Uuid().v4(),
    nameCaller: data['caller_name']?.toString() ?? 'Verificación de identidad',
    appName: 'MiMarketplace',
    type: 0,
    duration: 30000,
    callingNotification: const NotificationParams(showNotification: false),
    extra: {
      'encuentro_id': encuentroId,
      'caller_name': data['caller_name']?.toString() ?? '',
    },
    android: const AndroidParams(
      isCustomNotification: true,
      isShowLogo: true,
      logoUrl: 'assets/icon/icon.png',
      ringtonePath: 'system_ringtone_default',
      backgroundColor: '#0A5BE0',
      actionColor: '#22C55E',
      textAccept: 'Aceptar',
      textDecline: 'Rechazar',
    ),
  );
  await FlutterCallkitIncoming.showCallkitIncoming(params);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 🔥 BLOQUEAR ROTACIÓN HORIZONTAL
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // 🔥 Inicializar SDK de monedas (tipos de cambio)
  try {
    await currencyClient.initialize();
    debugPrint('>>> 💱 currency_sdk inicializado OK');
  } catch (e) {
    debugPrint('>>> ❌ Error inicializando currency_sdk: $e');
  }


  
  // 🔥 Inicializar Firebase
  await Firebase.initializeApp();



  // 🔥 Estos NO se esperan: corren en segundo plano para que el splash salga al instante
  MobileAds.instance.initialize();

  // 🔥 REGISTRAR HANDLER DE MENSAJES EN SEGUNDO PLANO
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  // 🔥 INICIALIZAR NOTIFICACIONES (sin bloquear el arranque)
  NotificationService.init();

  // 🔥 Pedir permiso de full-screen intent (Android 14+), sin bloquear
  FlutterCallkitIncoming.requestFullIntentPermission();

  // 🔥 Escuchar cuando el usuario acepta la llamada
  FlutterCallkitIncoming.onEvent.listen((event) async {
    if (event == null) return;

    // 🔥 LIBERAR AUDIO AL COLGAR O RECHAZAR
    if (event is CallEventActionCallEnded || event is CallEventActionCallDecline) {
      // Forzar la liberación del audio focus de Android
      try {
        await FlutterCallkitIncoming.endAllCalls();
      } catch (e) {
        debugPrint('Error liberando audio CallKit: $e');
      }
      return;
    }

    if (event is CallEventActionCallAccept) {
      final extra = event.callKitParams.extra;
      final encuentroId =
          int.tryParse(extra?['encuentro_id']?.toString() ?? '0') ?? 0;
      if (encuentroId > 0) {
        final callerName = extra?['caller_name']?.toString() ?? '';
        if (callerName.contains('Verificar identidad del otro')) {
          NotificationService.navigatorKey.currentState?.push(
            MaterialPageRoute(
              builder: (_) => PantallaVerificarIdentidadOtro(encuentroId: encuentroId),
            ),
          );
        } else {
          NotificationService.navigatorKey.currentState?.push(
            MaterialPageRoute(
              builder: (_) => PantallaVerificacionEncuentro(encuentroId: encuentroId),
            ),
          );
        }
      }
    }
  });

  runApp(
    Phoenix(
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: NotificationService.navigatorKey,
      title: 'Mi Marketplace',
      theme: ThemeData(primarySwatch: Colors.blue),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      initialRoute: '/',
      routes: {
        '/': (context) => const SplashScreen(),
        '/auth': (context) => const AuthGate(),
      },
      debugShowCheckedModeBanner: false,
    );
  }
}

// ============ CONTROL DE AUTENTICACIÓN ============
class AuthGate extends StatelessWidget {
  final int initialIndex;
  const AuthGate({super.key, this.initialIndex = 0});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return MainScreen(initialIndex: initialIndex);
        } else {
          return const LoginScreen();
        }
      },
    );
  }
}

// ============ PANTALLA DE LOGIN ============
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isLoading = false;

  Future<void> _login() async {
    setState(() => _isLoading = true);
    try {
      final userCredential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );
      
      // 🔥 GUARDAR FCM TOKEN DESPUÉS DE INICIAR SESIÓN
      if (userCredential.user != null) {
        await NotificationService.guardarToken(userCredential.user!.uid);
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: ${e.message}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _resetPassword() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Escribí tu correo primero'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Te enviamos un correo a $email para restablecer tu contraseña'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: ${e.message}'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _loginWithGoogle() async {
    setState(() => _isLoading = true);
    try {
      // 🔥 google_sign_in 7.x: se usa la instancia y se inicializa antes
      final GoogleSignIn googleSignIn = GoogleSignIn.instance;
      await googleSignIn.initialize();
      
      final GoogleSignInAccount googleUser = await googleSignIn.authenticate();
      
      final auth = googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        idToken: auth.idToken,
      );
      
      final userCredential = await FirebaseAuth.instance.signInWithCredential(credential);
      
      // 🔥 GUARDAR FCM TOKEN DESPUÉS DE INICIAR SESIÓN CON GOOGLE
      if (userCredential.user != null) {
        await NotificationService.guardarToken(userCredential.user!.uid);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.iniciarSesion),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            const SizedBox(height: 40),
            Image.asset(
              'assets/icon/icon.png',
              width: 180,
              height: 180,
            ),
            const SizedBox(height: 30),
            TextField(
              controller: _emailController,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context)!.correoElectronico,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              ),
              keyboardType: TextInputType.emailAddress,
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _passwordController,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context)!.contrasena,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              ),
              obscureText: true,
              style: const TextStyle(fontSize: 18),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _resetPassword,
                child: const Text('¿Olvidaste tu contraseña?'),
              ),
            ),
            const SizedBox(height: 10),
            _isLoading
                ? const CircularProgressIndicator()
                : Column(
                    children: [
                      ElevatedButton(
                        onPressed: _login,
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 60),
                          textStyle: const TextStyle(fontSize: 20),
                          backgroundColor: Colors.blue,
                          foregroundColor: Colors.white,
                        ),
                        child: Text(AppLocalizations.of(context)!.iniciarSesion),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _loginWithGoogle,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 55),
                          side: const BorderSide(color: Colors.grey),
                          textStyle: const TextStyle(fontSize: 18),
                          foregroundColor: Colors.black87,
                        ),
                       icon: const Icon(
  Icons.g_mobiledata,
  size: 28,
  color: Colors.blue,
),
                        label: Text(AppLocalizations.of(context)!.continuarConGoogle),
                      ),
                    ],
                  ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const RegisterScreen()),
                );
              },
              style: TextButton.styleFrom(
                textStyle: const TextStyle(fontSize: 16),
              ),
              child: Text(AppLocalizations.of(context)!.noTienesCuenta),
            ),
          ],
        ),
      ),
    );
  }
}

// ============ MENÚ PRINCIPAL ============
class MainScreen extends StatefulWidget {
  final int initialIndex;
  const MainScreen({super.key, this.initialIndex = 0});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen>
    with WidgetsBindingObserver {
  bool _sincronizandoCacheChats = false;
  late int _selectedIndex;
  final Set<int> _pestanasVisitadas = {};
  bool _hayAlertasNuevas = false; // 🔥 NUEVO
  bool _hayMensajesNuevos = false; // 🔥 NUEVO

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex;
    _pestanasVisitadas.add(_selectedIndex);
    _verificarAlertasNuevas();
    _verificarMensajesNuevos();
    _escucharNotificaciones();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_sincronizarCacheChatsPendientes());

    // 🔥 GUARDAR FCM TOKEN CADA VEZ QUE SE ABRE LA APP
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      NotificationService.guardarToken(user.uid);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_sincronizarCacheChatsPendientes());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _suscripcionAvisosEnPantalla?.cancel();
    _quitarRecuadroAviso();
    unawaited(_sonidoAvisos.dispose());
    super.dispose();
  }

  Future<void> _sincronizarCacheChatsPendientes() async {
    final user = FirebaseAuth.instance.currentUser;
    if (_sincronizandoCacheChats || user == null) return;

    // El chat de revisión usa su propia caché.
    if (user.uid == 'EZMe6wgaX2W0D7sGUxHowHz5wDA2') return;

    _sincronizandoCacheChats = true;

    bool sigueLaMismaCuenta() =>
        mounted && FirebaseAuth.instance.currentUser?.uid == user.uid;

    try {
      final token = await user.getIdToken();
      if (token == null || !sigueLaMismaCuenta()) return;

      final headers = {'Authorization': 'Bearer $token'};
      const servidor = 'mimarketplace-production.up.railway.app';

      final bandeja = await http.get(
        Uri.https(servidor, '/api/conversaciones/${user.uid}'),
        headers: headers,
      ).timeout(const Duration(seconds: 10));

      if (bandeja.statusCode != 200 || !sigueLaMismaCuenta()) return;

      final chats = jsonDecode(bandeja.body) as List<dynamic>;
      final prefs = await SharedPreferences.getInstance();

      for (final chat in chats) {
        if (!sigueLaMismaCuenta()) return;
        if (chat['chat_bloqueado'] != false) continue;

        final remitente = chat['ultimo_mensaje_usuario_id'];
        if (remitente == null ||
            remitente == user.uid ||
            remitente == 'SYSTEM') {
          continue;
        }

        final ultimaFecha = chat['ultima_fecha']?.toString() ?? '';
        final fechaMensaje = DateTime.tryParse(ultimaFecha);
        final fechaLeido =
            DateTime.tryParse(chat['mi_ultimo_leido']?.toString() ?? '');

        if (fechaMensaje == null ||
            (fechaLeido != null && !fechaMensaje.isAfter(fechaLeido))) {
          continue;
        }

        final chatId = chat['id']?.toString() ?? '';
        if (chatId.isEmpty) continue;

        final clave = 'chat_cache_${user.uid}_$chatId';
        final claveFecha = '${clave}_fecha_sincronizada';
        final cacheAnterior = prefs.getString(clave);

        if (cacheAnterior != null &&
            prefs.getString(claveFecha) == ultimaFecha) {
          continue;
        }

        try {
          final respuesta = await http.get(
            Uri.https(servidor, '/api/mensajes/$chatId'),
            headers: headers,
          ).timeout(const Duration(seconds: 10));

          if (!sigueLaMismaCuenta()) return;
          if (respuesta.statusCode != 200) continue;

          final mensajes = jsonDecode(respuesta.body) as List<dynamic>;
          if (mensajes.isEmpty) continue;

          final historial = mensajes.map((mensaje) {
            final fecha = DateTime.tryParse(
              mensaje['fecha']?.toString() ?? '',
            )?.toLocal();
            final hora = fecha == null
                ? ''
                : '${fecha.hour.toString().padLeft(2, '0')}:'
                  '${fecha.minute.toString().padLeft(2, '0')}';

            return {
              'id': mensaje['id']?.toString() ?? '',
              'texto': mensaje['texto']?.toString() ?? '',
              'usuario_id': mensaje['usuario_id']?.toString() ?? '',
              'hora': hora,
              'foto_perfil': '',
              'imagen': mensaje['imagen']?.toString() ?? '',
            };
          }).toList();

          // El chat abierto puede haber actualizado la caché mientras tanto.
          if (prefs.getString(clave) != cacheAnterior) continue;

          final guardado = await prefs.setString(clave, jsonEncode(historial));
          if (guardado) {
            await prefs.setString(claveFecha, ultimaFecha);
          }
        } catch (error) {
          debugPrint('[CACHE CHATS] Error sincronizando $chatId: $error');
        }
      }
    } catch (error) {
      debugPrint('[CACHE CHATS] Error consultando bandeja: $error');
    } finally {
      _sincronizandoCacheChats = false;
    }
  }

  // 🔥 Verificar si hay mensajes no leídos al abrir la app
  Future<void> _verificarMensajesNuevos() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/conversaciones/no-leidos/${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final hayNuevos = data['hay_nuevos'] == true;
        if (mounted) {
          setState(() => _hayMensajesNuevos = hayNuevos);
        }
      }
    } catch (e) {
      print('Error al verificar mensajes: $e');
    }
  }

  // 🔥 Verificar si hay alertas no leídas al abrir la app
  Future<void> _verificarAlertasNuevas() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/alertas/no-leidas/${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final hayNuevas = data['hay_nuevas'] == true;
        if (mounted) {
          setState(() => _hayAlertasNuevas = hayNuevas);
        }
      }
    } catch (e) {
      print('Error al verificar alertas: $e');
    }
  }

  StreamSubscription<RemoteMessage>? _suscripcionAvisosEnPantalla;
  OverlayEntry? _recuadroAviso;
  Timer? _timerRecuadroAviso;
  final AudioPlayer _sonidoAvisos = AudioPlayer();

  Future<void> _reproducirSonidoAviso() async {
    try {
      await _sonidoAvisos.play(AssetSource('sounds/click.wav'));
    } catch (error) {
      debugPrint('[AVISOS] No se pudo reproducir el sonido: $error');
    }
  }

  void _quitarRecuadroAviso() {
    _timerRecuadroAviso?.cancel();
    _timerRecuadroAviso = null;
    _recuadroAviso?.remove();
    _recuadroAviso = null;
  }

  Future<String> _consultarProductoDelAviso(RemoteMessage aviso) async {
    final conversacionId = aviso.data['conversacionId']?.toString() ??
        aviso.data['conversacion_id']?.toString() ??
        '';
    final encuentroId = aviso.data['encuentro_id']?.toString() ?? '';

    if (conversacionId.isEmpty && encuentroId.isEmpty) return '';

    try {
      final cuenta = FirebaseAuth.instance.currentUser;
      final token = await cuenta?.getIdToken();
      if (token == null || FirebaseAuth.instance.currentUser?.uid != cuenta?.uid) {
        return '';
      }

      final respuesta = await http.get(
        Uri.https(
          'mimarketplace-production.up.railway.app',
          '/api/chat/producto-del-aviso',
          {
            if (conversacionId.isNotEmpty) 'conversacion_id': conversacionId,
            if (encuentroId.isNotEmpty) 'encuentro_id': encuentroId,
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 3));

      if (respuesta.statusCode != 200 ||
          FirebaseAuth.instance.currentUser?.uid != cuenta?.uid) {
        return '';
      }

      final data = jsonDecode(respuesta.body);
      return data['producto_nombre']?.toString().trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  void _mostrarRecuadroAviso(RemoteMessage aviso) {
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }

    final viendoPestanas = ModalRoute.of(context)?.isCurrent == true;
    if (viendoPestanas && (_selectedIndex == 1 || _selectedIndex == 3)) {
      return;
    }

    final tipo = aviso.data['tipo'];
    final esMensaje = tipo == 'texto' || tipo == 'imagen' || tipo == 'audio';
    final nombreProducto = esMensaje
        ? (aviso.data['nombreProducto']?.toString().trim() ?? '')
        : '';
    final l10n = AppLocalizations.of(context)!;
    final nombreRevision = aviso.data['nombre_revision']?.toString();
    final textoRevision = nombreRevision == null
        ? null
        : switch (aviso.data['aviso_revision']) {
            'propuesta' => l10n.reviewPushMeetingProposal(nombreRevision),
            'cerrar_trato' => l10n.reviewPushCloseDeal(nombreRevision),
            _ => null,
          };

    final textoOriginal = (aviso.notification?.body ??
            aviso.data['mensaje']?.toString() ??
            aviso.data['texto']?.toString() ??
            '')
        .trim();

    final lineas = textoOriginal.split('\n');
    final esRecordatorio = tipo == 'recordatorio_1h' ||
        tipo == 'recordatorio_encuentro' ||
        tipo == 'recordatorio_10m';

    final lugar = aviso.data['lugar_nombre']?.toString().trim() ??
        (esRecordatorio &&
                lineas.length > 1 &&
                (lineas.first == 'Tu encuentro es en 1 hora.' ||
                    lineas.first == 'Estás a 10 minutos.')
            ? lineas[1].trim()
            : '');

    final producto = aviso.data['producto_nombre']?.toString().trim() ??
        RegExp(r'^Ya podés escribir en el chat de (.+)\.$')
            .firstMatch(textoOriginal)
            ?.group(1) ??
        '';

    final textoLocalizado = textoRevision ??
        switch (tipo) {
          'recordatorio_1h' ||
          'recordatorio_encuentro' => l10n.alertMeetingInOneHour,
          'recordatorio_10m' => l10n.alertMeetingInTenMinutes,
          'confirmacion_asistencia' => l10n.alertAttendanceConfirmed,
          'propuesta_encuentro' => l10n.alertMeetingProposed,
          'propuesta_aceptada' => l10n.chatProposalAcceptedNotice,
          'cerrar_trato' => l10n.alertOtherWantsToCloseDeal,
          'trato_cerrado' => switch (
              RegExp(
                r'^Tu encuentro ha sido confirmado para el (.+?)\. Revisa los detalles en la aplicación\.$',
              ).firstMatch(textoOriginal)?.group(1)) {
            final String fecha => l10n.bannerMeetingConfirmedAt(fecha),
            _ => l10n.chatMeetingConfirmed,
          },
          'encuentro_cancelado' => l10n.chatMeetingCancelledReopened,
          'encuentro_cancelado_por_grabacion' =>
            l10n.chatRecordingMeetingCancelledReason,
          'escudo_rechazado' => l10n.chatShieldRejected,
          'no_presentado' => l10n.bannerMeetingDidNotTakePlace,
          'tardanza' => l10n.alertLateArrival,
          'verificacion_cuenta' => l10n.bannerAccountVerified,
          'chat_desbloqueado' => producto.isEmpty
              ? l10n.alertChatUnlocked
              : l10n.bannerChatUnlockedForProduct(producto),
          _ => textoOriginal,
        };

    final detalles = tipo == 'no_presentado'
        ? lineas
            .map((linea) => linea.trim())
            .where((linea) =>
                linea.startsWith('📍 ') || linea.startsWith('🕐 '))
        : [
            if (esRecordatorio && lugar.isNotEmpty) lugar,
          ];

    final esAvisoEncuentro = esRecordatorio || const {
      'confirmacion_asistencia',
      'propuesta_encuentro',
      'propuesta_aceptada',
      'cerrar_trato',
      'trato_cerrado',
      'encuentro_cancelado',
      'encuentro_cancelado_por_grabacion',
      'no_presentado',
      'tardanza',
      'verificar_identidad',
      'chat_desbloqueado',
    }.contains(tipo);

    final nombreEnDatos = aviso.data['nombreProducto']?.toString().trim() ?? '';
    final tituloProducto = esMensaje
        ? nombreProducto
        : esAvisoEncuentro
            ? (producto.isNotEmpty ? producto : nombreEnDatos)
            : '';

    final futuroTituloProducto = esAvisoEncuentro && tituloProducto.isEmpty
        ? _consultarProductoDelAviso(aviso)
        : null;

    final contenido = tipo == 'chat_desbloqueado' && tituloProducto.isNotEmpty
        ? l10n.alertChatUnlocked
        : textoLocalizado;
    final texto = [contenido, ...detalles].join('\n').trim();
    if (texto.isEmpty) return;

    final overlay = NotificationService.navigatorKey.currentState?.overlay;
    if (overlay == null) return;

    _quitarRecuadroAviso();

    final recuadro = OverlayEntry(
      builder: (_) => Positioned(
        top: 0,
        left: 16,
        right: 16,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: IgnorePointer(
                  child: Material(
                    color: Colors.white,
                    elevation: 6,
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            esMensaje
                                ? Icons.chat_bubble_outline
                                : Icons.notifications,
                            color: const Color(0xFF087FE8),
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                FutureBuilder<String>(
                                  future: futuroTituloProducto,
                                  initialData: tituloProducto,
                                  builder: (context, snapshot) {
                                    final titulo = snapshot.data ?? '';
                                    if (titulo.isEmpty) {
                                      return const SizedBox.shrink();
                                    }

                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 3),
                                      child: Text(
                                        titulo,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFF161B22),
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                Text(
                                  texto,
                                  softWrap: true,
                                  style: const TextStyle(
                                    color: Color(0xFF161B22),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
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
          ),
        ),
      ),
    );

    overlay.insert(recuadro);
    _recuadroAviso = recuadro;
    unawaited(_reproducirSonidoAviso());
    _timerRecuadroAviso = Timer(
      const Duration(seconds: 5),
      _quitarRecuadroAviso,
    );
  }

  // 🔥 Escuchar notificaciones en primer plano
  void _escucharNotificaciones() {
    _suscripcionAvisosEnPantalla =
        FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      if (message.data['tipo'] == 'producto_eliminado_bandeja') return;

      print('>>> 📨 Notificación en primer plano: ${message.notification?.title}');

      // 🔥 Si es una llamada de verificación, mostrar CallKit
      if (message.data['tipo'] == 'llamada_verificacion') {
        await _mostrarLlamadaCallkit(message.data);
        return;
      }

      if (mounted) {
        _mostrarRecuadroAviso(message);

        // 🔥 Detectar si es un mensaje de chat
        final tipo = message.data['tipo']?.toString() ?? '';
        if (tipo == 'texto' || tipo == 'imagen' || message.data['conversacionId'] != null) {
          setState(() => _hayMensajesNuevos = true);
        }
        setState(() => _hayAlertasNuevas = true);
      }
    });
  }

  static final List<Widget> _widgetOptions = <Widget>[
    const HomeScreen(),
    const AlertasScreen(),
    const SellScreen(),
    const ChatListScreen(),
    const ProfileScreen(),
  ];

  void _onItemTapped(int index) {
    if (_selectedIndex == index) return;
    if (index == 1 || index == 3) _quitarRecuadroAviso();

    setState(() {
      _pestanasVisitadas.add(index);
      _selectedIndex = index;
      if (index == 1) {
        _hayAlertasNuevas = false;
      }
      // 🔥 Si entra a Mensajes, quitar el punto
      if (index == 3) {
        _hayMensajesNuevos = false;
      }
    });
  }

  Widget _buildPestanas() {
    return IndexedStack(
      index: _selectedIndex,
      children: List.generate(
        _widgetOptions.length,
        (index) => _pestanasVisitadas.contains(index)
            ? TickerMode(
                enabled: index == _selectedIndex,
                child: _widgetOptions[index],
              )
            : const SizedBox.shrink(),
      ),
    );
  }

  // 🎨 Colores según la pestaña activa
  Color _getBackgroundColor() {
    switch (_selectedIndex) {
      case 1: // Avisos
        return Colors.white;
      case 2: // Vender
        return const Color(0xFF1A0B2E); // Morado oscuro
      case 3: // Mensajes
        return const Color(0xFF0A1628); // Azul oscuro
      case 4: // Perfil
        return const Color(0xFF0A1929); // Azul oscuro
      default:
        return Colors.white;
    }
  }



  Color _getSelectedColor() {
    switch (_selectedIndex) {
      case 2: // Vender - morado neón
        return const Color(0xFFBF00FF);
      case 3: // Mensajes - cyan neón
        return const Color(0xFF00E5FF);
      case 4: // Perfil - verde neón
        return const Color(0xFF39FF14);
      default:
        return Colors.blue;
    }
  }

  Color _getUnselectedColor() {
    switch (_selectedIndex) {
      case 2: // Vender
        return Colors.white.withValues(alpha: 0.5);
      case 3: // Mensajes
        return Colors.white.withValues(alpha: 0.5);
      case 4: // Perfil
        return Colors.white.withValues(alpha: 0.5);
      default:
        return Colors.black87;
    }
  }

  Color _getVenderIconColor() {
    switch (_selectedIndex) {
      case 2: // Vender
        return const Color(0xFFBF00FF);
      case 4: // Perfil
        return const Color(0xFF39FF14);
      default:
        return Colors.blue;
    }
  }

  @override
  Widget build(BuildContext context) {
    // 🔥 BottomNavigationBar base (reutilizado abajo)
    final barra = BottomNavigationBar(
      type: BottomNavigationBarType.fixed,
      backgroundColor: _getBackgroundColor(),
      elevation: _selectedIndex == 4 ? 10 : 0,
      currentIndex: _selectedIndex,
      onTap: _onItemTapped,
      selectedItemColor: _getSelectedColor(),
      unselectedItemColor: _getUnselectedColor(),
      showSelectedLabels: true,
      showUnselectedLabels: true,
      items: [
        BottomNavigationBarItem(
          icon: const Icon(Icons.shop),
          label: AppLocalizations.of(context)!.inicio,
        ),
        BottomNavigationBarItem(
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              const Icon(Icons.notifications),
              if (_hayAlertasNuevas)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
          label: AppLocalizations.of(context)!.avisos,
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.add_circle, size: 50, color: _getVenderIconColor()),
          label: AppLocalizations.of(context)!.vender,
        ),
        BottomNavigationBarItem(
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              const Icon(Icons.chat_bubble_outline),
              if (_hayMensajesNuevos)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
          label: AppLocalizations.of(context)!.mensajes,
        ),
        BottomNavigationBarItem(
          icon: Icon(
            Icons.person_outline,
            shadows: _selectedIndex == 4
                ? [
                    Shadow(
                      color: const Color(0xFF39FF14).withValues(alpha: 0.8),
                      blurRadius: 15,
                    ),
                  ]
                : null,
          ),
          label: AppLocalizations.of(context)!.perfil,
        ),
      ],
    );

    return Scaffold(
      body: _buildPestanas(),
      bottomNavigationBar: barra,
    );
  }
}
