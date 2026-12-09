import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;
import 'protected_web_video_player_stub.dart' show ProtectedVideoController;

export 'protected_web_video_player_stub.dart' show ProtectedVideoController;

class ProtectedWebVideoPlayer extends StatefulWidget {
  final String streamUrl;
  final bool isPlaying;
  final ProtectedVideoController? controller;
  final VoidCallback? onSecurityViolation;

  const ProtectedWebVideoPlayer({
    super.key,
    required this.streamUrl,
    this.isPlaying = true,
    this.controller,
    this.onSecurityViolation,
  });

  @override
  State<ProtectedWebVideoPlayer> createState() => _ProtectedWebVideoPlayerState();
}

class _ProtectedWebVideoPlayerState extends State<ProtectedWebVideoPlayer> {
  late final String _viewType;
  web.HTMLVideoElement? _videoElement;

  @override
  void initState() {
    super.initState();
    _viewType = 'pindo-video-${DateTime.now().microsecondsSinceEpoch}-${widget.streamUrl.hashCode}';
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final video = web.document.createElement('video') as web.HTMLVideoElement;
      video.src = widget.streamUrl;
      // Strictly disable browser native controls (hides download/cast/save menu)
      video.controls = false;
      video.autoplay = widget.isPlaying;
      video.playsInline = true;
      video.disablePictureInPicture = true;
      video.setAttribute('controlsList', 'nodownload noplaybackrate');
      video.setAttribute('disablePictureInPicture', 'true');
      video.setAttribute('disableRemotePlayback', 'true');
      video.setAttribute('x-webkit-airplay', 'deny');
      video.setAttribute('playsinline', 'true');
      video.setAttribute('webkit-playsinline', 'true');
      video.style.width = '100%';
      video.style.height = '100%';
      video.style.backgroundColor = 'black';
      video.style.objectFit = 'contain';
      video.style.pointerEvents = 'none';
      video.style.userSelect = 'none';

      video.addEventListener(
        'contextmenu',
        ((web.Event e) {
          e.preventDefault();
        }).toJS,
      );

      // Recordings made in the browser (MediaRecorder WebM) carry no duration, so the browser
      // reports Infinity and the progress bar could not seek. Jumping far past the end makes it
      // scan the file and learn the real duration; then go back to the start.
      var measuringDuration = false;

      double bufferedAhead() {
        final ranges = video.buffered;
        double end = 0;
        for (var i = 0; i < ranges.length; i++) {
          if (ranges.start(i) <= video.currentTime + 0.5) end = ranges.end(i);
        }
        return end;
      }

      video.addEventListener(
        'loadedmetadata',
        ((web.Event _) {
          final dur = video.duration;
          if (!dur.isFinite) {
            measuringDuration = true;
            video.currentTime = 1e101;
            return;
          }
          widget.controller?.updateState(duration: dur, buffering: false, error: false);
        }).toJS,
      );

      video.addEventListener(
        'durationchange',
        ((web.Event _) {
          final dur = video.duration;
          if (!dur.isFinite) return;
          if (measuringDuration) {
            measuringDuration = false;
            video.currentTime = 0;
            if (widget.isPlaying) video.play().toDart.catchError((_) => null);
          }
          widget.controller?.updateState(duration: dur, buffering: false, error: false);
        }).toJS,
      );

      video.addEventListener(
        'progress',
        ((web.Event _) {
          if (!measuringDuration) widget.controller?.updateState(buffered: bufferedAhead());
        }).toJS,
      );

      video.addEventListener(
        'ended',
        ((web.Event _) {
          if (measuringDuration) return;
          widget.controller?.updateState(playing: false, ended: true);
        }).toJS,
      );

      video.addEventListener(
        'timeupdate',
        ((web.Event _) {
          if (measuringDuration) return;
          final pos = video.currentTime;
          final dur = video.duration;
          widget.controller?.updateState(
            position: pos.isFinite ? pos : 0,
            duration: dur.isFinite ? dur : 0,
            playing: !video.paused && !video.ended,
            buffering: false,
            buffered: bufferedAhead(),
          );
        }).toJS,
      );

      video.addEventListener(
        'play',
        ((web.Event _) {
          widget.controller?.updateState(playing: true, buffering: false, ended: false);
        }).toJS,
      );

      video.addEventListener(
        'pause',
        ((web.Event _) {
          widget.controller?.updateState(playing: false);
        }).toJS,
      );

      video.addEventListener(
        'waiting',
        ((web.Event _) {
          widget.controller?.updateState(buffering: true);
        }).toJS,
      );

      video.addEventListener(
        'canplay',
        ((web.Event _) {
          widget.controller?.updateState(buffering: false, error: false);
        }).toJS,
      );

      video.addEventListener(
        'error',
        ((web.Event _) {
          widget.controller?.updateState(
            playing: false,
            buffering: false,
            error: true,
            errMsg: 'تعذر تحميل الفيديو المسجل أو انتهت صلاحية رابط الحماية.',
          );
        }).toJS,
      );

      // Block Safari AirPlay / Picture-in-Picture bypass attempts immediately
      video.addEventListener(
        'enterpictureinpicture',
        ((web.Event _) {
          try {
            web.document.exitPictureInPicture();
          } catch (_) {}
          video.pause();
          widget.onSecurityViolation?.call();
        }).toJS,
      );

      video.addEventListener(
        'webkitpresentationmodechanged',
        ((web.Event _) {
          try {
            final mode = (video as JSObject).getProperty('webkitPresentationMode'.toJS);
            final modeStr = mode?.dartify()?.toString() ?? 'inline';
            if (modeStr == 'picture-in-picture' || modeStr == 'fullscreen') {
              video.pause();
              widget.onSecurityViolation?.call();
            }
          } catch (_) {}
        }).toJS,
      );

      widget.controller?.attach(
        onPlay: () {
          video.play().toDart.catchError((_) => null);
        },
        onPause: () => video.pause(),
        onSeek: (sec) {
          if (video.duration.isFinite && video.duration > 0) {
            video.currentTime = sec.clamp(0.0, video.duration);
          }
        },
        onMute: (muted) => video.muted = muted,
        onSpeed: (speed) => video.playbackRate = speed,
      );

      _videoElement = video;
      return video;
    });
  }

  @override
  void didUpdateWidget(covariant ProtectedWebVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_videoElement != null) {
      if (oldWidget.streamUrl != widget.streamUrl) {
        _videoElement!.src = widget.streamUrl;
      }
      if (oldWidget.isPlaying != widget.isPlaying) {
        if (widget.isPlaying) {
          _videoElement!.play();
        } else {
          _videoElement!.pause();
        }
      }
    }
  }

  @override
  void dispose() {
    _videoElement?.pause();
    _videoElement?.removeAttribute('src');
    _videoElement?.load();
    _videoElement = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.streamUrl.startsWith('http://') && !widget.streamUrl.startsWith('https://')) {
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        child: const Text(
          'رابط الفيديو غير متاح حالياً.',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
      );
    }

    return HtmlElementView(viewType: _viewType);
  }
}
