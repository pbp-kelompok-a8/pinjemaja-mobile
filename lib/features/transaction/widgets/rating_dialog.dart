
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:pinjem_aja_mobile/core/services/api_exception.dart';
import 'package:pinjem_aja_mobile/features/transaction/services/api_client.dart';

class RatingDialog extends StatefulWidget {
  const RatingDialog({
    super.key,
    required this.transaksiId,
    required this.namaPemilik,
  });

  final String transaksiId;
  final String namaPemilik;

  @override
  State<RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<RatingDialog> {
  int _rating = 0;
  bool _isSubmitting = false;

  
Future<void> _submit({bool skip = false}) async {
  if (!skip && (_rating < 1 || _rating > 5)) return;
  if (_isSubmitting) return;

  setState(() => _isSubmitting = true);

  try {
    await context.read<ApiClient>().kirimRating(
      widget.transaksiId,
      rating: skip ? null : _rating,
      skip: skip,
    );

    if (!mounted) return;

    // Tutup dialog dan kirim hasil true ke pemanggil.
    Navigator.of(context, rootNavigator: true).pop(true);
  } on ApiException catch (e) {
    if (!mounted) return;

    setState(() => _isSubmitting = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(e.message)),
    );
  } catch (e) {
    if (!mounted) return;

    setState(() => _isSubmitting = false);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Gagal mengirim rating. Coba lagi.')),
    );
  }
}


  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Expanded(
            child: Text('Beri Rating Pemilik'),
          ),
          TextButton(
            onPressed: _isSubmitting
                ? null
                : () => _submit(skip: true),
            child: const Text('Lewati rating'),
          ),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Bagaimana pengalamanmu meminjam dari @${widget.namaPemilik}?',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey[700]),
          ),
          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              final index = i + 1;
              final selected = index <= _rating;

              return IconButton(
                onPressed: _isSubmitting
                    ? null
                    : () => setState(() => _rating = index),
                icon: Icon(
                  selected ? Icons.star : Icons.star_border,
                  color: selected ? Colors.amber : Colors.grey[400],
                  size: 36,
                ),
              );
            }),
          ),

          if (_rating > 0)
            Text(
              '$_rating dari 5 bintang',
              style: TextStyle(
                color: Colors.amber[800],
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting
              ? null
              : () => Navigator.pop(context, false),
          child: const Text('Nanti Saja'),
        ),
        FilledButton(
          onPressed: (_isSubmitting || _rating == 0)
              ? null
              : () => _submit(),
          child: _isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Kirim Rating'),
        ),
      ],
    );
  }
}
