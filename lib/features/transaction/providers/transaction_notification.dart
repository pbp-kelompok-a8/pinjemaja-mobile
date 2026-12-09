
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:pinjem_aja_mobile/features/transaction/services/api_client.dart';

class TransactionNotificationProvider extends ChangeNotifier
    with WidgetsBindingObserver {
  TransactionNotificationProvider(this._api) {
    WidgetsBinding.instance.addObserver(this);
  }

  final ApiClient _api;

  int? _userId;
  int _revision = 0;
  int _borrowerCount = 0;
  int _ownerCount = 0;
  bool _disposed = false;
  bool _loading = false;

  Timer? _refresh;

  int get borrowerCount => _borrowerCount;
  int get ownerCount => _ownerCount;
  int get pendingCount => _borrowerCount + _ownerCount;

  void syncUser(int? id) {
    if (_userId == id) return;

    _userId = id;
    _revision++;
    _loading = false;
    _refresh?.cancel();

    if (id == null) {
      _borrowerCount = 0;
      _ownerCount = 0;
      notifyListeners();
      return;
    }

    refreshCount();

    // Refresh berkala setiap 30 detik.
    _refresh = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        if (_userId != null &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          refreshCount(quiet: true);
        }
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _userId != null) {
      refreshCount(quiet: true);
    }
  }

  Future<void> refreshCount({bool quiet = false}) async {
    if (_userId == null || _loading || _disposed) return;

    final revision = _revision;
    _loading = true;

    try {
      final results = await Future.wait([
        _api.getBorrowed(),
        _api.getIncoming(),
      ]);

      if (_disposed || revision != _revision) return;

      _borrowerCount = results[0].where((t) =>
          t.status == 'menunggu_pembayaran' ||
          t.status == 'ditolak').length;

      _ownerCount = results[1].where((t) =>
          t.status == 'menunggu_verifikasi' ||
          t.status == 'menunggu_konfirmasi').length;
    } catch (e) {
      debugPrint('Gagal mengambil notifikasi transaksi: $e');
    } finally {
      if (!_disposed && revision == _revision) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _refresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
