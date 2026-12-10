import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/impersonation_service.dart';

/// Red strip shown above the whole app while support staff look at an account through the
/// control center: read-only, time-limited, with a one-tap exit.
class ImpersonationBanner extends StatefulWidget {
  final ImpersonationSession session;
  final Future<void> Function() onExit;
  final Widget child;

  const ImpersonationBanner({super.key, required this.session, required this.onExit, required this.child});

  @override
  State<ImpersonationBanner> createState() => _ImpersonationBannerState();
}

class _ImpersonationBannerState extends State<ImpersonationBanner> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      if (DateTime.now().isAfter(widget.session.expiresAt)) {
        widget.onExit();
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final minutes = widget.session.expiresAt.difference(DateTime.now()).inMinutes.clamp(0, 999);
    final by = widget.session.adminName.isEmpty ? '' : ' · بواسطة ${widget.session.adminName}';

    return Column(
      children: [
        Material(
          color: const Color(0xFFB91C1C),
          child: SafeArea(
            bottom: false,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  children: [
                    const Icon(Icons.visibility_outlined, color: Colors.white, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'وضع الدعم (قراءة فقط): حساب ${widget.session.user.name}$by · ينتهي خلال $minutes د',
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('impersonation_exit'),
                      onPressed: widget.onExit,
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                      child: const Text('خروج'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}
