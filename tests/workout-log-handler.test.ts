import { it, expect, vi } from "vitest";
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
  expect(persist).toHaveBeenCalledWith("u1", {
    performedAt: new Date("2026-05-30T15:00:00.000Z"),
    title: "Heavy lifts",
    sets: [{ exerciseName: "Squat", weight: 250, reps: 5, setNumber: 1 }],
  });
});

it("200 with empty PRs on a dedup hit", async () => {
  const resp = await handleWorkoutLog(req(validBody), {
    auth: okAuth,
    persist: async () => ({
      ok: true,
      added: 0,
      skipped: 1,
      workoutId: "w-existing",
    }),
    loadBests: async () => new Map(),
  });
  expect(resp.status).toBe(200);
  const json = await resp.json();
  expect(json).toEqual({ id: "w-existing", prs: [] });
});

it("400 with field errors when persist rejects validation", async () => {
  const resp = await handleWorkoutLog(req(validBody), {
    auth: okAuth,
    persist: async () => ({
      ok: false,
      added: 0,
      skipped: 0,
      fieldErrors: { sets: "Add at least one set." },
    }),
    loadBests: async () => new Map(),
  });
  expect(resp.status).toBe(400);
  const json = await resp.json();
  expect(json).toEqual({
    error: "invalid_payload",
    fieldErrors: { sets: "Add at least one set." },
  });
});

it("200 on a dedup hit whose existing-row lookup misses (no workoutId)", async () => {
  const resp = await handleWorkoutLog(req(validBody), {
    auth: okAuth,
    persist: async () => ({ ok: true, added: 0, skipped: 1 }),
    loadBests: async () => new Map(),
  });
  expect(resp.status).toBe(200);
  const json = await resp.json();
  expect(json).toEqual({ id: "", prs: [] });
});
