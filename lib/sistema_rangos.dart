import 'dart:math';

class InfoRango {
  final int nivelIndex;
  final String nombreNivel;
  final int eloMinimo;
  final int eloSiguiente;
  final bool esMaximo;

  const InfoRango({
    required this.nivelIndex,
    required this.nombreNivel,
    required this.eloMinimo,
    required this.eloSiguiente,
    this.esMaximo = false,
  });
}

class ParticipanteElo {
  final String usuario;
  final int eloActual;
  final int puntuacion;

  const ParticipanteElo({
    required this.usuario,
    required this.eloActual,
    required this.puntuacion,
  });
}

class ResultadoElo {
  final String usuario;
  final int eloAnterior;
  final int eloNuevo;
  final int cambioElo;
  final InfoRango rangoNuevo;
  final bool subioDeNivel;
  final bool bajoDeNivel;

  const ResultadoElo({
    required this.usuario,
    required this.eloAnterior,
    required this.eloNuevo,
    required this.cambioElo,
    required this.rangoNuevo,
    required this.subioDeNivel,
    required this.bajoDeNivel,
  });

  Map<String, Object> toJson() => {
        'usuario': usuario,
        'elo': eloNuevo,
        'cambioElo': cambioElo,
        'nivelIndex': rangoNuevo.nivelIndex,
        'nombreNivel': rangoNuevo.nombreNivel,
        'eloMinimoNivel': rangoNuevo.eloMinimo,
        'eloSiguienteNivel': rangoNuevo.eloSiguiente,
        'subioDeNivel': subioDeNivel,
        'bajoDeNivel': bajoDeNivel,
      };
}

class SistemaRangos {
  static const int eloInicial = 1000;
  static const int eloMinimoGlobal = 100;

  static InfoRango obtenerInfoRango(int elo) {
    if (elo < 1150) {
      return const InfoRango(
        nivelIndex: 0,
        nombreNivel: 'Bronce',
        eloMinimo: 1000,
        eloSiguiente: 1150,
      );
    } else if (elo < 1300) {
      return const InfoRango(
        nivelIndex: 1,
        nombreNivel: 'Plata',
        eloMinimo: 1150,
        eloSiguiente: 1300,
      );
    } else if (elo < 1450) {
      return const InfoRango(
        nivelIndex: 2,
        nombreNivel: 'Oro',
        eloMinimo: 1300,
        eloSiguiente: 1450,
      );
    } else if (elo < 1600) {
      return const InfoRango(
        nivelIndex: 3,
        nombreNivel: 'Platino',
        eloMinimo: 1450,
        eloSiguiente: 1600,
      );
    } else if (elo < 1750) {
      return const InfoRango(
        nivelIndex: 4,
        nombreNivel: 'Diamante',
        eloMinimo: 1600,
        eloSiguiente: 1750,
      );
    } else if (elo < 1900) {
      return const InfoRango(
        nivelIndex: 5,
        nombreNivel: 'Maestro',
        eloMinimo: 1750,
        eloSiguiente: 1900,
      );
    } else {
      return const InfoRango(
        nivelIndex: 6,
        nombreNivel: 'Gran Maestro',
        eloMinimo: 1900,
        eloSiguiente: 1900,
        esMaximo: true,
      );
    }
  }

  static double _obtenerFactorK(int elo) {
    if (elo >= 1900) return 16.0;
    if (elo >= 1750) return 24.0;
    return 32.0;
  }

  /// Calcula el nuevo Elo usando enfrentamientos virtuales 1 vs 1 contra cada rival.
  static Map<String, ResultadoElo> calcularEloPartida(
    List<ParticipanteElo> participantes,
  ) {
    final resultados = <String, ResultadoElo>{};
    final n = participantes.length;
    if (n < 2) return resultados;

    for (final a in participantes) {
      final kEfectivo = _obtenerFactorK(a.eloActual) / (n - 1);
      double deltaTotal = 0.0;

      for (final b in participantes) {
        if (a.usuario == b.usuario) continue;

        final esperado =
            1.0 / (1.0 + pow(10.0, (b.eloActual - a.eloActual) / 400.0));

        double real;
        if (a.puntuacion > b.puntuacion) {
          real = 1.0;
        } else if (a.puntuacion == b.puntuacion) {
          real = 0.5;
        } else {
          real = 0.0;
        }

        deltaTotal += kEfectivo * (real - esperado);
      }

      final cambio = deltaTotal.round();
      final eloNuevo = max(eloMinimoGlobal, a.eloActual + cambio);
      final rangoAntes = obtenerInfoRango(a.eloActual);
      final rangoDespues = obtenerInfoRango(eloNuevo);

      resultados[a.usuario] = ResultadoElo(
        usuario: a.usuario,
        eloAnterior: a.eloActual,
        eloNuevo: eloNuevo,
        cambioElo: eloNuevo - a.eloActual,
        rangoNuevo: rangoDespues,
        subioDeNivel: rangoDespues.nivelIndex > rangoAntes.nivelIndex,
        bajoDeNivel: rangoDespues.nivelIndex < rangoAntes.nivelIndex,
      );
    }

    return resultados;
  }
}