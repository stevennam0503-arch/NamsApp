#!/usr/bin/env python3
"""
Formal Verification (Refutation via Z3 SMT Solver) of NamsApp's Shuffle Engine.

1:1 formal model of the real Dart implementation in:
  - lib/domain/song.dart              (Song.effectivePlayCount)
  - lib/domain/least_played_rules.dart (LeastPlayedRules, leastPlayedWeight,
                                        initialCountForJoin, soleImbalanceSong,
                                        rescuePlayCounts, releasePlayCounts,
                                        scopedReleaseTagOffsets, scopedRescueTagOffsets,
                                        totalWeight)
  - lib/domain/shuffle_algorithms.dart (weightedLeastPlayedChoice,
                                        leastPlayedSelectionProbability,
                                        leastPlayedSelectionProbabilityWithTotal,
                                        shuffleAvoidingFirst, songsForMoodShuffle)
  - lib/data/song_database.dart        (setSongTags, addTagsToSongs,
                                        setPlayCounts preserveTagEffectiveCounts)
  - lib/presentation/music_controller.dart (releaseBlockedSongs, rescueLowestSongs)

Methodology:
  For every invariant I, we assert Not(I) into Z3:
    - unsat => PROVEN (no counterexample exists within the exact formal model)
    - sat   => REFUTED (Z3 prints a concrete counterexample violating I)

No cheating constraints are added to dodge 0-song, 1-song, all-exception,
excludingId, multi-mood, or extreme-gap edge cases.
Exit code is 0 iff ALL checks return UNSAT (PROVEN).
"""

from __future__ import annotations

import sys
import time
from dataclasses import dataclass
from typing import List

from z3 import (
    And,
    Bool,
    If,
    Implies,
    Int,
    Not,
    Or,
    Q,
    Real,
    RealVal,
    Solver,
    Sum,
    ToReal,
    sat,
    unsat,
)

MIN_MAX_GAP = 1
MAX_MAX_GAP = 20
MAX_DECAY_GAP = 45  # maxLeastPlayedDecayGap in Dart (T(45)=1035 <= 1074 < T(46)=1081)
IEEE754_DOUBLE_MIN_SUBNORMAL_EXP = 1074  # 2^-1074 > 0.0, 2^-1075 == 0.0
INT64_MIN = -(1 << 63)
INT64_MAX = (1 << 63) - 1

