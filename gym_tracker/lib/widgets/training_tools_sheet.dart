import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/workout_analytics_service.dart';
import '../theme/gym_theme.dart';

class PlateBreakdown {
  final double targetWeight;
  final double barWeight;
  final double achievedWeight;
  final double remainderWeight;
  final List<double> platesPerSide;

  const PlateBreakdown({
    required this.targetWeight,
    required this.barWeight,
    required this.achievedWeight,
    required this.remainderWeight,
    required this.platesPerSide,
  });
}

class PlateCalculator {
  static const List<double> standardPlatesKg = [
    20.0,
    15.0,
    10.0,
    5.0,
    2.5,
    1.25,
  ];

  /// Calcula a combinação ótima de anilhas POR LADO usando aritmética inteira (centésimos de kg)
  static PlateBreakdown calculate({
    required double totalWeight,
    double barWeight = 20.0,
    List<double> availablePlates = standardPlatesKg,
  }) {
    final double safeBar = barWeight < 0 ? 0.0 : barWeight;
    if (totalWeight <= safeBar) {
      return PlateBreakdown(
        targetWeight: totalWeight,
        barWeight: safeBar,
        achievedWeight: safeBar,
        remainderWeight: 0.0,
        platesPerSide: const [],
      );
    }

    int remainingPerSideCents = (((totalWeight - safeBar) / 2.0) * 100).round();
    final List<double> plates = [];

    final sortedPlates = List<double>.from(availablePlates)
      ..sort((a, b) => b.compareTo(a));

    for (final plate in sortedPlates) {
      final int plateCents = (plate * 100).round();
      if (plateCents <= 0) continue;
      while (remainingPerSideCents >= plateCents) {
        plates.add(plate);
        remainingPerSideCents -= plateCents;
      }
    }

    final double perSideAchieved =
        plates.fold(0.0, (sum, p) => sum + p);
    final double achieved = safeBar + (perSideAchieved * 2.0);
    final double remainder =
        ((totalWeight - achieved) * 100).round().abs() / 100.0;

    return PlateBreakdown(
      targetWeight: totalWeight,
      barWeight: safeBar,
      achievedWeight: achieved,
      remainderWeight: remainder,
      platesPerSide: plates,
    );
  }
}

class TrainingToolsSheet extends StatefulWidget {
  final double initialWeight;

  const TrainingToolsSheet({super.key, this.initialWeight = 60.0});

  static Future<void> show(
    BuildContext context, {
    double initialWeight = 60.0,
  }) {
    final c = context.gym;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surfacePrimary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => TrainingToolsSheet(initialWeight: initialWeight),
    );
  }

  @override
  State<TrainingToolsSheet> createState() => _TrainingToolsSheetState();
}

class _TrainingToolsSheetState extends State<TrainingToolsSheet> {
  int _tabIndex = 0; // 0 = Anilhas | 1 = RPE / RIR & 1RM

  late final TextEditingController _targetWeightCtrl;
  double _barWeight = 20.0;

  final TextEditingController _e1rmWeightCtrl =
      TextEditingController(text: '60');
  final TextEditingController _e1rmRepsCtrl = TextEditingController(text: '10');
  double _selectedRpe = 8.5;

  static const _barOptions = [
    {'label': 'Olímpica (20 kg)', 'value': 20.0},
    {'label': 'Padrão (12 kg)', 'value': 12.0},
    {'label': 'Barra W (10 kg)', 'value': 10.0},
    {'label': 'Sem barra (0 kg)', 'value': 0.0},
  ];

  @override
  void initState() {
    super.initState();
    _targetWeightCtrl = TextEditingController(
      text: _fmt(widget.initialWeight),
    );
  }

  @override
  void dispose() {
    _targetWeightCtrl.dispose();
    _e1rmWeightCtrl.dispose();
    _e1rmRepsCtrl.dispose();
    super.dispose();
  }

  String _fmt(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String _rpeDescription(double rpe) {
    if (rpe >= 10.0) {
      return 'Falha concêntrica (0 reps na reserva). Reserve para última série isolada ou teste.';
    }
    if (rpe >= 9.0) {
      return 'Muito pesado (~1 rep na reserva). Ótimo para séries finais de hipertrofia.';
    }
    if (rpe >= 8.0) {
      return 'Zona ideal de hipertrofia (~2 reps na reserva). Alto estímulo com fadiga controlada.';
    }
    if (rpe >= 7.0) {
      return 'Moderado-forte (~3 reps na reserva). Bom para primeiras séries de trabalho ou deload.';
    }
    return 'Aquecimento / técnica (~4+ reps na reserva). Foque em controle e amplitude.';
  }

  Color _plateColor(double kg, GymColors c) {
    if (kg >= 20) return const Color(0xFF2563EB);
    if (kg >= 15) return const Color(0xFFEAB308);
    if (kg >= 10) return const Color(0xFF16A34A);
    if (kg >= 5) return const Color(0xFFEF4444);
    return c.accent;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gym;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom +
        MediaQuery.of(context).padding.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.borderSubtle,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(Icons.calculate_rounded, color: c.accent, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Ferramentas de treino',
                    style: GymText.headline(c),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: c.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Alternador Anilhas | RPE & 1RM
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: c.bgCanvas,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: c.borderSubtle),
              ),
              child: Row(
                children: [
                  _buildTabChip(c, 0, 'Calculadora de anilhas'),
                  _buildTabChip(c, 1, 'RPE / RIR & 1RM'),
                ],
              ),
            ),
            const SizedBox(height: 18),

