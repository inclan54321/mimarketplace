import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../models/producto.dart';

const _vigencia = Duration(hours: 24);

class RelojProductosRecientes extends StatefulWidget {
  final List<Producto> productos;
  final Widget child;

  const RelojProductosRecientes({
    super.key,
    required this.productos,
    required this.child,
  });

  @override
  State<RelojProductosRecientes> createState() =>
      _RelojProductosRecientesState();
}

class _RelojProductosRecientesState extends State<RelojProductosRecientes>
    with WidgetsBindingObserver {
  DateTime _ahora = DateTime.now().toUtc();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _programar();
  }

  @override
  void didUpdateWidget(covariant RelojProductosRecientes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.productos, widget.productos)) {
      _ahora = DateTime.now().toUtc();
      _programar();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _actualizar();
    } else {
      _timer?.cancel();
    }
  }

  void _programar() {
    _timer?.cancel();

    final estado = WidgetsBinding.instance.lifecycleState;
    if (estado != null && estado != AppLifecycleState.resumed) return;

    DateTime? proximoCambio;
    for (final producto in widget.productos) {
      final publicada = producto.fechaPublicacion;
      if (publicada == null) continue;

      final vence = publicada.add(_vigencia);
      if (!vence.isAfter(_ahora)) continue;

      final cambio = publicada.isAfter(_ahora) ? publicada : vence;
      if (proximoCambio == null || cambio.isBefore(proximoCambio)) {
        proximoCambio = cambio;
      }
    }

    if (proximoCambio != null) {
      _timer = Timer(proximoCambio.difference(DateTime.now()), _actualizar);
    }
  }

  void _actualizar() {
    if (!mounted) return;
    setState(() => _ahora = DateTime.now().toUtc());
    _programar();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _HoraEtiquetas(ahora: _ahora, child: widget.child);
  }
}

class _HoraEtiquetas extends InheritedWidget {
  final DateTime ahora;

  const _HoraEtiquetas({required this.ahora, required super.child});

  @override
  bool updateShouldNotify(_HoraEtiquetas anterior) => ahora != anterior.ahora;
}

class EtiquetaProductoReciente extends StatelessWidget {
  final Producto producto;
  final double margenFinal;

  const EtiquetaProductoReciente({
    super.key,
    required this.producto,
    this.margenFinal = 6,
  });

  @override
  Widget build(BuildContext context) {
    final publicada = producto.fechaPublicacion;
    if (publicada == null) return const SizedBox.shrink();

    final ahora =
        context.dependOnInheritedWidgetOfExactType<_HoraEtiquetas>()?.ahora ??
        DateTime.now().toUtc();

    if (ahora.isBefore(publicada) ||
        !ahora.isBefore(publicada.add(_vigencia))) {
      return const SizedBox.shrink();
    }

    return PositionedDirectional(
      top: 6,
      start: 6,
      end: margenFinal,
      child: IgnorePointer(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF0F5C44),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              child: Text(
                AppLocalizations.of(context)!.productoAgregadoRecientemente,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}