import 'package:servidor_jueguito/sistema_rangos.dart';
import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';

import 'package:servidor_jueguito/base_datos.dart';
import 'package:servidor_jueguito/gestor_salas.dart';

// --- VARIABLES GLOBALES ---
final String secretoJWT = _obtenerSecretoJWT();

String _obtenerSecretoJWT() {
  final secretoEnv = Platform.environment['JWT_SECRET'];
  if (secretoEnv != null && secretoEnv.trim().isNotEmpty) {
    return secretoEnv;
  }
  print('ADVERTENCIA: JWT_SECRET no definido. Usando clave temporal de desarrollo.');
  return 'dev_secreto_local_brilliant_cambiar_en_prod';
}

String? _validarCredenciales(dynamic usuario, dynamic password) {
  if (usuario is! String || password is! String) {
    return 'Usuario y contraseña deben ser texto válido.';
  }

  final user = usuario.trim();
  if (user.length < 3 || user.length > 20) {
    return 'El usuario debe tener entre 3 y 20 caracteres.';
  }

  final regexUsuario = RegExp(r'^[a-zA-Z0-9_]+$');
  if (!regexUsuario.hasMatch(user)) {
    return 'El usuario solo puede contener letras, números y guion bajo (_).';
  }

  if (password.length < 6 || password.length > 32) {
    return 'La contraseña debe tener entre 6 y 32 caracteres.';
  }

  if (password.contains(' ')) {
    return 'La contraseña no puede contener espacios.';
  }

  return null; // Todo válido
}

final db = BaseDatos();
final gestorSalas = GestorSalas(db);

// --- SISTEMA ANTI FUERZA BRUTA ---
final Map<String, int> intentosFallidos = {};
final Map<String, DateTime> cuentasBloqueadas = {};

// --- MIDDLEWARE PARA PERMITIR CONEXIONES WEB (CORS) ---
Middleware corsHeaders() => (innerHandler) {
  return (request) async {
    if (request.method == 'OPTIONS') {
      return Response.ok('', headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
        'Access-Control-Allow-Headers': 'Origin, Content-Type, Authorization',
      });
    }

    final response = await innerHandler(request);
    return response.change(headers: {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
      'Access-Control-Allow-Headers': 'Origin, Content-Type, Authorization',
    });
  };
};