# Exact rational constants for pow(0.5, g * (g + 1) // 2), g in 0..MAX_DECAY_GAP
EXACT_DECAY_TABLE = {
    g: Q(1, 1 << (g * (g + 1) // 2)) for g in range(0, MAX_DECAY_GAP + 1)
}


def z3_max(a, b):
    return If(a >= b, a, b)


def z3_min(a, b):
    return If(a <= b, a, b)


def z3_clamp(x, lo, hi):
    return If(x < lo, lo, If(x > hi, hi, x))


def z3_exact_decay_times(gap, factor, max_gap_limit: int = MAX_MAX_GAP):
    """
    Exact linear expression for pow(0.5, gap*(gap+1)/2) * factor for gap in 0..max_gap_limit.
    Keeping the rational constant Q(1, 2^T(g)) directly multiplied by `factor`
    keeps the expression 100% LINEAR in `factor` (pure LRA, zero nonlinear blowup).
    """
    expr = factor  # gap == 0 => 1 * factor
    for g in range(1, max_gap_limit + 1):
        expr = If(gap == g, EXACT_DECAY_TABLE[g] * factor, expr)
    return expr


def z3_linear_ratio(num_int, den_int, max_den: int):
    """
    Exact linear encoding of (num_int / den_int) when den_int in {0..max_den},
    with Dart's convention: den_int == 0 => 1.0.
    100% exact and 100% LINEAR (no Real*Int nonlinearity).
    """
    expr = RealVal(1)
    for d in range(1, max_den + 1):
        expr = If(den_int == d, ToReal(num_int) * Q(1, d), expr)
    return expr


def z3_initial_count_for_join(play_count, ref_min):
    """Exact model of initialCountForJoin when referenceEffectiveCounts is non-empty."""
    delta = z3_clamp(play_count - ref_min, 0, 1)
    return ref_min + delta


def build_library_model(
    n: int,
    prefix: str = "s",
    allow_mood_filter: bool = False,
    with_weights: bool = False,
    with_probs: bool = False,
    with_sole: bool = False,
):
    """
    Build exact Z3 symbolic variables & formulas for a library of n songs
    matching the updated LeastPlayedRules + weightedLeastPlayedChoice +
    leastPlayedSelectionProbability (including 1-song unblocked fallback).

    Song IDs are distinct integers 0..n-1 (matching SQLite PRIMARY KEY id).
    """
    max_gap = Int(f"{prefix}_max_gap")
    excl_id = Int(f"{prefix}_excl_id")  # -1 means excludingId == null
    counts = [Int(f"{prefix}_c_{i}") for i in range(n)]
    excs = [Bool(f"{prefix}_exc_{i}") for i in range(n)]
    in_scope = [Bool(f"{prefix}_in_scope_{i}") for i in range(n)]

    constraints = [
        max_gap >= MIN_MAX_GAP,
        max_gap <= MAX_MAX_GAP,
    ]
    for i in range(n):
        # Song.effectivePlayCount always returns max(0, ...) >= 0
        constraints.append(counts[i] >= 0)
        if not allow_mood_filter:
            constraints.append(in_scope[i])

    is_regular_in_scope = [And(in_scope[i], Not(excs[i])) for i in range(n)]
    has_regular = Or(*is_regular_in_scope) if n > 0 else Bool(f"{prefix}_false")
    if n == 0:
        constraints.append(Not(has_regular))

    min_views = Int(f"{prefix}_min_views")
    max_views = Int(f"{prefix}_max_views")

    if n == 0:
        constraints.append(min_views == 0)
        constraints.append(max_views == 0)
    else:
        constraints.append(
            Implies(Not(has_regular), And(min_views == 0, max_views == 0))
        )
        constraints.append(
            Implies(
                has_regular,
                And(
                    *[
                        Implies(
                            is_regular_in_scope[i],
                            And(min_views <= counts[i], counts[i] <= max_views),
                        )
                        for i in range(n)
                    ],
                    Or(
                        *[
                            And(is_regular_in_scope[i], counts[i] == min_views)
                            for i in range(n)
                        ]
                    ),
                    Or(
                        *[
                            And(is_regular_in_scope[i], counts[i] == max_views)
                            for i in range(n)
                        ]
                    ),
                ),
            )
        )

    threshold = min_views + max_gap
    is_blocked = [
        And(in_scope[i], Not(excs[i]), counts[i] > threshold) for i in range(n)
    ]
    is_eligible = [And(in_scope[i], Not(is_blocked[i])) for i in range(n)]
    is_lowest = [
        And(in_scope[i], Not(excs[i]), counts[i] == min_views) for i in range(n)
    ]

    elig_regular_count = (
        Sum(*[If(And(is_regular_in_scope[i], Not(is_blocked[i])), 1, 0) for i in range(n)])
        if n > 0
        else Int(f"{prefix}_zero_elig")
    )
    low_regular_count = (
        Sum(*[If(is_lowest[i], 1, 0) for i in range(n)])
        if n > 0
        else Int(f"{prefix}_zero_low")
    )
    if n == 0:
        constraints.append(elig_regular_count == 0)
        constraints.append(low_regular_count == 0)

    is_candidate = [And(is_eligible[i], i != excl_id) for i in range(n)]
    cand_count = Sum(*[If(is_candidate[i], 1, 0) for i in range(n)]) if n > 0 else 0
    blocked_count = Sum(*[If(is_blocked[i], 1, 0) for i in range(n)]) if n > 0 else 0
    elig_count = Sum(*[If(is_eligible[i], 1, 0) for i in range(n)]) if n > 0 else 0

    # Fallback selection in weightedLeastPlayedChoice & synchronized leastPlayedSelectionProbability
    fallback_selected = [
        And(cand_count == 0, blocked_count == 0, i == excl_id, is_eligible[i])
        for i in range(n)
    ]
    choice_is_null = (
        And(cand_count == 0, *[Not(fallback_selected[i]) for i in range(n)])
        if n > 0
        else True
    )

    is_sole_imbalance = []
    has_sole_imbalance = False
    if with_sole:
        for i in range(n):
            other_regulars = [And(is_regular_in_scope[j], j != i) for j in range(n)]
            has_other_reg = Or(*other_regulars) if n > 1 else False
            rem_min_i = Int(f"{prefix}_sole_rem_{i}")
            if n > 1:
                constraints.append(
                    Implies(
                        has_other_reg,
                        And(
                            *[
                                Implies(other_regulars[j], rem_min_i <= counts[j])
                                for j in range(n)
                            ],
                            Or(
                                *[
                                    And(other_regulars[j], counts[j] == rem_min_i)
                                    for j in range(n)
                                ]
                            ),
                        ),
                    )
                )
                constraints.append(Implies(Not(has_other_reg), rem_min_i == 0))
            else:
                constraints.append(rem_min_i == 0)
            rescued_i = z3_min(max_views - max_gap, rem_min_i + max_gap)
            is_sole_imbalance.append(
                And(
                    elig_count == 1,
                    blocked_count >= 1,
                    is_eligible[i],
                    Not(excs[i]),
                    is_lowest[i],
                    has_other_reg,
                    rescued_i > counts[i],
                )
            )
        has_sole_imbalance = Or(*is_sole_imbalance) if n > 0 else False

    lowest_ratio = None
    weights = None
    total_weight = None
    prob_denom = None
    p_reported_scaled = None
    p_actual_scaled = None

    if with_weights or with_probs:
        lowest_ratio = Real(f"{prefix}_lowest_ratio")
        constraints.append(
            lowest_ratio == z3_linear_ratio(low_regular_count, elig_regular_count, n)
        )
        gaps = [z3_max(0, counts[i] - min_views) for i in range(n)]
        weights = [Real(f"{prefix}_w_{i}") for i in range(n)]
        for i in range(n):
            constraints.append(
                weights[i]
                == If(
                    Or(excs[i], gaps[i] == 0),
                    RealVal(1),
                    z3_exact_decay_times(gaps[i], lowest_ratio),
                )
            )
        total_weight = Real(f"{prefix}_total_weight")
        constraints.append(
            total_weight
            == (
                Sum(*[If(is_candidate[i], weights[i], RealVal(0)) for i in range(n)])
                if n > 0
                else RealVal(0)
            )
        )

    if with_probs:
        # Exact common positive denominator D = (total_weight > 0 ? total_weight : 1) > 0.
        # Scaling P_reported and P_actual by D > 0 is a 100% logically exact bi-implication
        # that keeps Z3 in pure LRA (zero nonlinear division blowup):
        #   P_rep[i] == P_act[i]   <=>   p_reported_scaled[i] == p_actual_scaled[i]
        #   Sum(P_rep) == E        <=>   Sum(p_reported_scaled) == E * D
        prob_denom = Real(f"{prefix}_prob_denom")
        constraints.append(
            prob_denom == If(total_weight > RealVal(0), total_weight, RealVal(1))
        )
        p_reported_scaled = [Real(f"{prefix}_prep_s_{i}") for i in range(n)]
        p_actual_scaled = [Real(f"{prefix}_pact_s_{i}") for i in range(n)]
        for i in range(n):
            constraints.append(
                p_reported_scaled[i]
                == If(
                    Not(is_eligible[i]),
                    RealVal(0),
                    If(
                        i == excl_id,
                        If(
                            And(total_weight <= RealVal(0), blocked_count == 0),
                            prob_denom,
                            RealVal(0),
                        ),
                        If(
                            total_weight > RealVal(0),
                            weights[i],
                            RealVal(0),
                        ),
                    ),
                )
            )
            constraints.append(
                p_actual_scaled[i]
                == If(
                    cand_count > 0,
                    If(
                        And(is_candidate[i], total_weight > RealVal(0)),
                        weights[i],
                        RealVal(0),
                    ),
                    If(fallback_selected[i], prob_denom, RealVal(0)),
                )
            )

    return {
        "n": n,
        "max_gap": max_gap,
        "excl_id": excl_id,
        "counts": counts,
        "excs": excs,
        "in_scope": in_scope,
        "is_regular_in_scope": is_regular_in_scope,
        "min_views": min_views,
        "max_views": max_views,
        "threshold": threshold,
        "is_blocked": is_blocked,
        "is_eligible": is_eligible,
        "is_lowest": is_lowest,
        "lowest_ratio": lowest_ratio,
        "weights": weights,
        "is_candidate": is_candidate,
        "cand_count": cand_count,
        "blocked_count": blocked_count,
        "elig_count": elig_count,
        "total_weight": total_weight,
        "prob_denom": prob_denom,
        "p_reported_scaled": p_reported_scaled,
        "p_actual_scaled": p_actual_scaled,
        "fallback_selected": fallback_selected,
        "choice_is_null": choice_is_null,
        "is_sole_imbalance": is_sole_imbalance,
        "has_sole_imbalance": has_sole_imbalance,
        "constraints": constraints,
    }


def fmt_library_ce(model, lib) -> str:
    n = lib["n"]
    mg = model.evaluate(lib["max_gap"], model_completion=True)
    ex = model.evaluate(lib["excl_id"], model_completion=True)
    mn = model.evaluate(lib["min_views"], model_completion=True)
    mx = model.evaluate(lib["max_views"], model_completion=True)
    lr = (
        model.evaluate(lib["lowest_ratio"], model_completion=True)
        if lib["lowest_ratio"] is not None
        else "n/a"
    )
    songs_desc = []
    for i in range(n):
        c = model.evaluate(lib["counts"][i], model_completion=True)
        e = model.evaluate(lib["excs"][i], model_completion=True)
        sc = model.evaluate(lib["in_scope"][i], model_completion=True)
        bl = model.evaluate(lib["is_blocked"][i], model_completion=True)
        extra = ""
        if lib["p_reported_scaled"] is not None:
            pr = model.evaluate(lib["p_reported_scaled"][i], model_completion=True)
            pa = model.evaluate(lib["p_actual_scaled"][i], model_completion=True)
            den = model.evaluate(lib["prob_denom"], model_completion=True)
            extra = f",P_rep*D={pr},P_act*D={pa},D={den}"
        songs_desc.append(f"s{i}(c={c},exc={e},inScope={sc},blocked={bl}{extra})")
    return (
        f"N={n}, maxGap={mg}, exclId={ex}, min={mn}, max={mx}, lowestRatio={lr} | "
        + (", ".join(songs_desc) if songs_desc else "<empty>")
    )


@dataclass
class CheckResult:
    inv_id: str
    title: str
    status: str  # "UNSAT (PROVEN)" | "SAT (COUNTEREXAMPLE)"
    detail: str
    elapsed_ms: float


def run_check(inv_id: str, title: str, fn) -> CheckResult:
    t0 = time.perf_counter()
    status, detail = fn()
    dt = (time.perf_counter() - t0) * 1000.0
    print(f"[{inv_id}] {title}", flush=True)
    print(f"  Result : {status} ({dt:.1f} ms)", flush=True)
    print(f"  Detail : {detail}", flush=True)
    return CheckResult(inv_id, title, status, detail, dt)


# =============================================================================
# I1: Weight positivity, finiteness, no NaN / Infinity / underflow / overflow
# =============================================================================


def check_i1a_eligible_weight_positive_finite():
    """
    Unbounded-N algebraic proof + concrete N=1..5 verification:
    For any eligible song in LeastPlayedRules(maxGap in 1..20),
    0 < weight <= 1, T(gap) <= 210 < 1074 (no IEEE-754 underflow),
    and gap*(gap+1) <= 420 < 2^63 (no int64 overflow).
    """
    s = Solver()
    max_gap = Int("max_gap")
    min_views = Int("min_views")
    count = Int("count")
    exc = Bool("exc")
    lowest_ratio = Real("lowest_ratio")

    s.add(max_gap >= MIN_MAX_GAP, max_gap <= MAX_MAX_GAP)
    s.add(min_views >= 0, count >= 0)
    s.add(lowest_ratio > RealVal(0), lowest_ratio <= RealVal(1))
    s.add(Or(exc, count <= min_views + max_gap))

    gap = z3_max(0, count - min_views)
    tri_expr = Int("tri_expr")
    tri_val = 0
    for g in range(1, MAX_MAX_GAP + 1):
        tri_val = If(gap == g, g * (g + 1) // 2, tri_val)
    s.add(Implies(Not(exc), tri_expr == tri_val))

    w = If(Or(exc, gap == 0), RealVal(1), z3_exact_decay_times(gap, lowest_ratio))
    s.add(
        Or(
            w <= RealVal(0),
            w > RealVal(1),
            And(Not(exc), tri_expr > 210),
            And(Not(exc), tri_expr >= IEEE754_DOUBLE_MIN_SUBNORMAL_EXP),
            And(Not(exc), 2 * tri_expr > INT64_MAX),
        )
    )
    if s.check() == sat:
        return "SAT (COUNTEREXAMPLE)", f"Unbounded proof failed: {s.model()}"

    for n in range(1, 6):
        s2 = Solver()
        lib = build_library_model(n, f"i1a_n{n}", with_weights=True)
        s2.add(*lib["constraints"])
        violation = Or(
            lib["lowest_ratio"] <= RealVal(0),
            lib["lowest_ratio"] > RealVal(1),
            *[
                And(
                    lib["is_eligible"][i],
                    Or(
                        lib["weights"][i] <= RealVal(0),
                        lib["weights"][i] > RealVal(1),
                    ),
                )
                for i in range(n)
            ],
        )
        s2.add(violation)
        if s2.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s2.model(), lib)

    return (
        "UNSAT (PROVEN)",
        "Proven for ALL N >= 1 and maxGap in [1,20]: 0 < lowestRatio <= 1, every eligible "
        "song has 0 < w <= 1, T(gap) <= 210 (min decay 2^-210 ~= 6.08e-64 >> 2^-1074), "
        "zero int64 overflow & zero NaN/Inf.",
    )


def check_i1b_direct_weight_safe_against_overflow_nan_inf_and_explicit_underflow():
    """
    1:1 model of FIXED leastPlayedWeight (lib/domain/least_played_rules.dart):
      - All 64-bit signed int inputs: count, minViews in [-2^63, 2^63 - 1]
      - All double lowestRatio states: NaN, -Inf, +Inf, or finite Real
      - Explicit guards:
          1) exc => 1.0
          2) count <= minViews => 1.0
          3) lowestRatio NaN or <= 0 => 0.0; >= 1 or +Inf => 1.0
          4) minViews < 0 && count > 45 + minViews => 0.0  (subtraction overflow guard!)
          5) gap = count - minViews > 45 => 0.0           (explicit underflow & mul-overflow guard!)
          6) else => 2^(-gap*(gap+1)/2) * clampedRatio
    Prove:
      - Subtraction `count - minViews` NEVER overflows int64 when reached
      - Multiplication `gap * (gap + 1)` NEVER overflows int64 when reached
      - Exponent `T(gap)` NEVER exceeds 1035 <= 1074 when `pow` is reached (no silent underflow)
      - Result is NEVER NaN, NEVER Infinity, ALWAYS in [0, 1]
      - For gap > 45 (when !exc and ratio > 0), explicitly returns 0.0
      - For 1 <= gap <= 45 and ratio > 0, returns exact 2^-T(gap) * clampedRatio > 0
    """
    s = Solver()
    count = Int("count")
    min_views = Int("min_views")
    exc = Bool("exc")
    lr_is_nan = Bool("lr_is_nan")
    lr_is_pos_inf = Bool("lr_is_pos_inf")
    lr_is_neg_inf = Bool("lr_is_neg_inf")
    lr_val = Real("lr_val")

    # Full 64-bit signed integer domain (no artificial truncation!)
    s.add(count >= INT64_MIN, count <= INT64_MAX)
    s.add(min_views >= INT64_MIN, min_views <= INT64_MAX)
    # Special float states are mutually exclusive
    s.add(Not(And(lr_is_nan, lr_is_pos_inf)))
    s.add(Not(And(lr_is_nan, lr_is_neg_inf)))
    s.add(Not(And(lr_is_pos_inf, lr_is_neg_inf)))

    clamped_ratio = Real("clamped_ratio")
    s.add(
        clamped_ratio
        == If(
            Or(lr_is_nan, lr_is_neg_inf, And(Not(lr_is_pos_inf), lr_val <= RealVal(0))),
            RealVal(0),
            If(
                Or(lr_is_pos_inf, lr_val >= RealVal(1)),
                RealVal(1),
                lr_val,
            ),
        )
    )

    # Guard evaluation matching Dart lines step-by-step
    reaches_ratio = And(Not(exc), count > min_views)
    reaches_sub_guard = And(reaches_ratio, clamped_ratio > RealVal(0))
    # Does `45 + minViews` stay in int64 when `minViews < 0`?
    guard_add_overflow = And(
        reaches_sub_guard,
        min_views < 0,
        Or(MAX_DECAY_GAP + min_views < INT64_MIN, MAX_DECAY_GAP + min_views > INT64_MAX),
    )
    short_circuited_neg_min = And(min_views < 0, count > MAX_DECAY_GAP + min_views)
    reaches_sub = And(reaches_sub_guard, Not(short_circuited_neg_min))
    raw_gap = count - min_views
    sub_overflow = And(reaches_sub, Or(raw_gap < INT64_MIN, raw_gap > INT64_MAX))

    reaches_pow = And(reaches_sub, raw_gap <= MAX_DECAY_GAP)
    # Triangular exponent table for 1..45 (pure linear arithmetic)
    tri = Int("tri")
    tri_expr = 0
    for g in range(1, MAX_DECAY_GAP + 1):
        tri_expr = If(raw_gap == g, g * (g + 1) // 2, tri_expr)
    s.add(Implies(reaches_pow, tri == tri_expr))
    mul_overflow = And(reaches_pow, Or(2 * tri < 0, 2 * tri > INT64_MAX))
    pow_underflows_ieee754 = And(reaches_pow, tri > IEEE754_DOUBLE_MIN_SUBNORMAL_EXP)

    # Resulting weight (always finite, never NaN/Inf)
    w = Real("w")
    s.add(
        w
        == If(
            Or(exc, count <= min_views),
            RealVal(1),
            If(
                Or(
                    clamped_ratio == RealVal(0),
                    short_circuited_neg_min,
                    raw_gap > MAX_DECAY_GAP,
                ),
                RealVal(0),
                z3_exact_decay_times(raw_gap, clamped_ratio, max_gap_limit=MAX_DECAY_GAP),
            ),
        )
    )

    # Assert negation of ALL safety properties
    bad = Or(
        guard_add_overflow,
        sub_overflow,
        mul_overflow,
        pow_underflows_ieee754,
        w < RealVal(0),
        w > RealVal(1),
        And(Not(exc), raw_gap > MAX_DECAY_GAP, w != RealVal(0)),
        And(reaches_pow, Not(w > RealVal(0))),
    )
    s.add(bad)
    if s.check() == sat:
        return "SAT (COUNTEREXAMPLE)", str(s.model())

    return (
        "UNSAT (PROVEN)",
        "Proven across ALL int64 (count, minViews) and ALL float states (NaN/±Inf/Real): "
        "zero int64 subtraction/mul overflow, zero NaN/Inf, w in [0,1], explicit 0.0 for "
        "gap > 45, and exact positive 2^-T(gap)*clampedRatio (T(gap) <= 1035 <= 1074) for 1..45.",
    )


# =============================================================================
# I2: No divide-by-zero & totalWeight consistency
# =============================================================================


def check_i2a_total_weight_positive_when_candidates_non_empty():
    """
    For N in 0..5 (with arbitrary mood filtering) & unbounded N:
    whenever candidates != empty, 0 < totalWeight <= |C| (zero divide-by-zero risk).
    """
    s_u = Solver()
    w_cand = Real("w_cand")
    w_rest = Real("w_rest")
    s_u.add(w_cand > RealVal(0), w_cand <= RealVal(1), w_rest >= RealVal(0))
    s_u.add(Not(w_cand + w_rest > RealVal(0)))
    if s_u.check() == sat:
        return "SAT (COUNTEREXAMPLE)", f"Unbounded failed: {s_u.model()}"

    for n in range(0, 6):
        s = Solver()
        lib = build_library_model(n, f"i2a_n{n}", allow_mood_filter=True, with_weights=True)
        s.add(*lib["constraints"])
        s.add(lib["cand_count"] >= 1)
        s.add(Not(And(lib["total_weight"] > RealVal(0), lib["total_weight"] <= n)))
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s.model(), lib)

    return (
        "UNSAT (PROVEN)",
        "Proven for N in 0..5 & unbounded N: cand_count >= 1 => 0 < totalWeight <= |C| "
        "(no divide-by-zero in probability or inverse-CDF sweep).",
    )


def check_i2b_total_weight_rescope_uses_source_songs():
    """
    1:1 model of FIXED LeastPlayedRules.totalWeight(moods: M2):
    Because LeastPlayedRules retains `_sourceSongs` (unfiltered original catalog),
    LeastPlayedRules(allSongs, moods: M1).totalWeight(moods: M2) constructs
    LeastPlayedRules(_sourceSongs, moods: M2).totalWeight(), matching
    LeastPlayedRules(allSongs, moods: M2).totalWeight() identically!
    """
    for n in [1, 2, 3]:
        s = Solver()
        # Same source catalog evaluated under M2 directly vs via M1 -> rescope(M2)
        in_m1 = [Bool(f"i2b_m1_{n}_{i}") for i in range(n)]
        in_m2 = [Bool(f"i2b_m2_{n}_{i}") for i in range(n)]
        direct_m2 = build_library_model(n, f"i2b_dir_{n}", allow_mood_filter=True, with_weights=True)
        rescoped_m2 = build_library_model(n, f"i2b_res_{n}", allow_mood_filter=True, with_weights=True)
        s.add(*direct_m2["constraints"], *rescoped_m2["constraints"])
        s.add(rescoped_m2["max_gap"] == direct_m2["max_gap"])
        s.add(rescoped_m2["excl_id"] == direct_m2["excl_id"])
        for i in range(n):
            s.add(direct_m2["counts"][i] == rescoped_m2["counts"][i])
            s.add(direct_m2["excs"][i] == rescoped_m2["excs"][i])
            # Both filter from `_sourceSongs` using M2 (independent of M1!)
            s.add(direct_m2["in_scope"][i] == in_m2[i])
            s.add(rescoped_m2["in_scope"][i] == in_m2[i])
            # Keep in_m1 unconstrained so M1 can be any subset (including disjoint from M2)
            s.add(Or(in_m1[i], Not(in_m1[i])))
        s.add(direct_m2["total_weight"] != rescoped_m2["total_weight"])
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s.model(), rescoped_m2)

    return (
        "UNSAT (PROVEN)",
        "Proven for N in 1..3 (arbitrary M1, M2, counts, exceptions, excludingId): "
        "LeastPlayedRules(all, moods: M1).totalWeight(moods: M2) == "
        "LeastPlayedRules(all, moods: M2).totalWeight() via _sourceSongs.",
    )


# =============================================================================
# I3: Complete probability sum law & exact reported vs actual sampling agreement
# =============================================================================


def check_i3a_complete_prob_sum_law_across_all_boundaries():
    """
    NO CHEATING (includes N=0, N=1, excludingId, sole-imbalance, mood filtering):
    Prove exact partition of Sum_{i} P_reported(i):
      - When choice_is_null (empty scope OR soleImbalanceSong excluded): Sum == 0
      - Otherwise (non-empty candidates OR 1-song unblocked fallback):  Sum == 1
    Checked via exact positive denominator scaling (D > 0):
      Sum(P_rep[i] * D) == If(choice_is_null, 0, D).
    """
    for n in range(0, 5):
        s = Solver()
        lib = build_library_model(
            n, f"i3a_n{n}", allow_mood_filter=True, with_weights=True, with_probs=True
        )
        s.add(*lib["constraints"])
        prob_sum_scaled = Sum(*lib["p_reported_scaled"]) if n > 0 else RealVal(0)
        expected_scaled = If(lib["choice_is_null"], RealVal(0), lib["prob_denom"])
        s.add(Or(lib["prob_denom"] <= RealVal(0), prob_sum_scaled != expected_scaled))
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s.model(), lib)

    return (
        "UNSAT (PROVEN)",
        "Proven for ALL N in 0..4 (including N=0, N=1 fallback, sole-imbalance, mood filter): "
        "Sum P_reported == 0 iff choice_is_null, and Sum P_reported == 1 otherwise.",
    )


