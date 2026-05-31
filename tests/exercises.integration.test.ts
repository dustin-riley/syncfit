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
  await db.insert(workoutSet).values([
    {
      workoutId: WORKOUT_ID,
      userId: U,
      exerciseName: "Squat",
      equipment: null,
      setNumber: 1,
      seq: 0,
      weight: "225",
      reps: 5,
    },
    {
      workoutId: WORKOUT_ID,
      userId: U,
      exerciseName: "Squat",
      equipment: null,
      setNumber: 2,
      seq: 1,
      weight: "225",
      reps: 5,
    },
    {
      workoutId: WORKOUT_ID,
      userId: U,
      exerciseName: "Bench",
      equipment: null,
      setNumber: 1,
      seq: 2,
      weight: "135",
      reps: 8,
    },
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
