/// Algerian account numbers as people type them: a 20-digit RIP, or a CCP number with or without
/// its key. Same rules as the server (`App\Support\PostalAccount`). The key rule is a sign of a
/// typing mistake to look at, never a reason to refuse.
class PostalAccount {
  /// 20 digits (RIP), or 10 digits (CCP).
  final String number;

  /// The CCP number inside it; null for an account of another bank.
  final String? ccp;

  /// Null when there is no key to check.
  final bool? keyMatches;

  const PostalAccount._(this.number, this.ccp, this.keyMatches);

  static const int ripLength = 20;

  /// Null when digits are missing or there are too many.
  static PostalAccount? parse(String typed) {
    final d = digits(typed);
    if (d.length == ripLength) {
      if (!d.startsWith('007')) return PostalAccount._(d, null, null);
      final ccp = d.substring(8, 18);
      return PostalAccount._(d, ccp, ripOf(ccp) == d);
    }
    if (d.length < 5 || d.length > 12) return null;
    // The CCP number followed by its two-digit key: 11 or 12 digits, or written apart («41475368 76»).
    final keyApart = RegExp(r'^\D*\d{3,10}\D+\d{2}\D*$').hasMatch(latin(typed));
    final ccp = (d.length > 10 || keyApart ? d.substring(0, d.length - 2) : d).padLeft(10, '0');
    return PostalAccount._(ccp, ccp, null);
  }

  static String ripOf(String ccp) {
    final padded = ccp.padLeft(10, '0');
    final rest = (int.parse(padded) * 100) % 97 + 85;
    return '00799999$padded${(97 - (rest >= 97 ? rest - 97 : rest)).toString().padLeft(2, '0')}';
  }

  /// The digits only, whatever keyboard they were typed with.
  static String digits(String typed) => latin(typed).replaceAll(RegExp('[^0-9]'), '');

  static String latin(String text) => String.fromCharCodes(text.runes.map((r) {
        if (r >= 0x0660 && r <= 0x0669) return r - 0x0660 + 0x30;
        if (r >= 0x06F0 && r <= 0x06F9) return r - 0x06F0 + 0x30;
        return r;
      }));
}
