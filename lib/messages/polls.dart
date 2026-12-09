import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';

/// Polls (MSC3381, the format Element and FluffyChat use): a poll start
/// event with a question and answers, votes as `poll.response` events that
/// refer to it, and a `poll.end` event that closes it.

bool isPollStart(Event event) => event.type == PollEventContent.startType;

/// "Poll: Where shall we eat?" for the room list and reply quotes.
String pollSnippet(Event event) {
  try {
    return 'Poll: ${event.parsedPollEventContent.pollStartContent.question.mText}';
  } catch (_) {
    return 'Poll';
  }
}

/// Votes per answer id, from each voter's latest valid response.
/// Responses naming more answers than allowed, or unknown answers, are
/// trimmed the way MSC3381 says: invalid ids dropped, extras cut.
Map<String, int> tallyPoll(
  Map<String, Set<String>> responses,
  List<String> answerIds,
  int maxSelections,
) {
  final counts = {for (final id in answerIds) id: 0};
  for (final picks in responses.values) {
    final valid = picks.where(counts.containsKey).take(maxSelections);
    for (final id in valid) {
      counts[id] = counts[id]! + 1;
    }
  }
  return counts;
}

/// A poll in the timeline: tap answers to vote (change your mind until it
/// ends), see results as they come in for open polls, or once it ends for
/// undisclosed ones. Its creator (or a moderator) can end it.
class PollCard extends StatefulWidget {
  final Event event;
  final Timeline timeline;

  const PollCard({required this.event, required this.timeline, super.key});

  @override
  State<PollCard> createState() => _PollCardState();
}

class _PollCardState extends State<PollCard> {
  /// The user's picks while their vote is on its way.
  Set<String>? _pending;
  bool _busy = false;

  Event get event => widget.event;
  Room get room => event.room;

  @override
  void initState() {
    super.initState();
    // Responses outside the loaded part of the timeline.
    event
        .fetchPollResponses(widget.timeline)
        .catchError((Object e) {
          Logs().d('Could not fetch poll responses', e);
        })
        .whenComplete(() {
          if (mounted) setState(() {});
        });
  }