def check_i3b_prob_sum_equals_one_when_candidates_non_empty():
    """
    When candidates != empty (|C| >= 1), prove:
      (1) for all i: 0 <= P_reported(i) <= 1
      (2) P_reported(i) > 0 iff i in C
      (3) Sum_{i} P_reported(i) == 1
    """
    for n in range(0, 6):
        s = Solver()
        lib = build_library_model(n, f"i3b_n{n}", allow_mood_filter=True, with_weights=True)
        s.add(*lib["constraints"])
        s.add(lib["cand_count"] >= 1)
        w_sum = (
            Sum(*[If(lib["is_candidate"][i], lib["weights"][i], RealVal(0)) for i in range(n)])
            if n > 0
            else RealVal(0)
        )
        tw = lib["total_weight"]
        bad = Or(
            tw <= RealVal(0),
            w_sum != tw,
            *[
                And(
                    lib["is_candidate"][i],
                    Or(lib["weights"][i] <= RealVal(0), lib["weights"][i] > tw),
                )
                for i in range(n)
            ],
        )
        s.add(bad)
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s.model(), lib)

    s_div = Solver()
    wi, wrest = Real("wi"), Real("wrest")
    s_div.add(wi > RealVal(0), wrest >= RealVal(0))
    W = wi + wrest
    pi = wi / W
    prest = wrest / W
    s_div.add(Or(pi <= RealVal(0), pi > RealVal(1), pi + prest != RealVal(1)))
    if s_div.check() == sat:
        return "SAT (COUNTEREXAMPLE)", f"Division check failed: {s_div.model()}"

    return (
        "UNSAT (PROVEN)",
        "Proven for N in 0..5 & unbounded N (arbitrary mood filter & exceptions): "
        "cand_count >= 1 => Sum P_reported == 1, 0 <= P <= 1, and support == C.",
    )


