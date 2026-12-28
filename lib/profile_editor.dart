import 'package:flutter/material.dart';
import 'profile.dart';
import 'arasaac.dart';

class ProfileEditor extends StatefulWidget {
  const ProfileEditor({super.key, required this.profile, required this.store});
  final Profile profile;
  final ProfileStore store;
  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  late final _words = [...widget.profile.words];
  late double _noise = widget.profile.noise, _motion = widget.profile.motion;
  late int _activation = widget.profile.activation, _recovery = widget.profile.recovery;
  bool _saving = false;

  Future<void> _edit([int? index]) async {
    final word = await Navigator.of(context).push<Word>(MaterialPageRoute(
      builder: (_) => _WordEditor(store: widget.store,
          word: index == null ? null : _words[index]),
    ));
    if (!mounted || word == null) return;
    setState(() {
      if (index == null) {
        _words.add(word);
      } else {
        _words[index] = word;
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final p = Profile(words: List.unmodifiable(_words), noise: _noise,
        motion: _motion, activation: _activation, recovery: _recovery,
        tags: Map.fromEntries(widget.profile.tags.entries.where(
            (e) => _words.any((w) => w.id == e.value))));
    try {
      await widget.store.save(p);
      if (mounted) Navigator.pop(context, p);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Salvataggio non riuscito. Riprova.')));
    }
  }

  Widget _slider(String label, double value, double min, double max,
      int divisions, ValueChanged<double> change) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('$label: ${value.toStringAsFixed(1)}'),
      Slider(value: value, min: min, max: max, divisions: divisions,
          label: value.toStringAsFixed(1), onChanged: _saving ? null : change),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Profilo e vocabolario')),
      bottomNavigationBar: SafeArea(child: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton(onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Salvataggio…' : 'Salva profilo')),
      )),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Vocabolario', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const Text('Le sei posizioni iniziali restano disponibili. Aggiungi parole in fondo.'),
        for (var i = 0; i < _words.length; i++)
          ListTile(
            key: ValueKey(_words[i].id),
            leading: _words[i].picture == null ? const Icon(Icons.image_outlined) :
                Image.file(widget.store.image(_words[i].picture!), width: 44, height: 44,
                    errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined)),
            title: Text(_words[i].label),
            subtitle: Text('${_words[i].category} · ${_words[i].speech}'),
            onTap: _saving ? null : () => _edit(i),
            trailing: i < 6 ? const Icon(Icons.edit_outlined) :
                IconButton(tooltip: 'Elimina ${_words[i].label}',
                    onPressed: _saving ? null : () => setState(() => _words.removeAt(i)),
                    icon: const Icon(Icons.delete_outline)),
          ),
        OutlinedButton.icon(onPressed: _saving || _words.length >= 60 ? null : () => _edit(),
            icon: const Icon(Icons.add), label: const Text('Aggiungi parola')),
        const Text(arasaacCredit, style: TextStyle(fontSize: 11)),
        const Divider(height: 32),
        const Text('Profilo sensoriale sperimentale',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const Text('Soglie tecniche, non cliniche. Il microfono non misura dB SPL; '
            'il movimento riguarda il telefono.'),
        _slider('Soglia rumore PCM', _noise, 40, 100, 60, (v) => setState(() => _noise = v)),
        _slider('Soglia movimento (m/s²)', _motion, 1, 20, 38, (v) => setState(() => _motion = v)),
        _slider('Attivazione (s)', _activation.toDouble(), 1, 10, 9,
            (v) => setState(() => _activation = v.round())),
        _slider('Recupero (s)', _recovery.toDouble(), 3, 30, 27,
            (v) => setState(() => _recovery = v.round())),
        TextButton(onPressed: _saving ? null : () => setState(() {
          const p = Profile();
          _noise = p.noise; _motion = p.motion;
          _activation = p.activation; _recovery = p.recovery;
        }), child: const Text('Ripristina soglie iniziali')),
      ]),
    ),
  );
}

