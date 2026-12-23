import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/guftagu_host_theme.dart';
import 'earnings_api.dart';

class PayoutMethodForm extends StatefulWidget {
  const PayoutMethodForm({required this.api, super.key});

  final EarningsApi api;

  @override
  State<PayoutMethodForm> createState() => _PayoutMethodFormState();
}

class _PayoutMethodFormState extends State<PayoutMethodForm> {
  static const banks = [
    'State Bank of India',
    'HDFC Bank',
    'ICICI Bank',
    'Axis Bank',
    'Punjab National Bank',
    'Bank of Baroda',
    'Kotak Mahindra Bank',
    'Canara Bank',
    'Union Bank of India',
    'Other bank',
  ];
  final _form = GlobalKey<FormState>();
  final _upi = TextEditingController();
  final _bankName = TextEditingController();
  final _branch = TextEditingController();
  final _holder = TextEditingController();
  final _number = TextEditingController();
  final _repeat = TextEditingController();
  final _ifsc = TextEditingController();
  String _method = 'upi';
  String? _bank;
  String _accountType = 'savings';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [
      _upi,
      _bankName,
      _branch,
      _holder,
      _number,
      _repeat,
      _ifsc,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final payout = await widget.api.savePayoutMethod(
        _method == 'upi'
            ? {'type': 'upi', 'upiId': _upi.text.trim()}
            : {
                'type': 'bank',
                'bank': _bank == 'Other bank' ? _bankName.text.trim() : _bank!,
                'branch': _branch.text.trim(),
                'holder': _holder.text.trim(),
                'accountNumber': _number.text.trim(),
                'ifsc': _ifsc.text.trim().toUpperCase(),
                'accountType': _accountType,
              },
      );
      if (mounted) Navigator.of(context).pop(payout);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is StateError
            ? error.message
            : 'Could not save payout method. Try again.';
      });
    }
  }

  String? _required(String? value) =>
      (value ?? '').trim().length < 2 ? 'Enter this detail.' : null;

  Widget _field(
    TextEditingController controller,
    String label, {
    required String? Function(String?) validator,
    bool number = false,
    bool secret = false,
    TextCapitalization capitalization = TextCapitalization.none,
    int length = 100,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      enabled: !_saving,
      maxLength: length,
      buildCounter: (
        _, {
        required currentLength,
        required isFocused,
        maxLength,
      }) => null,
      inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
      keyboardType: number ? TextInputType.number : TextInputType.text,
      obscureText: secret,
      enableSuggestions: !secret,
      autocorrect: false,
      textCapitalization: capitalization,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator: validator,
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: guftaguHostAppBar('Add payout method'),
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: guftaguBackdrop),
        child: SafeArea(
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 580),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'upi', label: Text('UPI ID')),
                            ButtonSegment(
                              value: 'bank',
                              label: Text('Bank account'),
                            ),
                          ],
                          selected: {_method},
                          onSelectionChanged: _saving
                              ? null
                              : (value) => setState(() {
                                  _method = value.single;
                                  _error = null;
                                }),
                        ),
                        const SizedBox(height: 16),
                        if (_method == 'upi')
                          _field(
                            _upi,
                            'UPI ID',
                            length: 120,
                            validator: (value) =>
                                RegExp(
                                  r'^[a-z0-9._-]+@[a-z0-9._-]+$',
                                  caseSensitive: false,
                                ).hasMatch((value ?? '').trim())
                                ? null
                                : 'Enter a UPI ID such as name@bank.',
                          )
                        else ...[
                          DropdownButtonFormField<String>(
                            initialValue: _bank,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Bank',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final bank in banks)
                                DropdownMenuItem(
                                  value: bank,
                                  child: Text(bank),
                                ),
                            ],
                            onChanged: _saving
                                ? null
                                : (value) => setState(() => _bank = value),
                            validator: (value) =>
                                value == null ? 'Choose your bank.' : null,
                          ),
                          const SizedBox(height: 12),
                          if (_bank == 'Other bank')
                            _field(
                              _bankName,
                              'Bank name',
                              validator: _required,
                            ),
                          _field(_branch, 'Branch name', validator: _required),
                          _field(
                            _holder,
                            'Account holder name',
                            validator: _required,
                          ),
                          _field(
                            _number,
                            'Account number',
                            number: true,
                            secret: true,
                            length: 34,
                            validator: (value) =>
                                RegExp(r'^\d{6,34}$').hasMatch(value ?? '')
                                ? null
                                : 'Enter your account number.',
                          ),
                          _field(
                            _repeat,
                            'Confirm account number',
                            number: true,
                            length: 34,
                            validator: (value) =>
                                value == _number.text && _number.text.isNotEmpty
                                ? null
                                : 'Account numbers must match.',
                          ),
                          _field(
                            _ifsc,
                            'IFSC',
                            length: 11,
                            capitalization: TextCapitalization.characters,
                            validator: (value) =>
                                RegExp(
                                  r'^[A-Z]{4}0[A-Z0-9]{6}$',
                                ).hasMatch((value ?? '').trim().toUpperCase())
                                ? null
                                : 'Enter a valid 11-character IFSC.',
                          ),
                          DropdownButtonFormField<String>(
                            initialValue: _accountType,
                            decoration: const InputDecoration(
                              labelText: 'Account type',
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'savings',
                                child: Text('Savings'),
                              ),
                              DropdownMenuItem(
                                value: 'current',
                                child: Text('Current'),
                              ),
                            ],
                            onChanged: _saving
                                ? null
                                : (value) {
                                    if (value != null) _accountType = value;
                                  },
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (_error case final error?) ...[
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        FilledButton(
                          style: guftaguActionStyle,
                          onPressed: _saving ? null : _save,
                          child: Text(
                            _saving
                                ? 'Saving payout method'
                                : 'Save payout method',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
