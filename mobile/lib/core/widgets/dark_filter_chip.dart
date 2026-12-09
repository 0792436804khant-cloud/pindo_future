import 'package:flutter/material.dart';

/// Filter chip for the app's dark screens.
///
/// Material's FilterChip / ChoiceChip take their colours partly from the app's light theme, and
/// on some phones the unselected chip came out white with white text, so the subject names were
/// invisible. This chip paints every colour itself.
class DarkFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color accent;
  final double fontSize;

  static const Color unselectedBackground = Color(0xFF111827);
  static const Color unselectedText = Color(0xFFE5E7EB);
  static const Color selectedText = Color(0xFF070B14);

  const DarkFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.accent = const Color(0xFF00E5FF),
    this.fontSize = 12,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: selected ? accent : unselectedBackground,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: selected ? accent : Colors.white.withValues(alpha: 0.16)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  const Icon(Icons.check_rounded, size: 14, color: selectedText),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? selectedText : unselectedText,
                    fontSize: fontSize,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
