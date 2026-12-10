import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/paradero.dart';

class DbService {
  static Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    String path = join(await getDatabasesPath(), 'despierta_aqp.db');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) {
        return db.execute('''
          CREATE TABLE paraderos(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            nombre TEXT NOT NULL,
            referencia TEXT NOT NULL,
            latitud REAL NOT NULL,
            longitud REAL NOT NULL,
            radioMetros REAL NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  Future<int> insertParadero(Paradero p) async {
    final db = await database;
    return await db.insert('paraderos', p.toMap());
  }

  Future<List<Paradero>> getParaderos() async {
    final db = await database;
    final maps = await db.query('paraderos', orderBy: 'id DESC');
    return maps.map((e) => Paradero.fromMap(e)).toList();
  }

  Future<int> updateParadero(Paradero p) async {
    final db = await database;
    return await db.update('paraderos', p.toMap(), where: 'id = ?', whereArgs: [p.id]);
  }

  Future<int> deleteParadero(int id) async {
    final db = await database;
    return await db.delete('paraderos', where: 'id = ?', whereArgs: [id]);
  }
}