import 'dart:io';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:shelf/shelf.dart';

class ServicioJwt {
  late final String _secreto;

  ServicioJwt() {
    final secretoEnv = Platform.environment['JWT_SECRET'];
    if (secretoEnv != null && secretoEnv.trim().isNotEmpty) {
      _secreto = secretoEnv;
    } else {
      print('ADVERTENCIA: JWT_SECRET no definido. Usando clave temporal de desarrollo.');
      _secreto = 'dev_secreto_local_brilliant_cambiar_en_prod';
    }
  }

  String generarToken({required int idJugador, required String nombre}) {
    final jwt = JWT({
      'id_jugador': idJugador,
      'nombre': nombre,
      'rol': 'jugador',
    });

    return jwt.sign(
      SecretKey(_secreto),
      expiresIn: const Duration(days: 7),
    );
  }

  Map<String, dynamic>? verificarToken(String token) {
    try {
      final jwt = JWT.verify(token, SecretKey(_secreto));
      return Map<String, dynamic>.from(jwt.payload as Map);
    } catch (_) {
      return null;
    }
  }

  /// Extrae y valida el token del header `Authorization: Bearer <token>`.
  Map<String, dynamic>? verificarRequest(Request request) {
    final authHeader = request.headers['Authorization'];
    if (authHeader == null || !authHeader.startsWith('Bearer ')) {
      return null;
    }
    return verificarToken(authHeader.substring(7));
  }
}