  Future<void> _vote(PollStartContent poll, String answerId) async {
    final mine =
        _pending ??
        event.getPollResponses(widget.timeline)[room.client.userID] ??
        {};
    Set<String> picks;
    if (poll.maxSelections <= 1) {
      picks = {answerId};
    } else if (mine.contains(answerId)) {
      picks = {...mine}..remove(answerId);
    } else {
      if (mine.length >= poll.maxSelections) return;
      picks = {...mine, answerId};
    }
    setState(() {
      _pending = picks;
      _busy = true;
    });
    try {
      await event.answerPoll(picks.toList());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not vote: $e')));
        setState(() => _pending = null);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _end() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End poll?'),
        content: const Text(
          'Nobody can vote after this, and everyone sees the results.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End poll'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await event.endPoll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not end the poll: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final PollStartContent poll;
    try {
      poll = event.parsedPollEventContent.pollStartContent;
    } catch (_) {
      return Text(
        event.content.tryGet<String>(PollEventContent.mTextJsonKey) ??
            event.body,
        style: TextStyle(color: c.text),
      );
    }
    final responses = event.getPollResponses(widget.timeline);
    final serverMine = responses[room.client.userID] ?? const <String>{};
    // Drop the local guess once the server has our vote.
    if (_pending != null && !_busy && _setEquals(_pending!, serverMine)) {
      _pending = null;
    }
    final mine = _pending ?? serverMine;
    final ended = event.getPollHasBeenEnded(widget.timeline);
    final disclosed = poll.kind != PollKind.undisclosed;
    final ids = [for (final a in poll.answers) a.id];
    final counts = tallyPoll(responses, ids, poll.maxSelections);
    final voters = responses.values.where((v) => v.isNotEmpty).length;
    final showResults = ended || (disclosed && mine.isNotEmpty);
    final top = counts.values.fold(0, (a, b) => a > b ? a : b);
    final canEnd =
        !ended &&
        event.status.isSent &&
        (event.senderId == room.client.userID || room.canRedact);
    final canVote =
        !ended &&
        event.status.isSent &&
        room.membership == Membership.join &&
        room.canSendEvent(PollEventContent.responseType);

    return Container(
      constraints: const BoxConstraints(maxWidth: 480),
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.input,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.poll_outlined, size: 18, color: c.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  poll.question.mText,
                  style: TextStyle(
                    color: c.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 15.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (ended)
                'Final results'
              else if (!disclosed)
                'Results show when the poll ends',
              if (poll.maxSelections > 1) 'Pick up to ${poll.maxSelections}',
            ].join(' · '),
            style: TextStyle(color: c.muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          for (final a in poll.answers)
            _AnswerRow(
              text: a.mText,
              selected: mine.contains(a.id),
              multiple: poll.maxSelections > 1,
              votes: showResults ? counts[a.id] ?? 0 : null,
              total: voters,
              winner: ended && top > 0 && counts[a.id] == top,
              onTap: canVote && !_busy ? () => _vote(poll, a.id) : null,
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  ended
                      ? '$voters ${voters == 1 ? 'vote' : 'votes'} · Ended'
                      : !disclosed
                      ? (mine.isEmpty
                            ? '$voters ${voters == 1 ? 'vote' : 'votes'} so far'
                            : 'You voted · $voters ${voters == 1 ? 'vote' : 'votes'}')
                      : mine.isEmpty
                      ? 'Vote to see the results · $voters ${voters == 1 ? 'vote' : 'votes'}'
                      : '$voters ${voters == 1 ? 'vote' : 'votes'}',
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
              ),
              if (canEnd)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _end,
                  child: const Text('End poll'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

bool _setEquals(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

class _AnswerRow extends StatelessWidget {
  final String text;
  final bool selected;
  final bool multiple;
  final int? votes;
  final int total;
  final bool winner;
  final VoidCallback? onTap;

  const _AnswerRow({
    required this.text,
    required this.selected,
    required this.multiple,
    required this.votes,
    required this.total,
    required this.winner,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final share = votes == null || total == 0 ? 0.0 : votes! / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? c.accent : c.divider,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    multiple
                        ? (selected
                              ? Icons.check_box
                              : Icons.check_box_outline_blank)
                        : (selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked),
                    size: 18,
                    color: selected ? c.accent : c.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        color: c.text,
                        fontWeight: winner ? FontWeight.w700 : null,
                      ),
                    ),
                  ),
                  if (votes != null) ...[
                    if (winner)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          Icons.emoji_events,
                          size: 16,
                          color: c.accent,
                        ),
                      ),
                    Text(
                      '$votes',
                      style: TextStyle(color: c.muted, fontSize: 12.5),
                    ),
                  ],
                ],
              ),
              if (votes != null) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: share,
                    minHeight: 5,
                    backgroundColor: c.divider,
                    color: winner || selected ? c.accent : c.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for a question and answers, then starts a poll in [room].
Future<void> showCreatePollDialog(BuildContext context, Room room) async {
  final messenger = ScaffoldMessenger.of(context);
  final draft = await showDialog<_PollDraft>(
    context: context,
    builder: (_) => const _CreatePollDialog(),
  );
  if (draft == null) return;
  try {
    await room.startPoll(
      question: draft.question,
      kind: draft.kind,
      maxSelections: draft.maxSelections,
      answers: [
        for (final a in draft.answers)
          PollAnswer(id: room.client.generateUniqueTransactionId(), mText: a),
      ],
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Could not start the poll: $e')),
    );
  }
}

class _PollDraft {
  final String question;
  final List<String> answers;
  final PollKind kind;
  final int maxSelections;

  const _PollDraft(this.question, this.answers, this.kind, this.maxSelections);
}

class _CreatePollDialog extends StatefulWidget {
  const _CreatePollDialog();

  @override
  State<_CreatePollDialog> createState() => _CreatePollDialogState();
}

class _CreatePollDialogState extends State<_CreatePollDialog> {
  final _question = TextEditingController();
  final _answers = [TextEditingController(), TextEditingController()];
  bool _hideResults = false;
  bool _multiple = false;

  static const _maxAnswers = 20;

  @override
  void initState() {
    super.initState();
    _question.addListener(_changed);
    for (final a in _answers) {
      a.addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _question.dispose();
    for (final a in _answers) {
      a.dispose();
    }
    super.dispose();
  }

  List<String> get _filled => [
    for (final a in _answers)
      if (a.text.trim().isNotEmpty) a.text.trim(),
  ];

  bool get _valid => _question.text.trim().isNotEmpty && _filled.length >= 2;

  void _addAnswer() {
    if (_answers.length >= _maxAnswers) return;
    setState(
      () => _answers.add(TextEditingController()..addListener(_changed)),
    );
  }

  void _removeAnswer(int i) {
    if (_answers.length <= 2) return;
    setState(() => _answers.removeAt(i).dispose());
  }

  void _submit() {
    if (!_valid) return;
    final answers = _filled;
    Navigator.pop(
      context,
      _PollDraft(
        _question.text.trim(),
        answers,
        _hideResults ? PollKind.undisclosed : PollKind.disclosed,
        _multiple ? answers.length : 1,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create poll'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _question,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Question',
                ),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < _answers.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    controller: _answers[i],
                    textCapitalization: TextCapitalization.sentences,
                    onSubmitted: (_) {
                      if (i == _answers.length - 1) _addAnswer();
                    },
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      labelText: 'Answer ${i + 1}',
                      suffixIcon: _answers.length > 2
                          ? IconButton(
                              tooltip: 'Remove answer',
                              icon: const Icon(Icons.close),
                              onPressed: () => _removeAnswer(i),
                            )
                          : null,
                    ),
                  ),
                ),
              if (_answers.length < _maxAnswers)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Add answer'),
                    onPressed: _addAnswer,
                  ),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _multiple,
                onChanged: (v) => setState(() => _multiple = v),
                title: const Text('Allow more than one answer'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _hideResults,
                onChanged: (v) => setState(() => _hideResults = v),
                title: const Text('Hide results until the poll ends'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _valid ? _submit : null,
          child: const Text('Create poll'),
        ),
      ],
    );
  }
}
