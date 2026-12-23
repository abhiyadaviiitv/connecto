import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../auth/auth_client.dart';
import '../design/connecto_theme.dart';
import '../design/guftagu_host_theme.dart';
import 'privacy_client.dart';
import 'privacy_copy.dart';

class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({this.host = false, super.key});

  final bool host;

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  final _http = http.Client();
  String _locale = 'en';
  String? _status;
  bool _loaded = false;
  bool _busy = false;
  bool _failed = false;

  String _text(PrivacyText text) => privacyText(_locale, text);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({String? locale, bool deletion = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final data = await PrivacyClient(_http)
          .load(locale: locale, deletion: deletion);
      if (!mounted) return;
      setState(() {
        _locale = data.locale;
        _status = data.deletionStatus;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPolicy() async {
    try {
      final policy = await AuthClient(_http).onboardingPolicy();
      if (!mounted) return;
      if (await launchUrl(policy.privacy, mode: LaunchMode.externalApplication))
        return;
    } catch (_) {
      // A missing policy or browser is reported below.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_text(PrivacyText.policyUnavailable))),
      );
    }
  }

  Future<void> _requestDeletion() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_text(PrivacyText.deletion)),
        content: Text(_text(PrivacyText.explanation)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_text(PrivacyText.cancel)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_text(PrivacyText.confirm)),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await _load(deletion: true);
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final status = switch (_status) {
      'pending' => PrivacyText.pending,
      'processing' => PrivacyText.processing,
      'completed' => PrivacyText.completed,
      'rejected' => PrivacyText.rejected,
      _ => null,
    };
    return Scaffold(
      appBar: widget.host
          ? guftaguHostAppBar(_text(PrivacyText.title))
          : AppBar(title: Text(_text(PrivacyText.title))),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: widget.host ? guftaguBackdrop : profileBackdrop(colors),
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            if (_busy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
            ],
            if (_loaded) ...[
              DropdownButtonFormField<String>(
                key: ValueKey(_locale),
                initialValue: _locale,
                decoration: InputDecoration(
                  labelText: _text(PrivacyText.language),
                  prefixIcon: widget.host
                      ? const Icon(Icons.translate, color: guftaguTeal)
                      : null,
                ),
                onChanged: _busy
                    ? null
                    : (value) {
                        if (value != null) _load(locale: value);
                      },
                items: [
                  for (final entry in privacyLanguages.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            Material(
              color: widget.host ? Colors.white : colors.surfaceContainerLowest,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: widget.host ? guftaguBorder : colors.outlineVariant,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: Icon(
                  Icons.description_outlined,
                  color: widget.host ? guftaguTeal : colors.primary,
                ),
                title: Text(_text(PrivacyText.policy)),
                trailing: const Icon(Icons.open_in_new),
                onTap: _openPolicy,
              ),
            ),
            if (status != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: switch (status) {
                      PrivacyText.completed =>
                        widget.host ? guftaguMint : const Color(0xFFC2FFD2),
                      PrivacyText.rejected => colors.errorContainer,
                      _ => widget.host ? guftaguCoral : const Color(0xFFFFDBCA),
                    },
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    _text(status),
                    style: text.bodyMedium?.copyWith(
                      color: switch (status) {
                        PrivacyText.completed => const Color(0xFF00210F),
                        PrivacyText.rejected => colors.onErrorContainer,
                        _ => const Color(0xFF331200),
                      },
                    ),
                  ),
                ),
              ),
            ],
            if (_loaded &&
                (status == null || status == PrivacyText.rejected)) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.error,
                  side: BorderSide(color: colors.error.withValues(alpha: 0.5)),
                ),
                onPressed: _busy ? null : _requestDeletion,
                icon: const Icon(Icons.delete_outline),
                label: Text(_text(PrivacyText.deletion)),
              ),
            ],
            if (_failed) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _text(PrivacyText.error),
                          style: text.bodyMedium?.copyWith(
                            color: colors.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _load,
                      child: Text(_text(PrivacyText.retry)),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
