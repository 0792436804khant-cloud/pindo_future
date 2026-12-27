import 'package:flutter/material.dart';

import '../../../../core/config/platform_payment_config.dart';
import '../../domain/entities/cohort_offers.dart';
import 'free/free_ui.dart';

/// The offers being edited in a form: which ones are sold and at what price.
class CohortOffersController extends ChangeNotifier {
  final Map<String, bool> _sold;
  final Map<String, TextEditingController> _prices;
  bool _extraIsPaid;
  final TextEditingController extraPrice;

  CohortOffersController({
    CohortOffers offers = const CohortOffers(live: 2500, library: 1500, bundle: 3500),
    bool extraIsPaid = false,
    int extraPriceDzd = 0,
  })  : _sold = {for (final t in types) t: offers.priceOf(t) != null},
        _prices = {for (final t in types) t: TextEditingController(text: '${offers.priceOf(t) ?? ''}')},
        _extraIsPaid = extraIsPaid,
        extraPrice = TextEditingController(text: extraPriceDzd > 0 ? '$extraPriceDzd' : '500') {
    for (final c in [..._prices.values, extraPrice]) {
      c.addListener(notifyListeners);
    }
  }

  static const types = [CohortOffers.liveOnly, CohortOffers.libraryOnly, CohortOffers.fullBundle];

  bool sells(String type) => _sold[type]!;
  TextEditingController priceField(String type) => _prices[type]!;
  bool get extraIsPaid => _extraIsPaid;

  void setSold(String type, bool value) {
    _sold[type] = value;
    notifyListeners();
  }

  void setExtraIsPaid(bool value) {
    _extraIsPaid = value;
    notifyListeners();
  }

  int? _price(String type) {
    final value = sells(type) ? int.tryParse(_prices[type]!.text.trim()) : null;
    return value == null || value < 0 ? null : value;
  }

  CohortOffers get offers => CohortOffers(
        live: _price(CohortOffers.liveOnly),
        library: _price(CohortOffers.libraryOnly),
        bundle: _price(CohortOffers.fullBundle),
      );

  /// Everything sold here costs nothing.
  bool get allFree => _sold.containsValue(true) && error == null && offers.isFree;

  /// At least one offer is free, so the administration has to agree first.
  bool get someFree => types.any((t) => offers.priceOf(t) == 0);

  /// Why the offers cannot be saved, in words; null when they are fine. The server checks the same.
  String? get error {
    if (!_sold.containsValue(true)) return 'اختر عرضاً واحداً على الأقل: الحصص، المكتبة، أو الاثنين معاً.';
    for (final t in types) {
      if (sells(t) && _price(t) == null) return 'اكتب سعر «${CohortOffers.nameOf(t)}»، أو 0 إن كان مجانياً.';
    }
    final o = offers;
    if (o.bundle != null) {
      if (o.bundle! < (o.live ?? 0) || o.bundle! < (o.library ?? 0)) {
        return 'سعر الباقة الكاملة لا يمكن أن يكون أقل من سعر الحصص وحدها أو المكتبة وحدها.';
      }
      if (o.live != null && o.library != null && o.bundle! > o.live! + o.library!) {
        return 'سعر الباقة الكاملة أكبر من مجموع الحصص والمكتبة.';
      }
    }
    return null;
  }

  String? get extraError =>
      extraIsPaid && !allFree && (int.tryParse(extraPrice.text.trim()) ?? 0) <= 0 ? 'اكتب سعر الحصة الإضافية.' : null;

  Map<String, dynamic> toPayload() {
    final o = offers;
    return {
      'sells_live': o.live != null,
      'live_sessions_price': (o.live ?? 0).toDouble(),
      'sells_library': o.library != null,
      'library_price': (o.library ?? 0).toDouble(),
      'sells_bundle': o.bundle != null,
      'bundle_price': (o.bundle ?? 0).toDouble(),
    };
  }

  Map<String, dynamic> extraPayload() => {
        'extra_sessions_is_paid': extraIsPaid && !allFree,
        'extra_session_price_dzd': extraIsPaid && !allFree ? (double.tryParse(extraPrice.text.trim()) ?? 0.0) : 0.0,
      };

