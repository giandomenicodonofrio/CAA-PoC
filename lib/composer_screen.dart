import 'dart:math';
import 'package:flutter/material.dart';
import 'arasaac.dart';
import 'composer.dart';
import 'profile.dart';

class ComposerScreen extends StatefulWidget {
  const ComposerScreen({super.key, required this.profile, required this.store,
      required this.onSpeak});
  final Profile profile;
  final ProfileStore? store;
  final Future<void> Function(String) onSpeak;
  @override
  State<ComposerScreen> createState() => _ComposerScreenState();
}

class _ComposerScreenState extends State<ComposerScreen> {
  final _sentence = Sentence();
  String _filter = 'Tutte';

  IconData _icon(Word word) => switch (word.id) {
    'water' => Icons.water_drop,
    'food' => Icons.restaurant,
    'toilet' => Icons.wc,
    'play' => Icons.toys,
    'help' => Icons.pan_tool,
    'break' => Icons.pause_circle,
    'core-si' => Icons.check_circle_outline,
    'core-no' => Icons.cancel_outlined,
    'core-io' || 'core-tu' => Icons.person_outline,
    'core-voglio' => Icons.pan_tool_outlined,
    'core-andare' => Icons.directions_walk,
    'core-non' => Icons.block,
    'core-ancora' => Icons.repeat,
    'core-basta' => Icons.stop_circle_outlined,
    _ => Icons.chat_bubble_outline,
  };

  Widget _symbol(Word w) {
    final store = widget.store;
    return ExcludeSemantics(child: w.picture != null && store != null
      ? Image.file(store.image(w.picture!), height: 48, width: 48,
          fit: BoxFit.contain, errorBuilder: (_, __, ___) => Icon(_icon(w), size: 40))
      : Icon(_icon(w), size: 40));
  }

  Future<void> _showSentence() => showDialog<void>(
    context: context, builder: (context) => AlertDialog(
      title: const Text('Frase completa'),
      content: SingleChildScrollView(child: SelectableText(_sentence.text)),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chiudi'))],
    ),
  );

  Widget _tray() => SafeArea(top: false, child: Material(
    elevation: 4, color: Colors.white,
    child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Semantics(liveRegion: true, child: InkWell(
            onTap: _sentence.isEmpty ? null : _showSentence,
            child: Text(_sentence.isEmpty ? 'Seleziona le parole' : _sentence.text,
                maxLines: 2, overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium),
          ))),
          Text('${_sentence.words.length}/${Sentence.limit}'),
        ]),
        if (!_sentence.isEmpty)
          SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final w in _sentence.words)
              Padding(padding: const EdgeInsets.only(right: 6), child: Center(
                  child: Text(w.label, style: const TextStyle(fontWeight: FontWeight.w600)))),
          ])),
        Row(children: [
          IconButton(tooltip: 'Togli ultima parola',
              onPressed: _sentence.isEmpty ? null : () => setState(_sentence.undo),
              icon: const Icon(Icons.backspace_outlined)),
          IconButton(tooltip: 'Cancella frase',
              onPressed: _sentence.isEmpty ? null : () => setState(_sentence.clear),
              icon: const Icon(Icons.delete_outline)),
          Expanded(child: FilledButton.icon(
              onPressed: _sentence.isEmpty ? null : () => widget.onSpeak(_sentence.text),
              icon: const Icon(Icons.volume_up), label: const Text('Parla'))),
        ]),
      ]),
    ),
  ));

  @override
  Widget build(BuildContext context) {
    final words = composerWords(widget.profile, _filter);
    return Scaffold(
      appBar: AppBar(title: const Text('Componi frase')),
      bottomNavigationBar: _tray(),
      body: SafeArea(child: LayoutBuilder(builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final columns = scale > 1.5 || constraints.maxWidth < 300
            ? 1 : constraints.maxWidth >= 600 ? 3 : 2;
        return CustomScrollView(key: ValueKey(_filter), slivers: [
          SliverPadding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            sliver: SliverToBoxAdapter(child: Column(children: [
              Row(children: [
                Expanded(child: OutlinedButton(key: const ValueKey('quick-yes'),
                    onPressed: () => widget.onSpeak('Sì'), child: const Text('Sì'))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(key: const ValueKey('quick-no'),
                    onPressed: () => widget.onSpeak('No'), child: const Text('No'))),
              ]),
              SizedBox(height: max(52.0, 40 * scale), child: ListView(
                scrollDirection: Axis.horizontal, children: [
                  for (final c in ['Tutte', 'Preferiti', ...wordCategories])
                    Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(
                      label: Text(c), selected: _filter == c,
                      onSelected: (_) => setState(() => _filter = c))),
                ],
              )),
            ]))),
          if (words.isEmpty)
            const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24),
              child: Text('Nessuna parola in questa categoria', textAlign: TextAlign.center)))
          else
            SliverPadding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns, mainAxisExtent: 86 + 42 * max(1.0, scale),
                  crossAxisSpacing: 8, mainAxisSpacing: 8),
                delegate: SliverChildBuilderDelegate((context, index) {
                  final w = words[index];
                  return OutlinedButton(
                    key: ValueKey('composer-${w.id}'),
                    style: OutlinedButton.styleFrom(backgroundColor: Colors.white,
                        padding: const EdgeInsets.all(8)),
                    onPressed: _sentence.isFull ? null : () => setState(() => _sentence.add(w)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      _symbol(w), const SizedBox(height: 6),
                      Flexible(child: Text(w.label, textAlign: TextAlign.center,
                          maxLines: 3, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
                    ]),
                  );
                }, childCount: words.length),
              )),
          if (widget.profile.words.any((w) => w.picture != null))
            const SliverPadding(padding: EdgeInsets.all(12),
              sliver: SliverToBoxAdapter(child: Text(arasaacCredit,
                textAlign: TextAlign.center, style: TextStyle(fontSize: 10)))),
        ]);
      })),
    );
  }
}
