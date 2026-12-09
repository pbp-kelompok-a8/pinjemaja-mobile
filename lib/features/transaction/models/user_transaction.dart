import 'package:json_annotation/json_annotation.dart';

part 'user_transaction.g.dart';

@JsonSerializable(fieldRename: FieldRename.snake)
class UserTransaction {
  const UserTransaction({
    required this.id,
    required this.username,
    this.firstName = '',
    this.lastName = '',
    this.paymentProvider,
    this.paymentNumber,
    this.paymentHolder,
  });

  factory UserTransaction.fromJson(Map<String, dynamic> json) =>
      _$UserTransactionFromJson(json);

  final int id;
  final String username;
  final String firstName;
  final String lastName;

  // Informasi rekening — hanya terisi saat backend mengirimkannya
  // (peminjam + transfer + status menunggu_pembayaran + profil lengkap).
  final String? paymentProvider;
  final String? paymentNumber;
  final String? paymentHolder;

  String get namaLengkap {
    final nama = '$firstName $lastName'.trim();
    return nama.isEmpty ? username : nama;
  }

  bool get hasRekening =>
      (paymentProvider?.isNotEmpty ?? false) &&
      (paymentNumber?.isNotEmpty ?? false) &&
      (paymentHolder?.isNotEmpty ?? false);

  Map<String, dynamic> toJson() => _$UserTransactionToJson(this);
}