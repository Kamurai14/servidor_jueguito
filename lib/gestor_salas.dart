import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:servidor_jueguito/base_datos.dart';
import 'package:servidor_jueguito/modelos/modelos_sala.dart';
import 'package:servidor_jueguito/sistema_rangos.dart';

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

    for (final sala in _salas.values) {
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
      return;
    }

    final jugador = Jugador(usuario, canal, esInvitado: esInvitado);
    _conexionesActivas[canal] = jugador;

    canal.stream.listen(
      (mensaje) {
        try {
          final datos = jsonDecode(mensaje) as Map<String, dynamic>;
          _procesarMensaje(jugador, datos);
        } catch (e) {
          print('Mensaje malformado ignorado: $mensaje');
        }
      },
      onDone: () => _manejarDesconexion(jugador),
      onError: (error) => _manejarDesconexion(jugador),
    );
  }

  void _procesarMensaje(Jugador jugador, Map<String, dynamic> datos) {
    switch (datos['accion']) {
      case 'crear_sala':
        _manejarCrearSala(jugador, datos);
        break;
      case 'unirse_sala':
        _manejarUnirseSala(jugador, datos);
        break;
      case 'buscar_partida':
        _manejarBuscarPartida(jugador, datos);
        break;
      case 'iniciar_partida':
        _manejarIniciarPartida(jugador);
        break;
      case 'reclamar_zona':
        _manejarReclamarZona(jugador, datos);
        break;
      case 'listo_para_jugar':
        _manejarListoParaJugar(jugador);
        break;
      case 'tirar_dados':
        _manejarTirarDados(jugador);
        break;
      case 'terminar_turno':
        _manejarTerminarTurno(jugador, datos);
        break;
      case 'jugada':
        _notificarRival(jugador, datos);
        break;
      case 'declarar_victoria':
        _manejarDeclararVictoria(jugador);
        break;
      case 'solicitar_revancha':
        _manejarSolicitarRevancha(jugador);
        break;
      case 'rendirse':
        jugador.seRindio = true;
        _manejarDesconexion(jugador);
        break;
    }
  }

  void _manejarCrearSala(Jugador jugador, Map<String, dynamic> datos) {
    final bool esCompetitiva = datos['esCompetitiva'] == true;

    if (esCompetitiva && jugador.esInvitado) {
      _enviar(jugador.canal, {
        'tipo': 'error',
        'mensaje': 'Debes iniciar sesión para crear una sala competitiva.',
      });
      return;
    }

    final codigo = _generarCodigo();
    jugador.codigoSala = codigo;
    final mapaElegido = (datos['mapa'] as String?) ?? 'mapa1';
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
  }

  void _manejarBuscarPartida(Jugador jugador, Map<String, dynamic> datos) {
    final bool esCompetitiva = datos['esCompetitiva'] == true;

    if (esCompetitiva && jugador.esInvitado) {
      _enviar(jugador.canal, {
        'tipo': 'error',
        'mensaje': 'Debes iniciar sesión para buscar una partida competitiva.',
      });
      return;
    }

    // Buscar una sala pública del mismo modo que no haya empezado y tenga cupo (< 6)
    Sala? salaDisponible;
    for (final sala in _salas.values) {
      if (sala.esPublica &&
          sala.esCompetitiva == esCompetitiva &&
          !sala.enJuego &&
          sala.jugadores.length < 6) {
        salaDisponible = sala;
        break;
      }
    }

    if (salaDisponible != null) {
      jugador.codigoSala = salaDisponible.codigo;
      salaDisponible.jugadores.add(jugador);

      _enviar(jugador.canal, {
        'tipo': 'unido_exitosamente',
        'codigo': salaDisponible.codigo,
        'mapa': salaDisponible.mapa,
        'esCompetitiva': salaDisponible.esCompetitiva,
        'esPublica': true,
        'anfitrion': salaDisponible.anfitrion.usuario,
        'jugadores': salaDisponible.obtenerNombresJugadores(),
        'jugadoresInfo': _obtenerInfoJugadores(salaDisponible),
      });

      _notificarSala(salaDisponible, {
        'tipo': 'lobby_actualizado',
        'anfitrion': salaDisponible.anfitrion.usuario,
        'jugadores': salaDisponible.obtenerNombresJugadores(),
        'jugadoresInfo': _obtenerInfoJugadores(salaDisponible),
      });
    } else {
      // Si no hay ninguna abierta (o ya están llenas), creamos una sala pública nueva
      final codigo = _generarCodigo();
      jugador.codigoSala = codigo;
      final mapaElegido = (datos['mapa'] as String?) ?? 'mapa1';
      final nuevaSala = Sala(
        codigo,
        jugador,
        mapa: mapaElegido,
        esCompetitiva: esCompetitiva,
        esPublica: true,
      );
      _salas[codigo] = nuevaSala;

      _enviar(jugador.canal, {
        'tipo': 'sala_creada',
        'codigo': codigo,
        'mapa': mapaElegido,
        'esCompetitiva': esCompetitiva,
        'esPublica': true,
        'jugadores': nuevaSala.obtenerNombresJugadores(),
        'jugadoresInfo': _obtenerInfoJugadores(nuevaSala),
      });
    }
  }

  void _manejarUnirseSala(Jugador jugador, Map<String, dynamic> datos) {
    final codigo = (datos['codigo'] as String).toUpperCase();
    final sala = _salas[codigo];

    if (sala == null) {
      _enviar(jugador.canal, {'tipo': 'error', 'mensaje': 'Código inválido o sala cerrada'});
      return;
    }

    if (sala.esCompetitiva && jugador.esInvitado) {
      _enviar(jugador.canal, {
        'tipo': 'error',
        'mensaje': 'Esta es una sala competitiva. Inicia sesión para entrar.',
      });
      return;
    }

    if (sala.enJuego) {
      _enviar(jugador.canal, {'tipo': 'error', 'mensaje': 'La partida ya comenzó'});
      return;
    }

    if (sala.jugadores.length >= 6) {
      _enviar(jugador.canal, {'tipo': 'error', 'mensaje': 'La sala está llena (Máximo 6)'});
      return;
    }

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

  void _manejarIniciarPartida(Jugador jugador) {
    final sala = _salas[jugador.codigoSala];
    if (sala == null || sala.anfitrion != jugador) return;

    if (sala.jugadores.length < 2) {
      _enviar(jugador.canal, {'tipo': 'error', 'mensaje': 'Se necesitan al menos 2 jugadores'});
      return;
    }

    sala.enJuego = true;
    _notificarSala(sala, {
      'tipo': 'partida_lista',
      'mapa': sala.mapa,
      'esCompetitiva': sala.esCompetitiva,
    });
  }

  void _manejarReclamarZona(Jugador jugador, Map<String, dynamic> datos) {
    final sala = _salas[jugador.codigoSala];
    if (sala == null || !sala.enJuego) return;

    final idZona = datos['idZona'] as String;
    final turno = datos['turno'] as int;

    final turnosDeEstaZona = sala.turnosZonasReclamadas.putIfAbsent(idZona, () => []);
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

  void _manejarListoParaJugar(Jugador jugador) {
    final sala = _salas[jugador.codigoSala];
    if (sala == null) return;

    sala.jugadoresListos.add(jugador);
    _notificarSala(sala, {
      'tipo': 'actualizacion_listos',
      'listos': sala.jugadoresListos.length,
      'total': sala.jugadores.length,
    });
  }

  void _manejarTirarDados(Jugador jugador) {
    final sala = _salas[jugador.codigoSala];
    if (sala == null || sala.anfitrion != jugador) return;

    _notificarSala(sala, {
      'tipo': 'nuevos_dados',
      'dado1': Random().nextInt(6) + 1,
      'dado2': Random().nextInt(6) + 1,
    });
  }

  void _manejarTerminarTurno(Jugador jugador, Map<String, dynamic> datos) {
    final sala = _salas[jugador.codigoSala];
    if (sala == null || !sala.enJuego) return;

    jugador.tablero = (datos['tablero'] as List<dynamic>?) ?? [];
    jugador.puntuacion = (datos['puntuacion'] as int?) ?? 0;

    sala.jugadoresTerminaronTurno.add(jugador);
    if (sala.jugadoresTerminaronTurno.length < sala.jugadores.length) return;

    sala.jugadoresTerminaronTurno.clear();

    final tableros = <String, dynamic>{};
    final puntuaciones = <String, int>{};
    for (final j in sala.jugadores) {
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

  void _manejarDeclararVictoria(Jugador jugador) {
    final sala = _salas[jugador.codigoSala];
    if (sala == null || !sala.enJuego) return;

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

  void _manejarSolicitarRevancha(Jugador jugador) {
    final sala = _salas[jugador.codigoSala];
    if (sala == null || sala.enJuego) return;

    sala.votosRevancha.add(jugador);
    _notificarSala(sala, {
      'tipo': 'revancha_actualizada',
      'votos': sala.votosRevancha.length,
      'total': sala.jugadores.length,
    });

    if (sala.votosRevancha.length < sala.jugadores.length || sala.jugadores.length < 2) {
      return;
    }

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

  void _procesarAbandonoEnJuego(Sala sala, Jugador jugadorQueSalio, String mensaje) {
    sala.jugadores.remove(jugadorQueSalio);
    sala.jugadoresListos.remove(jugadorQueSalio);
    sala.jugadoresTerminaronTurno.remove(jugadorQueSalio);
    sala.votosRevancha.remove(jugadorQueSalio);

    final cambiosRango = <String, dynamic>{};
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
    if (jugador.codigoSala == null) return;

    final sala = _salas[jugador.codigoSala];
    if (sala == null) return;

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
      return;
    }

    sala.jugadores.remove(jugador);
    sala.jugadoresListos.remove(jugador);
    sala.jugadoresTerminaronTurno.remove(jugador);
    sala.votosRevancha.remove(jugador);

    if (sala.jugadores.isEmpty) {
      _salas.remove(jugador.codigoSala);
    } else if (sala.anfitrion == jugador) {
      if (sala.esPublica) {
        sala.anfitrion = sala.jugadores.first;
        _notificarSala(sala, {
          'tipo': 'lobby_actualizado',
          'anfitrion': sala.anfitrion.usuario,
          'mensaje': 'Nuevo anfitrión: ${sala.anfitrion.usuario}',
          'jugadores': sala.obtenerNombresJugadores(),
          'jugadoresInfo': _obtenerInfoJugadores(sala),
        });
      } else {
        _notificarSala(sala, {'tipo': 'sala_cerrada', 'razon': 'El anfitrión cerró la sala.'});
        _salas.remove(jugador.codigoSala);
      }
    } else {
      _notificarSala(sala, {
        'tipo': 'lobby_actualizado',
        'anfitrion': sala.anfitrion.usuario,
        'jugadores': sala.obtenerNombresJugadores(),
        'jugadoresInfo': _obtenerInfoJugadores(sala),
      });
    }
  }

  List< Map<String, dynamic> > _obtenerInfoJugadores(Sala sala) {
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
    for (final j in sala.jugadores) {
      try {
        j.canal.sink.add(payload);
      } catch (_) {}
    }
  }

  void _notificarRival(Jugador jugador, Map<String, dynamic> mensaje) {
    final sala = _salas[jugador.codigoSala];
    if (sala == null) return;

    final payload = jsonEncode(mensaje);
    for (final rival in sala.jugadores) {
      if (rival.usuario != jugador.usuario) {
        try {
          rival.canal.sink.add(payload);
        } catch (_) {}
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