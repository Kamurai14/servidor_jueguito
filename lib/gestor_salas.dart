import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:servidor_jueguito/base_datos.dart';
import 'package:servidor_jueguito/sistema_rangos.dart';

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
  final Jugador anfitrion;
  final bool esCompetitiva;
  final List<Jugador> jugadores = [];

  final Map<String, int> zonasReclamadas = {};
  final Set<Jugador> jugadoresListos = {};
  final Set<Jugador> jugadoresTerminaronTurno = {};
  final Set<Jugador> votosRevancha = {};

  bool enJuego = false;
  String mapa;
  final Map<String, List<int>> turnosZonasReclamadas = {};

  final List zonasReclamadasEnEsteTurno = [];
  final Map<String, Timer> timersDesconexion = {};

  Sala(
    this.codigo,
    this.anfitrion, {
    this.mapa = 'mapa1',
    this.esCompetitiva = false,
  }) {
    jugadores.add(anfitrion);
  }

  List<String> obtenerNombresJugadores() {
    return jugadores.map((j) => j.usuario).toList();
  }
}

class GestorSalas {
  final BaseDatos _db;
  final Map<String, Sala> _salas = {};
  final Map<WebSocketChannel, Jugador> _conexionesActivas = {};

  GestorSalas(this._db);

  void manejarConexion(
    WebSocketChannel canal,
    String usuario, {
    bool esInvitado = false,
  }) {
    Sala? salaRecuperada;
    Jugador? jugadorPerdido;

    for (var sala in _salas.values) {
      if (sala.enJuego) {
        try {
          jugadorPerdido = sala.jugadores.firstWhere((j) => j.usuario == usuario);
          salaRecuperada = sala;
          break;
        } catch (_) {}
      }
    }

    if (salaRecuperada != null && jugadorPerdido != null) {
      jugadorPerdido.canal = canal;
      _conexionesActivas[canal] = jugadorPerdido;

      salaRecuperada.timersDesconexion[usuario]?.cancel();
      salaRecuperada.timersDesconexion.remove(usuario);

      _enviar(canal, {
        'tipo': 'partida_lista',
        'mapa': salaRecuperada.mapa,
        'esCompetitiva': salaRecuperada.esCompetitiva,
      });

      _notificarRival(jugadorPerdido, {
        'tipo': 'lobby_actualizado',
        'mensaje': 'Tu rival se ha reconectado a la partida',
        'jugadores': salaRecuperada.obtenerNombresJugadores(),
        'jugadoresInfo': _obtenerInfoJugadores(salaRecuperada),
      });
    } else {
      final jugador = Jugador(usuario, canal, esInvitado: esInvitado);
      _conexionesActivas[canal] = jugador;

      canal.stream.listen(
        (mensaje) {
          try {
            final datos = jsonDecode(mensaje);
            _procesarMensaje(jugador, datos);
          } catch (e) {
            print('Mensaje malformado ignorado: $mensaje');
          }
        },
        onDone: () => _manejarDesconexion(jugador),
        onError: (error) => _manejarDesconexion(jugador),
      );
    }
  }

