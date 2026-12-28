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
    _ => Icons.chat_bubble_outline,
  };

  Widget _symbol(Word w) {
    final store = widget.store;
    if (w.picture != null && store != null) {
      return Image.file(store.image(w.picture!), height: 48, width: 48,
          fit: BoxFit.contain, errorBuilder: (_, __, ___) => Icon(_icon(w), size: 40));
    }
    return Icon(_icon(w), size: 40);
  }

  @override
  Widget build(BuildContext context) {
    final words = composerWords(widget.profile, _filter);
    return Scaffold(
      appBar: AppBar(title: const Text('Componi frase')),
      body: SafeArea(child: Padding(padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: OutlinedButton(
                onPressed: () => widget.onSpeak('Sì'), child: const Text('Sì'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(
                onPressed: () => widget.onSpeak('No'), child: const Text('No'))),
          ]),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(liveRegion: true, child: Text(
                _sentence.isEmpty ? 'Seleziona le parole' : _sentence.text,
                maxLines: 3, overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge)),
            SizedBox(height: 76, child: ListView(
              scrollDirection: Axis.horizontal,
              children: [for (final w in _sentence.words)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center,
                      children: [_symbol(w), Text(w.label, overflow: TextOverflow.ellipsis)])),
              ],
            )),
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
            if (_sentence.isFull) const Text('Limite: 12 parole.'),
          ]))),
          SizedBox(height: 48, child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final c in ['Tutte', 'Preferiti', ...wordCategories])
              Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(
                label: Text(c), selected: _filter == c,
                onSelected: (_) => setState(() => _filter = c))),
          ])),
          Expanded(child: words.isEmpty
              ? const Center(child: Text('Nessuna parola in questa categoria'))
              : GridView.builder(
                  key: ValueKey(_filter), itemCount: words.length,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 180, mainAxisExtent: 108,
                    crossAxisSpacing: 8, mainAxisSpacing: 8),
                  itemBuilder: (context, index) {
                    final w = words[index];
                    return OutlinedButton(
                      key: ValueKey(w.id),
                      onPressed: _sentence.isFull ? null : () => setState(() => _sentence.add(w)),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        _symbol(w), const SizedBox(height: 6),
                        Flexible(child: Text(w.label, textAlign: TextAlign.center)),
                      ]),
                    );
                  })),
          if (widget.profile.words.any((w) => w.picture != null))
            const Text(arasaacCredit, textAlign: TextAlign.center, style: TextStyle(fontSize: 10)),
        ]),
      )),
    );
  }
}
