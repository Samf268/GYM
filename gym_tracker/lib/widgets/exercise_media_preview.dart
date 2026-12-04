import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ExerciseMediaPreview extends StatefulWidget {
  final String exerciseName;
  final double height;
  final double? width;
  final bool isThumbnail;

  const ExerciseMediaPreview({
    super.key,
    required this.exerciseName,
    this.height = 190,
    this.width,
    this.isThumbnail = false,
  });

  @override
  State<ExerciseMediaPreview> createState() => _ExerciseMediaPreviewState();
}

class _ExerciseMediaPreviewState extends State<ExerciseMediaPreview> {
  static List<dynamic>? _cachedCatalog;
  static final Map<String, List<String>> _resolvedUrlsCache = {};
  static final Map<String, String> _assignedFolderByExercise = {};

  List<String> _imageUrls = [];
  bool _isLoading = true;
  bool _isPlaying = true;
  int _currentFrame = 0;
  Timer? _frameTimer;

  @override
  void initState() {
    super.initState();
    _loadMedia();
  }

  @override
  void didUpdateWidget(covariant ExerciseMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exerciseName != widget.exerciseName) {
      _loadMedia();
    }
  }

  @override
  void dispose() {
    _frameTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadMedia() async {
    setState(() => _isLoading = true);

    final urls = await _resolveExerciseImages(widget.exerciseName);

    if (!mounted) return;

    for (final url in urls) {
      precacheImage(NetworkImage(url), context).catchError((_) {});
    }

    setState(() {
      _imageUrls = urls;
      _isLoading = false;
    });

    _startAnimationLoop();
  }

  void _startAnimationLoop() {
    _frameTimer?.cancel();
    if (_imageUrls.length > 1) {
      _frameTimer = Timer.periodic(const Duration(milliseconds: 950), (timer) {
        if (mounted && _isPlaying) {
          setState(() {
            _currentFrame = (_currentFrame + 1) % _imageUrls.length;
          });
        }
      });
    }
  }

  Future<List<String>> _resolveExerciseImages(String ptName) async {
    final cleanKey = ptName.trim().toLowerCase();
    if (_resolvedUrlsCache.containsKey(cleanKey)) {
      return _resolvedUrlsCache[cleanKey]!;
    }

    const String baseUrl = 'https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/exercises/';

    // 1. Mapeamento exato para os exercícios do catálogo (carregamento instantâneo)
    final String? exactCatalogFolder = _getExactCatalogFolder(cleanKey);
    if (exactCatalogFolder != null) {
      _assignedFolderByExercise[cleanKey] = exactCatalogFolder;
      final urls = [
        '$baseUrl$exactCatalogFolder/0.jpg',
        '$baseUrl$exactCatalogFolder/1.jpg',
      ];
      _resolvedUrlsCache[cleanKey] = urls;
      return urls;
    }

    final Set<String> usedFolders = _assignedFolderByExercise.entries
        .where((e) => e.key != cleanKey)
        .map((e) => e.value)
        .toSet();

    final List<String> candidateFolders = _getCandidateFolders(cleanKey);
    String? chosenFolder;

    for (final folder in candidateFolders) {
      if (!usedFolders.contains(folder)) {
        chosenFolder = folder;
        break;
      }
    }

    if (chosenFolder == null) {
      try {
        if (_cachedCatalog == null) {
          final res = await http
              .get(Uri.parse('https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/dist/exercises.json'))
              .timeout(const Duration(seconds: 8));
          if (res.statusCode == 200) {
            _cachedCatalog = jsonDecode(res.body) as List<dynamic>;
          }
        }

        final List<String> searchTerms = _translateToEnglishKeywords(cleanKey);

        if (_cachedCatalog != null && _cachedCatalog!.isNotEmpty) {
          Map<String, dynamic>? bestMatch;
          int bestScore = -1;

          for (final item in _cachedCatalog!) {
            final String enName = (item['name'] ?? '').toString().toLowerCase();
            final String enId = (item['id'] ?? '').toString();

            if (usedFolders.contains(enId)) continue;

            int score = 0;
            for (int i = 0; i < searchTerms.length; i++) {
              final term = searchTerms[i].toLowerCase();
              if (enName == term || enId.toLowerCase() == term.replaceAll(' ', '_')) {
                score += 60 - (i * 5);
              } else if (enName.contains(term)) {
                score += 25 - (i * 3);
              }
            }

            if (score > bestScore && item['images'] is List && (item['images'] as List).isNotEmpty) {
              bestScore = score;
              bestMatch = item as Map<String, dynamic>;
            }
          }

          if (bestMatch != null && bestScore > 0) {
            final String matchedId = bestMatch['id'].toString();
            _assignedFolderByExercise[cleanKey] = matchedId;
            final List<String> urls = (bestMatch['images'] as List)
                .map((img) => '$baseUrl$img')
                .toList();
            _resolvedUrlsCache[cleanKey] = urls;
            return urls;
          }
        }
      } catch (e) {
        debugPrint('Aviso ao buscar catálogo de mídia: $e');
      }
    }

    chosenFolder ??= candidateFolders.first;
    _assignedFolderByExercise[cleanKey] = chosenFolder;

    final urls = [
      '$baseUrl$chosenFolder/0.jpg',
      '$baseUrl$chosenFolder/1.jpg',
    ];
    _resolvedUrlsCache[cleanKey] = urls;
    return urls;
  }

  /// Associa cada exercício do catálogo visual à sua pasta única sem colisões
  String? _getExactCatalogFolder(String pt) {
    const Map<String, String> exactMap = {
      // Peito
      'supino reto com barra': 'Barbell_Bench_Press_-_Medium_Grip',
      'supino reto com halteres': 'Dumbbell_Bench_Press',
      'supino reto na máquina': 'Leverage_Chest_Press',
      'supino inclinado com halteres': 'Incline_Dumbbell_Press',
      'supino inclinado na máquina': 'Leverage_Incline_Chest_Press',
      'supino inclinado com barra': 'Barbell_Incline_Bench_Press_-_Medium_Grip',
      'supino declinado com barra': 'Decline_Barbell_Bench_Press',
      'voador (peck deck)': 'Butterfly',
      'crucifixo reto com halteres': 'Dumbbell_Flyes',
      'crossover polia alta': 'Cable_Crossover',
      'crossover polia baixa': 'Low_Cable_Crossover',
      'flexão de braços': 'Pushups',
      'paralelas (foco peito)': 'Dips_-_Chest_Version',

      // Costas
      'puxada frontal aberta': 'Wide-Grip_Lat_Pulldown',
      'puxada fechada no triângulo': 'Close-Grip_Front_Lat_Pulldown',
      'puxada supinada': 'Underhand_Cable_Pulldowns',
      'remada baixa sentado (triângulo)': 'Seated_Cable_Rows',
      'remada máquina articulada': 'Leverage_Iso_Row',
      'remada unilateral com halter (serrote)': 'One-Arm_Dumbbell_Row',
      'remada curvada com barra': 'Bent_Over_Barbell_Row',
      'remada cavalinho (barra t)': 'T-Bar_Row_with_Handle',
      'pulldown na polia com corda': 'Straight-Arm_Pulldown',
      'barra fixa': 'Pullups',

      // Pernas
      'agachamento livre com barra': 'Barbell_Squat',
      'leg press 45': 'Leg_Press',
      'agachamento no hack': 'Hack_Squat',
      'agachamento no smith': 'Smith_Machine_Squat',
      'cadeira extensora': 'Leg_Extensions',
      'mesa flexora': 'Lying_Leg_Curls',
      'cadeira flexora sentado': 'Seated_Leg_Curl',
      'stiff com barra': 'Romanian_Deadlift',
      'agachamento búlgaro': 'Single_Leg_Squat',
      'passada com halteres': 'Dumbbell_Lunges',
      'elevação pélvica com barra': 'Barbell_Hip_Thrust',
      'cadeira abdutora': 'Thigh_Abductor',
      'cadeira adutora': 'Thigh_Adductor',
      'panturrilha em pé': 'Standing_Calf_Raises',
      'panturrilha sentado': 'Seated_Calf_Raise',

      // Ombros
      'desenvolvimento com halteres': 'Seated_Dumbbell_Press',
      'desenvolvimento na máquina': 'Leverage_Shoulder_Press',
      'desenvolvimento militar com barra': 'Seated_Barbell_Military_Press',
      'elevação lateral com halteres': 'Side_Lateral_Raise',
      'elevação lateral na polia': 'One-Arm_Side_Laterals',
      'elevação frontal com halteres': 'Front_Dumbbell_Raise',
      'crucifixo inverso na máquina': 'Reverse_Machine_Flyes',
      'face pull na polia': 'Face_Pull',
      'remada alta na polia': 'Upright_Cable_Row',
      'encolhimento com halteres': 'Dumbbell_Shrug',

      // Bíceps
      'rosca direta com barra': 'Barbell_Curl',
      'rosca direta com barra w': 'EZ-Bar_Curl',
      'rosca alternada com halteres': 'Dumbbell_Alternate_Bicep_Curl',
      'rosca martelo com halteres': 'Hammer_Curls',
      'rosca scott na máquina': 'Machine_Preacher_Curls',
      'rosca scott com barra w': 'Preacher_Curl',
      'rosca direta na polia baixa': 'Standing_Biceps_Cable_Curl',
      'rosca inclinada 45° com halteres': 'Incline_Dumbbell_Curl',
      'rosca concentrada': 'Concentration_Curls',

      // Tríceps
      'tríceps corda na polia': 'Triceps_Pushdown_-_Rope_Attachment',
      'tríceps barra reta na polia': 'Triceps_Pushdown',
      'tríceps testa com barra w': 'EZ-Bar_Skullcrusher',
      'tríceps francês com halter': 'Standing_Dumbbell_Triceps_Extension',
      'tríceps coice com halter': 'Tricep_Dumbbell_Kickback',
      'mergulho no banco': 'Bench_Dips',
      'paralelas (foco tríceps)': 'Dips_-_Triceps_Version',

      // Abdômen
      'abdominal supra no solo': 'Crunches',
      'abdominal na polia (cabo)': 'Cable_Crunch',
      'elevação de pernas na barra': 'Hanging_Leg_Raise',
      'prancha abdominal': 'Plank',
    };

    return exactMap[pt];
  }

  List<String> _getCandidateFolders(String pt) {
    final bool isMachine = pt.contains('máquina') || pt.contains('maquina') || pt.contains('articulad');
    final bool isSmith = pt.contains('smith') || pt.contains('guiada');
    final bool isDumbbell = pt.contains('halter');
    final bool isCable = pt.contains('polia') || pt.contains('cabo') || pt.contains('cross');
    final bool isIncline = pt.contains('inclinad');
    final bool isDecline = pt.contains('declinad');

    if (pt.contains('supino')) {
      if (isIncline && isMachine) return ['Leverage_Incline_Chest_Press', 'Smith_Machine_Incline_Bench_Press'];
      if (isDecline && isMachine) return ['Leverage_Decline_Chest_Press', 'Smith_Machine_Decline_Press'];
      if (isMachine) return ['Leverage_Chest_Press', 'Machine_Bench_Press'];
      if (isIncline && isSmith) return ['Smith_Machine_Incline_Bench_Press', 'Leverage_Incline_Chest_Press'];
      if (isSmith) return ['Smith_Machine_Bench_Press', 'Machine_Bench_Press'];
      if (isIncline && isDumbbell) return ['Incline_Dumbbell_Press', 'Incline_Dumbbell_Press_Reverse-Grip'];
      if (isDumbbell) return ['Dumbbell_Bench_Press', 'One-Arm_Dumbbell_Bench_Press'];
      if (isIncline) return ['Barbell_Incline_Bench_Press_-_Medium_Grip', 'Leverage_Incline_Chest_Press'];
      if (isDecline) return ['Decline_Barbell_Bench_Press', 'Leverage_Decline_Chest_Press'];
      return ['Barbell_Bench_Press_-_Medium_Grip', 'Wide-Grip_Barbell_Bench_Press'];
    }
    if (pt.contains('voador') || pt.contains('peck deck')) return ['Butterfly', 'Cable_Chest_Press'];
    if (pt.contains('crucifixo')) {
      if (pt.contains('inverso') || pt.contains('posterior')) return ['Reverse_Machine_Flyes', 'Seated_Bent-Over_Rear_Delt_Raise'];
      if (isIncline) return ['Incline_Dumbbell_Flyes', 'Incline_Cable_Flye'];
      if (isMachine) return ['Butterfly', 'Cable_Crossover'];
      return ['Dumbbell_Flyes', 'Butterfly'];
    }
    if (pt.contains('crossover') || pt.contains('cross over')) {
      if (pt.contains('baixa') || pt.contains('inferior')) return ['Low_Cable_Crossover', 'Single-Arm_Cable_Crossover'];
      return ['Cable_Crossover', 'Low_Cable_Crossover'];
    }
    if (pt.contains('puxada')) {
      if (pt.contains('fechada') || pt.contains('triângulo') || pt.contains('triangulo')) return ['Close-Grip_Front_Lat_Pulldown', 'V-Bar_Pulldown'];
      if (pt.contains('supinada') || pt.contains('inversa')) return ['Underhand_Cable_Pulldowns', 'Close-Grip_Front_Lat_Pulldown'];
      return ['Wide-Grip_Lat_Pulldown', 'Full_Range-Of-Motion_Lat_Pulldown'];
    }
    if (pt.contains('pulldown') || pt.contains('pull down')) return ['Straight-Arm_Pulldown', 'Rope_Straight-Arm_Pulldown'];
    if (pt.contains('remada')) {
      if (pt.contains('unilateral') || pt.contains('serrote')) return ['One-Arm_Dumbbell_Row', 'Single-Arm_Cable_Seated_Row'];
      if (pt.contains('cavalinho') || pt.contains('barra t')) return ['T-Bar_Row_with_Handle', 'Lying_T-Bar_Row'];
      if (isMachine) return ['Leverage_Iso_Row', 'Seated_Cable_Rows'];
      if (pt.contains('baixa') || pt.contains('sentad') || isCable) return ['Seated_Cable_Rows', 'Leverage_Iso_Row'];
      if (pt.contains('alta')) return ['Upright_Cable_Row', 'Upright_Barbell_Row'];
      return ['Bent_Over_Barbell_Row', 'Reverse_Grip_Bent-Over_Rows'];
    }
    if (pt.contains('scott')) {
      if (isMachine) return ['Machine_Preacher_Curls', 'Preacher_Curl'];
      return ['Preacher_Curl', 'Machine_Preacher_Curls'];
    }
    if (pt.contains('martelo')) return ['Hammer_Curls', 'Cable_Hammer_Curls_-_Rope_Attachment'];
    if (pt.contains('rosca')) {
      if (isIncline || pt.contains('45')) return ['Incline_Dumbbell_Curl', 'Alternate_Incline_Dumbbell_Curl'];
      if (pt.contains('concentrada')) return ['Concentration_Curls', 'Standing_Concentration_Curl'];
      if (pt.contains('alternada')) return ['Dumbbell_Alternate_Bicep_Curl', 'Dumbbell_Bicep_Curl'];
      if (isCable) return ['Standing_Biceps_Cable_Curl', 'High_Cable_Curls'];
      if (pt.contains('barra w')) return ['EZ-Bar_Curl', 'Barbell_Curl'];
      return ['Barbell_Curl', 'EZ-Bar_Curl'];
    }
    if (pt.contains('tríceps') || pt.contains('triceps')) {
      if (pt.contains('corda')) return ['Triceps_Pushdown_-_Rope_Attachment', 'Triceps_Pushdown'];
      if (pt.contains('testa')) return ['EZ-Bar_Skullcrusher', 'Lying_Triceps_Press'];
      if (pt.contains('francês') || pt.contains('frances')) return ['Standing_Dumbbell_Triceps_Extension', 'Seated_Triceps_Press'];
      if (pt.contains('coice')) return ['Tricep_Dumbbell_Kickback', 'One-Arm_Tricep_Extension'];
      return ['Triceps_Pushdown', 'Triceps_Pushdown_-_V-Bar_Attachment'];
    }
    if (pt.contains('elevação lateral') || pt.contains('elevacao lateral')) {
      if (isCable) return ['One-Arm_Side_Laterals', 'Cable_Seated_Lateral_Raise'];
      return ['Side_Lateral_Raise', 'Seated_Side_Lateral_Raise'];
    }
    if (pt.contains('elevação frontal') || pt.contains('elevacao frontal')) return ['Front_Dumbbell_Raise', 'Front_Cable_Raise'];
    if (pt.contains('desenvolvimento')) {
      if (isMachine) return ['Leverage_Shoulder_Press', 'Machine_Shoulder_(Military)_Press'];
      if (isDumbbell) return ['Seated_Dumbbell_Press', 'Arnold_Dumbbell_Press'];
      return ['Seated_Barbell_Military_Press', 'Standing_Military_Press'];
    }
    if (pt.contains('leg press')) return ['Leg_Press', 'Narrow_Stance_Leg_Press'];
    if (pt.contains('extensora')) return ['Leg_Extensions', 'Single-Leg_Leg_Extension'];
    if (pt.contains('flexora')) {
      if (pt.contains('sentad')) return ['Seated_Leg_Curl', 'Lying_Leg_Curls'];
      return ['Lying_Leg_Curls', 'Seated_Leg_Curl'];
    }
    if (pt.contains('hack')) return ['Hack_Squat', 'Barbell_Hack_Squat'];
    if (pt.contains('agachamento')) {
      if (pt.contains('búlgaro') || pt.contains('bulgaro')) return ['Single_Leg_Squat', 'Dumbbell_Lunges'];
      if (isSmith) return ['Smith_Machine_Squat', 'Barbell_Squat'];
      return ['Barbell_Squat', 'Front_Barbell_Squat'];
    }
    if (pt.contains('stiff') || pt.contains('terra')) return ['Romanian_Deadlift', 'Stiff-Legged_Barbell_Deadlift'];
    if (pt.contains('passada') || pt.contains('afundo')) return ['Dumbbell_Lunges', 'Barbell_Walking_Lunge'];
    if (pt.contains('pélvica') || pt.contains('pelvica')) return ['Barbell_Hip_Thrust', 'Barbell_Glute_Bridge'];
    if (pt.contains('abdutora')) return ['Thigh_Abductor', 'Cable_Hip_Adduction'];
    if (pt.contains('adutora')) return ['Thigh_Adductor', 'Side_Lying_Groin_Stretch'];
    if (pt.contains('panturrilha')) {
      if (pt.contains('sentad')) return ['Seated_Calf_Raise', 'Barbell_Seated_Calf_Raise'];
      return ['Standing_Calf_Raises', 'Seated_Calf_Raise'];
    }
    if (pt.contains('abdominal') || pt.contains('prancha')) {
      if (isCable) return ['Cable_Crunch', 'Crunches'];
      if (pt.contains('prancha')) return ['Plank', 'Crunches'];
      return ['Crunches', 'Hanging_Leg_Raise'];
    }

    return ['Barbell_Bench_Press_-_Medium_Grip', 'Dumbbell_Bench_Press'];
  }

  List<String> _translateToEnglishKeywords(String pt) {
    final folders = _getCandidateFolders(pt);
    return folders.map((f) => f.replaceAll('_', ' ')).toList();
  }

  @override
  Widget build(BuildContext context) {
    final double borderRadius = widget.isThumbnail ? 12.0 : 16.0;

    if (_isLoading) {
      return Container(
        height: widget.height,
        width: widget.width ?? double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xFF141416),
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        child: const Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(color: Color(0xFF22c55e), strokeWidth: 2),
          ),
        ),
      );
    }

    if (_imageUrls.isEmpty) {
      return const SizedBox.shrink();
    }

    final currentUrl = _imageUrls[_currentFrame];

    return Container(
      height: widget.height,
      width: widget.width ?? double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF141416),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: widget.isThumbnail
              ? const Color(0xFF22c55e).withOpacity(0.25)
              : Colors.white.withOpacity(0.08),
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: Image.network(
              currentUrl,
              key: ValueKey<String>(currentUrl),
              fit: BoxFit.cover,
              width: widget.width ?? double.infinity,
              height: widget.height,
              errorBuilder: (context, error, stackTrace) {
                return Center(
                  child: Icon(
                    LucideIcons.dumbbell,
                    color: Colors.white24,
                    size: widget.isThumbnail ? 22 : 36,
                  ),
                );
              },
            ),
          ),

          // Se for miniatura na lista lateral, exibe apenas um selo discreto de vídeo no canto
          if (widget.isThumbnail)
            Positioned(
              right: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.75),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: const BoxDecoration(
                        color: Color(0xFF22c55e),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '${_currentFrame + 1}/2',
                      style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ),

          // Se for o reprodutor grande, exibe a barra completa de fase e botão Pausar/Animar
          if (!widget.isThumbnail) ...[
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 54,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withOpacity(0.85),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.75),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF22c55e).withOpacity(0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: _isPlaying ? const Color(0xFF22c55e) : Colors.orange,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _currentFrame == 0 ? 'MOVIMENTO • INÍCIO (1/2)' : 'MOVIMENTO • CONTRAÇÃO (2/2)',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 8,
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    _isPlaying = !_isPlaying;
                    if (!_isPlaying) {
                      _currentFrame = (_currentFrame + 1) % _imageUrls.length;
                    }
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.75),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isPlaying ? LucideIcons.pause : LucideIcons.play,
                        color: const Color(0xFF22c55e),
                        size: 14,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _isPlaying ? 'Pausar' : 'Animar',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}