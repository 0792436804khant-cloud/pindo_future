import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

class ProtectedMaterialFrame extends StatefulWidget {
  final String materialUrl;
  final String fileType;

  const ProtectedMaterialFrame({
    super.key,
    required this.materialUrl,
    required this.fileType,
  });

  @override
  State<ProtectedMaterialFrame> createState() => _ProtectedMaterialFrameState();
}

class _ProtectedMaterialFrameState extends State<ProtectedMaterialFrame> {
  late final String _viewType;

  @override
  void initState() {
    super.initState();
    _viewType = 'pindo-mat-${DateTime.now().microsecondsSinceEpoch}-${widget.materialUrl.hashCode}';
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int _) {
      final isImage = widget.materialUrl.toLowerCase().contains('.png') ||
          widget.materialUrl.toLowerCase().contains('.jpg') ||
          widget.materialUrl.toLowerCase().contains('.jpeg');

      if (isImage) {
        final img = web.document.createElement('img') as web.HTMLImageElement;
        img.src = widget.materialUrl;
        img.style.width = '100%';
        img.style.height = '100%';
        img.style.objectFit = 'contain';
        img.style.userSelect = 'none';
        img.style.pointerEvents = 'none';
        return img;
      }

      final iframe = web.document.createElement('iframe') as web.HTMLIFrameElement;
      iframe.src = '${widget.materialUrl}#toolbar=0&navpanes=0&scrollbar=1';
      iframe.style.width = '100%';
      iframe.style.height = '100%';
      iframe.style.border = 'none';
      iframe.style.backgroundColor = '#0A0F1D';
      return iframe;
    });
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewType);
  }
}
