import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chaldea/app/modules/bond/bond_rules.dart';
import 'package:chaldea/models/models.dart';

import '../../test/test_init.dart';

Iterable<Map<String, Object?>> effects(
  Iterable<NiceSkill> skills, {
  bool support = false,
  bool portrait = false,
}) sync* {
  for (final skill in skills) {
    for (final func in skill.functions) {
      if (func.funcType != FuncType.servantFriendshipUp) continue;
      final vals = support
          ? func.followerVals?.firstOrNull ?? func.svals.firstOrNull
          : func.svals.firstOrNull;
      if (vals == null || (support && vals.ApplySupportSvt == 0)) continue;
      if ((vals.RateCount ?? 0) == 0 && (vals.AddCount ?? 0) == 0) continue;
      if (func.funcTargetType != FuncTargetType.self &&
          func.funcTargetType != FuncTargetType.ptFull)
        continue;
      yield {
        'team': portrait || func.funcTargetType == FuncTargetType.ptFull,
        'rate': vals.RateCount ?? 0,
        'flat': vals.AddCount ?? 0,
        if ((vals.EventId ?? 0) != 0) 'event': vals.EventId,
        if ((vals.Individuality ?? 0) != 0) 'wearerTrait': vals.Individuality,
        if (skill.actIndividuality.isNotEmpty) 'wearer': skill.actIndividuality,
        if (func.funcquestTvals.isNotEmpty) 'field': func.funcquestTvals,
        if (func.functvals.isNotEmpty) 'target': func.functvals,
        if (func.getOverwriteTvalsList().isNotEmpty)
          'groups': func.getOverwriteTvalsList(),
      };
    }
  }
}

