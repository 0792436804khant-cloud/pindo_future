import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/dark_filter_chip.dart';
import '../../teachers/data/teacher_page_api.dart';
import '../data/search_api.dart';

/// What one result says about itself.
String searchKindLabel(SearchResult r) => switch (r.kind) {
      SearchKind.teacher => 'أستاذ',
      SearchKind.live => 'لايف الآن',
      SearchKind.institution => r.institutionType == 'academy' ? 'أكاديمية' : 'مدرسة لغات',
      SearchKind.cohort => 'فوج',
    };

/// Full-screen search: results change with every typed letter.
class SearchScreen extends StatefulWidget {
  final ValueChanged<SearchResult> onOpen;
  final SearchApi? api;

  /// Starts on one kind: teacher, live, school, academy or cohort.
  final String? initialType;

  /// The teachers this student follows, offered before anything is typed.
  final Future<List<FollowedTeacher>> Function()? followed;

  const SearchScreen({super.key, required this.onOpen, this.api, this.initialType, this.followed});

  static const List<(String?, String)> types = [
    (null, 'الكل'),
    ('teacher', 'أساتذة'),
    ('live', 'لايف الآن'),
    ('school', 'مدارس اللغات'),
    ('academy', 'أكاديميات'),
    ('cohort', 'أفواج'),
  ];

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const Color _cyan = Color(0xFF00E5FF);
  static const Color _card = Color(0xFF111A2E);
  static const Duration _pause = Duration(milliseconds: 120);
  static const List<String> _subjects = ['الرياضيات', 'الفيزياء', 'العلوم', 'الإنجليزية', 'الفرنسية', 'الفلسفة'];

  late final SearchApi _api = widget.api ?? SearchApi();
  final TextEditingController _text = TextEditingController();
  late String? _type = widget.initialType;

  /// Answers already received, so that deleting a letter shows its results at once.
  final Map<String, SearchPage> _known = {};
  SearchPage? _page;
  bool _loading = false;
  bool _loadingMore = false;
  bool _failed = false;
  Timer? _timer;
  int _request = 0;

  List<FollowedTeacher> _followed = const [];

  String get _query => _text.text.trim();
  String get _key => '$_type|$_query';

  /// Nothing typed and no kind chosen: suggestions instead of results.
  bool get _idle => _query.isEmpty && _type == null;

  @override
  void initState() {
    super.initState();
    if (!_idle) _load();
    _loadFollowed();
    TeacherPageApi.followChanges.addListener(_loadFollowed);
  }

  Future<void> _loadFollowed() async {
    try {
      final followed = await widget.followed?.call();
      if (mounted && followed != null) setState(() => _followed = followed);
    } catch (_) {
      // The search works without this list.
    }
  }

