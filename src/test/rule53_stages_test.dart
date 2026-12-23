// Line 53: fairness as ordered stages, not a weighted sum.
//
// The plan's own measurement is the case this file is built on: a weighted sum
// chose a month whose worst night gap was 9 because its total was smaller, and
// the staged rule chose the month whose worst gap was 2 and whose total was
// larger. That is the whole argument for stages - a total lets one doctor pay
// for another - and it is what these tests pin down.
//
// Four things are asserted:
//   1. the stages take the smaller WORST deviation, not the smaller sum;
//   2. a stage's optimum becomes a constraint on the next: equal worst gaps are
//      separated by the total, and a better total cannot buy a worse worst;
//   3. nothing below can pay for a stage above: one more unfilled cover post
//      loses however good the fairness is;
//   4. a tie is decided by the input order - the seed's order - and says so,
//      so the same seed gives the same month and nobody reads a tie as a choice.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/fairness_stages.dart';

void main() {
  test('the stages take the smaller worst deviation, not the smaller sum', () {
    // A weighted sum adds these two columns and picks the first: 9 < 14.
    const oneDoctorFarOut = MonthStageValues(largestDeviation: 9, totalDeviation: 9);
    const everyoneCloseButWider = MonthStageValues(largestDeviation: 2, totalDeviation: 14);
    final chosen = selectByStages(
        const [oneDoctorFarOut, everyoneCloseButWider], (m) => m);
    expect(chosen.chosen, everyoneCloseButWider,
        reason: 'a total lets one doctor pay for another: the month whose worst '
            'gap is 2 wins over the month whose worst is 9 even though its sum '
            'is larger');
    expect(chosen.decidedBy, FairnessStage.largestDeviation,
        reason: 'the stage that decided is recorded, so the choice can be '
            'explained rather than asserted');
  });

  test('a better total cannot buy a worse worst', () {
    const worstTwoTotalTwenty = MonthStageValues(largestDeviation: 2, totalDeviation: 20);
    const worstThreeTotalTwelve = MonthStageValues(largestDeviation: 3, totalDeviation: 12);
    final chosen = selectByStages(
        const [worstThreeTotalTwelve, worstTwoTotalTwenty], (m) => m);
    expect(chosen.chosen, worstTwoTotalTwenty);
    expect(chosen.decidedBy, FairnessStage.largestDeviation);
  });

  test('equal worst gaps are separated by the total', () {
    const sameWorstBiggerTotal = MonthStageValues(largestDeviation: 2, totalDeviation: 30);
    const sameWorstSmallerTotal = MonthStageValues(largestDeviation: 2, totalDeviation: 11);
    final chosen = selectByStages(
        const [sameWorstBiggerTotal, sameWorstSmallerTotal], (m) => m);
    expect(chosen.chosen, sameWorstSmallerTotal);
    expect(chosen.decidedBy, FairnessStage.totalDeviation,
        reason: 'the largest deviation reached its optimum and stopped deciding; '
            'the stage after it decides, and the record says which one');
  });

  test('nothing below can pay for a cover post nobody holds', () {
    const oneCoverPostOpen = MonthStageValues(
        coverUnfilled: 1, largestDeviation: 0, totalDeviation: 0);
    const coverFullButUnfair = MonthStageValues(
        coverUnfilled: 0, largestDeviation: 9, totalDeviation: 40);
    final chosen = selectByStages(
        const [oneCoverPostOpen, coverFullButUnfair], (m) => m);
    expect(chosen.chosen, coverFullButUnfair,
        reason: 'the hard set comes first: a month that fills the cover wins '
            'whatever its fairness costs, because an open post is not a fairness '
            'problem');
    expect(chosen.decidedBy, FairnessStage.hardSet);
  });

  test('a tie is the seed\'s order, and says it is a tie', () {
    const a = MonthStageValues(largestDeviation: 2, totalDeviation: 10);
    const b = MonthStageValues(largestDeviation: 2, totalDeviation: 10);
    final chosen = selectByStages(const [a, b], (m) => m);
    expect(chosen.chosenIndex, 0,
        reason: 'the first in the input order wins, which is the seed\'s order, '
            'so the same seed gives the same month');
    expect(chosen.undecided, isTrue,
        reason: 'nothing separated the candidates, and a reader must be able to '
            'tell a choice from a tie');
  });
}
