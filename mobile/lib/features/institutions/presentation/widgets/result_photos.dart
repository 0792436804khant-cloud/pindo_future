import 'package:flutter/material.dart';

/// The photos of one student's result (certificate, ceremony...): a strip of thumbnails that opens
/// a full-screen viewer you swipe through.
class ResultPhotos extends StatelessWidget {
  final List<String> urls;
  final double size;

  const ResultPhotos({super.key, required this.urls, this.size = 64});

  static List<String> of(Map<String, dynamic> item) =>
      ((item['photos'] as List?) ?? const []).map((e) => e.toString()).where((u) => u.isNotEmpty).toList();

  @override
  Widget build(BuildContext context) {
    if (urls.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: size,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: urls.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, i) => GestureDetector(
          key: Key('result_photo_$i'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => _PhotoViewer(urls: urls, initial: i),
            fullscreenDialog: true,
          )),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.network(
              urls[i],
              width: size * 1.3,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                width: size * 1.3,
                color: const Color(0xFF1E293B),
                child: const Icon(Icons.broken_image_outlined, color: Colors.white30),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoViewer extends StatefulWidget {
  final List<String> urls;
  final int initial;
  const _PhotoViewer({required this.urls, required this.initial});

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / ${widget.urls.length}'),
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: widget.urls.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (_, i) => InteractiveViewer(
          maxScale: 4,
          child: Center(
            child: Image.network(widget.urls[i],
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, color: Colors.white30, size: 48)),
          ),
        ),
      ),
    );
  }
}