class _WordEditor extends StatefulWidget {
  const _WordEditor({required this.word, required this.store});
  final Word? word;
  final ProfileStore store;
  @override
  State<_WordEditor> createState() => _WordEditorState();
}
class _WordEditorState extends State<_WordEditor> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.word?.label ?? '');
  late final _speech = TextEditingController(text: widget.word?.speech ?? '');
  late final _query = TextEditingController(text: widget.word?.label ?? '');
  late int? _selected = widget.word?.picture;
  late final _token = TextEditingController(text: widget.word?.token ?? '');
  late String _category = widget.word?.category ?? 'Altro';
  late bool _favorite = widget.word?.favorite ?? false;
  List<Pictogram> _results = [];
  bool _busy = false;
  String _status = 'La ricerca è online. Usa termini generici, non dati personali.';
  @override
  void dispose() {
    _label.dispose(); _speech.dispose(); _query.dispose(); _token.dispose(); super.dispose();
  }
  Future<void> _search() async {
    if (_busy || _query.text.trim().isEmpty) return;
    setState(() { _busy = true; _results = []; _status = 'Ricerca…'; });
    try {
      final result = await Arasaac.search(_query.text);
      if (mounted) {
        setState(() {
          _results = result;
          _status = result.isEmpty ? 'Nessun risultato' : 'Seleziona il simbolo corretto';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _status = 'Ricerca non riuscita. Verifica la connessione.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  Future<void> _select(Pictogram pic) async {
    if (_busy) return;
    setState(() { _busy = true; _status = 'Download…'; });
    try {
      await Arasaac.download(widget.store, pic.id);
      if (mounted) {
        setState(() {
          _selected = pic.id; _status = 'Pittogramma salvato sul dispositivo';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _status = 'Download non riuscito. Simbolo precedente mantenuto.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.word == null ? 'Nuova parola' : 'Modifica parola')),
    body: Form(key: _form, child: ListView(padding: const EdgeInsets.all(16), children: [
      TextFormField(controller: _label, maxLength: 40,
          decoration: const InputDecoration(labelText: 'Etichetta'),
          validator: (v) => v == null || v.trim().isEmpty ? 'Campo obbligatorio' : null),
      TextFormField(controller: _speech, maxLength: 240, maxLines: 2,
          decoration: const InputDecoration(labelText: 'Frase pronunciata'),
          validator: (v) => v == null || v.trim().isEmpty ? 'Campo obbligatorio' : null),
      TextFormField(controller: _token, maxLength: 80,
          decoration: const InputDecoration(labelText: 'Parola nel compositore',
              helperText: 'Se vuota, usa l’etichetta')),
      DropdownButtonFormField<String>(
          value: _category,
          decoration: const InputDecoration(labelText: 'Categoria'),
          items: wordCategories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
          onChanged: _busy ? null : (v) => setState(() => _category = v ?? 'Altro')),
      SwitchListTile(title: const Text('Preferito'), value: _favorite,
          onChanged: _busy ? null : (v) => setState(() => _favorite = v)),
      if (_selected != null) ...[
        Image.file(widget.store.image(_selected!), height: 100, fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported)),
        TextButton(onPressed: _busy ? null : () => setState(() => _selected = null),
            child: const Text('Rimuovi pittogramma')),
      ],
      FilledButton(onPressed: _busy ? null : () {
        if (!_form.currentState!.validate()) return;
        Navigator.pop(context, Word(
            widget.word?.id ?? 'custom-${DateTime.now().microsecondsSinceEpoch}',
            _label.text.trim(), _speech.text.trim(), picture: _selected,
            category: _category, favorite: _favorite,
            token: _token.text.trim().isEmpty ? null : _token.text.trim()));
      }, child: const Text('Conferma parola')),
      const Divider(),
      TextField(controller: _query, maxLength: 80,
          decoration: const InputDecoration(labelText: 'Cerca in ARASAAC (italiano)'),
          onSubmitted: (_) => _search()),
      OutlinedButton.icon(onPressed: _busy ? null : _search,
          icon: const Icon(Icons.search), label: const Text('Cerca pittogrammi')),
      if (_busy) const LinearProgressIndicator(),
      Text(_status),
      const Text(arasaacCredit, style: TextStyle(fontSize: 11)),
      for (final pic in _results)
        ListTile(leading: Image.network(Arasaac.imageUri(pic.id).toString(),
            width: 64, height: 64, fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported)),
            title: Text(pic.label), subtitle: Text('ARASAAC ${pic.id}'),
            trailing: _selected == pic.id ? const Icon(Icons.check_circle) : null,
            onTap: _busy ? null : () => _select(pic)),
    ])),
  );
}