            if (_tabIndex == 0)
              _buildPlateCalculatorTab(c)
            else
              _buildRpeTab(c),
          ],
        ),
      ),
    );
  }

  Widget _buildTabChip(GymColors c, int index, String label) {
    final bool active = _tabIndex == index;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _tabIndex = index);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? c.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? c.onAccent : c.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlateCalculatorTab(GymColors c) {
    final double target =
        double.tryParse(_targetWeightCtrl.text.replaceAll(',', '.')) ?? 0.0;
    final breakdown = PlateCalculator.calculate(
      totalWeight: target,
      barWeight: _barWeight,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _targetWeightCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          style: GymTheme.tabular(
            TextStyle(
              color: c.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          decoration: InputDecoration(
            labelText: 'Carga total desejada (kg)',
            labelStyle: GymText.footnote(c),
            suffixText: 'kg',
            filled: true,
            fillColor: c.bgCanvas,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.borderSubtle),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.borderSubtle),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.accent, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text('Peso da barra', style: GymText.caption1(c)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _barOptions.map((opt) {
            final double val = opt['value'] as double;
            final bool selected = _barWeight == val;
            return ChoiceChip(
              label: Text(opt['label'] as String),
              selected: selected,
              selectedColor: c.accent,
              backgroundColor: c.bgCanvas,
              labelStyle: TextStyle(
                color: selected ? c.onAccent : c.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
              side: BorderSide(color: selected ? c.accent : c.borderSubtle),
              onSelected: (_) {
                HapticFeedback.selectionClick();
                setState(() => _barWeight = val);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 18),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: c.bgCanvas,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Anilhas POR LADO',
                    style: GymText.caption1(c).copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Total montado: ${_fmt(breakdown.achievedWeight)} kg',
                    style: GymTheme.tabular(
                      TextStyle(
                        color: c.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (breakdown.platesPerSide.isEmpty)
                Text(
                  target <= _barWeight
                      ? 'Apenas a barra (${_fmt(_barWeight)} kg) já cobre ou excede a carga.'
                      : 'Informe uma carga válida acima do peso da barra.',
                  style: GymText.subhead(c),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: breakdown.platesPerSide.map((plate) {
                    final plateColor = _plateColor(plate, c);
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: plateColor.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: plateColor.withOpacity(0.55)),
                      ),
                      child: Text(
                        '${_fmt(plate)} kg',
                        style: GymTheme.tabular(
                          TextStyle(
                            color: c.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              if (breakdown.remainderWeight > 0) ...[
                const SizedBox(height: 10),
                Text(
                  'Diferença de ${_fmt(breakdown.remainderWeight)} kg para o alvo (menor anilha disponível: 1,25 kg por lado).',
                  style: GymText.caption1(c).copyWith(color: c.signalEnergy),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRpeTab(GymColors c) {
    final double w =
        double.tryParse(_e1rmWeightCtrl.text.replaceAll(',', '.')) ?? 0.0;
    final int reps = int.tryParse(_e1rmRepsCtrl.text.trim()) ?? 0;
    final double rir = (10.0 - _selectedRpe).clamp(0.0, 5.0);
    // Estimativa de 1RM considerando reps executadas + reps na reserva (RIR)
    final double effectiveReps = reps + rir;
    final double est1Rm = (w > 0 && reps > 0)
        ? WorkoutAnalyticsService.estimateOneRepMax(w, effectiveReps.round())
        : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _e1rmWeightCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                style: GymTheme.tabular(GymText.callout(c)),
                decoration: InputDecoration(
                  labelText: 'Carga (kg)',
                  labelStyle: GymText.footnote(c),
                  filled: true,
                  fillColor: c.bgCanvas,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: c.borderSubtle),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _e1rmRepsCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                style: GymTheme.tabular(GymText.callout(c)),
                decoration: InputDecoration(
                  labelText: 'Repetições',
                  labelStyle: GymText.footnote(c),
                  filled: true,
                  fillColor: c.bgCanvas,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: c.borderSubtle),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'RPE ${_fmt(_selectedRpe)}',
              style: GymTheme.tabular(
                TextStyle(
                  color: c.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'RIR ${_fmt(rir)} (${rir == 0 ? "falha" : "${_fmt(rir)} na reserva"})',
                style: GymTheme.tabular(
                  TextStyle(
                    color: c.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
        Slider(
          value: _selectedRpe,
          min: 6.0,
          max: 10.0,
          divisions: 8,
          activeColor: c.accent,
          onChanged: (v) {
            HapticFeedback.selectionClick();
            setState(() => _selectedRpe = v);
          },
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.bgCanvas,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _rpeDescription(_selectedRpe),
                style: GymText.subhead(c).copyWith(color: c.textPrimary),
              ),
              const SizedBox(height: 12),
              Divider(color: c.borderSubtle, height: 1),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('1RM estimado (ajustado por RIR)',
                      style: GymText.caption1(c)),
                  Text(
                    est1Rm > 0 ? '${_fmt(est1Rm)} kg' : '--',
                    style: GymTheme.tabular(
                      TextStyle(
                        color: c.signalSuccess,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
