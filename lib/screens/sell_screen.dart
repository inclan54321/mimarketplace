import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../l10n/generated/app_localizations.dart';
import 'package:flutter/services.dart';
import 'mapa_entrega_screen.dart';

class SellScreen extends StatefulWidget {
  const SellScreen({super.key});

  @override
  State<SellScreen> createState() => _SellScreenState();
}

class _SellScreenState extends State<SellScreen> {
  final TextEditingController _busquedaController = TextEditingController();
  String _filtro = '';
  String? _categoriaPresionada;

  @override
  void initState() {
    super.initState();
    // 🔥 Precargar las imágenes después del primer frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _precargarImagenes();
    });
  }

  @override
  void dispose() {
    _busquedaController.dispose();
    super.dispose();
  }

  // 🔥 PRECARGAR IMÁGENES DE CATEGORÍAS
  Future<void> _precargarImagenes() async {
    for (final data in categoriasConSubcategorias.values) {
      final imagen = data['imagen'] as String?;
      if (imagen == null || imagen.isEmpty) continue;
      try {
        await precacheImage(
          AssetImage('assets/images/categorias/$imagen'),
          context,
        );
      } catch (e) {
        print('Error precargando $imagen: $e');
      }
    }
    print('>>> ✅ Imágenes de categorías precargadas');
  }

  final Map<String, Map<String, dynamic>> categoriasConSubcategorias = const {
    'Servicios': {
      'imagen': 'servicios.png',
      'colorInicio': Color(0xFF2563EB),
      'colorFin': Color(0xFF0891B2),
    },
    'Electrónicos': {
      'imagen': 'electronica.png',
      'subcategorias': ['Televisores', 'Audio', 'Cámaras', 'Drones', 'Accesorios'],
      'icono': Icons.memory,
      'subtitulo': 'Móviles, Laptops, Audio',
      'colorInicio': Color(0xFF06B6D4),
      'colorFin': Color(0xFF3B82F6),
    },
    'Deportes': {
      'imagen': 'deportes.jpg',
      'subcategorias': ['Fútbol', 'Baloncesto', 'Tennis', 'Natación', 'Gimnasio'],
      'icono': Icons.directions_run,
      'subtitulo': 'Fútbol, Tenis, Running',
      'colorInicio': Color(0xFF22C55E),
      'colorFin': Color(0xFF10B981),
    },
    'Hogar': {
      'imagen': 'hogar.jpg',
      'subcategorias': ['Muebles', 'Decoración', 'Iluminación', 'Almacenamiento', 'Textiles'],
      'icono': Icons.home,
      'subtitulo': 'Muebles, Decoración, Cocina',
      'colorInicio': Color(0xFFF97316),
      'colorFin': Color(0xFFF59E0B),
    },
    'Ropa y Calzado': {
      'imagen': 'ropa_calzado.jpg',
      'subcategorias': ['Ropa de Hombre', 'Ropa de Mujer', 'Ropa Infantil', 'Zapatos', 'Bolsos y Accesorios'],
      'icono': Icons.checkroom,
      'subtitulo': 'Ropa, Zapatos, Accesorios',
      'colorInicio': Color(0xFFEC4899),
      'colorFin': Color(0xFF8B5CF6),
    },
    'Automóviles': {
      'imagen': 'automoviles.png',
      'subcategorias': ['Automóviles', 'Motocicletas', 'Repuestos', 'Llantas', 'Accesorios'],
      'icono': Icons.directions_car,
      'subtitulo': 'Autos, Motos, Repuestos',
      'colorInicio': Color(0xFF64748B),
      'colorFin': Color(0xFF3B82F6),
    },
    'Herramientas': {
      'imagen': 'herramientas.jpg',
      'subcategorias': ['Herramientas Eléctricas', 'Herramientas Manuales', 'Ferretería', 'Jardinería', 'Seguridad'],
      'icono': Icons.handyman,
      'subtitulo': 'Herramientas, Ferretería, Construcción',
      'colorInicio': Color(0xFFF59E0B),
      'colorFin': Color(0xFFEF4444),
    },
    'Música': {
      'imagen': 'musica.png',
      'subcategorias': ['Guitarras', 'Pianos', 'Baterías', 'Vientos', 'Cuerdas'],
      'icono': Icons.music_note,
      'subtitulo': 'Guitarras, Pianos, Audio',
      'colorInicio': Color(0xFFEC4899),
      'colorFin': Color(0xFFF472B6),
    },
    'Cocina': {
      'imagen': 'cocina.jpg',
      'subcategorias': ['Ollas', 'Sartenes', 'Utensilios', 'Electrodomésticos', 'Vajilla'],
      'icono': Icons.restaurant,
      'subtitulo': 'Ollas, Utensilios, Vajilla',
      'colorInicio': Color(0xFFEF4444),
      'colorFin': Color(0xFFF97316),
    },
    'Películas': {
      'imagen': 'peliculas.jpg',
      'subcategorias': ['Acción', 'Comedia', 'Drama', 'Terror', 'Ciencia Ficción'],
      'icono': Icons.movie,
      'subtitulo': 'Acción, Comedia, Drama',
      'colorInicio': Color(0xFFA855F7),
      'colorFin': Color(0xFF8B5CF6),
    },
    'Fotografía': {
      'imagen': 'fotografia.jpg',
      'subcategorias': ['Cámaras', 'Lentes', 'Trípodes', 'Iluminación', 'Accesorios'],
      'icono': Icons.camera_alt,
      'subtitulo': 'Cámaras, Lentes, Accesorios',
      'colorInicio': Color(0xFF6366F1),
      'colorFin': Color(0xFF8B5CF6),
    },
    'Videojuegos': {
      'imagen': 'videojuegos.png',
      'subcategorias': ['Consolas', 'Juegos', 'Controles', 'Accesorios', 'Realidad Virtual'],
      'icono': Icons.sports_esports,
      'subtitulo': 'Consolas, Juegos, Controles',
      'colorInicio': Color(0xFF14B8A6),
      'colorFin': Color(0xFF06B6D4),
    },
    'Juegos de Mesa': {
      'imagen': 'juegosdemesa.jpg',
      'subcategorias': ['Cartas', 'Tableros', 'Estrategia', 'Familiares', 'Rol'],
      'icono': Icons.casino,
      'subtitulo': 'Cartas, Tableros, Estrategia',
      'colorInicio': Color(0xFFF59E0B),
      'colorFin': Color(0xFFEF4444),
    },
    'Juguetes': {
      'imagen': 'juguetes.png',
      'subcategorias': ['Peluches', 'Bloques', 'Muñecas', 'Carros', 'Didácticos'],
      'icono': Icons.toys,
      'subtitulo': 'Peluches, Bloques, Carros',
      'colorInicio': Color(0xFFF472B6),
      'colorFin': Color(0xFFEC4899),
    },
    'Figuras': {
      'imagen': 'figuras.jpg',
      'subcategorias': ['Acción', 'Coleccionables', 'Anime', 'Estatua', 'Miniaturas'],
      'icono': Icons.emoji_people,
      'subtitulo': 'Acción, Coleccionables, Anime',
      'colorInicio': Color(0xFF8B5CF6),
      'colorFin': Color(0xFF6366F1),
    },
  };

  String _nombreCategoria(AppLocalizations l10n, String categoria) {
    switch (categoria) {
      case 'Electrónicos': return l10n.catElectronicos;
      case 'Deportes': return l10n.catDeportes;
      case 'Hogar': return l10n.catHogar;
      case 'Música': return l10n.catMusica;
      case 'Cocina': return l10n.catCocina;
      case 'Películas': return l10n.catPeliculas;
      case 'Fotografía': return l10n.catFotografia;
      case 'Videojuegos': return l10n.catVideojuegos;
      case 'Juegos de Mesa': return l10n.catJuegosDeMesa;
      case 'Juguetes': return l10n.catJuguetes;
      case 'Figuras': return l10n.catFiguras;
      case 'Servicios': return l10n.catServicios;
      default: return categoria;
    }
  }

  String _subtituloCategoria(AppLocalizations l10n, String categoria) {
    switch (categoria) {
      case 'Electrónicos': return l10n.subElectronicos;
      case 'Deportes': return l10n.subDeportes;
      case 'Hogar': return l10n.subHogar;
      case 'Música': return l10n.subMusica;
      case 'Cocina': return l10n.subCocina;
      case 'Películas': return l10n.subPeliculas;
      case 'Fotografía': return l10n.subFotografia;
      case 'Videojuegos': return l10n.subVideojuegos;
      case 'Juegos de Mesa': return l10n.subJuegosDeMesa;
      case 'Juguetes': return l10n.subJuguetes;
      case 'Figuras': return l10n.subFiguras;
      case 'Servicios': return l10n.subServicios;
      default: return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    // 🔥 Filtrar categorías según lo que el usuario escribió
    final l10n = AppLocalizations.of(context)!;
    final filtro = _filtro.trim().toLowerCase();
    final List<String> categorias = categoriasConSubcategorias.keys
        .where((categoria) =>
            categoria.toLowerCase().contains(filtro) ||
            _nombreCategoria(l10n, categoria).toLowerCase().contains(filtro))
        .toList();

    return Scaffold(
      backgroundColor: const Color(0xFF0A1929),
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.vender),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF0F2A47),
                Color(0xFF0A1929),
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF3B82F6).withValues(alpha: 0.4),
                blurRadius: 30,
                spreadRadius: 5,
              ),
            ],
          ),
        ),
      ),
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          // 🌄 Capa 1: Formas geométricas difusas (sin blur para evitar lag)
          Positioned.fill(
            child: Opacity(
              opacity: 0.6,
              child: const CustomPaint(
                painter: _GeometricBackgroundPainter(),
                size: Size.infinite,
              ),
            ),
          ),

          // 🌑 Capa 2: Gradiente oscuro encima
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0.0, -0.5),
                  radius: 1.5,
                  colors: [
                    Color(0x990A1929),
                    Color(0xCC0F2447),
                    Color(0xFF0A1929),
                  ],
                  stops: [0.0, 0.5, 1.0],
                ),
              ),
            ),
          ),

          // 📱 Capa 3: Contenido real
          SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ===== TÍTULO =====
                Text(
                  AppLocalizations.of(context)!.queVasAVender,
                  style: const TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),

                // ===== SUBTÍTULO =====
                Text(
                  AppLocalizations.of(context)!.seleccionaCategoria,
                  style: TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    color: Colors.white.withValues(alpha: 0.6),
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),

                // ===== BUSCADOR =====
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.4),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                        blurRadius: 15,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search,
                        color: Colors.white.withValues(alpha: 0.7),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _busquedaController,
                          onChanged: (value) {
                            setState(() {
                              _filtro = value.trim();
                            });
                          },
                          decoration: InputDecoration(
                            hintText: AppLocalizations.of(context)!.buscarCategoria,
                            hintStyle: TextStyle(
                              color: Colors.white.withValues(alpha: 0.5),
                              fontSize: 14,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          style: const TextStyle(fontSize: 14, color: Colors.white),
                        ),
                      ),
                      // 🔥 BOTÓN X PARA BORRAR Y SALIR DEL BUSCADOR
                      if (_busquedaController.text.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              _busquedaController.clear();
                              _filtro = '';
                            });
                            // 🔥 Cerrar el teclado
                            FocusManager.instance.primaryFocus?.unfocus();
                            SystemChannels.textInput.invokeMethod('TextInput.hide');
                          },
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            margin: const EdgeInsets.only(left: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.close,
                              color: Colors.white.withValues(alpha: 0.8),
                              size: 18,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // ===== CARDS DE CATEGORÍAS =====
                if (categorias.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Text(
                        AppLocalizations.of(context)!.noSeEncontraronCategorias,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6),
                          fontSize: 14,
                        ),
                      ),
                    ),
                  )
                else
                  for (int i = 0; i < categorias.length; i++) ...[
                    _buildImageFullWidth(context, categorias[i]),
                    if (i < categorias.length - 1) const SizedBox(height: 14),
                  ],

                const SizedBox(height: 20),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===== CARD DE CATEGORÍA CON ESTILO PREMIUM =====
  Widget _buildImageFullWidth(BuildContext context, String categoria) {
    final data = categoriasConSubcategorias[categoria]!;
    final colorInicio = data['colorInicio'] as Color;
    final colorFin = data['colorFin'] as Color;
    final presionada = _categoriaPresionada == categoria;

    return GestureDetector(
      onTapDown: (_) {
        setState(() => _categoriaPresionada = categoria);
      },
      onTapCancel: () {
        if (_categoriaPresionada == categoria) {
          setState(() => _categoriaPresionada = null);
        }
      },
      onTap: () async {
        try {
          FocusManager.instance.primaryFocus?.unfocus();
          SystemChannels.textInput.invokeMethod('TextInput.hide');

          await Future.delayed(const Duration(milliseconds: 150));
          if (!context.mounted) return;

          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => MapaEntregaScreen(
                categoria: categoria,
                subcategoria: categoria,
              ),
            ),
          );
        } finally {
          if (mounted && _categoriaPresionada == categoria) {
            setState(() => _categoriaPresionada = null);
          }
        }
      },
      child: Container(
        height: 140,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: colorInicio.withValues(alpha: 0.4),
              blurRadius: 25,
              spreadRadius: 2,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 15,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 🖼️ Imagen de fondo
              Image.asset(
                'assets/images/categorias/${data['imagen']}',
                fit: BoxFit.cover,
                cacheWidth: 800, // 🔥 Decodifica a 800px de ancho (menos RAM, menos lag)
                filterQuality: FilterQuality.low, // 🔥 Dibujo más rápido
              ),

              // 🌑 Overlay oscuro para que el texto se lea
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.black.withValues(alpha: 0.7),
                      Colors.black.withValues(alpha: 0.3),
                    ],
                  ),
                ),
              ),

              // 🎨 Borde sutil del color de la categoría
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: colorInicio.withValues(alpha: 0.5),
                    width: 1.5,
                  ),
                ),
              ),

              // 📦 Contenido
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [


                    // 📝 Título + subtítulo
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _nombreCategoria(
                              AppLocalizations.of(context)!, categoria),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            shadows: [
                              Shadow(
                                color: Colors.black54,
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _subtituloCategoria(
                              AppLocalizations.of(context)!, categoria),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // 🎯 Botón "Seleccionar →" abajo derecha
              Positioned(
                bottom: 12,
                right: 12,
                child: Container(
                  foregroundDecoration: presionada
                      ? BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.72),
                            width: 1.5,
                          ),
                        )
                      : null,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: LinearGradient(
                      colors: [colorInicio, colorFin],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: colorFin.withValues(alpha: 0.6),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        AppLocalizations.of(context)!.seleccionar,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.arrow_forward,
                        color: Colors.white,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// 🎨 GEOMETRIC BACKGROUND PAINTER
// ============================================================
class _GeometricBackgroundPainter extends CustomPainter {
  const _GeometricBackgroundPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final height = size.height;

    _drawHexagon(
      canvas,
      center: Offset(width * 0.75, height * 0.35),
      radius: width * 0.6,
      color: const Color(0xFF3B82F6),
      alpha: 0.9,
    );

    _drawHexagon(
      canvas,
      center: Offset(width * 0.15, height * 0.2),
      radius: width * 0.45,
      color: const Color(0xFF06B6D4),
      alpha: 0.7,
    );

    _drawHexagon(
      canvas,
      center: Offset(width * 0.5, height * 0.85),
      radius: width * 0.55,
      color: const Color(0xFF8B5CF6),
      alpha: 0.6,
    );

    _drawTriangle(
      canvas,
      center: Offset(width * 0.5, height * 0.1),
      radius: width * 0.4,
      color: const Color(0xFF60A5FA),
      alpha: 0.5,
    );

    _drawDiamond(
      canvas,
      center: Offset(width * 0.9, height * 0.75),
      radius: width * 0.35,
      color: const Color(0xFF0891B2),
      alpha: 0.6,
    );
  }

  void _drawHexagon(
    Canvas canvas, {
    required Offset center,
    required double radius,
    required Color color,
    required double alpha,
  }) {
    final path = Path();
    for (int i = 0; i < 6; i++) {
      final angle = (i * 60 - 90) * (math.pi / 180);
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawPath(path, paint);
  }

  void _drawTriangle(
    Canvas canvas, {
    required Offset center,
    required double radius,
    required Color color,
    required double alpha,
  }) {
    final path = Path();
    for (int i = 0; i < 3; i++) {
      final angle = (i * 120 - 90) * (math.pi / 180);
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawPath(path, paint);
  }

  void _drawDiamond(
    Canvas canvas, {
    required Offset center,
    required double radius,
    required Color color,
    required double alpha,
  }) {
    final path = Path();
    path.moveTo(center.dx, center.dy - radius);
    path.lineTo(center.dx + radius, center.dy);
    path.lineTo(center.dx, center.dy + radius);
    path.lineTo(center.dx - radius, center.dy);
    path.close();

    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}