# Live Workout — Web API Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the two backend endpoints the iOS Live Workout feature needs — `POST /api/log` (submit a finished strength workout, return server-detected PRs) and `GET /api/exercises` (the picker's exercise-name list) — both on the device-token bearer auth model.

**Architecture:** Thin route handlers delegate to testable libs (the established `plan-week-handler.ts` shape: route wires injectable deps, lib holds logic). The submit path **reuses** `logStrengthWorkout` (the existing atomic txDb workout+sets writer with `contentHash` dedup); PR detection is a new pure lib computed before the insert. Pure compute stays importable by offline Vitest; DB loaders live in their own files.

**Tech Stack:** Next.js 16 route handlers, Zod, Drizzle (neon-http `db` + neon-serverless `txDb`), Vitest (unit + integration).

**This is the prerequisite plan — build and merge it before the iOS plan**, which integrates against these endpoints.

---

### Task 1: Add `workoutId` to `LogResult` and populate it

The handler must return the created workout's id (and resolve an existing id on a dedup hit so retries are idempotent). `logStrengthWorkout` currently returns only `added/skipped`.

**Files:**
- Modify: `src/lib/manual-log.ts`

- [ ] **Step 1: Add `workoutId` to the `LogResult` type**

In `src/lib/manual-log.ts`, change the `LogResult` type (around line 109) to:

```ts
export type LogResult = {
  ok: boolean;
  added: number;
  skipped: number;
  fieldErrors?: Record<string, string>;
  error?: string;
  workoutId?: string;
};
```

- [ ] **Step 2: Capture the inserted id and resolve it on dedup**

Replace the body of `logStrengthWorkout` from the `const { txDb } = await import("@/db/tx");` line through the final `return inserted ? … : …;` (currently lines ~132-164) with:

```ts
  const { txDb } = await import("@/db/tx");
  const { workout, workoutSet } = await import("@/db/schema");
  const hash = strengthContentHash(input);

  const insertedId = await txDb.transaction(async (tx) => {
    const [row] = await tx
      .insert(workout)
      .values({
        userId,
        performedAt: input.performedAt,
        title: input.title.trim() || "Workout",
        source: "manual",
        contentHash: hash,
      })
      .onConflictDoNothing({ target: [workout.userId, workout.contentHash] })
      .returning();
    if (!row) return null; // duplicate: nothing inserted
    await tx.insert(workoutSet).values(
      input.sets.map((s, i) => ({
        workoutId: row.id,
        userId,
        exerciseName: s.exerciseName.trim(),
        equipment: null,
        setNumber: s.setNumber,
        seq: i,
        weight: String(s.weight),
        reps: s.reps,
      }))
    );
    return row.id as string;
  });

  if (insertedId) {
    return { ok: true, added: 1, skipped: 0, workoutId: insertedId };
  }

  // Dedup hit — resolve the existing workout's id so callers (e.g. /api/log)
  // can return it for an idempotent retry.
  const { db } = await import("@/db");
  const { and, eq } = await import("drizzle-orm");
  const [existing] = await db
    .select({ id: workout.id })
    .from(workout)
    .where(and(eq(workout.userId, userId), eq(workout.contentHash, hash)))
    .limit(1);
  return { ok: true, added: 0, skipped: 1, workoutId: existing?.id };
```

- [ ] **Step 3: Type-check**

Run: `npx tsc --noEmit`
Expected: no errors.

- [ ] **Step 4: Confirm offline unit tests still pass**

Run: `npm test`
Expected: PASS (these tests exercise pure helpers only; the dynamic-import body is untouched by them).

- [ ] **Step 5: Commit**

```bash
git add src/lib/manual-log.ts
git commit -m "feat(log): return workoutId from logStrengthWorkout (insert + dedup lookup)"
```

---

### Task 2: PR detection (pure lib)

**Files:**
- Create: `src/lib/workout-prs.ts`
- Test: `tests/workout-prs.test.ts`

- [ ] **Step 1: Write the failing tests**

Create `tests/workout-prs.test.ts`:

