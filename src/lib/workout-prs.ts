// Pure PR detection for submitted workouts. No DB, no HTTP — unit-tested
// offline. The DB loader that supplies prior bests is workout-bests.ts.

export type LoggedExerciseLike = {
  name: string;
  sets: { weight: number; reps: number }[];
};

export type SubmittedLiftTop = {
  exerciseName: string;
  topWeight: number;
  topReps: number;
};

export type PRResult = {
  exerciseName: string;
  weight: number;
  reps: number;
  deltaLb: number;
};

/** Heaviest set per lift (tie-break: higher reps). Lifts with no sets drop out. */
export function topSets(exercises: LoggedExerciseLike[]): SubmittedLiftTop[] {
  const out: SubmittedLiftTop[] = [];
  for (const ex of exercises) {
    let top: { weight: number; reps: number } | null = null;
    for (const s of ex.sets) {
      if (
        !top ||
        s.weight > top.weight ||
        (s.weight === top.weight && s.reps > top.reps)
      ) {
        top = s;
      }
    }
    if (top) {
      out.push({
        exerciseName: ex.name,
        topWeight: top.weight,
        topReps: top.reps,
      });
    }
  }
  return out;
}

/**
 * A lift PRs iff its top set is non-zero AND strictly heavier than the prior
 * best for that exercise name. A first-ever performance (no prior best, treated
 * as 0) is a PR with delta equal to the full top weight. Bodyweight (0) never PRs.
 */
export function detectPRs(
  lifts: SubmittedLiftTop[],
  bests: Map<string, number>
): PRResult[] {
  const out: PRResult[] = [];
  for (const lift of lifts) {
    if (lift.topWeight <= 0) continue;
    const prior = bests.get(lift.exerciseName) ?? 0;
    if (lift.topWeight > prior) {
      out.push({
        exerciseName: lift.exerciseName,
        weight: lift.topWeight,
        reps: lift.topReps,
        deltaLb: lift.topWeight - prior,
      });
    }
  }
  return out;
}