  void _procesarMensaje(Jugador jugador, Map<String, dynamic> datos) {
    final accion = datos['accion'];

    switch (accion) {
      case 'crear_sala':
        final bool esCompetitiva = datos['esCompetitiva'] == true;

        if (esCompetitiva && jugador.esInvitado) {
          _enviar(jugador.canal, {
            'tipo': 'error',
            'mensaje': 'Debes iniciar sesión para crear una sala competitiva.',
          });
          return;
        }

        String codigo = _generarCodigo();
        jugador.codigoSala = codigo;
        final mapaElegido = datos['mapa'] ?? 'mapa1';
        final nuevaSala = Sala(
          codigo,
          jugador,
          mapa: mapaElegido,
          esCompetitiva: esCompetitiva,
        );
        _salas[codigo] = nuevaSala;

        _enviar(jugador.canal, {
          'tipo': 'sala_creada',
          'codigo': codigo,
          'mapa': mapaElegido,
          'esCompetitiva': esCompetitiva,
          'jugadores': nuevaSala.obtenerNombresJugadores(),
          'jugadoresInfo': _obtenerInfoJugadores(nuevaSala),
        });
        break;

      case 'unirse_sala':
        String codigo = (datos['codigo'] as String).toUpperCase();
        final sala = _salas[codigo];

        if (sala != null) {
          if (sala.esCompetitiva && jugador.esInvitado) {
            _enviar(jugador.canal, {
              'tipo': 'error',
              'mensaje': 'Esta es una sala competitiva. Inicia sesión para entrar.',
            });
            return;
          }

          if (sala.enJuego) {
            _enviar(jugador.canal, {'tipo': 'error', 'mensaje': 'La partida ya comenzó'});
          } else if (sala.jugadores.length >= 6) {
            _enviar(jugador.canal, {'tipo': 'error', 'mensaje': 'La sala está llena (Máximo 6)'});
          } else {
            jugador.codigoSala = codigo;
            sala.jugadores.add(jugador);
            _enviar(jugador.canal, {
              'tipo': 'unido_exitosamente',
              'codigo': codigo,
              'mapa': sala.mapa,
              'esCompetitiva': sala.esCompetitiva,
              'anfitrion': sala.anfitrion.usuario,
              'jugadores': sala.obtenerNombresJugadores(),
              'jugadoresInfo': _obtenerInfoJugadores(sala),
            });
            _notificarSala(sala, {
              'tipo': 'lobby_actualizado',
              'jugadores': sala.obtenerNombresJugadores(),
              'jugadoresInfo': _obtenerInfoJugadores(sala),
            });
          }
        } else {
          _enviar(jugador.canal, {'tipo': 'error', 'mensaje': 'Código inválido o sala cerrada'});
        }
        break;

      case 'iniciar_partida':
        final sala = _salas[jugador.codigoSala];
        if (sala != null && sala.anfitrion == jugador) {
          if (sala.jugadores.length >= 2) {
            sala.enJuego = true;
            _notificarSala(sala, {
              'tipo': 'partida_lista',
              'mapa': sala.mapa,
              'esCompetitiva': sala.esCompetitiva,
            });
          } else {
            _enviar(jugador.canal, {'tipo': 'error', 'mensaje': 'Se necesitan al menos 2 jugadores'});
          }
        }
        break;

      case 'reclamar_zona':
        final sala = _salas[jugador.codigoSala];
        if (sala != null && sala.enJuego) {
          final idZona = datos['idZona'];
          final turno = datos['turno'];
          if (!sala.turnosZonasReclamadas.containsKey(idZona)) {
            sala.turnosZonasReclamadas[idZona] = [];
          }
          final turnosDeEstaZona = sala.turnosZonasReclamadas[idZona]!;
          if (!turnosDeEstaZona.contains(turno)) {
            turnosDeEstaZona.add(turno);
            turnosDeEstaZona.sort();
          }
          final lugar = turnosDeEstaZona.indexOf(turno) + 1;

          sala.zonasReclamadasEnEsteTurno.add({
            'idZona': idZona,
            'lugar': lugar,
            'usuario': jugador.usuario,
          });
        }
        break;

      case 'listo_para_jugar':
        final sala = _salas[jugador.codigoSala];
        if (sala != null) {
          sala.jugadoresListos.add(jugador);
          _notificarSala(sala, {
            'tipo': 'actualizacion_listos',
            'listos': sala.jugadoresListos.length,
            'total': sala.jugadores.length,
          });
        }
        break;

      case 'tirar_dados':
        final sala = _salas[jugador.codigoSala];
        if (sala != null && sala.anfitrion == jugador) {
          _notificarSala(sala, {
            'tipo': 'nuevos_dados',
            'dado1': Random().nextInt(6) + 1,
            'dado2': Random().nextInt(6) + 1,
          });
        }
        break;

      case 'terminar_turno':
        final sala = _salas[jugador.codigoSala];
        if (sala != null && sala.enJuego) {
          jugador.tablero = datos['tablero'] ?? [];
          jugador.puntuacion = datos['puntuacion'] ?? 0;

          sala.jugadoresTerminaronTurno.add(jugador);

          if (sala.jugadoresTerminaronTurno.length >= sala.jugadores.length) {
            sala.jugadoresTerminaronTurno.clear();

            Map<String, dynamic> tableros = {};
            Map<String, int> puntuaciones = {};
            for (var j in sala.jugadores) {
              tableros[j.usuario] = j.tablero;
              puntuaciones[j.usuario] = j.puntuacion;
            }

            _notificarSala(sala, {
              'tipo': 'resumen_turno',
              'dado1': Random().nextInt(6) + 1,
              'dado2': Random().nextInt(6) + 1,
              'tableros': tableros,
              'puntuaciones': puntuaciones,
              'avisos_zonas': sala.zonasReclamadasEnEsteTurno,
            });

            sala.zonasReclamadasEnEsteTurno.clear();
          }
        }
        break;

      case 'jugada':
        _notificarRival(jugador, datos);
        break;

      case 'declarar_victoria':
        final sala = _salas[jugador.codigoSala];
        if (sala != null && sala.enJuego) {
          Map<String, ResultadoElo> resultadosElo = {};

          if (sala.esCompetitiva && sala.jugadores.length >= 2) {
            final participantes = sala.jugadores.map((j) {
              return ParticipanteElo(
                usuario: j.usuario,
                eloActual: _db.obtenerElo(j.usuario) ?? SistemaRangos.eloInicial,
                puntuacion: j.puntuacion,
              );
            }).toList();

            resultadosElo = SistemaRangos.calcularEloPartida(participantes);

            for (final res in resultadosElo.values) {
              _db.actualizarElo(res.usuario, res.eloNuevo);
            }
          }

          final ranking = sala.jugadores.map((j) {
            final resElo = resultadosElo[j.usuario];
            return {
              'usuario': j.usuario,
              'puntuacion': j.puntuacion,
              'tablero': j.tablero,
              if (resElo != null) 'rango': resElo.toJson(),
            };
          }).toList();

          ranking.sort(
            (a, b) => (b['puntuacion'] as int).compareTo(a['puntuacion'] as int),
          );

          _notificarSala(sala, {
            'tipo': 'fin_de_partida',
            'esCompetitiva': sala.esCompetitiva,
            'ranking': ranking,
          });

          sala.enJuego = false;
          sala.votosRevancha.clear();
        }
        break;

      case 'solicitar_revancha':
        final sala = _salas[jugador.codigoSala];
        if (sala != null && !sala.enJuego) {
          sala.votosRevancha.add(jugador);

          _notificarSala(sala, {
            'tipo': 'revancha_actualizada',
            'votos': sala.votosRevancha.length,
            'total': sala.jugadores.length,
          });

          if (sala.votosRevancha.length >= sala.jugadores.length &&
              sala.jugadores.length >= 2) {
            sala.enJuego = true;
            sala.votosRevancha.clear();
            sala.jugadoresListos.clear();
            sala.jugadoresTerminaronTurno.clear();
            sala.turnosZonasReclamadas.clear();
            sala.zonasReclamadasEnEsteTurno.clear();

            for (final j in sala.jugadores) {
              j.puntuacion = 0;
              j.tablero = [];
              j.seRindio = false;
            }

            _notificarSala(sala, {
              'tipo': 'revancha_iniciada',
              'mapa': sala.mapa,
              'esCompetitiva': sala.esCompetitiva,
            });
          }
        }
        break;

      case 'rendirse':
        jugador.seRindio = true;
        _manejarDesconexion(jugador);
        break;
    }
  }

