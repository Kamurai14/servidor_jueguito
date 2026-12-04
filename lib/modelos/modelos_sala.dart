import 'dart:async';
import 'package:web_socket_channel/web_socket_channel.dart';

class Jugador {
  final String usuario;
  final bool esInvitado;
  WebSocketChannel canal;
  String? codigoSala;
  bool seRindio = false;
  List<dynamic> tablero = [];
  int puntuacion = 0;

  Jugador(this.usuario, this.canal, {this.esInvitado = false});
}

class Sala {
  final String codigo;
  Jugador anfitrion;
  final bool esCompetitiva;
  final bool esPublica;
  final List<Jugador> jugadores = [];

  final Set<Jugador> jugadoresListos = {};
  final Set<Jugador> jugadoresTerminaronTurno = {};
  final Set<Jugador> votosRevancha = {};

  bool enJuego = false;
  String mapa;
  final Map<String, List<int>> turnosZonasReclamadas = {};
  final List< Map<String, dynamic> > zonasReclamadasEnEsteTurno = [];
  final Map<String, Timer> timersDesconexion = {};

  Sala(
    this.codigo,
    this.anfitrion, {
    this.mapa = 'mapa1',
    this.esCompetitiva = false,
    this.esPublica = false,
  }) {
    jugadores.add(anfitrion);
  }

  List<String> obtenerNombresJugadores() {
    return jugadores.map((j) => j.usuario).toList();
  }
}