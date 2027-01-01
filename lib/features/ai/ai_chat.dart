import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/data/businesses.dart';
import 'ai_answers.dart';
import 'ai_history.dart';
import 'ai_server.dart';

/// One message in a Trezora AI chat.
class AiMessage {
  /// Asked by the person; otherwise a reply.
  final bool mine;
  final String text;

  /// Still being worked out: [text] says what is being checked.
  final bool working;
  final AiAnswer? answer;

  /// A note instead of an answer (offline, no internet, a limit).
  final bool needsServer;

  const AiMessage.question(this.text)
      : mine = true,
        working = false,
        answer = null,
        needsServer = false;

  const AiMessage.working(this.text)
      : mine = false,
        working = true,
        answer = null,
        needsServer = false;

  AiMessage.answer(AiAnswer this.answer)
      : mine = false,
        working = false,
        text = answer.text,
        needsServer = false;

  const AiMessage.needsServer(this.text)
      : mine = false,
        working = false,
        answer = null,
        needsServer = true;
}

/// The open chat of one business. Each answer saves it to [AiHistory];
/// New chat starts another. Typed questions go to the server when the
/// online account is on; the suggested questions are answered on this
/// device.
class AiChat extends ChangeNotifier {
  AiChat._();

  static final _chats = <String, AiChat>{};

  /// The chat of the business that is open.
  static AiChat get current =>
      _chats.putIfAbsent(Businesses.currentKey, AiChat._);

  @visibleForTesting
  static void reset() => _chats.clear();

  /// How long "Checking who owes what…" shows; tests make it shorter.
  static Duration thinking = const Duration(milliseconds: 700);

  final List<AiMessage> messages = [];
  Timer? _timer;
  bool _waiting = false;

  /// Bumped by [clear], so a late server answer is not added to a new chat.
  int _round = 0;

  /// Where this chat is kept in History; null until its first answer.
  String? id;
  DateTime? _started;

  bool get busy => _waiting || (_timer?.isActive ?? false);
  bool get isEmpty => messages.isEmpty;

  /// The questions and answers so far, for the server.
  List<AiTurn> get _history => [
        for (final m in messages)
          if (m.mine || m.answer != null) (mine: m.mine, text: m.text),
      ];

  /// Asks [question]. A [topic] (a suggested question) is answered by
  /// [local] after a moment. A typed question goes to [online] when given;
  /// without it, one about a topic is answered here, and anything else gets
  /// [offline].
  void ask(
    String question,
    AiAnswer Function(AiTopic topic) local, {
    AiTopic? topic,
    Future<AiReply> Function(String question, List<AiTurn> history)? online,
    required String offline,
  }) {
    final q = question.trim();
    if (q.isEmpty || busy) return;
    final about = topic ?? AiTopic.match(q);
    final history = _history;
    messages
      ..add(AiMessage.question(q))
      ..add(AiMessage.working(topic != null || online == null
          ? about?.working ?? ''
          : ''));
    notifyListeners();

    if (topic != null || online == null) {
      _timer = Timer(thinking, () {
        _reply(about == null
            ? AiMessage.needsServer(offline)
            : AiMessage.answer(local(about)));
      });
      return;
    }

    _waiting = true;
    final round = _round;
    online(q, history).then((reply) {
      if (round != _round) return;
      _waiting = false;
      final answer = reply.answer;
      _reply(answer != null
          ? AiMessage.answer(answer)
          : reply.canAnswerHere && about != null
              ? AiMessage.answer(local(about))
              : AiMessage.needsServer(reply.problem ?? offline));
    });
  }

  void _reply(AiMessage message) {
    if (messages.isNotEmpty && messages.last.working) messages.removeLast();
    messages.add(message);
    notifyListeners();
    unawaited(_save());
  }

  Future<void> _save() async {
    final chatId = id ??= AiHistory.newId();
    _started ??= DateTime.now();
    try {
      await AiHistory.save(chatId, messages, started: _started!);
    } catch (e) {
      debugPrint('Trezora AI: chat not saved ($e)');
    }
  }

  /// Shows [chat] from History; asking goes on where it stopped. A
  /// question still waiting for its answer is dropped.
  void open(AiSavedChat chat) {
    _stop();
    messages
      ..clear()
      ..addAll(chat.messages);
    id = chat.id;
    _started = chat.started;
    notifyListeners();
  }

  /// Starts over; the chat stays in History.
  void clear() {
    _stop();
    messages.clear();
    id = null;
    _started = null;
    notifyListeners();
  }

  void _stop() {
    _timer?.cancel();
    _waiting = false;
    _round++;
  }
}