  void _procesarAbandonoEnJuego(Sala sala, Jugador jugadorQueSalio, String mensaje) {
    sala.jugadores.remove(jugadorQueSalio);
    sala.jugadoresListos.remove(jugadorQueSalio);
    sala.jugadoresTerminaronTurno.remove(jugadorQueSalio);
    sala.votosRevancha.remove(jugadorQueSalio);

    Map<String, dynamic> cambiosRango = {};
    if (sala.esCompetitiva && sala.jugadores.isNotEmpty) {
      final participantes = [
        ParticipanteElo(
          usuario: jugadorQueSalio.usuario,
          eloActual: _db.obtenerElo(jugadorQueSalio.usuario) ?? SistemaRangos.eloInicial,
          puntuacion: 0,
        ),
        for (final restante in sala.jugadores)
          ParticipanteElo(
            usuario: restante.usuario,
            eloActual: _db.obtenerElo(restante.usuario) ?? SistemaRangos.eloInicial,
            puntuacion: 1,
          ),
      ];

      final resultados = SistemaRangos.calcularEloPartida(participantes);

      for (final res in resultados.values) {
        _db.actualizarElo(res.usuario, res.eloNuevo);
      }

      for (final restante in sala.jugadores) {
        final res = resultados[restante.usuario];
        if (res != null) {
          cambiosRango[restante.usuario] = res.toJson();
        }
      }
    }

    _notificarSala(sala, {
      'tipo': 'victoria_por_abandono',
      'esCompetitiva': sala.esCompetitiva,
      'cambiosRango': cambiosRango,
      'mensaje': mensaje,
    });
    _salas.remove(sala.codigo);
  }

