class ResultadoRango {
  final int nivelIndex;
  final String nombreNivel;
  final int puntos;
  final int cambioPuntos;
  final bool subioDeNivel;

  ResultadoRango({
    required this.nivelIndex,
    required this.nombreNivel,
    required this.puntos,
    required this.cambioPuntos,
    required this.subioDeNivel,
  });

  Map<String, dynamic> toJson() => {
        'nivelIndex': nivelIndex,
        'nombreNivel': nombreNivel,
        'puntos': puntos,
        'cambioPuntos': cambioPuntos,
        'subioDeNivel': subioDeNivel,
      };
}

class SistemaRangos {
  static const List<String> niveles = [
    'Bronce',
    'Plata',
    'Oro',
    'Platino',
    'Diamante',
    'Maestro',
    'Gran Maestro',
  ];

  static const int puntosPorVictoria = 10;
  static const int puntosPorDerrota = -4;
  static const int puntosParaSubir = 100;

  static String obtenerNombre(int nivelIndex) {
    final indexSeguro = nivelIndex.clamp(0, niveles.length - 1);
    return niveles[indexSeguro];
  }

  static ResultadoRango calcularNuevoEstado({
    required int nivelActual,
    required int puntosActuales,
    required bool gano,
  }) {
    int nuevoNivel = nivelActual.clamp(0, niveles.length - 1);
    int cambio = gano ? puntosPorVictoria : puntosPorDerrota;
    int nuevosPuntos = puntosActuales + cambio;
    bool subio = false;

    if (gano) {
      // Si no está en el nivel máximo (Gran Maestro) y llega a 100 o más
      if (nuevoNivel < niveles.length - 1 && nuevosPuntos >= puntosParaSubir) {
        nuevoNivel++;
        nuevosPuntos -= puntosParaSubir;
        subio = true;
      }
    } else {
      // Tope mínimo en 0 puntos dentro del nivel actual
      if (nuevosPuntos < 0) {
        nuevosPuntos = 0;
      }
    }

    return ResultadoRango(
      nivelIndex: nuevoNivel,
      nombreNivel: obtenerNombre(nuevoNivel),
      puntos: nuevosPuntos,
      cambioPuntos: cambio,
      subioDeNivel: subio,
    );
  }
}