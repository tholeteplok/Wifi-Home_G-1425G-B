import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/data/nokia/nokia_queue.dart';

void main() {
  group('NokiaRequestQueue tests', () {
    test('tasks are executed sequentially in FIFO order', () async {
      final queue = NokiaRequestQueue(timeout: const Duration(seconds: 5));
      final completed = <int>[];

      final f1 = queue.add(() async {
        await Future.delayed(const Duration(milliseconds: 50));
        completed.add(1);
        return 'one';
      });

      final f2 = queue.add(() async {
        await Future.delayed(const Duration(milliseconds: 10));
        completed.add(2);
        return 'two';
      });

      final results = await Future.wait([f1, f2]);
      expect(results, ['one', 'two']);
      expect(completed, [1, 2]);
    });

    test('error in a task propagates to caller and does not break subsequent tasks or throw catchError type error', () async {
      final queue = NokiaRequestQueue(timeout: const Duration(seconds: 5));

      // Task 1 melempar exception pada tipe non-nullable (String)
      final f1 = queue.add<String>(() async {
        await Future.delayed(const Duration(milliseconds: 20));
        throw Exception('Simulated router network failure');
      });

      // Task 2 berikutnya harus tetap bisa jalan normal
      final f2 = queue.add<String>(() async {
        await Future.delayed(const Duration(milliseconds: 20));
        return 'success after error';
      });

      // Memastikan caller task 1 menerima Exception asli (bukan ArgumentError Future.catchError)
      expect(
        () async => await f1,
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Simulated router network failure'),
          ),
        ),
      );

      // Task 2 harus sukses
      final res2 = await f2;
      expect(res2, 'success after error');
      expect(queue.pendingCount, 0);
    });

    test('task exceeding timeout throws TimeoutException and queue continues', () async {
      final queue = NokiaRequestQueue(timeout: const Duration(milliseconds: 50));

      final f1 = queue.add<String>(() async {
        await Future.delayed(const Duration(milliseconds: 150));
        return 'too late';
      });

      final f2 = queue.add<String>(() async {
        return 'prompt response';
      });

      expect(() async => await f1, throwsA(isA<TimeoutException>()));
      expect(await f2, 'prompt response');
      expect(queue.pendingCount, 0);
    });
  });
}