void main() {
  setUpAll(initiateForTest);
  test('export portable bond planner catalog', () {
    final data = db.gameData;
    final svts = data.servantsById.values
        .where((svt) => svt.isUserSvt && svt.collectionNo > 0)
        .toList();
    final releasedCn =
        data.mappingData.entityRelease.ofRegion(Region.cn)?.toSet() ?? <int>{};
    final ces = <Object>[];
    for (final ce in data.craftEssencesById.values) {
      if (ce.collectionNo <= 0) continue;
      final variants = [
        for (final mlb in [false, true])
          {
            'own': effects(
              ce.getActivatedSkills(mlb).values.expand((v) => v),
              portrait: ce.id == kHeroicSpiritPortraitDariusCeId,
            ).toList(),
            'support': effects(
              ce.getActivatedSkills(mlb).values.expand((v) => v),
              support: true,
              portrait: ce.id == kHeroicSpiritPortraitDariusCeId,
            ).toList(),
          },
      ];
      if (!variants.any((v) => v.values.any((v) => v.isNotEmpty))) continue;
      ces.add({
        'id': ce.id,
        'name': ce.lName.cn,
        'cost': ce.cost,
        'identity': BondCeIdentity.of(ce.id),
        'cn': releasedCn.contains(ce.id),
        'variants': variants,
      });
    }
    final quests = <String, Object>{};
    // The eight final-chapter Fantasy Trees each have six repeatable battles.
    bool isFantasyTreeRecollection(int id) => id >= 4000801 && id <= 4000848;
    // All 48 JP phases share these effective traits (battle background + phase).
    const fantasyTreeField = [2878, 94000081, 94000180];
    bool repeatable(Quest q, int phase) => switch (q.afterClear) {
      QuestAfterClearType.repeatFirst => phase == (q.phases.firstOrNull ?? 1),
      QuestAfterClearType.repeatLast => phase == (q.phases.lastOrNull ?? 1),
      _ => false,
    };
    Map<String, Object?> phaseCost(
      Quest q,
      int phase,
      ConsumeType type,
      int cost,
    ) => {
      'ap': type.useAp ? cost : 0,
      'bp': type == ConsumeType.rp ? cost : 0,
      'extraCost': type.useItem,
      if (!repeatable(q, phase)) 'singleRun': true,
    };
    for (final q in data.questPhases.values) {
      final eventId = q.logicEventId ?? 0;
      final eventRates = <String, Object>{};
      for (final svt
          in q.bond > 0 && !q.isNoBattle ? svts : const <Servant>[]) {
        final values = effects(
          svt.resolveBondEventSkills(q, logicEventId: eventId),
        ).toList();
        if (values.isNotEmpty) eventRates['${svt.id}'] = values;
      }
      quests['${q.id}/${q.phase}'] = {
        'id': q.id,
        'phase': q.phase,
        'name': q.lName.cn,
        if (q.recommendLv.isNotEmpty) 'level': q.recommendLv,
        ...phaseCost(data.quests[q.id] ?? q, q.phase, q.consumeType, q.consume),
        'bond': q.bond,
        if (isFantasyTreeRecollection(q.id)) 'mashPaladin': true,
        if (q.isNoBattle) 'noBattle': true,
        'event': eventId,
        'field': q.questIndividuality,
        'eventEffects': eventRates,
        'grand': q.isUseGrandBoard,
        'grandPositions': q.grandBoardPositions.toList(),
        'grandMax': q.defaultMaxGrandServants,
        'supportPosition': q.getSupportInitDeckIndex(),
        'fixedSupport':
            q.extraDetail?.eventDeckIndex != null ||
            q.restrictions.any(
              (r) => r.restriction.type == RestrictionType.fixedSupportPosition,
            ),
        'restrictions': [
          for (final r in q.restrictions)
            {
              'type': r.restriction.type.name,
              'range': r.restriction.rangeType.name,
              'values': r.restriction.targetVals,
            },
        ],
      };
    }
    for (final d in data.questPhaseDetails.values) {
      final q = data.quests[d.questId];
      if (q == null) continue;
      final type = d.consumeType2 ?? q.consumeType;
      quests.putIfAbsent(
        '${q.id}/${d.phase}',
        () => {
          'id': q.id,
          'phase': d.phase,
          'name': q.lName.cn,
          if (d.recommendLv case final level? when level.isNotEmpty)
            'level': level,
          'bond': d.bond > 0 ? d.bond : null,
          ...phaseCost(q, d.phase, type, d.actConsume ?? q.consume),
          'event': q.logicEventId ?? 0,
          if (isFantasyTreeRecollection(q.id)) ...{
            'mashPaladin': true,
            'grand': true,
            'grandPositions': [1, 2, 3, 4, 5, 6],
            'grandMax': 5,
            'field': fantasyTreeField,
            'eventEffects': {
              '800100': [
                // Stargazer's Journey (skill 962097, function 3023).
                {
                  'team': true,
                  'rate': 200,
                  'flat': 0,
                  'field': [94000081],
                },
              ],
            },
          },
          'summaryOnly': true,
        },
      );
    }
    final allQuests = {...data.quests};
    for (final q in data.questPhases.values) {
      allQuests.putIfAbsent(q.id, () => q);
    }
    final orderedQuests = allQuests.values.toList()
      ..sort((a, b) {
        if (a.warId != b.warId) return b.warId.compareTo(a.warId);
        if (a.warId == WarId.rankup || a.warId == WarId.interlude) {
          final dateOrder = b.openedAt.compareTo(a.openedAt);
          return dateOrder == 0 ? b.id.compareTo(a.id) : dateOrder;
        }
        return Quest.compare(a, b);
      });
    final indexedPhases = <int, Set<int>>{};
    for (final q in data.questPhases.values) {
      indexedPhases.putIfAbsent(q.id, () => {}).add(q.phase);
    }
    for (final detail in data.questPhaseDetails.values) {
      indexedPhases.putIfAbsent(detail.questId, () => {}).add(detail.phase);
    }
    final questIndex = {
      'wars': {
        for (final war in data.wars.values) '${war.id}': war.lLongName.cn,
      },
      'quests': [
        for (final (order, q) in orderedQuests.indexed)
          {
            'id': q.id,
            'name': q.lName.cn,
            if (q.name != q.lName.cn) 'jp': q.name,
            'type': q.type.name,
            'war': q.warId,
            'order': order,
            if (q.logicEventId case final eventId?) 'event': eventId,
            if (q.war?.isGrandBoardWar == true) 'grandBoardWar': true,
            if (q.recommendLv.isNotEmpty) 'level': q.recommendLv,
            'phases': ({...q.phases, ...?indexedPhases[q.id]}.toList()..sort()),
            'noBattle': q.isNoBattle ? q.phases : q.phasesNoBattle,
            'cost': q.consume,
            'costType': q.consumeType.name,
            'afterClear': q.afterClear.name,
          },
      ],
    };
    final output = {
      'version': data.version.dateTime.toIso8601String().substring(0, 10),
      'rateCap': ConstData.constants.maxFriendShipUpRatio,
      'maxCost': ConstData.maxUserCost,
      'servants': [
        for (final s in svts)
          {
            'id': s.id,
            'name': s.lName.cn,
            'no': s.collectionNo,
            'classId': s.classId,
            'rarity': s.rarity,
            'cnCostumeTrait': data.mappingData.isSvtTraitRelease(
              svtCollectionNo: s.collectionNo,
              trait: Trait.hasCostume.value,
              region: Region.cn,
            ),
            'growth': s.bondGrowth,
            'variants': {
              for (final limit in {0, 1, 2, 3, 4, ...s.costume.keys})
                '$limit': {
                  'cost':
                      s.getAscended(limit, (a) => a.overwriteCost) ?? s.cost,
                  'traits': BondReleaseRules.traits(
                    s,
                    limit,
                    0,
                    BondReleaseReference.cn,
                  ),
                  if (s.costume[limit] case final costume?) ...{
                    'costumeId': costume.id,
                    'name': costume.lName.cn,
                    if (costume.costumeCollectionNo == 0) 'storyOnly': true,
                  },
                },
            },
            'eventTraits': [
              for (final add in s.traitAdd.where((add) => add.eventId != 0))
                {
                  'event': add.eventId,
                  'limit': add.limitCount,
                  'traits': add.trait,
                },
            ],
          },
      ],
      'ces': ces,
      'quests': quests.values.toList(),
    };
    File(
      '.build/standalone-bond/catalog.js',
    ).writeAsStringSync('globalThis.BOND_CATALOG = ${jsonEncode(output)};\n');
    File('.build/standalone-bond/quest-index.js').writeAsStringSync(
      'globalThis.BOND_QUEST_INDEX = ${jsonEncode(questIndex)};\n',
    );
    expect(ces.length, greaterThan(20));
    expect(allQuests.length, greaterThan(5000));
  });
}