```ts
import { describe, it, expect } from "vitest";
import { topSets, detectPRs } from "@/lib/workout-prs";

describe("topSets", () => {
  it("picks the heaviest set per lift, tie-broken by higher reps", () => {
    const tops = topSets([
      { name: "Squat", sets: [
        { weight: 200, reps: 5 },
        { weight: 225, reps: 3 },
        { weight: 225, reps: 5 }, // same weight, more reps → wins
      ] },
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
      new Map([["Squat", 245], ["Bench", 185]])
    );
    expect(prs).toEqual([
      { exerciseName: "Squat", weight: 250, reps: 5, deltaLb: 5 },
    ]);
  });
});
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `npx vitest run tests/workout-prs.test.ts`
Expected: FAIL — `Cannot find module '@/lib/workout-prs'`.

- [ ] **Step 3: Implement the lib**

Create `src/lib/workout-prs.ts`:

```ts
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
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `npx vitest run tests/workout-prs.test.ts`
Expected: PASS (all cases).

- [ ] **Step 5: Commit**

```bash
git add src/lib/workout-prs.ts tests/workout-prs.test.ts
git commit -m "feat(log): pure PR detection (topSets + detectPRs)"
```

---

### Task 3: Submit handler lib

**Files:**
- Create: `src/lib/workout-log-handler.ts`
- Test: `tests/workout-log-handler.test.ts`

- [ ] **Step 1: Write the failing tests**

Create `tests/workout-log-handler.test.ts`:

```ts
import { describe, it, expect, vi } from "vitest";
import { handleWorkoutLog } from "@/lib/workout-log-handler";

function req(body: unknown, auth = true): Request {
  return new Request("http://test.local/api/log", {
    method: "POST",
    headers: auth ? { authorization: "Bearer t" } : {},
    body: JSON.stringify(body),
  });
}

const validBody = {
  planDayOfWeek: 3,
  title: "Heavy lifts",
  startedAt: "2026-05-30T15:00:00.000Z",
  submittedAt: "2026-05-30T16:00:00.000Z",
  exercises: [
    { name: "Squat", category: null, sets: [{ weight: 250, reps: 5 }] },
  ],
};

const okAuth = async () => ({ userId: "u1" });
const noAuth = async () => null;

it("401 when auth fails", async () => {
  const resp = await handleWorkoutLog(req(validBody, false), {
    auth: noAuth,
    persist: vi.fn(),
    loadBests: vi.fn(),
  });
  expect(resp.status).toBe(401);
});

it("400 on malformed payload", async () => {
  const resp = await handleWorkoutLog(req({ title: "" }), {
    auth: okAuth,
    persist: vi.fn(),
    loadBests: vi.fn(),
  });
  expect(resp.status).toBe(400);
});

it("201 with PRs on a new workout", async () => {
  const persist = vi.fn(async () => ({
    ok: true,
    added: 1,
    skipped: 0,
    workoutId: "w1",
  }));
  const loadBests = vi.fn(async () => new Map([["Squat", 245]]));
  const resp = await handleWorkoutLog(req(validBody), {
    auth: okAuth,
    persist,
    loadBests,
  });
  expect(resp.status).toBe(201);
  const json = await resp.json();
  expect(json.id).toBe("w1");
  expect(json.prs).toEqual([
    { exerciseName: "Squat", weight: 250, reps: 5, deltaLb: 5 },
  ]);
  // persist received sequenced, flattened sets with performedAt = startedAt
  expect(persist).toHaveBeenCalledWith("u1", {
    performedAt: new Date("2026-05-30T15:00:00.000Z"),
    title: "Heavy lifts",
    sets: [{ exerciseName: "Squat", weight: 250, reps: 5, setNumber: 1 }],
  });
});

it("200 with empty PRs on a dedup hit", async () => {
  const resp = await handleWorkoutLog(req(validBody), {
    auth: okAuth,
    persist: async () => ({ ok: true, added: 0, skipped: 1, workoutId: "w-existing" }),
    loadBests: async () => new Map(),
  });
  expect(resp.status).toBe(200);
  const json = await resp.json();
  expect(json).toEqual({ id: "w-existing", prs: [] });
});

it("500 when persist returns no workoutId", async () => {
  const resp = await handleWorkoutLog(req(validBody), {
    auth: okAuth,
    persist: async () => ({ ok: false, added: 0, skipped: 0 }),
    loadBests: async () => new Map(),
  });
  expect(resp.status).toBe(500);
});
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `npx vitest run tests/workout-log-handler.test.ts`
Expected: FAIL — `Cannot find module '@/lib/workout-log-handler'`.

- [ ] **Step 3: Implement the handler**

Create `src/lib/workout-log-handler.ts`:

```ts
import { NextResponse } from "next/server";
import { z } from "zod";
import { sequenceStrengthSets } from "@/lib/manual-log";
import { topSets, detectPRs, type PRResult } from "@/lib/workout-prs";

