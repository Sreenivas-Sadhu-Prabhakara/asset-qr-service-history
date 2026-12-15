import 'package:flutter/material.dart';

import '../domain/asset.dart';
import '../domain/dates.dart';
import '../domain/history.dart';
import '../domain/tag.dart';
import '../domain/warranty.dart';
import 'app_scope.dart';
import 'widgets.dart';

/// Logs one visit against an asset, or files a correction to a visit already
/// in the register.
class LogServiceScreen extends StatefulWidget {
  const LogServiceScreen({required this.assetTag, this.correcting, super.key});

  final String assetTag;

  /// The visit being corrected. Its values start the form; the original entry
  /// stays in the register, marked superseded.
  final AssetEntry? correcting;

  bool get isCorrection => correcting != null;

  @override
  State<LogServiceScreen> createState() => _LogServiceScreenState();
}

class _LogServiceScreenState extends State<LogServiceScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();

  late final ServiceRecord? _base = widget.correcting?.service;

  late final TextEditingController _serviceDate = TextEditingController(
    text: (_base?.serviceDate ?? ServiceDate.from(DateTime.now())).iso,
  );
  late final TextEditingController _technician = TextEditingController(
    text: _base?.technician ?? '',
  );
  late final TextEditingController _faultFound = TextEditingController(
    text: _base?.faultFound ?? '',
  );
  late final TextEditingController _faultNilReason = TextEditingController(
    text: _base?.faultNilReason ?? '',
  );
  late final TextEditingController _workDone = TextEditingController(
    text: _base?.workDone ?? '',
  );
  late final TextEditingController _workNilReason = TextEditingController(
    text: _base?.workNilReason ?? '',
  );
  late final TextEditingController _parts = TextEditingController(
    text: _base?.partsUsed.join('\n') ?? '',
  );
  late final TextEditingController _openIssue = TextEditingController(
    text: _base?.openIssue ?? '',
  );
  late final TextEditingController _resolutionNote = TextEditingController(
    text: _base?.resolutionNote ?? '',
  );
  late final TextEditingController _notes = TextEditingController(
    text: _base?.notes ?? '',
  );
  late final TextEditingController _recordedBy = TextEditingController();
  late final TextEditingController _supersedeReason = TextEditingController();

  late VisitKind _visitKind = _base?.visitKind ?? VisitKind.breakdown;
  late Recorded _faultStatus = _base?.faultStatus ?? Recorded.notRecorded;
  late Recorded _workStatus = _base?.workStatus ?? Recorded.notRecorded;
  late ChargeBasis _chargeBasis = _base?.chargeBasis ?? ChargeBasis.notRecorded;
  late String? _resolves = _base?.resolvesIssueOfEntryId;

  String? _refusal;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _serviceDate,
      _technician,
      _faultFound,
      _faultNilReason,
      _workDone,
      _workNilReason,
      _parts,
      _openIssue,
      _resolutionNote,
      _notes,
      _recordedBy,
      _supersedeReason,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final store = AssetScope.read(context);
    final date = ServiceDate.parse(_serviceDate.text);
    if (date == null) {
      setState(() => _refusal = 'The visit date is not a real date.');
      return;
    }
    setState(() {
      _saving = true;
      _refusal = null;
    });

    final outcome = await store.logService(
      ServiceDraft(
        assetTag: widget.assetTag,
        recordedBy: _recordedBy.text.trim(),
        supersedesId: widget.correcting?.id,
        supersedeReason: _supersedeReason.text.trim(),
        service: ServiceRecord(
          serviceDate: date,
          visitKind: _visitKind,
          technician: _technician.text.trim(),
          faultStatus: _faultStatus,
          faultFound: _faultFound.text.trim(),
          faultNilReason: _faultNilReason.text.trim(),
          workStatus: _workStatus,
          workDone: _workDone.text.trim(),
          workNilReason: _workNilReason.text.trim(),
          partsUsed: <String>[
            for (final line in _parts.text.split('\n'))
              if (line.trim().isNotEmpty) line.trim(),
          ],
          chargeBasis: _chargeBasis,
          openIssue: _openIssue.text.trim(),
          resolvesIssueOfEntryId: _resolves,
          resolutionNote: _resolutionNote.text.trim(),
          notes: _notes.text.trim(),
        ),
      ),
    );

    if (!mounted) return;
    setState(() => _saving = false);
    if (!outcome.wasWritten) {
      setState(() => _refusal = outcome.refusedBecause);
      return;
    }
    final entry = outcome.entry!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          outcome.isSafe
              ? 'Visit written into the register as entry '
                    '${store.register.serialOf(entry.id)}'
                    '${entry.isLate ? ', marked as written up ${entry.daysLate} day(s) after the visit' : ''}.'
              : outcome.storageProblem!,
        ),
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = AssetScope.of(context);
    final view = store.view(widget.assetTag);
    final scheme = Theme.of(context).colorScheme;
    final typedDate = ServiceDate.parse(_serviceDate.text);
    final warranty = deriveWarranty(
      view?.identity,
      typedDate ?? ServiceDate.from(DateTime.now()),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isCorrection ? 'Correct a visit' : 'Log a visit'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(22),
          child: Padding(
            padding: const EdgeInsets.only(left: 16, bottom: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                prettyTag(widget.assetTag),
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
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
                'This files a new entry that supersedes the one you are '
                'correcting. The original stays in the register and stays '
                'visible, so say what was wrong with it.',
                level: FindingLevel.notice,
              ),
              SectionCard.gap(),
            ],

            SectionCard(
              title: 'The visit',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  DateField(
                    controller: _serviceDate,
                    label: 'Date of the visit',
                    optional: false,
                    helper:
                        'The day the work happened. The time this entry goes '
                        'into the register comes from the device clock and '
                        'cannot be typed; if the two differ, the entry says '
                        'how many days apart they are.',
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<VisitKind>(
                    initialValue: _visitKind,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Why you came',
                    ),
                    items: <DropdownMenuItem<VisitKind>>[
                      for (final kind in VisitKind.values)
                        DropdownMenuItem<VisitKind>(
                          value: kind,
                          child: Text(kind.label),
                        ),
                    ],
                    onChanged: (v) =>
                        setState(() => _visitKind = v ?? _visitKind),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _technician,
                    decoration: const InputDecoration(
                      labelText: 'Who did the work',
                    ),
                    validator: (v) => (v ?? '').trim().isEmpty
                        ? 'A warranty claim rests on this name.'
                        : null,
                  ),
                ],
              ),
            ),
            SectionCard.gap(),

            SectionCard(
              title: 'What you found',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _ThreeState(
                    value: _faultStatus,
                    notRecordedLabel: 'Not recorded',
                    statedNoneLabel: 'No fault found',
                    recordedLabel: 'A fault, written below',
                    onChanged: (v) => setState(() => _faultStatus = v),
                  ),
                  const SizedBox(height: 10),
                  if (_faultStatus == Recorded.recorded)
                    TextFormField(
                      controller: _faultFound,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'The fault'),
                      validator: (v) => (v ?? '').trim().isEmpty
                          ? 'Say what was wrong. The next technician reads '
                                'this before they open the unit.'
                          : null,
                    ),
                  if (_faultStatus == Recorded.statedNone)
                    TextFormField(
                      controller: _faultNilReason,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'What you checked, and what it showed',
                        helperText:
                            '"No fault found" is a claim this register carries '
                            'for years. Make it evidence.',
                        helperMaxLines: 4,
                      ),
                      validator: (v) => (v ?? '').trim().isEmpty
                          ? 'Say what was checked and what it showed.'
                          : null,
                    ),
                  if (_faultStatus == Recorded.notRecorded)
                    const NoticeBox(
                      'Leaving this not recorded is allowed, and the history '
                      'will say NOT RECORDED in those words. It will never '
                      'read as "no fault found".',
                      level: FindingLevel.warning,
                    ),
                ],
              ),
            ),
            SectionCard.gap(),

            SectionCard(
              title: 'What you did',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _ThreeState(
                    value: _workStatus,
                    notRecordedLabel: 'Not recorded',
                    statedNoneLabel: 'No work done',
                    recordedLabel: 'Work, written below',
                    onChanged: (v) => setState(() => _workStatus = v),
                  ),
                  const SizedBox(height: 10),
                  if (_workStatus == Recorded.recorded)
                    TextFormField(
                      controller: _workDone,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'The work'),
                      validator: (v) => (v ?? '').trim().isEmpty
                          ? 'Say what work was done.'
                          : null,
                    ),
                  if (_workStatus == Recorded.statedNone)
                    TextFormField(
                      controller: _workNilReason,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Why none was done',
                        hintText:
                            'no access, spare not carried, customer '
                            'refused',
                      ),
                      validator: (v) => (v ?? '').trim().isEmpty
                          ? 'Say why. A blank reads as a visit nobody wrote '
                                'up.'
                          : null,
                    ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _parts,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Parts fitted, one per line',
                      helperText:
                          'What went in, in your words. Van stock levels are '
                          'a different tool; see the README.',
                      helperMaxLines: 3,
                    ),
                  ),
                ],
              ),
            ),
            SectionCard.gap(),

            SectionCard(
              title: 'Who pays',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  DropdownButtonFormField<ChargeBasis>(
                    initialValue: _chargeBasis,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Recorded as'),
                    items: <DropdownMenuItem<ChargeBasis>>[
                      for (final basis in ChargeBasis.values)
                        DropdownMenuItem<ChargeBasis>(
                          value: basis,
                          child: Text(basis.label),
                        ),
                    ],
                    onChanged: (v) =>
                        setState(() => _chargeBasis = v ?? _chargeBasis),
                  ),
                  const SizedBox(height: 10),
                  NoticeBox(
                    'This app\'s own reading for '
                    '${(typedDate ?? ServiceDate.from(DateTime.now())).label}: '
                    '${warranty.headline}. It comes only from warranty terms '
                    'somebody entered against this asset, and it is not a '
                    'decision by any manufacturer. If you record the visit as '
                    'under warranty and this disagrees, the history will say '
                    'so on that visit.',
                    level: warranty.isWithinTerm
                        ? FindingLevel.notice
                        : FindingLevel.warning,
                  ),
                ],
              ),
            ),
            SectionCard.gap(),

            SectionCard(
              title: 'What is still open',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  TextFormField(
                    controller: _openIssue,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText:
                          'Left unfinished, in the next '
                          'technician\'s words',
                      helperText:
                          'Leave blank if nothing is open. Blank does not say '
                          'the unit is now fine; it says this visit left '
                          'nothing hanging.',
                      helperMaxLines: 4,
                    ),
                  ),
                  if (view != null && view.openIssues.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 16),
                    Text(
                      'Closing an issue from an earlier visit?',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _resolves,
                      // An open issue is a sentence; without this the button
                      // sizes to the longest one and overflows the field.
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Issue this visit closes',
                      ),
                      items: <DropdownMenuItem<String>>[
                        const DropdownMenuItem<String>(
                          value: '',
                          child: Text('None of them'),
                        ),
                        for (final issue in view.openIssues)
                          DropdownMenuItem<String>(
                            value: issue.entryId,
                            child: Text(
                              '${issue.serviceDate.iso}: ${issue.text}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(
                        () => _resolves = (v == null || v.isEmpty) ? null : v,
                      ),
                    ),
                    if (_resolves != null) ...<Widget>[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _resolutionNote,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'What was done about it',
                        ),
                        validator: (v) => (v ?? '').trim().isEmpty
                            ? 'This line is the answer to "was it ever '
                                  'fixed?".'
                            : null,
                      ),
                    ],
                  ],
                ],
              ),
            ),
            SectionCard.gap(),

            SectionCard(
              title: 'This entry',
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
                        labelText:
                            'What was wrong with the entry you are '
                            'correcting',
                      ),
                      validator: (v) => (v ?? '').trim().isEmpty
                          ? 'Both entries stay in the register. Say what was '
                                'wrong.'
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
                    : 'Write it into the register',
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Once written, an entry cannot be edited or deleted. A mistake '
              'is corrected by a new entry that names this one.',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// The three-state control: silence, a stated absence, or something recorded.
class _ThreeState extends StatelessWidget {
  const _ThreeState({
    required this.value,
    required this.notRecordedLabel,
    required this.statedNoneLabel,
    required this.recordedLabel,
    required this.onChanged,
  });

  final Recorded value;
  final String notRecordedLabel;
  final String statedNoneLabel;
  final String recordedLabel;
  final void Function(Recorded) onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<Recorded>(
    segments: <ButtonSegment<Recorded>>[
      ButtonSegment<Recorded>(
        value: Recorded.notRecorded,
        label: Text(notRecordedLabel),
      ),
      ButtonSegment<Recorded>(
        value: Recorded.statedNone,
        label: Text(statedNoneLabel),
      ),
      ButtonSegment<Recorded>(
        value: Recorded.recorded,
        label: Text(recordedLabel),
      ),
    ],
    selected: <Recorded>{value},
    showSelectedIcon: false,
    onSelectionChanged: (set) => onChanged(set.first),
  );
}