  void _manejarDesconexion(Jugador jugador) {
    _conexionesActivas.remove(jugador.canal);

    if (jugador.codigoSala != null) {
      final sala = _salas[jugador.codigoSala];
      if (sala != null) {
        if (sala.enJuego) {
          if (jugador.seRindio) {
            _procesarAbandonoEnJuego(
              sala,
              jugador,
              sala.anfitrion == jugador
                  ? 'El anfitrión se ha rendido. Victoria por abandono'
                  : 'Tu rival ha huido. Has ganado por abandono',
            );
          } else {
            _notificarRival(jugador, {
              'tipo': 'lobby_actualizado',
              'mensaje': 'Tu rival se desconectó. Démosle 20 segundos para regresar...',
              'jugadores': sala.obtenerNombresJugadores(),
              'jugadoresInfo': _obtenerInfoJugadores(sala),
            });

            sala.timersDesconexion[jugador.usuario] = Timer(const Duration(seconds: 20), () {
              if (_salas.containsKey(sala.codigo)) {
                _procesarAbandonoEnJuego(
                  sala,
                  jugador,
                  'Tu rival perdió la conexión a internet. Has ganado por abandono',
                );
              }
            });
          }
        } else {
          sala.jugadores.remove(jugador);
          sala.jugadoresListos.remove(jugador);
          sala.jugadoresTerminaronTurno.remove(jugador);
          sala.votosRevancha.remove(jugador);

          if (sala.anfitrion == jugador) {
            _notificarSala(sala, {'tipo': 'sala_cerrada', 'razon': 'El anfitrión cerró la sala.'});
            _salas.remove(jugador.codigoSala);
          } else {
            if (sala.jugadores.isEmpty) {
              _salas.remove(jugador.codigoSala);
            } else {
              _notificarSala(sala, {
                'tipo': 'lobby_actualizado',
                'jugadores': sala.obtenerNombresJugadores(),
                'jugadoresInfo': _obtenerInfoJugadores(sala),
              });
            }
          }
        }
      }
    }
  }

  List _obtenerInfoJugadores(Sala sala) {
    return sala.jugadores.map((j) {
      if (j.esInvitado) {
        return {
          'usuario': j.usuario,
          'elo': null,
          'nivelIndex': -1,
          'nombreNivel': 'Invitado',
        };
      }
      final elo = _db.obtenerElo(j.usuario) ?? SistemaRangos.eloInicial;
      final info = SistemaRangos.obtenerInfoRango(elo);
      return {
        'usuario': j.usuario,
        'elo': elo,
        'nivelIndex': info.nivelIndex,
        'nombreNivel': info.nombreNivel,
      };
    }).toList();
  }

  void _notificarSala(Sala sala, Map<String, dynamic> mensaje) {
    final payload = jsonEncode(mensaje);
    for (var j in sala.jugadores) {
      try {
        j.canal.sink.add(payload);
      } catch (_) {}
    }
  }

  void _notificarRival(Jugador jugador, Map<String, dynamic> mensaje) {
    if (jugador.codigoSala == null) return;
    final sala = _salas[jugador.codigoSala];
    if (sala != null) {
      final payload = jsonEncode(mensaje);
      for (var rival in sala.jugadores) {
        if (rival.usuario != jugador.usuario) {
          try {
            rival.canal.sink.add(payload);
          } catch (_) {}
        }
      }
    }
  }

  void _enviar(WebSocketChannel canal, Map<String, dynamic> mensaje) {
    try {
      canal.sink.add(jsonEncode(mensaje));
    } catch (_) {}
  }

  String _generarCodigo() {
    const caracteres = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random();
    String codigo;
    do {
      codigo = String.fromCharCodes(
        Iterable.generate(4, (_) => caracteres.codeUnitAt(rnd.nextInt(caracteres.length))),
      );
    } while (_salas.containsKey(codigo));
    return codigo;
  }
}