const LoggedSet = z.object({
  weight: z.number().finite().min(0),
  reps: z.number().int().min(1),
});
const LoggedExercise = z.object({
  name: z.string().trim().min(1),
  category: z.string().nullable().optional(),
  sets: z.array(LoggedSet).min(1),
});
export const WorkoutLogSchema = z.object({
  planDayOfWeek: z.number().int().min(0).max(6).nullable().optional(),
  title: z.string().trim().min(1),
  startedAt: z.string().datetime(),
  submittedAt: z.string().datetime(),
  exercises: z.array(LoggedExercise).min(1),
});
export type WorkoutLogInput = z.infer<typeof WorkoutLogSchema>;

export type WorkoutLogAuth = (
  req: Request
) => Promise<{ userId: string } | null>;

export type WorkoutPersistInput = {
  performedAt: Date;
  title: string;
  sets: {
    exerciseName: string;
    weight: number;
    reps: number;
    setNumber: number;
  }[];
};
export type WorkoutPersist = (
  userId: string,
  input: WorkoutPersistInput
) => Promise<{
  ok: boolean;
  added: number;
  skipped: number;
  workoutId?: string;
  error?: string;
}>;
export type LoadBests = (
  userId: string,
  names: string[]
) => Promise<Map<string, number>>;

export async function handleWorkoutLog(
  req: Request,
  deps: { auth: WorkoutLogAuth; persist: WorkoutPersist; loadBests: LoadBests }
): Promise<NextResponse> {
  const session = await deps.auth(req);
  if (!session) return new NextResponse(null, { status: 401 });

  let json: unknown;
  try {
    json = await req.json();
  } catch {
    return NextResponse.json({ error: "invalid_payload" }, { status: 400 });
  }
  const parsed = WorkoutLogSchema.safeParse(json);
  if (!parsed.success) {
    return NextResponse.json({ error: "invalid_payload" }, { status: 400 });
  }
  const body = parsed.data;

  try {
    const tops = topSets(body.exercises);
    const names = [...new Set(body.exercises.map((e) => e.name.trim()))];
    const bests = await deps.loadBests(session.userId, names);

    const raw = body.exercises.flatMap((ex) =>
      ex.sets.map((s) => ({
        exerciseName: ex.name.trim(),
        weight: s.weight,
        reps: s.reps,
      }))
    );

    const res = await deps.persist(session.userId, {
      performedAt: new Date(body.startedAt),
      title: body.title,
      sets: sequenceStrengthSets(raw),
    });

    if (!res.ok || !res.workoutId) {
      return NextResponse.json(
        { error: "couldn't save workout" },
        { status: 500 }
      );
    }

    // PRs only for a newly inserted workout; a dedup hit reports none.
    const prs: PRResult[] = res.added > 0 ? detectPRs(tops, bests) : [];
    return NextResponse.json(
      { id: res.workoutId, prs },
      { status: res.added > 0 ? 201 : 200 }
    );
  } catch (e) {
    console.error("workout-log handler failed", e);
    return NextResponse.json(
      { error: "couldn't save workout" },
      { status: 500 }
    );
  }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `npx vitest run tests/workout-log-handler.test.ts`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add src/lib/workout-log-handler.ts tests/workout-log-handler.test.ts
git commit -m "feat(log): POST /api/log handler lib (zod + PR wiring + dedup)"
```

---

### Task 4: Bests loader (DB)

This touches `@/db`, so it lives in its own file and is covered by integration tests (not offline units).

**Files:**
- Create: `src/lib/workout-bests.ts`

- [ ] **Step 1: Implement the loader**

Create `src/lib/workout-bests.ts`:

```ts
import { and, eq, inArray, sql } from "drizzle-orm";
import { db } from "@/db";
import { workoutSet } from "@/db/schema";

/**
 * Prior best top-set weight per exercise name for a user, keyed by name only
 * (equipment is ignored — live-logged sets carry none). Names not present in
 * history are simply absent from the map (callers treat absence as 0).
 */
export async function loadExerciseBests(
  userId: string,
  names: string[]
): Promise<Map<string, number>> {
  const out = new Map<string, number>();
  if (names.length === 0) return out;
  const rows = await db
    .select({
      name: workoutSet.exerciseName,
      best: sql<string>`max(${workoutSet.weight})`,
    })
    .from(workoutSet)
    .where(
      and(eq(workoutSet.userId, userId), inArray(workoutSet.exerciseName, names))
    )
    .groupBy(workoutSet.exerciseName);
  for (const r of rows) out.set(r.name, Number(r.best));
  return out;
}
```

- [ ] **Step 2: Type-check**

Run: `npx tsc --noEmit`
Expected: no errors.

- [ ] **Step 3: Commit**

```bash
git add src/lib/workout-bests.ts
git commit -m "feat(log): loadExerciseBests DB loader for PR detection"
```

---

### Task 5: `POST /api/log` route

**Files:**
- Create: `src/app/api/log/route.ts`

- [ ] **Step 1: Implement the route**

Create `src/app/api/log/route.ts`:

```ts
import { NextRequest } from "next/server";
import { handleWorkoutLog } from "@/lib/workout-log-handler";
import { resolveDeviceUser } from "@/lib/device-auth";
import { logStrengthWorkout } from "@/lib/manual-log";
import { loadExerciseBests } from "@/lib/workout-bests";

export const runtime = "nodejs";

export async function POST(req: NextRequest) {
  return handleWorkoutLog(req, {
    auth: resolveDeviceUser,
    persist: logStrengthWorkout,
    loadBests: loadExerciseBests,
  });
}
```

- [ ] **Step 2: Type-check**

Run: `npx tsc --noEmit`
Expected: no errors. (If `logStrengthWorkout`'s signature doesn't structurally satisfy `WorkoutPersist`, that's a real mismatch — recheck Task 1/3 types.)

- [ ] **Step 3: Commit**

```bash
git add src/app/api/log/route.ts
git commit -m "feat(log): wire POST /api/log route"
```

---

### Task 6: `GET /api/exercises` (loader + route)

**Files:**
- Create: `src/lib/exercise-list.ts`
- Create: `src/app/api/exercises/route.ts`

- [ ] **Step 1: Implement the loader**

Create `src/lib/exercise-list.ts`:

```ts
import { desc, eq, sql } from "drizzle-orm";
import { db } from "@/db";
import { workoutSet } from "@/db/schema";

/** Distinct exercise names the user has logged, most-used first. */
export async function loadExerciseNames(userId: string): Promise<string[]> {
  const rows = await db
    .select({
      name: workoutSet.exerciseName,
      c: sql<number>`count(*)`,
    })
    .from(workoutSet)
    .where(eq(workoutSet.userId, userId))
    .groupBy(workoutSet.exerciseName)
    .orderBy(desc(sql`count(*)`));
  return rows.map((r) => r.name);
}
```

- [ ] **Step 2: Implement the route**

Create `src/app/api/exercises/route.ts`:

```ts
import { NextRequest, NextResponse } from "next/server";
import { resolveDeviceUser } from "@/lib/device-auth";
import { loadExerciseNames } from "@/lib/exercise-list";

export const runtime = "nodejs";

export async function GET(req: NextRequest) {
  const device = await resolveDeviceUser(req);
  if (!device) return new NextResponse(null, { status: 401 });
  try {
    const names = await loadExerciseNames(device.userId);
    return NextResponse.json({ exercises: names.map((name) => ({ name })) });
  } catch (e) {
    console.error("exercises handler failed", e);
    return NextResponse.json(
      { error: "couldn't load exercises" },
      { status: 500 }
    );
  }
}
```

- [ ] **Step 3: Type-check**

Run: `npx tsc --noEmit`
Expected: no errors.

- [ ] **Step 4: Commit**

```bash
git add src/lib/exercise-list.ts src/app/api/exercises/route.ts
git commit -m "feat(log): GET /api/exercises (history-driven picker source)"
```

---

### Task 7: Integration test — `POST /api/log`

**Files:**
- Create: `tests/log-submit.integration.test.ts`

- [ ] **Step 1: Write the integration test**

Create `tests/log-submit.integration.test.ts`:

```ts
import { describe, it, expect, afterAll, beforeAll } from "vitest";
import { eq, inArray } from "drizzle-orm";
import { db } from "@/db";
import { deviceToken, workout, workoutSet } from "@/db/schema";
import { hashToken, mintRandomToken } from "@/lib/health-pairing";
import { POST as logPOST } from "@/app/api/log/route";

const U = "itest-log-" + Date.now();
let TOKEN = "";

function logRequest(body: unknown, auth?: string): Request {
  const headers: Record<string, string> = { "content-type": "application/json" };
  if (auth) headers.authorization = `Bearer ${auth}`;
  return new Request("http://test.local/api/log", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

function payload(weight: number) {
  return {
    planDayOfWeek: 3,
    title: "Heavy lifts",
    startedAt: new Date().toISOString(),
    submittedAt: new Date().toISOString(),
    exercises: [
      { name: "ITest Squat", category: null, sets: [{ weight, reps: 5 }] },
    ],
  };
}

beforeAll(async () => {
  TOKEN = mintRandomToken();
  await db.insert(deviceToken).values({
    userId: U,
    tokenHash: hashToken(TOKEN),
    deviceName: "itest iPhone",
    platform: "ios",
  });
});

afterAll(async () => {
  await db.delete(workoutSet).where(eq(workoutSet.userId, U));
  await db.delete(workout).where(eq(workout.userId, U));
  await db.delete(deviceToken).where(inArray(deviceToken.userId, [U]));
});

describe("POST /api/log", () => {
  it("401 with no Authorization header", async () => {
    const resp = await logPOST(logRequest(payload(200)) as never);
    expect(resp.status).toBe(401);
  });

  it("400 on malformed payload", async () => {
    const resp = await logPOST(logRequest({ title: "" }, TOKEN) as never);
    expect(resp.status).toBe(400);
  });

  it("201 on first submit, with the first-ever lift flagged as a PR", async () => {
    const resp = await logPOST(logRequest(payload(225), TOKEN) as never);
    expect(resp.status).toBe(201);
    const body = (await resp.json()) as {
      id: string;
      prs: { exerciseName: string; deltaLb: number }[];
    };
    expect(body.id).toBeTruthy();
    expect(body.prs).toEqual([
      { exerciseName: "ITest Squat", weight: 225, reps: 5, deltaLb: 225 },
    ]);
  });

  it("201 + PR delta vs the now-stored best on a heavier second session", async () => {
    const resp = await logPOST(logRequest(payload(235), TOKEN) as never);
    expect(resp.status).toBe(201);
    const body = (await resp.json()) as {
      prs: { deltaLb: number }[];
    };
    expect(body.prs[0].deltaLb).toBe(10); // 235 - 225
  });

  it("200 + empty PRs on an exact resubmit (dedup), returning the existing id", async () => {
    const dup = payload(240);
    const first = await logPOST(logRequest(dup, TOKEN) as never);
    const firstBody = (await first.json()) as { id: string };
    const second = await logPOST(logRequest(dup, TOKEN) as never);
    expect(second.status).toBe(200);
    const body = (await second.json()) as { id: string; prs: unknown[] };
    expect(body.id).toBe(firstBody.id);
    expect(body.prs).toEqual([]);
  });
});
```

> Note: the dedup test reuses the *same* payload object so `startedAt`/`submittedAt` are identical, which is what makes `strengthContentHash` collide. Each other test uses a fresh `new Date()` so they don't collide.

- [ ] **Step 2: Run the integration test**

Run: `npm run test:integration -- tests/log-submit.integration.test.ts`
Expected: PASS (creates and cleans up the `itest-log-*` user).

- [ ] **Step 3: Commit**

```bash
git add tests/log-submit.integration.test.ts
git commit -m "test(log): integration coverage for POST /api/log (PR + dedup + auth)"
```

---

### Task 8: Integration test — `GET /api/exercises`

**Files:**
- Create: `tests/exercises.integration.test.ts`

- [ ] **Step 1: Write the integration test**

Create `tests/exercises.integration.test.ts`:

```ts
import { describe, it, expect, afterAll, beforeAll } from "vitest";
import { eq, inArray } from "drizzle-orm";
import { db } from "@/db";
import { deviceToken, workout, workoutSet } from "@/db/schema";
import { hashToken, mintRandomToken } from "@/lib/health-pairing";
import { GET as exercisesGET } from "@/app/api/exercises/route";

const U = "itest-ex-" + Date.now();
let TOKEN = "";
let WORKOUT_ID = "";

function exReq(auth?: string): Request {
  const headers: Record<string, string> = {};
  if (auth) headers.authorization = `Bearer ${auth}`;
  return new Request("http://test.local/api/exercises", {
    method: "GET",
    headers,
  });
}

beforeAll(async () => {
  TOKEN = mintRandomToken();
  await db.insert(deviceToken).values({
    userId: U,
    tokenHash: hashToken(TOKEN),
    deviceName: "itest iPhone",
    platform: "ios",
  });
  const [w] = await db
    .insert(workout)
    .values({
      userId: U,
      performedAt: new Date(),
      title: "itest",
      source: "manual",
      contentHash: "itest-ex-hash-" + Date.now(),
    })
    .returning();
  WORKOUT_ID = w.id;
  // "Squat" logged twice, "Bench" once → Squat should rank first.
  await db.insert(workoutSet).values([
    { workoutId: WORKOUT_ID, userId: U, exerciseName: "Squat", equipment: null, setNumber: 1, seq: 0, weight: "225", reps: 5 },
    { workoutId: WORKOUT_ID, userId: U, exerciseName: "Squat", equipment: null, setNumber: 2, seq: 1, weight: "225", reps: 5 },
    { workoutId: WORKOUT_ID, userId: U, exerciseName: "Bench", equipment: null, setNumber: 1, seq: 2, weight: "135", reps: 8 },
  ]);
});

afterAll(async () => {
  await db.delete(workoutSet).where(eq(workoutSet.userId, U));
  await db.delete(workout).where(eq(workout.userId, U));
  await db.delete(deviceToken).where(inArray(deviceToken.userId, [U]));
});

describe("GET /api/exercises", () => {
  it("401 with no Authorization header", async () => {
    const resp = await exercisesGET(exReq() as never);
    expect(resp.status).toBe(401);
  });

  it("returns distinct names ordered by frequency", async () => {
    const resp = await exercisesGET(exReq(TOKEN) as never);
    expect(resp.status).toBe(200);
    const body = (await resp.json()) as { exercises: { name: string }[] };
    const names = body.exercises.map((e) => e.name);
    expect(names).toContain("Squat");
    expect(names).toContain("Bench");
    expect(names.indexOf("Squat")).toBeLessThan(names.indexOf("Bench"));
  });
});
```

- [ ] **Step 2: Run the integration test**

Run: `npm run test:integration -- tests/exercises.integration.test.ts`
Expected: PASS.

- [ ] **Step 3: Commit**

```bash
git add tests/exercises.integration.test.ts
git commit -m "test(log): integration coverage for GET /api/exercises"
```

---

### Task 9: Full gate

- [ ] **Step 1: Run the complete offline + type + lint + format + build gate**

```bash
npm test && npx tsc --noEmit && npm run lint && npm run format:check && npm run build
```
Expected: all green. If `format:check` fails, run `npm run format` and re-commit.

- [ ] **Step 2: Run the full integration suite**

Run: `npm run test:integration`
Expected: all green (self-cleaning `itest-*` users).

- [ ] **Step 3: Commit any formatting fixups**

```bash
git add -A && git commit -m "chore(log): formatting" || echo "nothing to commit"
```

---

## Self-review notes (coverage)

- Spec "POST /api/log" → Tasks 1, 3, 4, 5, 7. PR rule (first perf = PR) → Task 2 tests + `detectPRs`. Dedup → 200 with existing id → Task 1 + Task 3 + Task 7. Reuse of `logStrengthWorkout` → Task 1/5. `GET /api/exercises` → Task 6, 8. Device-token auth → routes call `resolveDeviceUser`. Zod validation / empty-exercises → 400 → Task 3 schema (`.min(1)`). `performedAt = startedAt` → Task 3 handler + test assertion. `category` dropped (no column) → handler never forwards it.
- No placeholders: every step has concrete code/commands.
- Type consistency: `WorkoutPersist`/`WorkoutPersistInput` match `logStrengthWorkout(userId, ManualStrengthInput) → LogResult` after Task 1; `PRResult` shape identical across `workout-prs.ts`, handler, and tests.
