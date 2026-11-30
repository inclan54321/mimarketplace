import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;

class ChatWebSocketService {
  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _reconnectTimer;
  Timer? _pingTimer;

  final String conversacionId;
  final String usuarioId;

  bool _activo = false;
  int _intentosReconexion = 0;

  // Callbacks
  final void Function(Map<String, dynamic> data)? onNuevoMensaje;
  final void Function(Map<String, dynamic> data)? onEstadoCambio;
  final void Function()? onConectado;
  final void Function()? onDesconectado;

  ChatWebSocketService({
    required this.conversacionId,
    required this.usuarioId,
    this.onNuevoMensaje,
    this.onEstadoCambio,
    this.onConectado,
    this.onDesconectado,
  });

  static const String _baseUrl =
      'wss://mimarketplace-production.up.railway.app/ws/chat';

  void conectar() {
    if (_activo) return;
    _activo = true;
    _abrir();
  }

  Future<void> _abrir() async {
    try {
      final usuario = FirebaseAuth.instance.currentUser;

      if (!_activo || usuario == null || usuario.uid != usuarioId) {
        print('>>> 🚫 [WS] Sesión no válida');
        desconectar();
        return;
      }

      final token = await usuario.getIdToken();

      if (!_activo || token == null || token.isEmpty) {
        print('>>> 🚫 [WS] No se pudo obtener token Firebase');
        if (_activo) _programarReconexion();
        return;
      }

      final uri = Uri.parse(
        '$_baseUrl?conversacion_id=${Uri.encodeComponent(conversacionId)}',
      );

      final canal = WebSocketChannel.connect(uri);
      _channel = canal;

      await canal.ready;

      if (!_activo ||
          FirebaseAuth.instance.currentUser?.uid != usuarioId) {
        await canal.sink.close(status.normalClosure);
        return;
      }

      // Primer mensaje obligatorio: autenticación.
      canal.sink.add(jsonEncode({
        'tipo': 'autenticacion',
        'token': token,
      }));

      _sub = canal.stream.listen(
        (raw) {
          _intentosReconexion = 0;
          try {
            final data = jsonDecode(raw) as Map<String, dynamic>;
            final tipo = data['tipo'] as String?;

            // 🔥 BATCH: varios eventos en un solo mensaje
            if (tipo == 'batch') {
              final eventos = data['eventos'] as List?;
              if (eventos != null) {
                for (final evento in eventos) {
                  if (evento is Map<String, dynamic>) {
                    _procesarEvento(evento);
                  }
                }
              }
              return;
            }

            // Evento individual
            _procesarEvento(data);
          } catch (e) {
            print('>>> WS parse error: $e');
          }
        },
        onDone: _onClose,
        onError: (e) {
          print('>>> WS error: $e');
          _onClose();
        },
      );

      // Ping cada 30s para mantener viva la conexión
      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        try {
          _channel?.sink.add(jsonEncode({'tipo': 'ping'}));
        } catch (_) {}
      });

      print('>>> 🔌 WS conectado a $conversacionId');
    } catch (e) {
      print('>>> WS connect error: $e');
      _programarReconexion();
    }
  }

  void _procesarEvento(Map<String, dynamic> data) {
    final tipo = data['tipo'] as String?;
    switch (tipo) {
      case 'nuevo_mensaje':
        onNuevoMensaje?.call(data);
        break;
      case 'estado_cambio':
        onEstadoCambio?.call(data);
        break;
      case 'conectado':
        onConectado?.call();
        break;
    }
  }

  void _onClose() {
    _pingTimer?.cancel();
    _sub?.cancel();
    _channel = null;

    if (!_activo) return;
    onDesconectado?.call();
    _programarReconexion();
  }

  void _programarReconexion() {
    if (!_activo) return;
    _reconnectTimer?.cancel();
    // backoff exponencial: 1s, 2s, 4s, 8s, máximo 30s
    final segundos = (1 << _intentosReconexion).clamp(1, 30);
    _intentosReconexion = (_intentosReconexion + 1).clamp(0, 5);
    print('>>> WS reintentando en ${segundos}s');
    _reconnectTimer = Timer(Duration(seconds: segundos), _abrir);
  }

  void enviar(Map<String, dynamic> data) {
    try {
      _channel?.sink.add(jsonEncode(data));
    } catch (e) {
      print('>>> WS send error: $e');
    }
  }

  void desconectar() {
    _activo = false;

    _pingTimer?.cancel();
    _pingTimer = null;

    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    final suscripcion = _sub;
    final canal = _channel;

    _sub = null;
    _channel = null;

    unawaited(_cerrarConexion(suscripcion, canal));

    print('>>> 🔌 WS desconectado');
  }

  Future<void> _cerrarConexion(
    StreamSubscription? suscripcion,
    WebSocketChannel? canal,
  ) async {
    try {
      await suscripcion?.cancel();
    } catch (e) {
      print('>>> ⚠️ WS error cancelando suscripción: $e');
    }

    try {
      await canal?.sink.close(status.normalClosure);
    } catch (e) {
      print('>>> ⚠️ WS error cerrando conexión: $e');
    }
  }
}