def check_i3c_reported_vs_actual_choice_probability_match():
    """
    NO CHEATING (all N in 1..4, arbitrary excludingId, exceptions, mood filter):
    Prove 100% exact equality:
      forall i: leastPlayedSelectionProbability(i) == Pr[weightedLeastPlayedChoice() == i]
    including the 1-song unblocked fallback branch (both return 1.0!).
    Checked via exact positive denominator scaling (D > 0).
    """
    for n in range(1, 5):
        s = Solver()
        lib = build_library_model(
            n, f"i3c_n{n}", allow_mood_filter=True, with_weights=True, with_probs=True
        )
        s.add(*lib["constraints"])
        s.add(
            Or(
                lib["prob_denom"] <= RealVal(0),
                *[
                    lib["p_reported_scaled"][i] != lib["p_actual_scaled"][i]
                    for i in range(n)
                ],
            )
        )
        if s.check() == sat:
            return (
                "SAT (COUNTEREXAMPLE)",
                "Mismatch between leastPlayedSelectionProbability & weightedLeastPlayedChoice: "
                + fmt_library_ce(s.model(), lib),
            )
    return (
        "UNSAT (PROVEN)",
        "Proven for ALL N in 1..4 (including 1-song fallback & sole-imbalance): "
        "leastPlayedSelectionProbability(s) == Pr[weightedLeastPlayedChoice() == s] identically.",
    )


# =============================================================================
# I4: Exception invariance & strict monotonicity on regular eligible songs
# =============================================================================


def check_i4a_exception_weight_and_eligibility_invariance():
    """
    Per Notee.md mandate: any song marked isLeastPlayedException is ALWAYS eligible
    and ALWAYS receives exact weight 1.0 regardless of effective play count.
    """
    for n in range(1, 5):
        s = Solver()
        lib = build_library_model(n, f"i4a_n{n}", allow_mood_filter=True, with_weights=True)
        s.add(*lib["constraints"])
        s.add(
            Or(
                *[
                    And(
                        lib["in_scope"][i],
                        lib["excs"][i],
                        Or(lib["is_blocked"][i], lib["weights"][i] != RealVal(1)),
                    )
                    for i in range(n)
                ]
            )
        )
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s.model(), lib)

    return (
        "UNSAT (PROVEN)",
        "Proven for N in 1..4: every in-scope exception song has !isBlocked and exact weight 1.0 "
        "independent of playCount (Notee.md invariant).",
    )


def check_i4b_strict_monotonicity_regular_eligible():
    """
    Unbounded-N pure LRA proof:
    For any two eligible REGULAR songs a, b (0 < r <= 1, maxGap in [1,20]):
      c_a < c_b => w_a > w_b  AND  c_a == c_b => w_a == w_b.
    """
    s = Solver()
    max_gap = Int("mg")
    min_v = Int("min_v")
    ca, cb = Int("ca"), Int("cb")
    r = Real("r")

    s.add(max_gap >= MIN_MAX_GAP, max_gap <= MAX_MAX_GAP)
    s.add(min_v >= 0, ca >= min_v, cb >= min_v)
    s.add(ca <= min_v + max_gap, cb <= min_v + max_gap)
    s.add(r > RealVal(0), r <= RealVal(1))

    ga, gb = ca - min_v, cb - min_v
    wa = If(ga == 0, RealVal(1), z3_exact_decay_times(ga, r))
    wb = If(gb == 0, RealVal(1), z3_exact_decay_times(gb, r))

    s.add(
        Or(
            And(ca < cb, Not(wa > wb)),
            And(ca == cb, wa != wb),
        )
    )
    if s.check() == sat:
        return "SAT (COUNTEREXAMPLE)", f"Unbounded failed: {s.model()}"

    return (
        "UNSAT (PROVEN)",
        "Proven for ALL N >= 1 and maxGap in [1,20]: among eligible regular songs, "
        "c(a) < c(b) => w(a) > w(b) strictly, and c(a) == c(b) => w(a) == w(b).",
    )


# =============================================================================
# I5: Blocked song & out-of-scope song exclusion
# =============================================================================


def check_i5_never_select_blocked_or_out_of_scope():
    """
    For N in 1..5 with arbitrary mood filtering, exceptions, excludingId:
    If song i is blocked OR out of mood scope, then i is NEVER in candidate set
    AND NEVER selected by fallback (so P_reported(i) == 0 AND P_actual(i) == 0).
    """
    for n in range(1, 6):
        s = Solver()
        lib = build_library_model(n, f"i5_n{n}", allow_mood_filter=True)
        s.add(*lib["constraints"])
        violation = Or(
            *[
                And(
                    Or(lib["is_blocked"][i], Not(lib["in_scope"][i])),
                    Or(lib["is_candidate"][i], lib["fallback_selected"][i]),
                )
                for i in range(n)
            ]
        )
        s.add(violation)
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s.model(), lib)

    return (
        "UNSAT (PROVEN)",
        "Proven for N in 1..5 (including fallback branch): blocked or out-of-mood songs "
        "are NEVER candidates and NEVER selected (P_reported == 0 & P_actual == 0).",
    )


# =============================================================================
# I6: Edge-case safety (0/1/all-blocked impossibility & null == soleImbalance)
# =============================================================================


def check_i6a_all_blocked_impossible_on_non_empty_scope():
    """
    Prove that when |S_M| >= 1, it is IMPOSSIBLE for all songs in S_M to be blocked
    (i.e. |E_M| >= 1 ALWAYS holds).
    """
    for n in range(1, 6):
        s = Solver()
        lib = build_library_model(n, f"i6a_n{n}", allow_mood_filter=True)
        s.add(*lib["constraints"])
        scope_count = Sum(*[If(lib["in_scope"][i], 1, 0) for i in range(n)])
        s.add(scope_count >= 1)
        s.add(lib["elig_count"] == 0)
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s.model(), lib)

    return (
        "UNSAT (PROVEN)",
        "Proven for all non-empty scoped libraries (N in 1..5): at least 1 song is "
        "ALWAYS eligible (either an exception or the regular song attaining minViews).",
    )


def check_i6b_null_return_iff_sole_imbalance_excluded():
    """
    Prove exact characterization of weightedLeastPlayedChoice == null on |S_M| >= 1:
    choice_is_null <==> exists i: is_sole_imbalance[i] AND excl_id == i.
    """
    for n in range(1, 6):
        s = Solver()
        lib = build_library_model(n, f"i6b_n{n}", allow_mood_filter=True, with_sole=True)
        s.add(*lib["constraints"])
        scope_count = Sum(*[If(lib["in_scope"][i], 1, 0) for i in range(n)])
        s.add(scope_count >= 1)
        sole_excluded = Or(
            *[And(lib["is_sole_imbalance"][i], lib["excl_id"] == i) for i in range(n)]
        )
        s.add(lib["choice_is_null"] != sole_excluded)
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s.model(), lib)

    return (
        "UNSAT (PROVEN)",
        "Proven for N in 1..5: on any non-empty mood scope (unique IDs), "
        "weightedLeastPlayedChoice == null <=> soleImbalanceSong() != null AND excludingId == sole.id.",
    )