  @override
  void dispose() {
    for (final c in [..._prices.values, extraPrice]) {
      c.dispose();
    }
    super.dispose();
  }
}

/// One switch and one price per offer, with what is left after the platform's commission.
class CohortOffersEditor extends StatelessWidget {
  final CohortOffersController controller;

  /// Also asks whether extra sessions are paid, and their price.
  final bool withExtraSessions;

  /// Who keeps the net amount: «ربحك» for a teacher, «للمؤسسة» for an institution.
  final String netLabel;

  const CohortOffersEditor({
    super.key,
    required this.controller,
    this.withExtraSessions = false,
    this.netLabel = 'ربحك',
  });

  static const _hints = {
    CohortOffers.liveOnly: 'حضور الحصص المباشرة، بدون المكتبة',
    CohortOffers.libraryOnly: 'التسجيلات والملفات، بدون الحصص المباشرة',
    CohortOffers.fullBundle: 'الحصص والمكتبة معاً بسعر واحد',
  };

  static const _colors = {
    CohortOffers.liveOnly: Color(0xFF00E5FF),
    CohortOffers.libraryOnly: Color(0xFF34D399),
    CohortOffers.fullBundle: Color(0xFFF59E0B),
  };

  int _net(String type) {
    final o = controller.offers;
    return PlatformPaymentConfig.calculateCommission(
      totalPriceDzd: o.priceOf(type) ?? 0,
      packageName: type,
      packageType: type,
      livePriceDzd: o.live,
      libraryPriceDzd: o.library,
    ).teacherPayoutDzd;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final offers = controller.offers;
          final error = controller.error ?? (withExtraSessions ? controller.extraError : null);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final type in CohortOffersController.types)
                _row(
                  id: type,
                  title: CohortOffers.nameOf(type),
                  hint: _hints[type]!,
                  color: _colors[type]!,
                  isOn: controller.sells(type),
                  onChanged: (v) => controller.setSold(type, v),
                  field: controller.priceField(type),
                  net: switch (offers.priceOf(type)) {
                    null => null,
                    0 => 'مجاني',
                    _ => '$netLabel: ${_net(type)} دج',
                  },
                ),
              if (withExtraSessions && !controller.allFree)
                _row(
                  id: 'extra',
                  title: 'الحصص الإضافية مدفوعة',
                  hint: 'يدفع المشترك ثمن كل حصة إضافية وحدها',
                  color: const Color(0xFFC4B5FD),
                  isOn: controller.extraIsPaid,
                  onChanged: controller.setExtraIsPaid,
                  field: controller.extraPrice,
                  net: 'للحصة الواحدة',
                ),
              if (controller.someFree)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FreeUi.note(
                    'السعر 0 يعني مجاني: توافق الإدارة أولاً، ثم يرسل التلميذ طلب دخول وأنت تقبله أو ترفضه. لا يظهر له أي دفع.',
                    FreeUi.green,
                    icon: Icons.volunteer_activism_rounded,
                    key: const Key('offers_free_note'),
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(error,
                      key: const Key('offers_error'),
                      style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12, fontWeight: FontWeight.w600)),
                ),
            ],
          );
        },
      );

  Widget _row({
    required String id,
    required String title,
    required String hint,
    required Color color,
    required bool isOn,
    required ValueChanged<bool> onChanged,
    required TextEditingController field,
    String? net,
  }) =>
      Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        decoration: BoxDecoration(
          color: isOn ? color.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isOn ? color.withValues(alpha: 0.45) : Colors.white12),
        ),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    style: TextStyle(
                        color: isOn ? Colors.white : Colors.white60, fontSize: 13, fontWeight: FontWeight.bold)),
                Text(hint, style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ]),
            ),
            Switch(key: Key('offer_switch_$id'), value: isOn, activeThumbColor: color, onChanged: onChanged),
          ]),
          if (isOn)
            Row(children: [
              Expanded(
                child: TextField(
                  key: Key('offer_price_$id'),
                  controller: field,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '0 = مجاني',
                    hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
                    suffixText: 'دج',
                    suffixStyle: const TextStyle(color: Colors.white54),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                  ),
                ),
              ),
              if (net != null) ...[
                const SizedBox(width: 12),
                Text(net, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ]),
        ]),
      );
}
