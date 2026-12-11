import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../services/health_service.dart';
import '../theme/gym_theme.dart';

class HealthConnectSettingsCard extends StatelessWidget {
  final bool syncWorkouts;
  final bool writeEstimatedCalories;
  final String stepsSource;
  final ValueChanged<bool> onSyncWorkoutsChanged;
  final ValueChanged<bool> onWriteCaloriesChanged;
  final ValueChanged<String> onStepsSourceChanged;
  final VoidCallback onVerifyPermissions;

  const HealthConnectSettingsCard({
    super.key,
    required this.syncWorkouts,
    required this.writeEstimatedCalories,
    required this.stepsSource,
    required this.onSyncWorkoutsChanged,
    required this.onWriteCaloriesChanged,
    required this.onStepsSourceChanged,
    required this.onVerifyPermissions,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.gym;

    return GymSurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            activeColor: c.accent,
            title: Text(
              'Enviar treinos ao Health Connect',
              style: GymText.callout(c).copyWith(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Grava a sessão de musculação ao concluir um treino.',
              style: GymText.caption1(c),
            ),
            value: syncWorkouts,
            onChanged: (val) {
              HapticFeedback.selectionClick();
              onSyncWorkoutsChanged(val);
            },
          ),
          Divider(color: c.borderSubtle, height: 16),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            activeColor: c.accent,
            title: Text(
              'Incluir calorias estimadas por IA',
              style: GymText.callout(c).copyWith(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Opcional: mantém desativado para não misturar estimativas com medições reais.',
              style: GymText.caption1(c),
            ),
            value: writeEstimatedCalories,
            onChanged: syncWorkouts
                ? (val) {
                    HapticFeedback.selectionClick();
                    onWriteCaloriesChanged(val);
                  }
                : null,
          ),
          Divider(color: c.borderSubtle, height: 16),
          const SizedBox(height: 4),
          Text(
            'Fonte preferida de passos',
            style: GymText.caption1(c).copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: stepsSource,
            dropdownColor: c.surfaceElevated,
            style: GymText.callout(c),
            decoration: InputDecoration(
              filled: true,
              fillColor: c.bgCanvas,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
            items: HealthService.stepsSourceLabels.entries
                .map(
                  (e) => DropdownMenuItem<String>(
                    value: e.key,
                    child: Text(e.value),
                  ),
                )
                .toList(),
            onChanged: (val) {
              if (val == null) return;
              HapticFeedback.selectionClick();
              onStepsSourceChanged(val);
            },
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                HapticFeedback.selectionClick();
                onVerifyPermissions();
              },
              icon: Icon(LucideIcons.heartPulse, size: 18, color: c.accent),
              label: Text(
                'Verificar permissões do Health Connect',
                style: TextStyle(color: c.accent, fontWeight: FontWeight.w600),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: c.borderSubtle),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
