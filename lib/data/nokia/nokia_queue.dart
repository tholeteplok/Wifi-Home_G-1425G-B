import 'dart:async';

/// Antrean serial untuk semua request ke router Nokia.
///
/// Router Nokia G-1425G-B sensitif terhadap request paralel
/// (dapat memaksa logout sesi aktif).
/// Semua panggilan ke router WAJIB melewati antrean ini.
///
/// PRD §3: "semua permintaan ke router masuk satu antrean FIFO"
class NokiaRequestQueue {
  final Duration _timeout;

  Future<void> _last = Future.value();
  int _pendingCount = 0;

  NokiaRequestQueue({Duration timeout = const Duration(seconds: 10)})
      : _timeout = timeout;

  /// Jumlah request yang sedang menunggu/berjalan.
  int get pendingCount => _pendingCount;

  /// Tambahkan task ke antrean.
  /// Task dieksekusi secara serial (FIFO).
  /// Jika task melebihi [_timeout], exception dilempar.
  Future<T> add<T>(Future<T> Function() task) {
    _pendingCount++;
    final Future<T> next = _last.then((_) async {
      try {
        return await task().timeout(
          _timeout,
          onTimeout: () => throw TimeoutException(
            'Request ke router melebihi batas waktu ${_timeout.inSeconds}s',
            _timeout,
          ),
        );
      } finally {
        _pendingCount--;
      }
    });

    // Jadikan _last selalu complete tanpa error (agar antrean tidak terputus jika ada error)
    _last = next.then<void>((_) {}, onError: (Object? error, StackTrace? stackTrace) {});
    return next;
  }
}