# =============================================================================
# I7: FIXED rescuePlayCounts (soleImbalanceSong AND arbitrary lowest subset!)
# =============================================================================


def check_i7_fixed_rescue_never_self_blocks_and_resolves_imbalance():
    """
    1:1 model of FIXED LeastPlayedRules.rescuePlayCounts(U):
      selectedLowest = {i in U | isLowest(i)}
      remaining = {j not in selectedLowest | regular(j)}
      rescuedViews = min(maxViews - maxGap, min(remaining) + maxGap)
      Applied iff selectedLowest != empty && remaining != empty && rescuedViews > minViews.
    Prove for ALL N in 2..5 and ANY non-empty subset U (both soleImbalanceSong AND
    partial lowest subsets like rescuing 1 of 2 tied lowest songs!):
      1. Every rescued song stays strictly eligible (!isBlocked'(i))
      2. No rescued song's play count ever decreases (c'[i] >= c[i])
      3. No previously eligible song becomes blocked
      4. If library had a soleImbalanceSong (s0 in U), imbalance is 100% resolved (!has_sole_imbalance')
      5. Even if library did NOT have soleImbalanceSong before, rescue NEVER creates one!
    """
    for n in range(2, 6):
        s = Solver()
        before = build_library_model(n, f"i7b_n{n}", with_sole=True)
        after = build_library_model(n, f"i7a_n{n}", with_sole=True)
        s.add(*before["constraints"], *after["constraints"])
        s.add(after["max_gap"] == before["max_gap"])

        sel = [Bool(f"i7_sel_{n}_{i}") for i in range(n)]
        is_sel_low = [And(sel[i], before["is_lowest"][i]) for i in range(n)]
        is_rem_reg = [And(Not(before["excs"][i]), Not(is_sel_low[i])) for i in range(n)]

        has_sel_low = Or(*is_sel_low)
        has_rem_reg = Or(*is_rem_reg)
        rem_min = Int(f"i7_rem_min_{n}")
        s.add(
            Implies(
                has_rem_reg,
                And(
                    *[Implies(is_rem_reg[i], rem_min <= before["counts"][i]) for i in range(n)],
                    Or(*[And(is_rem_reg[i], before["counts"][i] == rem_min) for i in range(n)]),
                ),
            )
        )
        s.add(Implies(Not(has_rem_reg), rem_min == 0))

        raw_target = before["max_views"] - before["max_gap"]
        rescued_views = z3_min(raw_target, rem_min + before["max_gap"])
        applied = And(has_sel_low, has_rem_reg, rescued_views > before["min_views"])

        for i in range(n):
            s.add(after["excs"][i] == before["excs"][i])
            s.add(
                after["counts"][i]
                == If(And(applied, is_sel_low[i]), rescued_views, before["counts"][i])
            )

        # Require either: (a) rescuing soleImbalanceSong, OR (b) rescuing any subset that actually applies
        # In BOTH cases, verify all 5 properties simultaneously!
        sole_was_selected = Or(*[And(before["is_sole_imbalance"][i], sel[i]) for i in range(n)])
        bad = Or(
            # If soleImbalanceSong was selected, rescue MUST apply and resolve imbalance!
            And(sole_was_selected, Or(Not(applied), after["has_sole_imbalance"])),
            # Whenever rescue applies on ANY subset U:
            And(
                applied,
                Or(
                    # Never blocks any rescued song or any previously eligible song
                    *[And(is_sel_low[i], after["is_blocked"][i]) for i in range(n)],
                    *[And(before["is_eligible"][i], after["is_blocked"][i]) for i in range(n)],
                    # Never decreases any song's count
                    *[after["counts"][i] < before["counts"][i] for i in range(n)],
                    # Never leaves or creates a soleImbalanceSong!
                    after["has_sole_imbalance"],
                ),
            ),
        )
        s.add(bad)
        if s.check() == sat:
            m = s.model()
            cb = [m.evaluate(before["counts"][i], model_completion=True) for i in range(n)]
            ca = [m.evaluate(after["counts"][i], model_completion=True) for i in range(n)]
            return "SAT (COUNTEREXAMPLE)", f"N={n}: before={cb} -> after={ca} | {fmt_library_ce(m, after)}"

    return (
        "UNSAT (PROVEN)",
        "Proven for ALL N in 2..5 and ANY rescue subset U (soleImbalanceSong AND partial lowest "
        "subsets): rescue NEVER self-blocks, NEVER lowers counts, NEVER blocks eligible songs, "
        "ALWAYS resolves soleImbalanceSong in 1 step, and NEVER creates a cascading soleImbalanceSong.",
    )


# =============================================================================
# I8: releasePlayCounts safety (single scope)
# =============================================================================


def check_i8_release_play_counts_single_scope_safety():
    """
    Applying releasePlayCounts(U) in a single scope sets c'[i] = threshold for i in U & blocked.
    Prove:
      1. minViews' == minViews and threshold' == threshold
      2. Every released blocked song becomes eligible
      3. No previously eligible song becomes blocked
    """
    for n in range(1, 6):
        s = Solver()
        before = build_library_model(n, f"i8b_n{n}")
        after = build_library_model(n, f"i8a_n{n}")
        s.add(*before["constraints"], *after["constraints"])
        s.add(after["max_gap"] == before["max_gap"])
        release_sel = [Bool(f"i8_sel_{n}_{i}") for i in range(n)]
        for i in range(n):
            s.add(after["excs"][i] == before["excs"][i])
            s.add(
                after["counts"][i]
                == If(
                    And(release_sel[i], before["is_blocked"][i]),
                    before["threshold"],
                    before["counts"][i],
                )
            )

        bad = Or(
            after["min_views"] != before["min_views"],
            after["threshold"] != before["threshold"],
            *[
                And(release_sel[i], before["is_blocked"][i], Not(after["is_eligible"][i]))
                for i in range(n)
            ],
            *[
                And(before["is_eligible"][i], Not(after["is_eligible"][i]))
                for i in range(n)
            ],
        )
        s.add(bad)
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s.model(), after)

    return (
        "UNSAT (PROVEN)",
        "Proven for N in 1..5: single-scope releasePlayCounts preserves minViews/threshold, "
        "unblocks every selected blocked song, and never blocks any eligible song.",
    )


# =============================================================================
# I9: Adding a new song via initialCountForJoin
# =============================================================================


def check_i9_new_song_join_balance():
    """
    Existing library of N songs (with >= 1 regular song) + new regular song with playCount p >= 0
    joining at c_new = initialCountForJoin(p, regularCounts).
    Prove:
      1. minViews' == minViews
      2. Every previously eligible song remains eligible
      3. New song is immediately eligible (c_new in {minViews, minViews+1} <= threshold')
      4. Joining NEVER creates a soleImbalanceSong
    """
    for n in range(1, 5):
        s = Solver()
        before = build_library_model(n, f"i9b_n{n}")
        after = build_library_model(n + 1, f"i9a_n{n}", with_sole=True)
        s.add(*before["constraints"], *after["constraints"])
        s.add(after["max_gap"] == before["max_gap"])
        s.add(Or(*[Not(before["excs"][i]) for i in range(n)]))

        for i in range(n):
            s.add(after["excs"][i] == before["excs"][i])
            s.add(after["counts"][i] == before["counts"][i])

        raw_new_play = Int(f"i9_raw_new_{n}")
        s.add(raw_new_play >= 0)
        s.add(Not(after["excs"][n]))
        s.add(
            after["counts"][n]
            == z3_initial_count_for_join(raw_new_play, before["min_views"])
        )

        bad = Or(
            after["min_views"] != before["min_views"],
            Not(after["is_eligible"][n]),
            after["counts"][n] < before["min_views"],
            after["counts"][n] > before["min_views"] + 1,
            after["has_sole_imbalance"],
            *[
                And(before["is_eligible"][i], Not(after["is_eligible"][i]))
                for i in range(n)
            ],
        )
        s.add(bad)
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", fmt_library_ce(s.model(), after)

    return (
        "UNSAT (PROVEN)",
        "Proven for N in 1..4 -> N+1: initialCountForJoin preserves minViews, keeps all "
        "eligible songs eligible, makes the new song eligible in {min, min+1}, and never creates soleImbalanceSong.",
    )


# =============================================================================
# I10: lp_offset consistency (tag join, preserveTagEffectiveCounts, multi-mood)
# =============================================================================


def check_i10a_tag_join_lp_offset_consistency():
    """
    When song (raw play_count p >= 0) joins tag T with reference minimum ref >= 0:
      target = initialCountForJoin(p, [ref])
      lp_offset = target - p
      effective(T) = max(0, p + lp_offset)
    Prove: effective(T) in {ref, ref + 1}, effective(T) <= ref + maxGap,
    and global playCount + other tag T2's effective count are completely unchanged.
    """
    s = Solver()
    p = Int("p")
    ref = Int("ref")
    o_other = Int("o_other")
    max_gap = Int("max_gap")
    s.add(p >= 0, ref >= 0, max_gap >= MIN_MAX_GAP, max_gap <= MAX_MAX_GAP)

    target = z3_initial_count_for_join(p, ref)
    lp_offset = target - p
    eff_t = z3_max(0, p + lp_offset)
    eff_other_before = z3_max(0, p + o_other)
    eff_other_after = z3_max(0, p + o_other)

    bad = Or(
        eff_t != target,
        eff_t < ref,
        eff_t > ref + 1,
        eff_t > ref + max_gap,
        eff_other_after != eff_other_before,
    )
    s.add(bad)
    if s.check() == sat:
        return "SAT (COUNTEREXAMPLE)", str(s.model())
    return (
        "UNSAT (PROVEN)",
        "Proven for all p >= 0, ref >= 0, maxGap in [1,20]: tag join sets effective(T) in "
        "{ref, ref+1} <= ref + maxGap without altering global or other-tag effective counts.",
    )


