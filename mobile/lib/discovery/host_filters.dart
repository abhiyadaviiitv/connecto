import 'package:flutter/material.dart';

import '../auth/auth_client.dart';
import '../design/customer_activity.dart';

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
  late final _price = TextEditingController(
    text: _initialPrice('maxRatePaise'),
  );
  late final _languages =
      (widget.current['languageIds'] ?? widget.current['languageId'] ?? '')
          .split(',')
          .where((value) => value.isNotEmpty)
          .toSet();
  late String _gender = widget.current['gender'] ?? '';
  late final _minimumPrice = TextEditingController(
    text: _initialPrice('minRatePaise'),
  );
  late String _category = widget.current['categoryId'] ?? '';
  late String _rating = widget.current['minimumRating'] ?? '';
  late String _service = widget.current['service'] ?? '';
  late String _unit = widget.current['unit'] ?? 'minute';
  late bool _available = widget.current['availableOnly'] == 'true';
  final _form = GlobalKey<FormState>();

  String? _initialPrice(String key) {
    final paise = int.tryParse(widget.current[key] ?? '');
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
    return amount;
  }

  void _apply() {
    if (!_form.currentState!.validate()) return;
    final maxRate = _service.isEmpty ? null : _paise(_price.text.trim());
    final minRate = _service.isEmpty ? null : _paise(_minimumPrice.text.trim());
    Navigator.pop(context, <String, String>{
      if (widget.current['favoritesOnly'] == 'true') 'favoritesOnly': 'true',
      if (widget.current['myInterests'] == 'true') 'myInterests': 'true',
      if (widget.current['featuredOnly'] == 'true') 'featuredOnly': 'true',
      if (_gender.isNotEmpty) 'gender': _gender,
      if (minRate != null) 'minRatePaise': '$minRate',
      if (_state.isNotEmpty) 'state': _state,
      if (_district.isNotEmpty) 'district': _district,
      if (_languages.isNotEmpty) 'languageIds': _languages.join(','),
      if (_category.isNotEmpty) 'categoryId': _category,
      if (_rating.isNotEmpty) 'minimumRating': _rating,
      if (_service.isNotEmpty) 'service': _service,
      if (maxRate != null || minRate != null) 'unit': _unit,
      if (maxRate != null) 'maxRatePaise': '$maxRate',
      if (_available) 'availableOnly': 'true',
    });
  }

  @override
  void dispose() {
    _price.dispose();
    _minimumPrice.dispose();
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
    return Scaffold(
      appBar: activityAppBar(
        'Filter Experts',
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, <String, String>{}),
            child: const Text('Reset'),
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: ActivityFeed(
          refresh: () async {},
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
            const SizedBox(height: 12),
            Text('Languages', style: Theme.of(context).textTheme.titleMedium),
            Wrap(
              spacing: 8,
              children: [
                for (final language in widget.options.languages.entries)
                  FilterChip(
                    label: Text(language.value),
                    selected: _languages.contains(language.key),
                    onSelected: (value) => setState(() {
                      if (value && _languages.length < 10)
                        _languages.add(language.key);
                      if (!value) _languages.remove(language.key);
                    }),
                  ),
              ],
            ),
            _select('Gender', _gender, const {
              '': 'Any gender',
              'woman': 'Woman',
              'man': 'Man',
              'non_binary': 'Non-binary',
              'self_describe': 'Another identity',
            }, (value) => setState(() => _gender = value)),
            _select('Category', _category, {
              '': 'Any category',
              ...widget.options.categories,
            }, (v) => setState(() => _category = v)),
            _select('Minimum rating', _rating, {
              '': 'Any rating',
              for (var stars = 1; stars <= 5; stars++) '$stars': '$stars stars',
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
                controller: _minimumPrice,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Minimum price per $_unit (INR)',
                ),
                validator: (value) =>
                    (value ?? '').trim().isNotEmpty &&
                        _paise(value!.trim()) == null
                    ? 'Enter a valid amount.'
                    : null,
              ),
              TextFormField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(labelText: 'Maximum ₹ per $_unit'),
                validator: (value) =>
                    (value ?? '').trim().isNotEmpty &&
                        ((_paise(value!.trim()) ?? 0) <= 0 ||
                            (_paise(_minimumPrice.text.trim()) ?? 0) >
                                (_paise(value.trim()) ?? 0))
                    ? 'Enter a maximum above zero and at least the minimum.'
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
            const ListTile(
              leading: Icon(Icons.verified_outlined, color: activityBlue),
              title: Text('Approved experts only'),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton(
          style: activityButtonStyle,
          onPressed: _apply,
          child: const Text('Apply Filters'),
        ),
      ),
    );
  }
}
