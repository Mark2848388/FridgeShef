import 'package:flutter/material.dart';
import 'ai.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

String _s(dynamic v) => v == null ? '' : v.toString();

/// Убираем остатки markdown, если модель всё-таки его прислала.
String _clean(String s) => s
    .replaceAll(RegExp(r'\*\*|__|`'), '')
    .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
    .trim();

/// Чат с шефом: любой вопрос про еду → совет или рецепт, фото и ссылки на видео.
/// Лимит — один вопрос в минуту (хранится на устройстве, переживает перезапуск).
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final input = TextEditingController();
  final focus = FocusNode();
  final _sc = ScrollController();
  List<Map<String, dynamic>> msgs = Store.chat;
  bool busy = false;
  int left = 0;

  static const _ideas = [
    'Как приготовить борщ?',
    'Чем заменить сливки в соусе?',
    'Что быстро сделать из яиц и сыра?',
    'Как понять, что курица готова?',
  ];

  @override
  void initState() {
    super.initState();
    left = _remaining();
    focus.addListener(() {
      if (focus.hasFocus) Future.delayed(const Duration(milliseconds: 350), _toBottom);
    });
    _toBottom(animate: false);
  }

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    _sc.dispose();
    super.dispose();
  }

  /// Сколько секунд осталось до следующего вопроса.
  int _remaining() {
    final last = Store.lastChatAt;
    if (last == 0) return 0;
    final passed = DateTime.now().millisecondsSinceEpoch - last;
    if (passed < 0) return Store.chatCooldown; // часы переведены назад
    final ms = Store.chatCooldown * 1000 - passed;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  void _tick() {
    final l = _remaining();
    if (l != left && mounted) setState(() => left = l);
  }

  void _toBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_sc.hasClients) return;
      final end = _sc.position.maxScrollExtent;
      if (animate) {
        _sc.animateTo(end, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      } else {
        _sc.jumpTo(end);
      }
    });
  }

  /// Последние реплики для контекста («а можно без сметаны?»).
  List<Map<String, String>> _history() {
    final h = <Map<String, String>>[];
    final tail = msgs.length > 6 ? msgs.sublist(msgs.length - 6) : msgs;
    for (final m in tail) {
      // Support both current 'text' and older 'reply' keys.
      var t = _s(m['text']).isNotEmpty ? _s(m['text']) : _s(m['reply']);
      if (m['role'] == 'user') {
        if (t.trim().isNotEmpty) h.add({'role': 'user', 'content': t});
      } else {
        final rc = m['recipe'];
        if (rc is Map) t += '\n[Показан рецепт: ${_s(rc['title'])}]';
        if (t.trim().isNotEmpty) h.add({'role': 'assistant', 'content': t});
      }
    }
    return h;
  }

  Future<void> _send() async {
    final q = input.text.trim();
    if (q.isEmpty || busy) return;
    if (_remaining() > 0) {
      _tick();
      return snack(context, 'Не удалось отправить запрос, попробуй ещё раз.');
    }
    final history = _history();
    final userMsg = <String, dynamic>{
      'role': 'user',
      'text': q,
      'ts': DateTime.now().millisecondsSinceEpoch,
    };
    setState(() {
      msgs.add(userMsg);
      busy = true;
    });
    input.clear();
    focus.unfocus();
    Store.lastChatAt = DateTime.now().millisecondsSinceEpoch;
    _tick();
    _toBottom();

    try {
      final a = await Ai.chat(q, history);
      // Ai.chat returns 'reply'; UI expects 'text' for both history and bubbles.
      msgs.add({
        'role': 'chef',
        'ts': DateTime.now().millisecondsSinceEpoch,
        'text': (a['reply'] ?? '').toString(),
        'dish': a['dish'],
        'dish_en': a['dish_en'],
        'recipe': a['recipe'],
      });
      Store.saveChat(msgs);
    } catch (e) {
      // ошибка (нет сети, сбой модели) — вопрос возвращаем в поле, лимит не списываем
      msgs.remove(userMsg);
      Store.lastChatAt = 0;
      if (mounted) {
        input.text = q;
        snack(context, '$e');
      }
    }
    if (!mounted) return;
    setState(() => busy = false);
    _tick();
    _toBottom();
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Очистить чат?'),
        content: const Text('История переписки с шефом будет удалена.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Нет')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Очистить')),
        ],
      ),
    );
    if (ok == true) {
      setState(() => msgs.clear());
      Store.saveChat(msgs);
    }
  }

  // ── оформление ──

  Widget _avatar() {
    final s = Theme.of(context).colorScheme;
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: s.primaryContainer, shape: BoxShape.circle),
      child: const Text('👨‍🍳', style: TextStyle(fontSize: 19)),
    );
  }

  Widget _userBubble(String text) {
    final s = Theme.of(context).colorScheme;
    final maxW = MediaQuery.of(context).size.width * 0.82;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: s.primary,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(20),
                topRight: Radius.circular(20),
                bottomLeft: Radius.circular(20),
                bottomRight: Radius.circular(5),
              ),
            ),
            child: SelectableText(text,
                style: TextStyle(color: s.onPrimary, fontSize: 15.5, height: 1.35)),
          ),
        ),
      ),
    );
  }

  Widget _chefBubble(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cardColor(context),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withAlpha(110)),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(5),
          topRight: Radius.circular(20),
          bottomLeft: Radius.circular(20),
          bottomRight: Radius.circular(20),
        ),
      ),
      child: SelectableText(text, style: const TextStyle(fontSize: 15.5, height: 1.4)),
    );
  }

  Widget _chefMsg(Map<String, dynamic> m) {
    // Prefer 'text'; fall back to legacy 'reply' from older saves.
    final text = _clean(_s(m['text']).isNotEmpty ? _s(m['text']) : _s(m['reply']));
    final dish = _s(m['dish']).trim();
    final rc = m['recipe'];
    final recipe = rc is Map ? Map<String, dynamic>.from(rc) : null;
    final mediaDish = dish.isNotEmpty ? dish : (recipe != null ? _s(recipe['title']) : '');
    final dishEn = _s(m['dish_en']).trim();
    final maxW = MediaQuery.of(context).size.width - 12 - 12 - 36 - 8;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _avatar(),
        const SizedBox(width: 8),
        SizedBox(
          width: maxW,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (text.isNotEmpty) Align(alignment: Alignment.centerLeft, child: _chefBubble(text)),
            if (mediaDish.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: DishMedia(dish: mediaDish, dishEn: dishEn.isEmpty ? null : dishEn),
              ),
            if (recipe != null)
              RecipeCard(recipe: recipe, showMedia: false, margin: const EdgeInsets.only(top: 8)),
          ]),
        ),
      ]),
    );
  }

  Widget _typing() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Row(children: [
        _avatar(),
        const SizedBox(width: 8),
        _chefBubble('Шеф думает…'),
      ]),
    );
  }

  Widget _empty() {
    final t = Theme.of(context).textTheme;
    final s = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('👨‍🍳', style: TextStyle(fontSize: 56)),
          const SizedBox(height: 10),
          Text('Спроси шефа',
              style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            'Рецепт, замена продукта, совет по готовке — отвечу, покажу фото блюда и дам ссылку на видео.',
            textAlign: TextAlign.center,
            style: t.bodyMedium?.copyWith(color: s.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final idea in _ideas)
                ActionChip(
                  backgroundColor: cardColor(context),
                  label: Text(idea),
                  onPressed: () {
                    input.text = idea;
                    input.selection = TextSelection.collapsed(offset: idea.length);
                    focus.requestFocus();
                  },
                ),
            ],
          ),
        ]),
      ),
    );
  }

  Widget _inputBar() {
    final s = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 12.5, color: s.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: cardColor(context),
        border: Border(top: BorderSide(color: s.outlineVariant.withAlpha(110))),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (left > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Text('⏳ Следующий вопрос через $left с', style: muted),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: left / Store.chatCooldown,
                    minHeight: 5,
                  ),
                ),
              ),
            ]),
          ),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: TextField(
              controller: input,
              focusNode: focus,
              minLines: 1,
              maxLines: 4,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                counterText: '',
                hintText: left > 0
                    ? 'Можно писать — отправится через $left с'
                    : 'Спроси про рецепт или совет…',
                filled: true,
                fillColor: s.surface,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: input,
            builder: (c, v, _) => IconButton.filled(
              onPressed: (v.text.trim().isNotEmpty && !busy && left == 0) ? _send : null,
              icon: busy
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.arrow_upward),
            ),
          ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final count = msgs.length + (busy ? 1 : 0);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: s.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        titleSpacing: 16,
        title: Row(children: [
          _avatar(),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Шеф-повар',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            Text('ИИ-помощник · без ожидания',
                style: TextStyle(fontSize: 12, color: s.onSurfaceVariant)),
          ]),
        ]),
        actions: [
          if (msgs.isNotEmpty)
            IconButton(tooltip: 'Очистить чат', onPressed: _clear, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: count == 0
              ? _empty()
              : ListView.builder(
                  controller: _sc,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: count,
                  itemBuilder: (c, i) {
                    if (i >= msgs.length) return _typing();
                    final m = msgs[i];
                    return m['role'] == 'user' ? _userBubble(_s(m['text'])) : _chefMsg(m);
                  },
                ),
        ),
        _inputBar(),
      ]),
    );
  }
}