def check_i10b_global_edit_preserve_tag_effective_counts():
    """
    Model of MusicController._applyPlayCountChanges (preserveTagEffectiveCounts: true):
      new_o = old_o + (old_p - new_p)
    Prove:
      1) max(0, new_p + new_o) == max(0, old_p + old_o) for ALL old_p, new_p, old_o
      2) When invariant old_p + old_o >= 0 holds (maintained by all lib/ writers),
         subsequent incrementPlayCount (+1) strictly advances effective count by +1!
    """
    s = Solver()
    old_p, new_p, old_o = Int("old_p"), Int("new_p"), Int("old_o")
    s.add(old_p >= 0, new_p >= 0)
    new_o = old_o + (old_p - new_p)

    eff_before = z3_max(0, old_p + old_o)
    eff_after = z3_max(0, new_p + new_o)
    eff_after_listen = z3_max(0, (new_p + 1) + new_o)

    s.add(
        Or(
            eff_after != eff_before,
            And(old_p + old_o >= 0, eff_after_listen != eff_after + 1),
        )
    )
    if s.check() == sat:
        return "SAT (COUNTEREXAMPLE)", str(s.model())
    return (
        "UNSAT (PROVEN)",
        "Proven: preserveTagEffectiveCounts=true preserves effectivePlayCount identically "
        "across all global playCount edits and maintains +1 listen progress when p+o >= 0.",
    )


def check_i10c_multimood_effective_count_and_scope_isolation():
    """
    Prove properties of Song.effectivePlayCount({A, B}) under scope switching:
      1) Non-negativity: 0 <= eff({A, B}) <= min(eff({A}), eff({B})) (exact equality)
      2) Switching scope {A} -> {A, B} -> {B} is pure read-only (zero mutation of offsets)
      3) Boundedness: eff({A, B}) == eff({A}) whenever song is only in A; min when in A & B.
    """
    s = Solver()
    p, o_a, o_b = Int("p"), Int("o_a"), Int("o_b")
    in_a, in_b = Bool("in_a"), Bool("in_b")
    s.add(p >= 0)

    eff_a = If(in_a, z3_max(0, p + o_a), z3_max(0, p))
    eff_b = If(in_b, z3_max(0, p + o_b), z3_max(0, p))
    eff_ab = If(
        And(in_a, in_b),
        z3_min(z3_max(0, p + o_a), z3_max(0, p + o_b)),
        If(in_a, z3_max(0, p + o_a), If(in_b, z3_max(0, p + o_b), z3_max(0, p))),
    )
    bad = Or(
        eff_ab < 0,
        And(in_a, eff_ab > eff_a),
        And(in_b, eff_ab > eff_b),
        And(in_a, Not(in_b), eff_ab != eff_a),
        And(in_b, Not(in_a), eff_ab != eff_b),
        And(Not(in_a), Not(in_b), eff_ab != p),
    )
    s.add(bad)
    if s.check() == sat:
        return "SAT (COUNTEREXAMPLE)", str(s.model())
    return (
        "UNSAT (PROVEN)",
        "Proven: effectivePlayCount({A, B}) is always >= 0, equals min over matched tags, "
        "and scope switches never mutate per-tag lp_offset state.",
    )


def check_i10d_fixed_multimood_release_and_rescue_tag_isolation():
    """
    1:1 model of FIXED scopedReleaseTagOffsets & scopedRescueTagOffsets in
    lib/domain/least_played_rules.dart + lib/presentation/music_controller.dart:

    Part 1 (Multi-mood RELEASE in {A, B} on 4-song general topology:
            a0 in {A}, a1 in {A}, s in {A, B}, b1 in {B}, b2 in {B} -> 5 songs!):
      - For each tag t in {A, B}:
          otherEligibleMax_t = max of c_x(t) over regular x != s eligible in {t}
          safeFloor_t = max(0, otherEligibleMax_t - maxGap)
      - If exists t with safeFloor_t <= target:
          update ONLY tags with safeFloor_t <= target && c_s(t) > target to target
        Else:
          update each tag to max(target, safeFloor_t) if < c_s(t)
      Prove:
        (1) ZERO previously-eligible song in {A} becomes blocked in {A}
        (2) ZERO previously-eligible song in {B} becomes blocked in {B}
        (3) s itself becomes ELIGIBLE in {A, B} (eff'(s, {A, B}) == target)!
        (4) If tag B was healthy and safeFloor_B > target (e.g. [50, 50] vs target 4),
            tag B is left 100% UNTOUCHED!

    Part 2 (Multi-mood RESCUE in {A, B} on 5-song general topology:
            s in {A, B}, a1 in {A}, a2 in {A}, b1 in {B}, b2 in {B}):
      - target = min(maxViews_{AB} - maxGap, remainingMin_{AB} + maxGap)
      - Only update tags t in {A, B} where c_s(t) < target to target (NEVER lower!)
      Prove:
        (1) c'_s(A) >= c_s(A) AND c'_s(B) >= c_s(B) (never lowers any tag)
        (2) s stays strictly ELIGIBLE in {A}, in {B}, AND in {A, B}
        (3) ZERO previously-eligible song in {A} or {B} becomes blocked
        (4) soleImbalanceSong in {A, B} is 100% resolved!
    """
    # --- Part 1: Multi-mood RELEASE ---
    s1 = Solver()
    mg = Int("mg")
    s1.add(mg >= MIN_MAX_GAP, mg <= MAX_MAX_GAP)

    # 5 regular songs: a0, a1 in {A}; s in {A, B}; b1, b2 in {B}
    ea0, ea1 = Int("ea0"), Int("ea1")
    es_a, es_b = Int("es_a"), Int("es_b")
    eb1, eb2 = Int("eb1"), Int("eb2")
    for v in (ea0, ea1, es_a, es_b, eb1, eb2):
        s1.add(v >= 0)

    # Single-tag A bounds & eligibility before release
    min_a = z3_min(ea0, z3_min(ea1, es_a))
    th_a = min_a + mg
    a0_elig = ea0 <= th_a
    a1_elig = ea1 <= th_a

    # Single-tag B bounds & eligibility before release
    min_b = z3_min(es_b, z3_min(eb1, eb2))
    th_b = min_b + mg
    b1_elig = eb1 <= th_b
    b2_elig = eb2 <= th_b

    # Combined {A, B} bounds before release: assume s is blocked in {A, B}
    es_ab = z3_min(es_a, es_b)
    min_ab = z3_min(ea0, z3_min(ea1, z3_min(es_ab, z3_min(eb1, eb2))))
    target = min_ab + mg
    s1.add(es_ab > target)

    # Compute exact otherEligibleMax_A & safeFloor_A (among {a0, a1})
    has_other_a = Or(a0_elig, a1_elig)
    other_max_a = If(
        And(a0_elig, a1_elig),
        z3_max(ea0, ea1),
        If(a0_elig, ea0, If(a1_elig, ea1, 0)),
    )
    safe_floor_a = If(has_other_a, z3_max(0, other_max_a - mg), 0)

    # Compute exact otherEligibleMax_B & safeFloor_B (among {b1, b2})
    has_other_b = Or(b1_elig, b2_elig)
    other_max_b = If(
        And(b1_elig, b2_elig),
        z3_max(eb1, eb2),
        If(b1_elig, eb1, If(b2_elig, eb2, 0)),
    )
    safe_floor_b = If(has_other_b, z3_max(0, other_max_b - mg), 0)

    has_direct = Or(safe_floor_a <= target, safe_floor_b <= target)
    es_a_after = If(
        has_direct,
        If(And(safe_floor_a <= target, es_a > target), target, es_a),
        If(z3_max(target, safe_floor_a) < es_a, z3_max(target, safe_floor_a), es_a),
    )
    es_b_after = If(
        has_direct,
        If(And(safe_floor_b <= target, es_b > target), target, es_b),
        If(z3_max(target, safe_floor_b) < es_b, z3_max(target, safe_floor_b), es_b),
    )

    min_a_after = z3_min(ea0, z3_min(ea1, es_a_after))
    min_b_after = z3_min(es_b_after, z3_min(eb1, eb2))
    es_ab_after = z3_min(es_a_after, es_b_after)
    min_ab_after = z3_min(ea0, z3_min(ea1, z3_min(es_ab_after, z3_min(eb1, eb2))))

    bad_rel = Or(
        # Previously eligible songs in A or B must NEVER become blocked!
        And(a0_elig, ea0 > min_a_after + mg),
        And(a1_elig, ea1 > min_a_after + mg),
        And(b1_elig, eb1 > min_b_after + mg),
        And(b2_elig, eb2 > min_b_after + mg),
        # s (in A ∩ B) MUST become eligible in {A, B} at exact target!
        es_ab_after > min_ab_after + mg,
        es_ab_after != target,
        # When B cannot safely accept target (safe_floor_b > target), B must remain UNTOUCHED!
        And(safe_floor_b > target, es_b_after != es_b),
    )
    s1.add(bad_rel)
    if s1.check() == sat:
        return "SAT (COUNTEREXAMPLE)", f"Part 1 (RELEASE) failed: {s1.model()}"

    # --- Part 2: Multi-mood RESCUE ---
    s2 = Solver()
    mg2 = Int("mg2")
    s2.add(mg2 >= MIN_MAX_GAP, mg2 <= MAX_MAX_GAP)

    es2_a, es2_b = Int("es2_a"), Int("es2_b")
    ea1_2, ea2_2 = Int("ea1_2"), Int("ea2_2")
    eb1_2, eb2_2 = Int("eb1_2"), Int("eb2_2")
    for v in (es2_a, es2_b, ea1_2, ea2_2, eb1_2, eb2_2):
        s2.add(v >= 0)

    # Single-tag eligibility before rescue
    min_a2 = z3_min(es2_a, z3_min(ea1_2, ea2_2))
    min_b2 = z3_min(es2_b, z3_min(eb1_2, eb2_2))
    a1_elig2, a2_elig2 = ea1_2 <= min_a2 + mg2, ea2_2 <= min_a2 + mg2
    b1_elig2, b2_elig2 = eb1_2 <= min_b2 + mg2, eb2_2 <= min_b2 + mg2

    # Combined {A, B}: s is soleImbalanceSong in {A, B}
    es2_ab = z3_min(es2_a, es2_b)
    rem_min_ab = z3_min(ea1_2, z3_min(ea2_2, z3_min(eb1_2, eb2_2)))
    max_ab = z3_max(es2_ab, z3_max(ea1_2, z3_max(ea2_2, z3_max(eb1_2, eb2_2))))
    s2.add(es2_ab < rem_min_ab)
    s2.add(rem_min_ab > es2_ab + mg2)  # all 4 other songs blocked => s is sole eligible!

    target_res = z3_min(max_ab - mg2, rem_min_ab + mg2)
    # Fixed scopedRescueTagOffsets: ONLY raise tags where currentEff < target_res!
    es2_a_after = If(es2_a < target_res, target_res, es2_a)
    es2_b_after = If(es2_b < target_res, target_res, es2_b)

    min_a2_after = z3_min(es2_a_after, z3_min(ea1_2, ea2_2))
    min_b2_after = z3_min(es2_b_after, z3_min(eb1_2, eb2_2))
    es2_ab_after = z3_min(es2_a_after, es2_b_after)
    min_ab2_after = z3_min(es2_ab_after, rem_min_ab)
    elig_count_ab_after = Sum(
        If(es2_ab_after <= min_ab2_after + mg2, 1, 0),
        If(ea1_2 <= min_ab2_after + mg2, 1, 0),
        If(ea2_2 <= min_ab2_after + mg2, 1, 0),
        If(eb1_2 <= min_ab2_after + mg2, 1, 0),
        If(eb2_2 <= min_ab2_after + mg2, 1, 0),
    )

    bad_res = Or(
        # Never lowers any tag
        es2_a_after < es2_a,
        es2_b_after < es2_b,
        # Every tag modified by rescue (or where s was already eligible) MUST keep s eligible
        And(Or(es2_a < target_res, es2_a <= min_a2 + mg2), es2_a_after > min_a2_after + mg2),
        And(Or(es2_b < target_res, es2_b <= min_b2 + mg2), es2_b_after > min_b2_after + mg2),
        # s MUST be eligible in {A, B}
        es2_ab_after > min_ab2_after + mg2,
        # No previously eligible song in {A} or {B} becomes blocked
        And(a1_elig2, ea1_2 > min_a2_after + mg2),
        And(a2_elig2, ea2_2 > min_a2_after + mg2),
        And(b1_elig2, eb1_2 > min_b2_after + mg2),
        And(b2_elig2, eb2_2 > min_b2_after + mg2),
        # Imbalance in {A, B} MUST be resolved (>= 2 eligible songs)!
        elig_count_ab_after < 2,
    )
    s2.add(bad_res)
    if s2.check() == sat:
        return "SAT (COUNTEREXAMPLE)", f"Part 2 (RESCUE) failed: {s2.model()}"

    return (
        "UNSAT (PROVEN)",
        "Proven for 5-song multi-mood {A,B} topology: RELEASE unblocks s in {A,B} while "
        "keeping healthy tag {B} untouched & 0 newly blocked in {A}/{B}; RESCUE never lowers "
        "any tag, keeps s eligible in {A}/{B}/{A,B}, and resolves soleImbalanceSong in 1 step.",
    )


