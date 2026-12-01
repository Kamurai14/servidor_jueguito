import 'package:test/test.dart';
import 'package:servidor_jueguito/sistema_rangos.dart';

void main() {
  group('SistemaRangos - Escala Elo desde 0', () {
    test('El Elo inicial y el mínimo global deben ser 0', () {
      expect(SistemaRangos.eloInicial, 0);
      expect(SistemaRangos.eloMinimoGlobal, 0);
    });

    test('Asigna correctamente los rangos según los umbrales', () {
      expect(SistemaRangos.obtenerInfoRango(0).nombreNivel, 'Bronce');
      expect(SistemaRangos.obtenerInfoRango(149).nombreNivel, 'Bronce');
      expect(SistemaRangos.obtenerInfoRango(150).nombreNivel, 'Plata');
      expect(SistemaRangos.obtenerInfoRango(300).nombreNivel, 'Oro');
      expect(SistemaRangos.obtenerInfoRango(450).nombreNivel, 'Platino');
      expect(SistemaRangos.obtenerInfoRango(600).nombreNivel, 'Diamante');
      expect(SistemaRangos.obtenerInfoRango(750).nombreNivel, 'Maestro');
      expect(SistemaRangos.obtenerInfoRango(900).nombreNivel, 'Gran Maestro');
      expect(SistemaRangos.obtenerInfoRango(900).esMaximo, isTrue);
    });

    test('Un jugador con 0 Elo que pierde no puede bajar de 0', () {
      final resultados = SistemaRangos.calcularEloPartida([
        const ParticipanteElo(usuario: 'ganador', eloActual: 0, puntuacion: 25),
        const ParticipanteElo(usuario: 'perdedor', eloActual: 0, puntuacion: 10),
      ]);

      expect(resultados['ganador']!.eloNuevo, greaterThan(0));
      expect(resultados['perdedor']!.eloNuevo, 0);
      expect(resultados['perdedor']!.cambioElo, 0);
    });

    test('Detecta ascenso de rango al cruzar el umbral de 150 Elo', () {
      final resultados = SistemaRangos.calcularEloPartida([
        const ParticipanteElo(usuario: 'jugador1', eloActual: 145, puntuacion: 30),
        const ParticipanteElo(usuario: 'jugador2', eloActual: 145, puntuacion: 12),
      ]);

      final resGanador = resultados['jugador1']!;
      expect(resGanador.eloNuevo, greaterThanOrEqualTo(150));
      expect(resGanador.rangoNuevo.nombreNivel, 'Plata');
      expect(resGanador.subioDeNivel, isTrue);
      expect(resGanador.bajoDeNivel, isFalse);
    });

    test('En un empate entre jugadores con el mismo Elo no hay cambios', () {
      final resultados = SistemaRangos.calcularEloPartida([
        const ParticipanteElo(usuario: 'a', eloActual: 200, puntuacion: 20),
        const ParticipanteElo(usuario: 'b', eloActual: 200, puntuacion: 20),
      ]);

      expect(resultados['a']!.cambioElo, 0);
      expect(resultados['b']!.cambioElo, 0);
    });
  });
}