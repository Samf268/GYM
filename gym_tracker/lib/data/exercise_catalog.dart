class ExerciseCatalog {
  static const Map<String, List<String>> byBodyPart = {
    'Peito': [
      'Supino Reto com Barra',
      'Supino Reto com Halteres',
      'Supino Reto na Máquina',
      'Supino Vertical na Máquina',
      'Supino Inclinado com Halteres',
      'Supino Inclinado na Máquina',
      'Supino Inclinado com Barra',
      'Supino Declinado com Barra',
      'Voador (Peck Deck)',
      'Crucifixo Máquina',
      'Crucifixo Reto com Halteres',
      'Crossover Polia Alta',
      'Crossover Polia Baixa',
      'Flexão de Braços',
      'Paralelas (Foco Peito)',
    ],
    'Costas': [
      'Puxada Frontal Aberta',
      'Puxada Fechada no Triângulo',
      'Puxada Supinada',
      'Remada Baixa Sentado (Triângulo)',
      'Remada Máquina Articulada',
      'Remada Unilateral com Halter (Serrote)',
      'Remada Curvada com Barra',
      'Remada Cavalinho (Barra T)',
      'Pulldown na Polia com Corda',
      'Barra Fixa',
    ],
    'Pernas': [
      'Agachamento Livre com Barra',
      'Leg Press 45',
      'Agachamento no Hack',
      'Agachamento no Smith',
      'Cadeira Extensora',
      'Mesa Flexora',
      'Cadeira Flexora Sentado',
      'Stiff com Barra',
      'Agachamento Búlgaro',
      'Passada com Halteres',
      'Elevação Pélvica com Barra',
      'Cadeira Abdutora',
      'Cadeira Adutora',
      'Panturrilha em Pé',
      'Panturrilha Sentado',
    ],
    'Ombros': [
      'Desenvolvimento com Halteres',
      'Desenvolvimento na Máquina',
      'Desenvolvimento Militar com Barra',
      'Elevação Lateral com Halteres',
      'Elevação Lateral na Polia',
      'Elevação Frontal com Halteres',
      'Crucifixo Inverso na Máquina',
      'Face Pull na Polia',
      'Remada Alta na Polia',
      'Encolhimento com Halteres',
    ],
    'Bíceps': [
      'Rosca Direta com Barra',
      'Rosca Direta com Barra W',
      'Rosca Alternada com Halteres',
      'Rosca Martelo com Halteres',
      'Rosca Scott na Máquina',
      'Rosca Scott com Barra W',
      'Rosca Direta na Polia Baixa',
      'Rosca Inclinada 45° com Halteres',
      'Rosca Concentrada',
    ],
    'Tríceps': [
      'Tríceps Corda na Polia',
      'Tríceps Barra Reta na Polia',
      'Tríceps Testa com Barra W',
      'Tríceps Francês com Halter',
      'Tríceps Coice com Halter',
      'Tríceps Banco (Mergulho)',
      'Tríceps Máquina',
    ],
    'Abdômen': [
      'Abdominal Supra no Solo',
      'Abdominal Infra na Paralela',
      'Abdominal na Polia (Crunch)',
      'Abdominal Máquina',
      'Prancha Isométrica',
      'Abdominal Bicicleta',
      'Rotação Russa',
    ],
  };

  static List<String> get bodyParts => byBodyPart.keys.toList(growable: false);

  /// Detecta o grupo muscular principal a partir do nome do exercício
  static String detectBodyPart(String exerciseName) {
    final pt = exerciseName.trim().toLowerCase();
    if (pt.isEmpty) return 'Peito';

    // Verifica correspondência exata no catálogo primeiro
    for (final entry in byBodyPart.entries) {
      for (final item in entry.value) {
        if (item.toLowerCase() == pt) return entry.key;
      }
    }

    if (pt.contains('crucifixo inverso') ||
        pt.contains('desenvolvimento') ||
        pt.contains('elevação lateral') ||
        pt.contains('elevação frontal') ||
        pt.contains('face pull') ||
        pt.contains('remada alta') ||
        pt.contains('encolhimento') ||
        pt.contains('ombro')) {
      return 'Ombros';
    }
    if (pt.contains('supino') ||
        pt.contains('crucifixo') ||
        pt.contains('voador') ||
        pt.contains('peck') ||
        pt.contains('crossover') ||
        pt.contains('flexão de braç') ||
        pt.contains('peito')) {
      return 'Peito';
    }
    if (pt.contains('puxada') ||
        pt.contains('remada') ||
        pt.contains('pulldown') ||
        pt.contains('barra fixa') ||
        pt.contains('serrote') ||
        pt.contains('costas') ||
        pt.contains('dorsal')) {
      return 'Costas';
    }
    if (pt.contains('agachamento') ||
        pt.contains('leg press') ||
        pt.contains('extensora') ||
        pt.contains('flexora') ||
        pt.contains('stiff') ||
        pt.contains('búlgaro') ||
        pt.contains('passada') ||
        pt.contains('pélvica') ||
        pt.contains('abdutora') ||
        pt.contains('adutora') ||
        pt.contains('panturrilha') ||
        pt.contains('perna') ||
        pt.contains('glúteo')) {
      return 'Pernas';
    }
    if (pt.contains('rosca') || pt.contains('bíceps') || pt.contains('biceps')) {
      return 'Bíceps';
    }
    if (pt.contains('tríceps') ||
        pt.contains('triceps') ||
        pt.contains('testa') ||
        pt.contains('francês') ||
        pt.contains('coice') ||
        pt.contains('mergulho')) {
      return 'Tríceps';
    }
    if (pt.contains('abdominal') ||
        pt.contains('prancha') ||
        pt.contains('rotação russa') ||
        pt.contains('abdômen')) {
      return 'Abdômen';
    }
    return 'Peito';
  }

  static List<String> getFallbackAlternatives(
    String currentName, {
    int limit = 4,
  }) {
    final bodyPart = detectBodyPart(currentName);
    final list = byBodyPart[bodyPart] ?? byBodyPart['Peito']!;
    return list
        .where((e) => e.toLowerCase() != currentName.trim().toLowerCase())
        .take(limit)
        .toList();
  }
}
