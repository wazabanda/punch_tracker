import 'package:punch_core/punch_core.dart';

import 'training.dart';

/// Punch-type filtering uses exact labels so unknown punches and opposite-hand
/// hooks are never compared against a study of a specific technique.
enum SpeedPunch {
  all('All punches'),
  jab('Jab'),
  cross('Cross'),
  rearHook('Rear hook'),
  rearUppercut('Rear uppercut'),
  leadHook('Lead hook'),
  leadUppercut('Lead uppercut'),
  unknown('Unknown');

  const SpeedPunch(this.label);
  final String label;

  bool matches(TrainingEntry entry) {
    if (entry.punch == null) return false;
    return switch (this) {
      all => true,
      jab => entry.type == 'jab',
      cross => entry.type == 'cross',
      rearHook => entry.type == 'rear hook',
      rearUppercut => entry.type == 'rear uppercut',
      leadHook => entry.type == 'lead hook',
      leadUppercut => entry.type == 'lead uppercut',
      unknown => entry.type == 'unknown',
    };
  }
}

class CohortSpeed {
  const CohortSpeed(this.label, this.mean, this.sd);
  final String label;
  final double mean, sd;
}

/// Both cohorts in a comparison were measured in the same study.
/// SD is descriptive variability within the published sample.
class SpeedStudy {
  const SpeedStudy({
    required this.name,
    required this.url,
    required this.method,
    required this.finding,
    required this.lower,
    required this.higher,
  });

  final String name, url, method, finding;
  final CohortSpeed lower, higher;
}

const _menzelUrl = 'https://doi.org/10.3390/s21237882';
const _dinuUrl = 'https://doi.org/10.3389/fspor.2020.598861';
const _liuUrl = 'https://doi.org/10.3389/fphys.2022.1015154';

SpeedStudy _menzel(
  double novice,
  double noviceSd,
  double experienced,
  double experiencedSd,
) => SpeedStudy(
  name: 'Menzel & Potthast, 2021',
  url: _menzelUrl,
  method:
      'Glove sensors, single maximal bag punches. 20 less-experienced and 11 experienced adults.',
  finding:
      'The study found no significant speed difference between its experience groups.',
  lower: CohortSpeed('Novice', novice, noviceSd),
  higher: CohortSpeed('Experienced', experienced, experiencedSd),
);

SpeedStudy _dinu(
  double junior,
  double juniorSd,
  double elite,
  double eliteSd,
  String finding,
) => SpeedStudy(
  name: 'Dinu & Louis, 2020',
  url: _dinuUrl,
  method:
      'Full-body IMUs, highest-force rear-hand bag punch. 8 junior and 15 elite male boxers. Reported maximal speed, with impact-time analysis.',
  finding: finding,
  lower: CohortSpeed('Junior', junior, juniorSd),
  higher: CohortSpeed('Elite', elite, eliteSd),
);

/// Published group means ± SD in m/s. Values use the papers' peak/maximal
/// velocity rows, not average velocity over an entire punch.
List<SpeedStudy> speedStudies(SpeedPunch punch) => switch (punch) {
  SpeedPunch.jab => [
    _menzel(6.9, 1.1, 7.9, .9),
    const SpeedStudy(
      name: 'Liu et al., 2022',
      url: _liuUrl,
      method:
          '200 Hz camera motion capture, best lead straight to a force target. 16 male boxers.',
      finding:
          'Elite boxers had significantly higher peak lead-straight velocity.',
      lower: CohortSpeed('Junior', 6.317, .415),
      higher: CohortSpeed('Elite', 7.162, .475),
    ),
  ],
  SpeedPunch.cross => [
    _menzel(7.6, 1.4, 7.88, 1.0),
    _dinu(
      8.1,
      1.3,
      8.1,
      2.1,
      'The two groups had the same mean cross velocity.',
    ),
  ],
  SpeedPunch.rearHook => [
    _menzel(6.6, 1.2, 6.93, .9),
    _dinu(
      8.9,
      .9,
      11.2,
      2.0,
      'Elite boxers had significantly higher hook velocity.',
    ),
  ],
  SpeedPunch.rearUppercut => [
    // Menzel & Potthast label this uppercut without specifying the hand.
    SpeedStudy(
      name: 'Menzel & Potthast, 2021',
      url: _menzelUrl,
      method:
          'Glove sensors, maximal bag punches. 20 less-experienced and 11 experienced adults. The uppercut hand is unspecified.',
      finding:
          'The study found no significant speed difference between its experience groups.',
      lower: const CohortSpeed('Novice', 6.34, .8),
      higher: const CohortSpeed('Experienced', 6.8, .9),
    ),
    _dinu(
      7.3,
      1.0,
      10.2,
      1.8,
      'Elite boxers had significantly higher uppercut velocity.',
    ),
  ],
  _ => const [],
};

/// Compare the same punch type and wrist over equal-length date periods.
class SpeedProgress {
  SpeedProgress(
    Iterable<TrainingEntry> entries, {
    required DateTime now,
    required int days,
    required this.punch,
    Wrist? wrist,
  }) : current = TrainingStats(
         entries.where(punch.matches),
         now: now,
         days: days,
         wrist: wrist,
       ),
       previous = TrainingStats(
         entries.where(punch.matches),
         now: DateTime(now.year, now.month, now.day - days),
         days: days,
         wrist: wrist,
       );

  final TrainingStats current, previous;
  final SpeedPunch punch;

  int get samples =>
      current.entries.where((entry) => entry.speed != null).length;
  int get previousSamples =>
      previous.entries.where((entry) => entry.speed != null).length;

  double? get changePercent {
    final currentMean = current.averageSpeed;
    final previousMean = previous.averageSpeed;
    if (currentMean == null || previousMean == null || previousMean <= 0) {
      return null;
    }
    return 100 * (currentMean - previousMean) / previousMean;
  }
}
