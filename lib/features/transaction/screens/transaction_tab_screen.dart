
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'transaction_list_screen.dart';
import 'package:pinjem_aja_mobile/features/transaction/providers/transaction_notification.dart';

class TransactionTabScreen extends StatelessWidget {
  const TransactionTabScreen({super.key, required this.onLoginTap});

  final VoidCallback onLoginTap;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Transaksi'),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(kTextTabBarHeight),
            child: Consumer<TransactionNotificationProvider>(
              builder: (context, notification, child) {
                return TabBar(
                  indicatorSize: TabBarIndicatorSize.label,
                  dividerColor: Colors.transparent,
                  indicator: const UnderlineTabIndicator(
                    borderSide: BorderSide(
                      color: Color(0xFF6D9773),
                      width: 3,
                    ),
                    insets: EdgeInsets.symmetric(horizontal: 12),
                  ),
                  labelColor: Colors.white,
                  unselectedLabelColor: const Color(0xFFD5E3DA),
                  tabs: [
                    _buildTab(
                      'Riwayat Peminjaman',
                      notification.borrowerCount
                    ),
                    _buildTab(
                      'Permintaan Masuk',
                      notification.ownerCount
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        body: TabBarView(
          children: [
            TransactionListScreen(
              isPeminjamView: true,
              onLoginTap: onLoginTap,
            ),
            TransactionListScreen(
              isPeminjamView: false,
              onLoginTap: onLoginTap,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTab(String title, int count) {
    final displayCount = count > 99 ? '99+' : '$count';
    return Tab(
      text: count > 0 ? '$title ($displayCount)' : title,
    );
  }
}
