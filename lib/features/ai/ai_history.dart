import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/data/day_box.dart';
import 'ai_answers.dart';
import 'ai_chat.dart';
import 'ai_server.dart';

/// A Trezora AI chat kept in History.
class AiSavedChat {
  final String id;

  /// The first question.
  final String title;
  final DateTime started;
  final DateTime updated;
  final List<AiMessage> messages;

  const AiSavedChat({
    required this.id,
    required this.title,
    required this.started,
    required this.updated,
    required this.messages,
  });
}

/// Trezora AI chats of the open business, newest first. They are kept with
/// the day book (`q:<id>`) and sync as `ai_chats`, so every signed-in phone
/// and computer of the shop has the same History.
abstract final class AiHistory {
  static const prefix = 'q:';

  /// Older chats go when there are more.
  static const keep = 50;

  /// The server takes records up to 64 KB, as PHP writes them: a long chat
  /// keeps its newest messages.
  static const _maxBytes = 64000;

  /// History changed, on this device or another.
  static Listenable get changes => DayBox.changes;

  static String newId() => const Uuid().v4();

  static List<AiSavedChat> all() => [
        for (final m in DayBox.all(prefix))
          if (_read(m) case final chat?) chat,
      ]..sort((a, b) => b.updated.compareTo(a.updated));

  static AiSavedChat? byId(String id) => switch (DayBox.get('$prefix$id')) {
        final Map m => _read(m),
        _ => null,
      };

  /// Saves [messages] as chat [id] (questions, answers and notes; not one
  /// still being worked out).
  static Future<void> save(
    String id,
    List<AiMessage> messages, {
    required DateTime started,
    DateTime? now,
  }) async {
    final list = [
      for (final m in messages)
        if (!m.working) _write(m),
    ];
    if (list.isEmpty) return;
    final title = messages
        .firstWhere((m) => m.mine, orElse: () => messages.first)
        .text
        .trim();
    Map<String, dynamic> record() => {
          'id': id,
          'title': title.length > 120 ? '${title.substring(0, 119)}…' : title,
          'started': started.toUtc().toIso8601String(),
          'updated': (now ?? DateTime.now()).toUtc().toIso8601String(),
          'messages': list,
        };
    var map = record();
    while (list.length > 2 && serverSize(map) > _maxBytes) {
      list.removeRange(0, 2);
      map = record();
    }
    await DayBox.put('$prefix$id', map);
    final chats = all();
    for (final old in chats.skip(keep)) {
      await DayBox.remove('$prefix${old.id}');
    }
  }

  /// The size of [record] as the server measures it: PHP's json_encode
  /// writes `/` as `\/` and each non-ASCII unit as `\uXXXX`.
  @visibleForTesting
  static int serverSize(Map record) {
    var size = 0;
    for (final unit in jsonEncode(record).codeUnits) {
      size += unit == 0x2F
          ? 2
          : unit < 0x80
              ? 1
              : 6;
    }
    return size;
  }

  static Future<void> delete(String id) => DayBox.remove('$prefix$id');

  static Future<void> clear() async {
    for (final chat in all()) {
      await DayBox.remove('$prefix${chat.id}');
    }
  }

  static Map<String, dynamic> _write(AiMessage m) => {
        'text': m.text,
        if (m.mine) 'mine': true,
        if (m.needsServer) 'note': true,
        if (m.answer case final a?)
          // As the server sends answers, so they are read back the same way.
          'answer': {
            if (a.topic case final t?) 'topic': t.name,
            if (a.rows.isNotEmpty)
              'rows': [
                for (final r in a.rows)
                  {
                    'title': r.title,
                    if (r.subtitle.isNotEmpty) 'subtitle': r.subtitle,
                    if (r.value.isNotEmpty) 'value': r.value,
                    if (r.warn) 'warn': true,
                    if (r.route case final route?) 'route': route,
                  },
              ],
            if (a.steps) 'steps': true,
            if (a.moreRoute case final route?)
              'more': {'label': a.moreLabel ?? '', 'route': route},
            if (a.suggestions.isNotEmpty) 'follow_ups': a.suggestions,
          },
      };

  /// Chats also come from other devices: everything is checked again.
  static AiSavedChat? _read(Map m) {
    final id = m['id'];
    final started = DateTime.tryParse('${m['started']}');
    final raw = m['messages'];
    if (id is! String || started == null || raw is! List) return null;
    final messages = <AiMessage>[
      for (final x in raw)
        if (x is Map)
          if (_message(x) case final message?) message,
    ];
    if (messages.isEmpty) return null;
    final title = m['title'] is String ? (m['title'] as String).trim() : '';
    return AiSavedChat(
      id: id,
      title: title.isEmpty ? messages.first.text : title,
      started: started.toLocal(),
      updated: (DateTime.tryParse('${m['updated']}') ?? started).toLocal(),
      messages: messages,
    );
  }

  static AiMessage? _message(Map x) {
    final text = x['text'] is String ? (x['text'] as String).trim() : '';
    if (text.isEmpty) return null;
    if (x['mine'] == true) return AiMessage.question(text);
    final a = x['answer'];
    if (a is Map) {
      final answer = AiServer.parse({...a, 'text': text});
      if (answer == null) return null;
      final topic = AiTopic.values
          .where((t) => t.name == a['topic'])
          .firstOrNull;
      return AiMessage.answer(topic == null
          ? answer
          : AiAnswer(
              topic: topic,
              text: answer.text,
              rows: answer.rows,
              steps: answer.steps,
              moreLabel: answer.moreLabel,
              moreRoute: answer.moreRoute,
              suggestions: answer.suggestions,
            ));
    }
    return AiMessage.needsServer(text);
  }
}