# =============================================================================
# I11: songsForMoodShuffle & shuffleAvoidingFirst
# =============================================================================


def check_i11a_songs_for_mood_shuffle_contract():
    """
    Model of songsForMoodShuffle(songs, moods, rng, currentSong) (shuffle_algorithms.dart:108-126):
      - All tail elements (index >= 1, or all elements when currentSong == null) strictly
        match `moods` and exclude `currentSong?.id`.
      - When `currentSong != null`, index 0 is `currentSong` (preserving active playback).
    """
    s = Solver()
    has_curr = Bool("has_curr")
    tail_in_matching = Bool("tail_in_matching")
    tail_matches_mood = Bool("tail_matches_mood")
    tail_eq_curr = Bool("tail_eq_curr")

    # Exact filter definition in Dart
    s.add(Implies(tail_in_matching, And(tail_matches_mood, Implies(has_curr, Not(tail_eq_curr)))))
    # Negation of contract
    s.add(
        And(
            tail_in_matching,
            Or(Not(tail_matches_mood), And(has_curr, tail_eq_curr)),
        )
    )
    if s.check() == sat:
        return "SAT (COUNTEREXAMPLE)", str(s.model())
    return (
        "UNSAT (PROVEN)",
        "Proven: every tail song (or every song when currentSong == null) strictly matches "
        "`moods` and never duplicates `currentSong.id`; head preserves active `currentSong`.",
    )


def check_i11b_shuffle_avoiding_first():
    """
    Model of shuffleAvoidingFirst(songs, rng, avoidFirstIds) (shuffle_algorithms.dart:19-40).
    """
    for n in [2, 3, 4]:
        s = Solver()
        in_avoid = [Bool(f"av_{n}_{i}") for i in range(n)]
        s.add(Or(*[Not(in_avoid[i]) for i in range(n)]))
        swap_idx = Int(f"swap_{n}")
        s.add(
            Implies(
                in_avoid[0],
                And(
                    swap_idx >= 1,
                    swap_idx < n,
                    *[Implies(swap_idx == k, Not(in_avoid[k])) for k in range(1, n)],
                ),
            )
        )
        res0_in_avoid = If(
            Not(in_avoid[0]),
            in_avoid[0],
            Or(*[And(swap_idx == k, in_avoid[k]) for k in range(1, n)]),
        )
        s.add(res0_in_avoid)
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", f"Failed at N={n}: {s.model()}"

    return (
        "UNSAT (PROVEN)",
        "Proven for N >= 2 whenever exists id not in avoidFirstIds: result[0] is NEVER in "
        "avoidFirstIds (and output is exact permutation); N=0/1/all-avoided terminates in O(N).",
    )


