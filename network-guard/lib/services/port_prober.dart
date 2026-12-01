import 'dart:async';
import 'dart:io';

enum PortState {
  /// Something accepted the connection.
  open,

  /// The host answered "nothing here" (TCP reset). The port is closed but
  /// the host definitely exists.
  closed,

  /// No answer: nothing at this address, or a firewall dropped us.
  silent,
}

/// Checks TCP ports with plain connection attempts. This is the same thing
/// any app does when it opens a web page, so it needs no special privileges
/// on Android or iOS.
class PortProber {
  const PortProber({this.timeout = const Duration(milliseconds: 600)});

  final Duration timeout;

  Future<PortState> probe(String host, int port) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      return PortState.open;
    } on SocketException catch (e) {
      return isConnectionRefused(e) ? PortState.closed : PortState.silent;
    } catch (_) {
      return PortState.silent;
    } finally {
      socket?.destroy();
    }
  }

  /// ECONNREFUSED is 111 on Linux/Android, 61 on iOS/macOS and 10061 on
  /// Windows.
  static bool isConnectionRefused(SocketException e) {
    final code = e.osError?.errorCode;
    if (code == 111 || code == 61 || code == 10061) return true;
    final msg = '${e.osError?.message ?? ''} ${e.message}'.toLowerCase();
    return msg.contains('refused');
  }
}

/// Lets the user stop a scan.
class CancelToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
}

class ScanCancelled implements Exception {
  const ScanCancelled();
}

/// Runs [task] for every item with at most [concurrency] running at once.
Future<void> runPool<T>(
  Iterable<T> items,
  int concurrency,
  Future<void> Function(T item) task, {
  CancelToken? cancel,
}) async {
  final iterator = items.iterator;
  Future<void> worker() async {
    // Dart is single-threaded, so sharing the iterator between workers is
    // safe: moveNext() never runs concurrently.
    while (!(cancel?.isCancelled ?? false) && iterator.moveNext()) {
      await task(iterator.current);
    }
  }

  await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
}