  @override
  void dispose() {
    TeacherPageApi.followChanges.removeListener(_loadFollowed);
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed() {
    _timer?.cancel();
    _request++;
    final known = _known[_key];
    setState(() {
      _failed = false;
      _loadingMore = false;
      _loading = !_idle && known == null;
      // The previous results stay until the new ones arrive: no flicker between letters.
      if (_idle || known != null) _page = known;
    });
    if (_loading) _timer = Timer(_pause, _load);
  }

  Future<void> _load() async {
    _timer?.cancel();
    if (_idle) return;
    final request = ++_request;
    final key = _key;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final page = await _api.search(_query, type: _type);
      // Live classes start and end: they are always asked again.
      if (_type != 'live') _known[key] = page;
      if (!mounted || request != _request) return;
      setState(() {
        _page = page;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _page = null;
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _more() async {
    final page = _page;
    if (page == null || _loadingMore) return;
    final request = _request;
    final key = _key;
    setState(() => _loadingMore = true);
    try {
      final next = await _api.search(_query, type: _type, offset: page.items.length);
      if (!mounted || request != _request) return;
      final all = SearchPage([...page.items, ...next.items], total: next.total, hasMore: next.hasMore && next.items.isNotEmpty);
      if (_type != 'live') _known[key] = all;
      setState(() => _page = all);
    } catch (_) {
      if (mounted && request == _request) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر تحميل المزيد. أعد المحاولة.')));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loadingMore = false);
    }
  }

  void _fill(String word) {
    _text.value = TextEditingValue(text: word, selection: TextSelection.collapsed(offset: word.length));
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF070B14),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(children: [
                _box(),
                _types(),
                SizedBox(
                  height: 3,
                  child: _loading
                      ? const LinearProgressIndicator(key: Key('search_loading'), color: _cyan, backgroundColor: Colors.transparent)
                      : null,
                ),
                Expanded(child: _body()),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _box() => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(children: [
          IconButton(
            tooltip: 'رجوع',
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: TextField(
              key: const Key('search_field'),
              controller: _text,
              autofocus: true,
              maxLength: 100,
              onChanged: (_) => _changed(),
              onSubmitted: (_) => _load(),
              textInputAction: TextInputAction.search,
              style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w600),
              cursorColor: _cyan,
              decoration: InputDecoration(
                counterText: '',
                hintText: 'أستاذ، مدرسة، أكاديمية، لايف، مادة…',
                hintStyle: const TextStyle(color: Colors.white38, fontSize: 14.5),
                prefixIcon: const Icon(Icons.search_rounded, color: _cyan),
                suffixIcon: _text.text.isEmpty
                    ? null
                    : IconButton(
                        key: const Key('search_clear'),
                        tooltip: 'مسح',
                        icon: const Icon(Icons.close_rounded, color: Colors.white70),
                        onPressed: () => _fill(''),
                      ),
                filled: true,
                fillColor: _card,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ]),
      );

  Widget _types() => SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final (type, label) in SearchScreen.types)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: Center(
                  child: DarkFilterChip(
                    key: Key('search_type_${type ?? 'all'}'),
                    label: label,
                    selected: _type == type,
                    accent: _cyan,
                    fontSize: 12.5,
                    onTap: () {
                      if (_type == type) return;
                      _type = type;
                      _page = null;
                      _changed();
                    },
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _body() {
    if (_idle) return _suggestions();
    if (_failed) {
      return _message(
        const Key('search_error'),
        Icons.wifi_off_rounded,
        'تعذّر البحث الآن. تحقّق من اتصال الإنترنت.',
        TextButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded, color: _cyan),
          label: const Text('إعادة المحاولة', style: TextStyle(color: _cyan, fontWeight: FontWeight.bold)),
        ),
      );
    }
    final page = _page;
    if (page == null) return const SizedBox.shrink();
    if (page.items.isEmpty) {
      if (_loading) return const SizedBox.shrink();
      return _message(
        const Key('search_empty'),
        Icons.search_off_rounded,
        _query.isEmpty
            ? (_type == 'live' ? 'لا توجد حصة مباشرة الآن.' : 'لا توجد نتائج هنا بعد.')
            : 'لا توجد نتائج لـ «$_query». جرّب أول حروف الاسم فقط، بالعربية أو بالفرنسية.',
      );
    }
    return ListView.builder(
      key: const Key('search_results'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      itemCount: page.items.length + (page.hasMore ? 1 : 0),
      itemBuilder: (_, i) => i < page.items.length ? _row(page.items[i]) : _moreButton(),
    );
  }

  Widget _moreButton() => TextButton(
        key: const Key('search_more'),
        onPressed: _loadingMore ? null : _more,
        child: Text(_loadingMore ? 'جاري التحميل…' : 'عرض المزيد', style: const TextStyle(color: _cyan, fontWeight: FontWeight.bold)),
      );

  Widget _suggestions() => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_followed.isNotEmpty) ...[
            const Text('أساتذة تتابعهم', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            for (final t in _followed)
              _row(SearchResult(
                kind: SearchKind.teacher,
                id: t.id,
                name: t.name,
                subtitle: t.openCohorts > 0 ? 'أفواج مفتوحة: ${t.openCohorts}' : t.subjects.join('، '),
                imageUrl: t.avatarUrl,
                verified: t.verified,
                teacherId: t.teacherId,
              )),
            const SizedBox(height: 16),
          ],
          const Text('ابدأ بأول حرف من الاسم', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('أو اختر مادة:', style: TextStyle(color: Colors.white60, fontSize: 13)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final s in _subjects) DarkFilterChip(label: s, selected: false, accent: _cyan, fontSize: 13, onTap: () => _fill(s)),
          ]),
        ],
      );

  Widget _message(Key key, IconData icon, String text, [Widget? action]) => ListView(
        key: key,
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
        children: [
          Icon(icon, color: Colors.white24, size: 44),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.5)),
          if (action != null) Center(child: action),
        ],
      );

  Widget _row(SearchResult r) {
    final live = r.isLive || r.kind == SearchKind.live;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: Key('search_result_${r.kind.name}_${r.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => widget.onOpen(r),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              _avatar(r, live),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: _name(r.name)),
                    if (r.verified) ...[
                      const SizedBox(width: 4),
                      const Icon(Icons.verified_rounded, color: Color(0xFF38BDF8), size: 16),
                    ],
                  ]),
                  const SizedBox(height: 2),
                  Text(
                    // A school's subtitle already begins with its kind.
                    r.kind == SearchKind.institution && r.subtitle.isNotEmpty
                        ? r.subtitle
                        : [searchKindLabel(r), r.subtitle].where((t) => t.isNotEmpty).join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                  ),
                  if (r.offers.isNotEmpty)
                    Text(r.offers.join('، '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 11.5)),
                ]),
              ),
              if (live) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(8)),
                  child: Text(r.canJoin ? 'ادخل الآن' : 'مباشر',
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _avatar(SearchResult r, bool live) {
    final icon = switch (r.kind) {
      SearchKind.live => Icons.sensors_rounded,
      SearchKind.institution => r.institutionType == 'academy' ? Icons.workspace_premium_outlined : Icons.apartment_rounded,
      SearchKind.cohort => Icons.groups_rounded,
      SearchKind.teacher => null,
    };
    final url = r.imageUrl;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: live ? const Color(0xFFEF4444) : Colors.transparent, width: 2),
      ),
      child: CircleAvatar(
        radius: 22,
        backgroundColor: const Color(0xFF7C4DFF).withValues(alpha: 0.35),
        foregroundImage: url != null ? NetworkImage(url) : null,
        // A picture that cannot be loaded leaves the letter or icon behind it.
        onForegroundImageError: url != null ? (_, __) {} : null,
        child: icon != null
            ? Icon(icon, color: Colors.white, size: 22)
            : Text(r.name.isNotEmpty ? r.name.characters.first.toUpperCase() : 'أ',
                style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
      ),
    );
  }

  /// The typed letters stand out in the name.
  Widget _name(String name) {
    const style = TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600);
    final query = _query.toLowerCase();
    final lower = name.toLowerCase();
    final at = query.isEmpty || lower.length != name.length ? -1 : lower.indexOf(query);
    if (at < 0) return Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    return Text.rich(
      TextSpan(style: style, children: [
        TextSpan(text: name.substring(0, at)),
        TextSpan(text: name.substring(at, at + query.length), style: const TextStyle(color: _cyan, fontWeight: FontWeight.w900)),
        TextSpan(text: name.substring(at + query.length)),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// The box shown on a dashboard: a tap opens the full search.
class SearchEntry extends StatelessWidget {
  /// Opens the search on one kind, or on everything when null.
  final ValueChanged<String?> onSearch;

  const SearchEntry({super.key, required this.onSearch});

  static const Color _cyan = Color(0xFF00E5FF);

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('search_entry'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          label: 'بحث',
          child: Material(
            color: const Color(0xFF111A2E),
            borderRadius: BorderRadius.circular(26),
            child: InkWell(
              key: const Key('search_entry_box'),
              borderRadius: BorderRadius.circular(26),
              onTap: () => onSearch(null),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: _cyan.withValues(alpha: 0.45), width: 1.5),
                ),
                child: const Row(children: [
                  Icon(Icons.search_rounded, color: _cyan, size: 24),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text('ابحث عن أستاذ، مدرسة، أكاديمية، لايف…',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white60, fontSize: 14.5)),
                  ),
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (type, label) in SearchScreen.types.skip(1))
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: DarkFilterChip(
                  key: Key('search_entry_$type'),
                  label: label,
                  selected: false,
                  accent: _cyan,
                  fontSize: 12.5,
                  onTap: () => onSearch(type),
                ),
              ),
          ]),
        ),
      ],
    );
  }
}
