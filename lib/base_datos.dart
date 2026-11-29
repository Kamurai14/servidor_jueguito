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
        elo INTEGER NOT NULL DEFAULT 1000
      );
    ''');

    try {
      _db.execute('ALTER TABLE usuarios ADD COLUMN elo INTEGER NOT NULL DEFAULT 1000;');
    } catch (_) {}

    _sembrarUsuariosPrueba();

    print('Base de datos SQLite inicializada correctamente.');
  }

  void _sembrarUsuariosPrueba() {
    final cuentasIniciales = [
      {'usuario': 'maestro_pro', 'password': '123456', 'elo': 1950},
      {'usuario': 'sofia_top', 'password': '123456', 'elo': 1640},
      {'usuario': 'ivan', 'password': '123456', 'elo': 1480},
      {'usuario': 'carlos_oro', 'password': '123456', 'elo': 1340},
    ];

    for (final cuenta in cuentasIniciales) {
      final usuario = cuenta['usuario'] as String;
      final password = cuenta['password'] as String;
      final elo = cuenta['elo'] as int;

      final existe = _db.select(
        'SELECT id FROM usuarios WHERE usuario = ?',
        [usuario],
      );

      if (existe.isEmpty) {
        final hashSeguro = BCrypt.hashpw(password, BCrypt.gensalt());
        final stmt = _db.prepare(
          'INSERT INTO usuarios (usuario, password_hash, elo) VALUES (?, ?, ?)',
        );
        stmt.execute([usuario, hashSeguro, elo]);
        stmt.dispose();
      }
    }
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

  int? obtenerElo(String usuario) {
    final ResultSet resultados = _db.select(
      'SELECT elo FROM usuarios WHERE usuario = ?',
      [usuario],
    );

    if (resultados.isEmpty) return null;
    return (resultados.first['elo'] as int?) ?? 1000;
  }

  bool actualizarElo(String usuario, int nuevoElo) {
    try {
      final stmt = _db.prepare(
        'UPDATE usuarios SET elo = ? WHERE usuario = ?',
      );
      stmt.execute([nuevoElo, usuario]);
      stmt.dispose();
      return true;
    } catch (e) {
      print('Error al actualizar Elo de $usuario: $e');
      return false;
    }
  }

  List<Map<String, Object>> obtenerTopJugadores({int limite = 25}) {
    final ResultSet resultados = _db.select(
      'SELECT usuario, elo FROM usuarios ORDER BY elo DESC, usuario ASC LIMIT ?',
      [limite],
    );

    return resultados.map((fila) {
      return {
        'usuario': fila['usuario'] as String,
        'elo': (fila['elo'] as int?) ?? 1000,
      };
    }).toList();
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