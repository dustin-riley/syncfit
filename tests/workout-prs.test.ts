import { describe, it, expect } from "vitest";
import { topSets, detectPRs } from "@/lib/workout-prs";

describe("topSets", () => {
  it("picks the heaviest set per lift, tie-broken by higher reps", () => {
    const tops = topSets([
      {
        name: "Squat",
        sets: [
          { weight: 200, reps: 5 },
          { weight: 225, reps: 3 },
          { weight: 225, reps: 5 }, // same weight, more reps → wins
        ],
      },
      { name: "Bench", sets: [{ weight: 135, reps: 8 }] },
    ]);
    expect(tops).toEqual([
      { exerciseName: "Squat", topWeight: 225, topReps: 5 },
      { exerciseName: "Bench", topWeight: 135, topReps: 8 },
    ]);
  });

  it("skips lifts with no sets", () => {
    expect(topSets([{ name: "Empty", sets: [] }])).toEqual([]);
  });
});

describe("detectPRs", () => {
  it("flags a strictly heavier top set than the prior best", () => {
    const prs = detectPRs(
      [{ exerciseName: "Squat", topWeight: 250, topReps: 5 }],
      new Map([["Squat", 245]])
    );
    expect(prs).toEqual([
      { exerciseName: "Squat", weight: 250, reps: 5, deltaLb: 5 },
    ]);
  });

  it("counts a first-ever performance as a PR with the full weight as delta", () => {
    const prs = detectPRs(
      [{ exerciseName: "Front squat", topWeight: 185, topReps: 3 }],
      new Map() // no prior best
    );
    expect(prs).toEqual([
      { exerciseName: "Front squat", weight: 185, reps: 3, deltaLb: 185 },
    ]);
  });

  it("does not flag a tie", () => {
    const prs = detectPRs(
      [{ exerciseName: "Squat", topWeight: 245, topReps: 5 }],
      new Map([["Squat", 245]])
    );
    expect(prs).toEqual([]);
  });

  it("never flags a bodyweight (0) top set, even with no prior best", () => {
    const prs = detectPRs(
      [{ exerciseName: "Pull-up", topWeight: 0, topReps: 12 }],
      new Map()
    );
    expect(prs).toEqual([]);
  });

  it("handles multiple lifts independently", () => {
    const prs = detectPRs(
      [
        { exerciseName: "Squat", topWeight: 250, topReps: 5 },
        { exerciseName: "Bench", topWeight: 180, topReps: 5 },
      ],
      new Map([
        ["Squat", 245],
        ["Bench", 185],
      ])
    );
    expect(prs).toEqual([
      { exerciseName: "Squat", weight: 250, reps: 5, deltaLb: 5 },
    ]);
  });
});