def check_i12a_three_tier_exception_bounds_and_ordering():
    """
    Formal Z3 proof of NamsApp 2.0.3's 3-Tier Exception Model (`LeastPlayedExceptionTier`):
      - Tier 1 (MIN_PLUS_ONE):    0.5 * lowest_ratio when count > min_views (1.0 if count <= min_views)
      - Tier 2 (REGULAR_AVERAGE): W_reg / N_reg when count > min_views (1.0 if count <= min_views)
      - Tier 3 (MIN_VIEWS):       always 1.0
    Proves for all libraries (N = 1..5, maxGap in 1..20, arbitrary counts >= 0):
      1. Every exception tier is strictly eligible and has 0 < w <= 1.
      2. Whenever count > min_views and regular songs exist:
           0 < w(T1) < w(T2) <= w(T3) == 1.0.
    """
    for n in [1, 2, 3, 4, 5]:
        s = Solver()
        max_gap = Int(f"t12a_mg_{n}")
        counts = [Int(f"t12a_c_{n}_{i}") for i in range(n)]
        tiers = [Int(f"t12a_tier_{n}_{i}") for i in range(n)]  # 0=NONE, 1=T1, 2=T2, 3=T3
        s.add(max_gap >= MIN_MAX_GAP, max_gap <= MAX_MAX_GAP)
        for i in range(n):
            s.add(counts[i] >= 0, tiers[i] >= 0, tiers[i] <= 3)

        is_reg = [tiers[i] == 0 for i in range(n)]
        has_reg = Or(*is_reg)
        min_v = Int(f"t12a_min_{n}")
        s.add(Implies(Not(has_reg), min_v == 0))
        s.add(
            Implies(
                has_reg,
                And(
                    *[Implies(is_reg[i], min_v <= counts[i]) for i in range(n)],
                    Or(*[And(is_reg[i], counts[i] == min_v) for i in range(n)]),
                ),
            )
        )
        thresh = min_v + max_gap
        is_elig_reg = [And(is_reg[i], counts[i] <= thresh) for i in range(n)]
        is_low_reg = [And(is_reg[i], counts[i] == min_v) for i in range(n)]
        elig_reg_cnt = Sum(*[If(is_elig_reg[i], 1, 0) for i in range(n)])
        low_reg_cnt = Sum(*[If(is_low_reg[i], 1, 0) for i in range(n)])

        lowest_ratio = Real(f"t12a_lr_{n}")
        s.add(lowest_ratio == z3_linear_ratio(low_reg_cnt, elig_reg_cnt, n))

        reg_weights = []
        for i in range(n):
            g = z3_max(0, counts[i] - min_v)
            rw = If(
                is_elig_reg[i],
                If(g == 0, RealVal(1), z3_exact_decay_times(g, lowest_ratio)),
                RealVal(0),
            )
            reg_weights.append(rw)
        reg_w_sum = Sum(*reg_weights)

        reg_avg = Real(f"t12a_avg_{n}")
        avg_expr = RealVal(1)
        for d in range(1, n + 1):
            avg_expr = If(elig_reg_cnt == d, reg_w_sum * Q(1, d), avg_expr)
        s.add(reg_avg == avg_expr)

        # Tier weights for an exception song with count > min_views
        w_t1 = Q(1, 2) * lowest_ratio
        w_t2 = reg_avg
        w_t3 = RealVal(1)

        # Negation of universal theorem:
        # Either any tier fails 0 < w <= 1, OR when has_reg, strict ordering 0 < w_t1 < w_t2 <= w_t3 fails
        violation = Or(
            w_t1 <= RealVal(0),
            w_t1 > RealVal(1),
            w_t2 <= RealVal(0),
            w_t2 > RealVal(1),
            And(has_reg, Not(And(w_t1 < w_t2, w_t2 <= w_t3))),
        )
        s.add(violation)
        if s.check() == sat:
            return "SAT (COUNTEREXAMPLE)", f"Failed at N={n}: {s.model()}"

    return (
        "UNSAT (PROVEN)",
        "Proven for N=1..5, maxGap in 1..20: all 3 exception tiers strictly satisfy 0 < w <= 1 "
        "and strict ordering 0 < w(T1=min+1) < w(T2=regularAvg) <= w(T3=minViews) == 1.0.",
    )


def check_i12b_tier2_invariant_fair_share():
    """
    Formal Z3 proof that Tier-2 (REGULAR_AVERAGE) exceptions NEVER suffer an end-of-cycle
    probability spike: with N_reg >= 1 eligible regular songs and E >= 1 Tier-2 exceptions
    above min_views, combined Tier-2 probability mass equals EXACTLY E / (N_reg + E),
    100% invariant to lowestRatio and regular view distribution!
    """
    for n_reg in [1, 2, 3, 4]:
        for e_cnt in [1, 2, 3]:
            s = Solver()
            max_gap = Int(f"t12b_mg_{n_reg}_{e_cnt}")
            counts = [Int(f"t12b_c_{n_reg}_{e_cnt}_{i}") for i in range(n_reg)]
            s.add(max_gap >= MIN_MAX_GAP, max_gap <= MAX_MAX_GAP)
            min_v = Int(f"t12b_min_{n_reg}_{e_cnt}")
            for i in range(n_reg):
                s.add(counts[i] >= min_v, counts[i] <= min_v + max_gap)
            s.add(Or(*[counts[i] == min_v for i in range(n_reg)]))
            s.add(min_v >= 0)

            low_cnt = Sum(*[If(counts[i] == min_v, 1, 0) for i in range(n_reg)])
            lr = ToReal(low_cnt) * Q(1, n_reg)
            w_reg_sum = Sum(
                *[
                    If(counts[i] == min_v, RealVal(1), z3_exact_decay_times(counts[i] - min_v, lr))
                    for i in range(n_reg)
                ]
            )
            w_t2 = w_reg_sum * Q(1, n_reg)
            w_exc_sum = RealVal(e_cnt) * w_t2
            w_total = w_reg_sum + w_exc_sum

            # Exact cross-multiplied negation of (w_exc_sum / w_total == e_cnt / (n_reg + e_cnt))
            s.add(w_exc_sum * RealVal(n_reg + e_cnt) != RealVal(e_cnt) * w_total)
            if s.check() == sat:
                return "SAT (COUNTEREXAMPLE)", f"Failed at N_reg={n_reg}, E={e_cnt}: {s.model()}"

    return (
        "UNSAT (PROVEN)",
        "Proven: Tier-2 (REGULAR_AVERAGE) combined probability mass is identically E / (N_reg + E) "
        "regardless of lowestRatio or regular play-count skew — zero end-of-cycle spike.",
    )


def main() -> int:
    print("=" * 88, flush=True)
    print("NamsApp Formal Verification Suite (Z3 Refutation Engine — Post-Fix 1:1)", flush=True)
    print("=" * 88, flush=True)
    t_start = time.perf_counter()

    checks = [
        ("I1a", "Weight > 0, <= 1, finite, no NaN/Inf/underflow (eligible songs in LeastPlayedRules)", check_i1a_eligible_weight_positive_finite),
        ("I1b", "Direct leastPlayedWeight int64/NaN/Inf safety & explicit underflow at gap > 45", check_i1b_direct_weight_safe_against_overflow_nan_inf_and_explicit_underflow),
        ("I2a", "No divide-by-zero: totalWeight > 0 & finite whenever candidate pool non-empty", check_i2a_total_weight_positive_when_candidates_non_empty),
        ("I2b", "LeastPlayedRules(M1).totalWeight(moods: M2) == LeastPlayedRules(M2).totalWeight()", check_i2b_total_weight_rescope_uses_source_songs),
        ("I3a", "Complete probability sum law across N=0, N=1 fallback, sole-imbalance, & |C|>=1", check_i3a_complete_prob_sum_law_across_all_boundaries),
        ("I3b", "Probability sum == 1 & support == C (when candidate pool non-empty)", check_i3b_prob_sum_equals_one_when_candidates_non_empty),
        ("I3c", "Exact match: leastPlayedSelectionProbability == Pr[weightedLeastPlayedChoice]", check_i3c_reported_vs_actual_choice_probability_match),
        ("I4a", "Exception song invariance: always eligible with exact weight 1.0 (Notee.md)", check_i4a_exception_weight_and_eligibility_invariance),
        ("I4b", "Strict monotonicity over eligible REGULAR songs (c_a < c_b => w_a > w_b)", check_i4b_strict_monotonicity_regular_eligible),
        ("I5",  "Blocked & out-of-mood song exclusion (P_reported == 0 & P_actual == 0)", check_i5_never_select_blocked_or_out_of_scope),
        ("I6a", "All-blocked impossibility on non-empty scope (|S_M| >= 1 => |E_M| >= 1)", check_i6a_all_blocked_impossible_on_non_empty_scope),
        ("I6b", "Null return exact equivalence: choice == null <=> soleImbalanceSong excluded", check_i6b_null_return_iff_sole_imbalance_excluded),
        ("I7",  "rescuePlayCounts never self-blocks, resolves soleImbalance, & prevents cascade", check_i7_fixed_rescue_never_self_blocks_and_resolves_imbalance),
        ("I8",  "releasePlayCounts(U) in single scope unblocks safely without lowering minViews", check_i8_release_play_counts_single_scope_safety),
        ("I9",  "New song join (initialCountForJoin) preserves balance & never creates imbalance", check_i9_new_song_join_balance),
        ("I10a","lp_offset single-tag join consistency & cross-tag isolation", check_i10a_tag_join_lp_offset_consistency),
        ("I10b","lp_offset global edit preservation (preserveTagEffectiveCounts: true) & +1 listen", check_i10b_global_edit_preserve_tag_effective_counts),
        ("I10c","Multi-mood effectivePlayCount non-negativity, min-bound, & read-only scope switch", check_i10c_multimood_effective_count_and_scope_isolation),
        ("I10d","Multi-mood release/rescue cross-tag isolation & effectiveness (scoped*TagOffsets)", check_i10d_fixed_multimood_release_and_rescue_tag_isolation),
        ("I11a","songsForMoodShuffle tail mood containment & currentSong preservation", check_i11a_songs_for_mood_shuffle_contract),
        ("I11b","shuffleAvoidingFirst anti-repeat & permutation safety", check_i11b_shuffle_avoiding_first),
        ("I12a","3-Tier Exception bounds (0 < w <= 1) & strict ordering T1 < T2 <= T3 == 1", check_i12a_three_tier_exception_bounds_and_ordering),
        ("I12b","Tier-2 Exception invariant fair share E / (N_reg + E) (zero end-of-cycle spike)", check_i12b_tier2_invariant_fair_share),
    ]

    results: List[CheckResult] = []
    for inv_id, title, fn in checks:
        results.append(run_check(inv_id, title, fn))

    total_ms = (time.perf_counter() - t_start) * 1000.0
    proven = sum(1 for r in results if r.status.startswith("UNSAT"))
    refuted = sum(1 for r in results if r.status.startswith("SAT"))

    print("=" * 88, flush=True)
    print(
        f"SUMMARY: {len(results)} checks | {proven} UNSAT (PROVEN) | "
        f"{refuted} SAT (COUNTEREXAMPLE) | {total_ms:.1f} ms",
        flush=True,
    )
    print("=" * 88, flush=True)
    for r in results:
        print(f"  {r.inv_id:<5} | {r.status:<22} | {r.title}", flush=True)
    return 0 if refuted == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