void main(List<String> args) async {
  final router = Router();

  // ==========================================
  // 1. RUTA DE REGISTRO
  // ==========================================
  router.post('/registro', (Request request) async {
    try {
      final cuerpo = await request.readAsString();
      final datos = jsonDecode(cuerpo);
      final usuario = datos['usuario'];
      final password = datos['password'];

      final errorValidacion = _validarCredenciales(usuario, password);
      if (errorValidacion != null) {
        return Response.badRequest(
          body: jsonEncode({'error': errorValidacion}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final exito = db.registrarUsuario((usuario as String).trim(), password as String);

      if (exito) {
        return Response.ok(jsonEncode({'mensaje': 'Usuario registrado correctamente'}));
      } else {
        return Response.forbidden(jsonEncode({'error': 'El usuario ya existe'}));
      }
    } catch (e, stackTrace) {
      print('=== ERROR FATAL EN REGISTRO ===');
      print(e);
      print(stackTrace);
      return Response.internalServerError(
        body: jsonEncode({'error': 'Error interno del servidor'}),
      );
    }
  });

  // ==========================================
  // 2. RUTA DE LOGIN (Con Anti Fuerza Bruta)
  // ==========================================
  router.post('/login', (Request request) async {
    try {
      final cuerpo = await request.readAsString();
      final datos = jsonDecode(cuerpo);
      final usuarioRaw = datos['usuario'];
      final passwordRaw = datos['password'];

      if (usuarioRaw is! String ||
          passwordRaw is! String ||
          usuarioRaw.trim().isEmpty ||
          passwordRaw.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Debes ingresar usuario y contraseña.'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final usuario = usuarioRaw.trim();
      final password = passwordRaw;

      if (cuentasBloqueadas.containsKey(usuario)) {
        final tiempoDesbloqueo = cuentasBloqueadas[usuario]!;
        if (DateTime.now().isBefore(tiempoDesbloqueo)) {
          return Response.forbidden(jsonEncode({
            'error': 'Demasiados intentos fallidos. Intenta de nuevo en 15 minutos.'
          }));
        } else {
          cuentasBloqueadas.remove(usuario);
          intentosFallidos.remove(usuario);
        }
      }

      final usuarioDb = db.validarLogin(usuario, password);

      if (usuarioDb != null) {
        intentosFallidos.remove(usuario);

        final jwt = JWT({
          'id_jugador': usuarioDb['id'],
          'nombre': usuarioDb['usuario'],
          'rol': 'jugador'
        });

        final token = jwt.sign(
          SecretKey(secretoJWT),
          expiresIn: const Duration(days: 7),
        );

        return Response.ok(
          jsonEncode({'mensaje': 'Login exitoso', 'token': token}),
          headers: {'Content-Type': 'application/json'},
        );
      } else {
        intentosFallidos[usuario] = (intentosFallidos[usuario] ?? 0) + 1;

        if (intentosFallidos[usuario]! >= 5) {
          cuentasBloqueadas[usuario] = DateTime.now().add(const Duration(minutes: 15));
          return Response.forbidden(jsonEncode({
            'error': 'Has fallado 5 veces. Cuenta bloqueada por seguridad durante 15 minutos.'
          }));
        }

        final intentosRestantes = 5 - intentosFallidos[usuario]!;
        return Response(401, body: jsonEncode({
          'error': 'Usuario o contraseña incorrectos. Intentos restantes: $intentosRestantes'
        }));
      }
    } catch (e, stackTrace) {
      print('=== ERROR FATAL EN LOGIN ===');
      print(e);
      print(stackTrace);
      return Response.internalServerError(
        body: jsonEncode({'error': 'Error interno del servidor'}),
      );
    }
  });

  // ==========================================
  // 3. RUTA PARA BORRAR CUENTA (Protegida con JWT)
  // ==========================================
  router.delete('/borrar-cuenta', (Request request) async {
    try {
      final authHeader = request.headers['Authorization'];
      if (authHeader == null || !authHeader.startsWith('Bearer ')) {
        return Response.forbidden(jsonEncode({'error': 'Token no proporcionado'}));
      }

      final token = authHeader.substring(7);
      final jwt = JWT.verify(token, SecretKey(secretoJWT));
      final idJugador = jwt.payload['id_jugador'];

      final exito = db.borrarUsuario(idJugador);

      if (exito) {
        return Response.ok(jsonEncode({'mensaje': 'Cuenta borrada exitosamente'}));
      } else {
        return Response.internalServerError(
          body: jsonEncode({'error': 'No se pudo borrar la cuenta'}),
        );
      }
    } catch (e) {
      return Response.forbidden(jsonEncode({'error': 'Token inválido o caducado'}));
    }
  });

  // ==========================================
  // 3.5 RUTA DE PERFIL Y ELO COMPETITIVO (Protegida con JWT)
  // ==========================================
  router.get('/perfil', (Request request) async {
    try {
      final authHeader = request.headers['Authorization'];
      if (authHeader == null || !authHeader.startsWith('Bearer ')) {
        return Response.forbidden(jsonEncode({'error': 'Token no proporcionado'}));
      }

      final token = authHeader.substring(7);
      final jwt = JWT.verify(token, SecretKey(secretoJWT));
      final nombreUsuario = jwt.payload['nombre'] as String;

      final elo = db.obtenerElo(nombreUsuario);
      if (elo == null) {
        return Response.notFound(jsonEncode({'error': 'Usuario no encontrado'}));
      }

      final info = SistemaRangos.obtenerInfoRango(elo);
      return Response.ok(
        jsonEncode({
          'usuario': nombreUsuario,
          'elo': elo,
          'nivelIndex': info.nivelIndex,
          'nombreNivel': info.nombreNivel,
          'eloMinimoNivel': info.eloMinimo,
          'eloSiguienteNivel': info.eloSiguiente,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.forbidden(jsonEncode({'error': 'Token inválido o caducado'}));
    }
  });

  // ==========================================
  // 3.6 RUTA DE HALL OF FAME (TOP JUGADORES POR ELO)
  // ==========================================
  router.get('/hall-of-fame', (Request request) async {
    try {
      final top = db.obtenerTopJugadores(limite: 25);

      final lista = <Map<String, Object>>[];
      for (int i = 0; i < top.length; i++) {
        final elo = top[i]['elo'] as int;
        final info = SistemaRangos.obtenerInfoRango(elo);

        lista.add({
          'posicion': i + 1,
          'usuario': top[i]['usuario'] as String,
          'elo': elo,
          'nivelIndex': info.nivelIndex,
          'nombreNivel': info.nombreNivel,
        });
      }

      return Response.ok(
        jsonEncode(lista),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'No se pudo cargar el Hall of Fame'}),
      );
    }
  });

  // ==========================================
  // 4. ENDPOINT MULTIJUGADOR (WEBSOCKETS)
  // ==========================================
  router.get('/ws', (Request request) async {
    final token = request.url.queryParameters['token'];
    final invitado = request.url.queryParameters['invitado'];

    String usuarioJugador;
    bool esInvitado = false;

    if (token != null) {
      try {
        final jwt = JWT.verify(token, SecretKey(secretoJWT));
        usuarioJugador = jwt.payload['nombre'];
      } catch (e) {
        return Response.forbidden(
          jsonEncode({'error': 'Token inválido o expirado'}),
        );
      }
    } else if (invitado != null && invitado.startsWith('Anonimo')) {
      usuarioJugador = invitado;
      esInvitado = true;
    } else {
      return Response.forbidden(jsonEncode({'error': 'No autorizado'}));
    }

    final handler = webSocketHandler((webSocket, _) {
      gestorSalas.manejarConexion(webSocket, usuarioJugador, esInvitado: esInvitado);
    }, pingInterval: const Duration(seconds: 5));

    return await handler(request);
  });

  // ==========================================
  // INICIAR EL SERVIDOR
  // ==========================================
  final handler = const Pipeline()
      .addMiddleware(corsHeaders())
      .addMiddleware(logRequests())
      .addHandler(router.call);

  final puertoEnv = Platform.environment['PORT'] ?? '8080';
  final port = int.parse(puertoEnv);

  final server = await io.serve(handler, InternetAddress.anyIPv4, port);
  print('Servidor corriendo en http://${server.address.host}:${server.port}');
}