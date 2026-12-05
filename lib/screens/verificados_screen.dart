import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/generated/app_localizations.dart';

class VerificadosScreen extends StatefulWidget {
  const VerificadosScreen({super.key});

  @override
  State<VerificadosScreen> createState() => _VerificadosScreenState();
}

class _VerificadosScreenState extends State<VerificadosScreen> {
  final TextEditingController _telefonoController = TextEditingController();
  bool _enviando = false;
  bool _enviado = false;
  late Future<bool> _estadoVerificacion;
  bool _verificadoEnCache = false;

  Future<void> _leerVerificadoEnCache() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid == 'EZMe6wgaX2W0D7sGUxHowHz5wDA2') return;

    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;

      if (prefs.getBool('verificado_$uid') == true) {
        setState(() => _verificadoEnCache = true);
      }
    } catch (error) {
      debugPrint('[VERIFICADOS] Error leyendo caché: $error');
    }
  }

  @override
  void initState() {
    super.initState();
    _estadoVerificacion = _consultarVerificacion();
    _leerVerificadoEnCache();
  }

  static const _uidRevisor = 'EZMe6wgaX2W0D7sGUxHowHz5wDA2';
  static const _urlDemo =
      'https://mimarketplace-production.up.railway.app/api/demo-google/verificacion-sinpe';

  Timer? _consultaDemo;

  bool get _esDemo => FirebaseAuth.instance.currentUser?.uid == _uidRevisor;

  @override
  void dispose() {
    _consultaDemo?.cancel();
    _telefonoController.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _leerEstadoDemo() async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No hay una sesión activa');
    }

    final respuesta = await http.get(
      Uri.parse(_urlDemo),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 10));

    if (respuesta.statusCode != 200) {
      throw StateError('No se pudo consultar la verificación de prueba');
    }

    return jsonDecode(respuesta.body) as Map<String, dynamic>;
  }

  void _programarConsultaDemo() {
    _consultaDemo?.cancel();
    if (!mounted || !_esDemo) return;

    _consultaDemo = Timer(const Duration(seconds: 10), () async {
      try {
        final estado = await _leerEstadoDemo();
        if (!mounted || !_esDemo) return;

        if (estado['verificado'] == true) {
          setState(() => _estadoVerificacion = Future<bool>.value(true));
          return;
        }
      } catch (error) {
        debugPrint('Error actualizando verificación de prueba: $error');
      }

      _programarConsultaDemo();
    });
  }

  Future<bool> _consultarVerificacion() async {
    if (_esDemo) {
      final estado = await _leerEstadoDemo();
      if (mounted) {
        _enviado = estado['pendiente'] == true;
        if (_enviado) _programarConsultaDemo();
      }
      return estado['verificado'] == true;
    }
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) {
      throw StateError('No hay una sesión activa');
    }

    final token = await usuario.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo obtener el token');
    }

    final respuesta = await http.get(
      Uri.https(
        'mimarketplace-production.up.railway.app',
        '/api/usuarios/${usuario.uid}/verificado',
      ),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (respuesta.statusCode != 200) {
      throw StateError('No se pudo consultar el estado de verificación');
    }

    final datos = jsonDecode(respuesta.body);
    if (datos is! Map<String, dynamic> || datos['verificado'] is! bool) {
      throw const FormatException('Respuesta de verificación inválida');
    }

    return datos['verificado'] == true;
  }

  final String _numeroSinpe = '87295743';
  final String _montoSinpe = '₡1';

  Future<void> _confirmarPago() async {
    final l10n = AppLocalizations.of(context)!;
    final telefono = _telefonoController.text.trim();
    final esDemo = _esDemo;

    if (esDemo && !RegExp(r'^[0-9]{8}$').hasMatch(telefono)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ingresá un número de 8 dígitos')),
      );
      return;
    }

    if (telefono.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.porFavorIngresaTuTelefono),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _enviando = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception(l10n.usuarioNoLogueado);

      final idToken = await user.getIdToken();

      final response = await http.post(
        Uri.parse(
          esDemo
              ? _urlDemo
              : 'https://mimarketplace-production.up.railway.app/api/verificacion/solicitar',
        ),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'usuario_id': user.uid,
          'telefono': telefono,
        }),
      );

      if (!mounted) return;

      if (response.statusCode == 201) {
        final verificadaDemo =
            esDemo && jsonDecode(response.body)['verificado'] == true;

        setState(() {
          _enviado = true;
          _enviando = false;
          if (verificadaDemo) {
            _estadoVerificacion = Future<bool>.value(true);
          }
        });

        if (esDemo && !verificadaDemo) _programarConsultaDemo();
      } else {
        final data = jsonDecode(response.body);
        throw Exception(data['error'] ?? l10n.errorGenerico('Error al enviar solicitud'));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.errorGenerico('$e')),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: const Color(0xFF0D1117),
      appBar: AppBar(
        title: Text(l10n.verificarCuenta),
        backgroundColor: const Color(0xFF087FE8),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: FutureBuilder<bool>(
        future: _estadoVerificacion,
        builder: (context, snapshot) {
          final esperandoServidor =
              snapshot.connectionState != ConnectionState.done;

          if (esperandoServidor && !_verificadoEnCache) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () {
                  setState(() {
                    _estadoVerificacion = _consultarVerificacion();
                  });
                },
                child: const Text(
                  'No se pudo consultar la verificación. Reintentar',
                ),
              ),
            );
          }

          if (snapshot.data == true ||
              (esperandoServidor && _verificadoEnCache)) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified, color: Color(0xFF1DA1F2), size: 72),
                  SizedBox(height: 16),
                  Text(
                    'Tu cuenta ya está verificada',
                    style: TextStyle(color: Colors.white, fontSize: 20),
                  ),
                ],
              ),
            );
          }

          return _enviado ? _buildExito(l10n) : _buildFormulario(l10n);
        },
      ),
    );
  }

  Widget _buildFormulario(AppLocalizations l10n) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF00E676).withValues(alpha: 0.15),
              ),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF1DA1F2),
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1DA1F2).withValues(alpha: 0.6),
                        blurRadius: 16,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: const Icon(Icons.verified, color: Colors.white, size: 40),
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Center(
            child: Text(
              l10n.verificaTuCuenta,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              l10n.obteneLaInsigniaDeVerificado,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(height: 32),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFF161B22),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF30363D)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.paso1EnviaSinpe,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.realizaSinpeDeMontoANumero(_montoSinpe),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 12),
                if (!_esDemo)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF087FE8).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF087FE8)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.phone, color: Color(0xFF087FE8)),
                      const SizedBox(width: 8),
                      Text(
                        _numeroSinpe,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  l10n.paso2IngresaTuNumero,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.ingresaNumeroDesdeElQueEnviaste,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _telefonoController,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                  decoration: InputDecoration(
                    hintText: l10n.ejemploTelefono,
                    hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3)),
                    filled: true,
                    fillColor: const Color(0xFF0D1117),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFF30363D)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFF30363D)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFF087FE8)),
                    ),
                    prefixIcon: const Icon(Icons.phone_android, color: Colors.grey),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _enviando ? null : _confirmarPago,
              icon: _enviando
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.check_circle),
              label: Text(
                _enviando ? l10n.enviando : l10n.confirmarPago,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00E676),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExito(AppLocalizations l10n) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF00E676).withValues(alpha: 0.15),
              ),
              child: const Icon(
                Icons.check_circle,
                size: 72,
                color: Color(0xFF00E676),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              l10n.solicitudEnviada,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.estamosVerificandoTuPago,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 15,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF087FE8),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(l10n.volverAlPerfil),
              ),
            ),
          ],
        ),
      ),
    );
  }
}