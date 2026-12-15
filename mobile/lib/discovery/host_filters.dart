import 'package:flutter/material.dart';

import '../auth/auth_client.dart';

class HostFilters extends StatefulWidget {
  const HostFilters({required this.options, required this.current, super.key});

  final DiscoveryOptions options;
  final Map<String, String> current;

  @override
  State<HostFilters> createState() => _HostFiltersState();
}

class _HostFiltersState extends State<HostFilters> {
  late String _state = widget.current['state'] ?? '';
  late String _district = widget.current['district'] ?? '';
  late final _price = TextEditingController(text: _initialPrice());
  late String _language = widget.current['languageId'] ?? '';
  late String _category = widget.current['categoryId'] ?? '';
  late String _rating = widget.current['minimumRating'] ?? '';
  late String _service = widget.current['service'] ?? '';
  late String _unit = widget.current['unit'] ?? 'minute';
  late bool _available = widget.current['availableOnly'] == 'true';
  final _form = GlobalKey<FormState>();

  String? _initialPrice() {
    final paise = int.tryParse(widget.current['maxRatePaise'] ?? '');
    return paise == null
        ? null
        : '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';
  }

  int? _paise(String text) {
    if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(text)) return null;
    final parts = text.split('.');
    final fraction = parts.length == 2
        ? int.parse(parts[1].padRight(2, '0'))
        : 0;
    final amount = int.parse(parts.first) * 100 + fraction;
    return amount > 0 ? amount : null;
  }

  void _apply() {
    if (!_form.currentState!.validate()) return;
    final maxRate = _service.isEmpty ? null : _paise(_price.text.trim());
    Navigator.pop(context, <String, String>{
      if (_state.isNotEmpty) 'state': _state,
      if (_district.isNotEmpty) 'district': _district,
      if (_language.isNotEmpty) 'languageId': _language,
      if (_category.isNotEmpty) 'categoryId': _category,
      if (_rating.isNotEmpty) 'minimumRating': _rating,
      if (_service.isNotEmpty) 'service': _service,
      if (maxRate != null) 'unit': _unit,
      if (maxRate != null) 'maxRatePaise': '$maxRate',
      if (_available) 'availableOnly': 'true',
    });
  }

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  Widget _select(
    String label,
    String value,
    Map<String, String> choices,
    ValueChanged<String> onChanged, {
    Key? key,
  }) => DropdownButtonFormField<String>(
    key: key,
    initialValue: choices.containsKey(value) ? value : choices.keys.first,
    decoration: InputDecoration(labelText: label),
    isExpanded: true,
    items: [
      for (final item in choices.entries)
        DropdownMenuItem(value: item.key, child: Text(item.value)),
    ],
    onChanged: (selection) {
      if (selection != null) onChanged(selection);
    },
  );

  @override
  Widget build(BuildContext context) {
    final locations = widget.options.districtsByState;
    final districts = locations[_state] ?? const <String>{};
    return AlertDialog(
      title: const Text('Filter hosts'),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _select(
                'State',
                _state,
                {
                  '': 'Any state',
                  for (final state in locations.keys) state: state,
                  if (_state.isNotEmpty && !locations.containsKey(_state))
                    _state: _state,
                },
                (value) => setState(() {
                  _state = value;
                  _district = '';
                }),
              ),
              if (_state.isNotEmpty)
                _select(
                  'District',
                  _district,
                  {
                    '': 'Any district',
                    for (final district in districts) district: district,
                    if (_district.isNotEmpty && !districts.contains(_district))
                      _district: _district,
                  },
                  (value) => setState(() => _district = value),
                  key: ValueKey(_state),
                ),
              _select('Language', _language, {
                '': 'Any language',
                ...widget.options.languages,
              }, (v) => setState(() => _language = v)),
              _select('Category', _category, {
                '': 'Any category',
                ...widget.options.categories,
              }, (v) => setState(() => _category = v)),
              _select('Minimum rating', _rating, {
                '': 'Any rating',
                for (var stars = 1; stars <= 5; stars++)
                  '$stars': '$stars stars',
              }, (v) => setState(() => _rating = v)),
              _select(
                'Service',
                _service,
                const {
                  '': 'Any service',
                  'chat': 'Chat',
                  'audio': 'Audio',
                  'video': 'Video',
                },
                (v) => setState(() {
                  _service = v;
                  if (v != 'chat') _unit = 'minute';
                }),
              ),
              if (_service.isNotEmpty) ...[
                if (_service == 'chat')
                  _select('Rate unit', _unit, const {
                    'minute': 'Per minute',
                    'message': 'Per message',
                  }, (v) => setState(() => _unit = v)),
                TextFormField(
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Maximum ₹ per $_unit',
                  ),
                  validator: (value) =>
                      (value ?? '').trim().isNotEmpty &&
                          _paise(value!.trim()) == null
                      ? 'Enter a valid amount.'
                      : null,
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Available now'),
                subtitle: const Text('Only show online hosts who are free.'),
                value: _available,
                onChanged: (value) => setState(() => _available = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, <String, String>{}),
          child: const Text('Clear filters'),
        ),
        FilledButton(onPressed: _apply, child: const Text('Apply')),
      ],
    );
  }
}
