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
  fieldErrors?: Record<string, string>;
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
    // PR detection must never block the write (spec §error-handling): if the
    // bests query fails, degrade to no prior bests rather than 500 + lose the
    // logged workout.
    const bests = await deps
      .loadBests(session.userId, names)
      .catch(() => new Map<string, number>());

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

    if (!res.ok) {
      // A validation rejection from the persist layer. The zod schema above
      // already enforces these, so this is defensive — but surface it as a 400
      // with the field errors rather than masking a client error as a 500.
      return NextResponse.json(
        { error: "invalid_payload", fieldErrors: res.fieldErrors ?? {} },
        { status: 400 }
      );
    }

    // A dedup hit whose existing-row lookup came up empty (a rare TOCTOU: the
    // row was deleted between the unique-conflict and the follow-up read) still
    // succeeded idempotently — the workout exists. Return 200, not 500; the id
    // falls back to "" since there's no PR work to do on a dedup (added === 0).
    const prs: PRResult[] = res.added > 0 ? detectPRs(tops, bests) : [];
    return NextResponse.json(
      { id: res.workoutId ?? "", prs },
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
