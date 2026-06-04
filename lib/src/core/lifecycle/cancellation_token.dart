import 'dart:async';

/// Cooperative cancellation — the Dart stand-in for C# `CancellationToken`.
///
/// A module's `initialize` receives one; on timeout / reinit / shutdown the manager
/// calls [cancel]. Modules check [isCancellationRequested] at `await` points, or
/// race [whenCancelled] against their work.
class CancellationToken {
  final Completer<void> _completer = Completer<void>();
  bool _cancelled = false;

  bool get isCancellationRequested => _cancelled;

  /// Completes when cancellation is requested. Never completes with an error.
  Future<void> get whenCancelled => _completer.future;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    if (!_completer.isCompleted) _completer.complete();
  }

  void throwIfCancellationRequested() {
    if (_cancelled) throw const CancelledException();
  }
}

class CancelledException implements Exception {
  const CancelledException();
  @override
  String toString() => 'CancelledException';
}
