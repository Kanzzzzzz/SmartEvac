import 'package:bcrypt/bcrypt.dart';
import '../database/database_helper.dart';
import '../models/admin_account.dart';

/// Repository for Admin Account operations with bcrypt password hashing
class AdminRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper();

  /// Hash password using bcrypt
  String hashPassword(String password) {
    return BCrypt.hashpw(password, BCrypt.gensalt());
  }

  /// Verify password against hash
  bool verifyPassword(String password, String hash) {
    return BCrypt.checkpw(password, hash);
  }

  /// Create default admin account if none exists
  Future<void> createDefaultAdminIfNeeded() async {
    final admins = await getAll();
    if (admins.isEmpty) {
      // Create default admin: admin/admin123
      final defaultAdmin = AdminAccount(
        adminName: 'System Administrator',
        username: 'admin',
        passwordHash: hashPassword('admin123'),
      );
      await insert(defaultAdmin);
    }
  }

  /// Authenticate admin by username and password
  Future<AdminAccount?> authenticate(String username, String password) async {
    final admin = await getByUsername(username);
    if (admin == null) return null;

    if (verifyPassword(password, admin.passwordHash)) {
      return admin;
    }
    return null;
  }

  /// Get all admin accounts
  Future<List<AdminAccount>> getAll() async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableAdminAccounts,
    );
    return List.generate(maps.length, (i) => AdminAccount.fromMap(maps[i]));
  }

  /// Get admin by ID
  Future<AdminAccount?> getById(int adminId) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableAdminAccounts,
      where: 'admin_id = ?',
      whereArgs: [adminId],
    );
    if (maps.isEmpty) return null;
    return AdminAccount.fromMap(maps.first);
  }

  /// Get admin by username
  Future<AdminAccount?> getByUsername(String username) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableAdminAccounts,
      where: 'username = ?',
      whereArgs: [username],
    );
    if (maps.isEmpty) return null;
    return AdminAccount.fromMap(maps.first);
  }

  /// Insert new admin account
  Future<int> insert(AdminAccount admin) async {
    final db = await _dbHelper.database;
    return await db.insert(
      DatabaseHelper.tableAdminAccounts,
      admin.toMap()..remove('admin_id'),
    );
  }

  /// Update admin account
  Future<int> update(AdminAccount admin) async {
    final db = await _dbHelper.database;
    return await db.update(
      DatabaseHelper.tableAdminAccounts,
      admin.toMap(),
      where: 'admin_id = ?',
      whereArgs: [admin.adminId],
    );
  }

  /// Update admin password
  Future<int> updatePassword(int adminId, String newPassword) async {
    final db = await _dbHelper.database;
    return await db.update(
      DatabaseHelper.tableAdminAccounts,
      {'password_hash': hashPassword(newPassword)},
      where: 'admin_id = ?',
      whereArgs: [adminId],
    );
  }

  /// Delete admin account
  Future<int> delete(int adminId) async {
    final db = await _dbHelper.database;
    return await db.delete(
      DatabaseHelper.tableAdminAccounts,
      where: 'admin_id = ?',
      whereArgs: [adminId],
    );
  }
}
