import 'package:flutter/material.dart';

import '../domain/asset.dart';
import '../domain/dates.dart';
import '../domain/history.dart';
import '../domain/tag.dart';
import 'app_scope.dart';
import 'widgets.dart';

/// Registers a new asset, or files a corrected statement of an existing one's
/// details.
///
/// Correcting does not change the earlier statement. It appends a new one that
/// names it, and both stay in the register - which is why a correction has to
/// say what was wrong.
class AssetFormScreen extends StatefulWidget {
  const AssetFormScreen({
    this.assetTag,
    this.revising,
    this.supersedesId,
    super.key,
  });

  /// Set when correcting an asset already in the register.
  final String? assetTag;

  /// The details that currently stand, to start the form from.
  final AssetIdentity? revising;

  /// The entry that stated them.
  final String? supersedesId;

  bool get isCorrection => assetTag != null && supersedesId != null;

  @override
  State<AssetFormScreen> createState() => _AssetFormScreenState();
}

class _AssetFormScreenState extends State<AssetFormScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();

  late final TextEditingController _assetType = _c(widget.revising?.assetType);
  late final TextEditingController _make = _c(widget.revising?.make);
  late final TextEditingController _model = _c(widget.revising?.model);
  late final TextEditingController _serial = _c(widget.revising?.serialNumber);
  late final TextEditingController _customer = _c(
    widget.revising?.customerName,
  );
  late final TextEditingController _location = _c(
    widget.revising?.siteLocation,
  );
  late final TextEditingController _installDate = _c(
    widget.revising?.installDate?.iso,
  );
  late final TextEditingController _notes = _c(widget.revising?.notes);
  late final TextEditingController _recordedBy = _c(null);
  late final TextEditingController _supersedeReason = _c(null);

  late final TextEditingController _warrantyMonths = _c(
    widget.revising?.warranty?.months.toString(),
  );
  late final TextEditingController _warrantyStart = _c(
    widget.revising?.warranty?.startDate.iso,
  );
  late final TextEditingController _warrantyBasis = _c(
    widget.revising?.warranty?.startBasis,
  );
  late final TextEditingController _warrantySource = _c(
    widget.revising?.warranty?.source,
  );
  late final TextEditingController _warrantyCovers = _c(
    widget.revising?.warranty?.covers,
  );

  String? _refusal;
  bool _saving = false;

  TextEditingController _c(String? initial) =>
      TextEditingController(text: initial ?? '');

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _assetType,
      _make,
      _model,
      _serial,
      _customer,
      _location,
      _installDate,
      _notes,
      _recordedBy,
      _supersedeReason,
      _warrantyMonths,
      _warrantyStart,
      _warrantyBasis,
      _warrantySource,
      _warrantyCovers,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The warranty as typed, or null when no term and no start date were given.
  ///
  /// Half a term is no term: a length with no start date, or a start date with
  /// no length, cannot produce a verdict, and the asset reads "no warranty
  /// recorded" rather than something this app made up.
  WarrantyTerms? _warranty() {
    final months = int.tryParse(_warrantyMonths.text.trim());
    final start = ServiceDate.parse(_warrantyStart.text);
    if (months == null || months < 1 || start == null) return null;
    return WarrantyTerms(
      months: months,
      startDate: start,
      startBasis: _warrantyBasis.text.trim(),
      source: _warrantySource.text.trim(),
      covers: _warrantyCovers.text.trim(),
    );
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final store = AssetScope.read(context);
    setState(() {
      _saving = true;
      _refusal = null;
    });

    final draft = IdentityDraft(
      identity: AssetIdentity(
        assetType: _assetType.text.trim(),
        make: _make.text.trim(),
        model: _model.text.trim(),
        serialNumber: _serial.text.trim(),
        customerName: _customer.text.trim(),
        siteLocation: _location.text.trim(),
        installDate: ServiceDate.parse(_installDate.text),
        warranty: _warranty(),
        notes: _notes.text.trim(),
      ),
      recordedBy: _recordedBy.text.trim(),
      supersedesId: widget.supersedesId,
      supersedeReason: _supersedeReason.text.trim(),
    );

    final outcome = widget.isCorrection
        ? await store.reviseIdentity(widget.assetTag!, draft)
        : await store.registerAsset(draft);

    if (!mounted) return;
    setState(() => _saving = false);

    if (!outcome.wasWritten) {
      setState(() => _refusal = outcome.refusedBecause);
      return;
    }
    final message = outcome.isSafe
        ? (widget.isCorrection
              ? 'Corrected details filed. The earlier record stays in the '
                    'register, marked superseded.'
              : 'Registered with tag '
                    '${prettyTag(outcome.entry!.assetTag)}. Print the sticker '
                    'from settings.')
        : outcome.storageProblem!;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    Navigator.of(context).pop<String>(outcome.entry!.assetTag);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isCorrection ? 'Correct the details' : 'Register an asset',
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: <Widget>[
            if (_refusal != null) ...<Widget>[
              NoticeBox(_refusal!, level: FindingLevel.severe),
              SectionCard.gap(),
            ],
            if (widget.isCorrection) ...<Widget>[
              const NoticeBox(
                'This files a new statement of the details and marks the old '
                'one superseded. Nothing is overwritten and nothing is '
                'deleted, so say what was wrong with the old one.',
                level: FindingLevel.notice,
              ),
              SectionCard.gap(),
            ],

            SectionCard(
              title: 'What it is',
              child: Column(
                children: <Widget>[
                  TextFormField(
                    controller: _assetType,
                    decoration: const InputDecoration(
                      labelText: 'Type of asset',
                      hintText: 'Split AC 1.5 TR, submersible pump 5 HP',
                    ),
                    validator: (v) => (v ?? '').trim().isEmpty
                        ? 'Say what this is, so the next technician knows what '
                              'they are looking at.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _make,
                    decoration: const InputDecoration(labelText: 'Make'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _model,
                    decoration: const InputDecoration(labelText: 'Model'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _serial,
                    decoration: const InputDecoration(
                      labelText: 'Serial number from the rating plate',
                      helperText:
                          'A warranty claim is made against this, not against '
                          'the tag.',
                      helperMaxLines: 3,
                    ),
                  ),
                ],
              ),
            ),
            SectionCard.gap(),

            SectionCard(
              title: 'Where it is',
              child: Column(
                children: <Widget>[
                  TextFormField(
                    controller: _customer,
                    decoration: const InputDecoration(labelText: 'Customer'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _location,
                    decoration: const InputDecoration(
                      labelText: 'Where in the building',
                      hintText: 'Plant room, basement 2',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DateField(
                    controller: _installDate,
                    label: 'Install date',
                    helper:
                        'Leave blank if nobody knows. The app will say '
                        '"not recorded" rather than guess.',
                  ),
                ],
              ),
            ),
            SectionCard.gap(),

            SectionCard(
              title: 'Warranty, as the paperwork says',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'This app knows no manufacturer\'s terms and will not '
                    'invent any. Terms vary by make, model, component and the '
                    'invoice a unit was sold under. Enter what the paperwork '
                    'says and the app works the dates out and shows these '
                    'figures as the basis. Leave it blank and the asset reads '
                    '"no warranty recorded", which is not the same as lapsed.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _warrantyMonths,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Length in months',
                      hintText: '12, 60',
                    ),
                    validator: (v) {
                      final text = (v ?? '').trim();
                      if (text.isEmpty) return null;
                      final months = int.tryParse(text);
                      return months == null || months < 1
                          ? 'Whole months, 1 or more.'
                          : null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DateField(controller: _warrantyStart, label: 'Runs from'),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _warrantyBasis,
                    decoration: const InputDecoration(
                      labelText: 'What that date is',
                      hintText: 'invoice date, commissioning date',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _warrantySource,
                    decoration: const InputDecoration(
                      labelText: 'Where these figures come from',
                      hintText: 'Invoice VLT-4471, warranty card',
                      helperText:
                          'Without this the app marks the verdict UNVERIFIED, '
                          'because nothing can be checked against paperwork '
                          'nobody named.',
                      helperMaxLines: 4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _warrantyCovers,
                    decoration: const InputDecoration(
                      labelText: 'What it covers',
                      hintText: 'compressor only, whole unit, parts and labour',
                    ),
                  ),
                ],
              ),
            ),
            SectionCard.gap(),

            SectionCard(
              title: 'This record',
              child: Column(
                children: <Widget>[
                  TextFormField(
                    controller: _notes,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _recordedBy,
                    decoration: const InputDecoration(labelText: 'Recorded by'),
                  ),
                  if (widget.isCorrection) ...<Widget>[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _supersedeReason,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'What was wrong with the old record',
                      ),
                      validator: (v) => (v ?? '').trim().isEmpty
                          ? 'Both records stay in the register. This line is '
                                'what a reader a year from now will go on.'
                          : null,
                    ),
                  ],
                ],
              ),
            ),
            SectionCard.gap(),

            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(
                widget.isCorrection
                    ? 'File the correction'
                    : 'Register and issue a tag',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
