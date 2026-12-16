import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({required this.token, required this.host, super.key});

  final String token;
  final bool host;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _http = http.Client();
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _bio = TextEditingController();
  final _state = TextEditingController();
  final _district = TextEditingController();
  final _selected = <String>{};
  Map<String, String>? _languages;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await AuthClient(_http).profile(widget.token);
      final location = data['location'] as Map?;
      final languages = <String, String>{
        for (final item in data['languages'] as List)
          item['id'] as String: item['label'] as String,
      };
      if (!mounted) return;
      _name.text = data['displayName'] as String;
      _bio.text = data['bio'] as String;
      _state.text = location?['state'] as String? ?? '';
      _district.text = location?['district'] as String? ?? '';
      _selected.addAll((data['languageIds'] as List).whereType<String>());
      for (final id in _selected) {
        languages.putIfAbsent(id, () => '$id (unavailable)');
      }
      setState(() => _languages = languages);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not load your profile. Try again.',
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    final state = _state.text.trim();
    try {
      await AuthClient(_http).profile(
        widget.token,
        changes: {
          'displayName': _name.text.trim(),
          'bio': _bio.text.trim(),
          'location': state.isEmpty
              ? null
              : {'state': state, 'district': _district.text.trim()},
          'languageIds': _selected.toList(),
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile saved.')));
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not save your profile. Try again.',
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _validateLocation(String? value, TextEditingController other) {
    return (value ?? '').trim().isEmpty && other.text.trim().isNotEmpty
        ? 'Enter both state and district.'
        : null;
  }

  @override
  void dispose() {
    _http.close();
    for (final controller in [_name, _bio, _state, _district]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final languages = _languages;
    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : languages == null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error ?? 'Could not load your profile.'),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                  ],
                ),
              )
            : Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    const ScreenIntro(
                      icon: Icons.person_outline,
                      title: 'Profile details',
                    ),
                    TextFormField(
                      controller: _name,
                      enabled: !_saving,
                      maxLength: 80,
                      decoration: const InputDecoration(
                        labelText: 'Display name',
                      ),
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? 'Enter a display name.'
                          : null,
                    ),
                    TextFormField(
                      controller: _bio,
                      enabled: !_saving,
                      maxLength: 500,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Bio'),
                      validator: (value) =>
                          widget.host && (value ?? '').trim().isEmpty
                          ? 'Enter a bio for your host profile.'
                          : null,
                    ),
                    TextFormField(
                      controller: _state,
                      enabled: !_saving,
                      maxLength: 100,
                      decoration: const InputDecoration(labelText: 'State'),
                      validator: (value) => _validateLocation(value, _district),
                    ),
                    TextFormField(
                      controller: _district,
                      enabled: !_saving,
                      maxLength: 100,
                      decoration: const InputDecoration(labelText: 'District'),
                      validator: (value) => _validateLocation(value, _state),
                    ),
                    Text(
                      'Languages',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (languages.isEmpty)
                      const Text('No languages are currently available.'),
                    for (final language in languages.entries)
                      CheckboxListTile(
                        title: Text(language.value),
                        value: _selected.contains(language.key),
                        onChanged:
                            _saving ||
                                (_selected.length >= 10 &&
                                    !_selected.contains(language.key))
                            ? null
                            : (selected) {
                                setState(() {
                                  if (selected == true) {
                                    _selected.add(language.key);
                                  } else {
                                    _selected.remove(language.key);
                                  }
                                });
                              },
                      ),
                    if (_error case final error?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? 'Saving…' : 'Save profile'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
