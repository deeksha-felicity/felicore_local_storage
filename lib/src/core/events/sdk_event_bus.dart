import 'dart:collection';

import '../logging/sdk_logger.dart';
import 'sdk_event.dart';

/// One history record for debugging (capped at [SDKEventBus.maxHistory]).
class EventHistoryEntry {
  EventHistoryEntry(this.type, this.event, this.timestamp, this.subscriberCount);
  final Type type;
  final SdkEvent event;
  final DateTime timestamp;
  final int subscriberCount;
}

/// Snapshot of bus stats.
class EventStatistics {
  EventStatistics({
    required this.totalDispatched,
    required this.queuedEvents,
    required this.totalSubscribers,
    required this.isReady,
  });
  final int totalDispatched;
  final int queuedEvents;
  final int totalSubscribers;
  final bool isReady;
}

typedef EventCallback<T extends SdkEvent> = void Function(T event);

/// Typed publish/subscribe bus — the port of Unity's static `SDKEventBus`.
///
/// Preserves the load-bearing semantics from the spec (01-core-foundation §7.11–7.14):
///  - **Pre-ready FIFO queue:** events dispatched before [setReady] are buffered and
///    flushed in order once ready.
///  - **Snapshot-safe dispatch:** subscribers are snapshotted before invoke, so a handler
///    may subscribe/unsubscribe during dispatch.
///  - **Duplicate-subscription rejection** (by identity), per-handler try/catch isolation,
///    history cap, and stats.
///
/// Unlike Unity this is an instance (not static) so it can be created per [SDKManager];
/// a single shared instance is the norm.
class SDKEventBus {
  SDKEventBus({SDKLogger? logger})
      : _log = logger ?? SDKLogger.forModule('Bus');

  static const int maxHistory = 100;

  final SDKLogger _log;
  final Map<Type, List<Function>> _subscribers = {};
  final Queue<SdkEvent> _queue = Queue<SdkEvent>();
  final ListQueue<EventHistoryEntry> _history = ListQueue<EventHistoryEntry>();

  bool _ready = false;
  int _totalDispatched = 0;

  bool get isReady => _ready;

  void subscribe<T extends SdkEvent>(EventCallback<T> callback) {
    final list = _subscribers.putIfAbsent(T, () => <Function>[]);
    if (list.contains(callback)) {
      _log.warning('SUBSCRIBE_DUP', fields: {'type': T.toString()});
      return;
    }
    list.add(callback);
    _log.debug('SUBSCRIBE',
        fields: {'type': T.toString(), 'subscribers': list.length});
  }

  void unsubscribe<T extends SdkEvent>(EventCallback<T> callback) {
    _subscribers[T]?.remove(callback);
  }

  /// Publish [event]. If the bus is not [isReady], the event is queued (FIFO) and
  /// flushed later by [setReady].
  void dispatch<T extends SdkEvent>(T event) {
    if (!_ready) {
      _queue.add(event);
      _log.debug('EVT_QUEUED', fields: {'type': event.runtimeType.toString()});
      return;
    }
    _dispatchNow(event.runtimeType, event);
  }

  /// Flush the pre-ready queue and switch to immediate dispatch.
  void setReady() {
    _ready = true;
    _log.info('EVT_FLUSH', fields: {'count': _queue.length});
    while (_queue.isNotEmpty) {
      final e = _queue.removeFirst();
      _dispatchNow(e.runtimeType, e);
    }
  }

  void _dispatchNow(Type runtimeType, SdkEvent event) {
    // Dispatch to handlers registered under the event's runtime type. (Callers use
    // concrete event types; we key on runtimeType so `dispatch<T>` and queued events
    // resolve identically.)
    final list = _subscribers[runtimeType];
    final count = list?.length ?? 0;
    _totalDispatched++;
    _recordHistory(runtimeType, event, count);
    _log.verbose('EVT_DISPATCH',
        fields: {'type': runtimeType.toString(), 'subscribers': count});
    if (list == null || list.isEmpty) return;
    for (final cb in List<Function>.of(list)) {
      try {
        cb(event);
      } catch (e, st) {
        _log.error('EVT_HANDLER_ERROR',
            fields: {'type': runtimeType.toString()}, error: e, stackTrace: st);
      }
    }
  }

  void _recordHistory(Type type, SdkEvent event, int subscriberCount) {
    _history.addLast(
        EventHistoryEntry(type, event, DateTime.now().toUtc(), subscriberCount));
    while (_history.length > maxHistory) {
      _history.removeFirst();
    }
  }

  bool hasSubscribers<T extends SdkEvent>() =>
      (_subscribers[T]?.isNotEmpty) ?? false;

  int subscriberCount<T extends SdkEvent>() => _subscribers[T]?.length ?? 0;

  List<EventHistoryEntry> get history => List.unmodifiable(_history);

  EventStatistics statistics() => EventStatistics(
        totalDispatched: _totalDispatched,
        queuedEvents: _queue.length,
        totalSubscribers:
            _subscribers.values.fold(0, (a, l) => a + l.length),
        isReady: _ready,
      );

  /// Resets to the pre-ready state (used by [SDKManager] teardown / reinitialize).
  void clear() {
    _subscribers.clear();
    _queue.clear();
    _history.clear();
    _totalDispatched = 0;
    _ready = false;
  }
}
