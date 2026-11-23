import 'package:sqlite3/sqlite3.dart';
import 'package:bcrypt/bcrypt.dart';

class BaseDatos {
  late Database _db;

  BaseDatos() {
    inicializar();
  }

  void inicializar() {
    _db = sqlite3.open('jueguito.db');

    _db.execute('''
      CREATE TABLE IF NOT EXISTS usuarios (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        usuario TEXT UNIQUE NOT NULL,
        password_hash TEXT NOT NULL,
        nivel_competitivo INTEGER NOT NULL DEFAULT 0,
        puntos_competitivos INTEGER NOT NULL DEFAULT 0
      );
    ''');

    // Migración segura para bases de datos ya existentes
    try {
      _db.execute('ALTER TABLE usuarios ADD COLUMN nivel_competitivo INTEGER NOT NULL DEFAULT 0;');
    } catch (_) {}

    try {
      _db.execute('ALTER TABLE usuarios ADD COLUMN puntos_competitivos INTEGER NOT NULL DEFAULT 0;');
    } catch (_) {}

    print('Base de datos SQLite inicializada correctamente.');
  }

  bool registrarUsuario(String usuario, String password) {
    try {
      final hashSeguro = BCrypt.hashpw(password, BCrypt.gensalt());

      final stmt = _db.prepare('INSERT INTO usuarios (usuario, password_hash) VALUES (?, ?)');
      stmt.execute([usuario, hashSeguro]);
      stmt.dispose();
      return true;
    } catch (e) {
      return false;
    }
  }

  Map<String, dynamic>? validarLogin(String usuario, String password) {
    final ResultSet resultados = _db.select(
      'SELECT * FROM usuarios WHERE usuario = ?',
      [usuario],
    );

    if (resultados.isNotEmpty) {
      final usuarioDb = resultados.first;
      final hashGuardado = usuarioDb['password_hash'] as String;

      if (BCrypt.checkpw(password, hashGuardado)) {
        return usuarioDb;
      }
    }
    return null;
  }

  Map<String, int>? obtenerRango(String usuario) {
    final ResultSet resultados = _db.select(
      'SELECT nivel_competitivo, puntos_competitivos FROM usuarios WHERE usuario = ?',
      [usuario],
    );

    if (resultados.isEmpty) return null;

    return {
      'nivel': resultados.first['nivel_competitivo'] as int,
      'puntos': resultados.first['puntos_competitivos'] as int,
    };
  }

  bool actualizarRango(String usuario, int nuevoNivel, int nuevosPuntos) {
    try {
      final stmt = _db.prepare(
        'UPDATE usuarios SET nivel_competitivo = ?, puntos_competitivos = ? WHERE usuario = ?',
      );
      stmt.execute([nuevoNivel, nuevosPuntos, usuario]);
      stmt.dispose();
      return true;
    } catch (e) {
      print('Error al actualizar rango de $usuario: $e');
      return false;
    }
  }

  bool borrarUsuario(int idUsuario) {
    try {
      final stmt = _db.prepare('DELETE FROM usuarios WHERE id = ?');
      stmt.execute([idUsuario]);
      stmt.dispose();
      return true;
    } catch (e) {
      print('Error al borrar usuario: $e');
      return false;
    }
  }
}