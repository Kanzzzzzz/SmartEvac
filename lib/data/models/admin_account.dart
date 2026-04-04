/// Admin Account model matching database schema
class AdminAccount {
  final int? adminId;
  final String adminName;
  final String username;
  final String passwordHash;

  AdminAccount({
    this.adminId,
    required this.adminName,
    required this.username,
    required this.passwordHash,
  });

  factory AdminAccount.fromMap(Map<String, dynamic> map) {
    return AdminAccount(
      adminId: map['admin_id'] as int?,
      adminName: map['admin_name'] as String,
      username: map['username'] as String,
      passwordHash: map['password_hash'] as String,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'admin_id': adminId,
      'admin_name': adminName,
      'username': username,
      'password_hash': passwordHash,
    };
  }
}
