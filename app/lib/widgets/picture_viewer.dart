import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// Shows [image] full screen. Pinch, scroll or double-tap to zoom; drag to look around.
Future<void> showPictureViewer(BuildContext context, Uint8List image, {String? title}) =>
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: true,
      barrierColor: Colors.black,
      pageBuilder: (_, _, _) => PictureViewer(image: image, title: title),
      transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
    ));

class PictureViewer extends StatefulWidget {
  const PictureViewer({super.key, required this.image, this.title});
  final Uint8List image;
  final String? title;

  @override
  State<PictureViewer> createState() => _PictureViewerState();
}

class _PictureViewerState extends State<PictureViewer> with SingleTickerProviderStateMixin {
  static const _zoom = 2.5;
  final _view = TransformationController();
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Animation<Matrix4>? _tween;
  Offset _tap = Offset.zero;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() => _view.value = _tween!.value);
  }

  @override
  void dispose() {
    _anim.dispose();
    _view.dispose();
    super.dispose();
  }

  bool get _zoomed => _view.value.getMaxScaleOnAxis() > 1.01;

  /// Double-tap: zoom in on the tapped spot, or back out.
  void _toggle() {
    final end = _zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(-_tap.dx * (_zoom - 1), -_tap.dy * (_zoom - 1), 0, 1)
          ..scaleByDouble(_zoom, _zoom, 1, 1));
    _tween = Matrix4Tween(begin: _view.value, end: end).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(widget.title ?? '', style: const TextStyle(color: Colors.white)),
          actions: [
            IconButton(
              tooltip: 'Zoom in or out',
              icon: const Icon(Icons.zoom_in),
              onPressed: () {
                final size = MediaQuery.sizeOf(context);
                _tap = Offset(size.width / 2, size.height / 2 - 40);
                _toggle();
              },
            ),
          ],
        ),
        body: GestureDetector(
          onDoubleTapDown: (d) => _tap = d.localPosition,
          onDoubleTap: _toggle,
          child: InteractiveViewer(
            transformationController: _view,
            minScale: 1,
            maxScale: 6,
            child: SizedBox.expand(child: Image.memory(widget.image, fit: BoxFit.contain, gaplessPlayback: true)),
          ),
        ),
        bottomNavigationBar: const SafeArea(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Pinch, scroll or double-tap to zoom',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
          ),
        ),
      );
}
