import { describe, it, expect, afterAll, beforeAll } from "vitest";
import { eq, inArray } from "drizzle-orm";
import { db } from "@/db";
import { deviceToken, workout, workoutSet } from "@/db/schema";
import { hashToken, mintRandomToken } from "@/lib/health-pairing";
import { POST as logPOST } from "@/app/api/log/route";

const U = "itest-log-" + Date.now();
let TOKEN = "";

function logRequest(body: unknown, auth?: string): Request {
  const headers: Record<string, string> = {
    "content-type": "application/json",
  };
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
      prs: {
        exerciseName: string;
        weight: number;
        reps: number;
        deltaLb: number;
      }[];
    };
    expect(body.id).toBeTruthy();
    expect(body.prs).toEqual([
      { exerciseName: "ITest Squat", weight: 225, reps: 5, deltaLb: 225 },
    ]);
  });

  it("201 + PR delta vs the now-stored best on a heavier second session", async () => {
    const resp = await logPOST(logRequest(payload(235), TOKEN) as never);
    expect(resp.status).toBe(201);
    const body = (await resp.json()) as { prs: { deltaLb: number }[] };
    expect(body.prs[0].deltaLb).toBe(10);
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
