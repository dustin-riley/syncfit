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
      and(
        eq(workoutSet.userId, userId),
        inArray(workoutSet.exerciseName, names)
      )
    )
    .groupBy(workoutSet.exerciseName);
  for (const r of rows) out.set(r.name, Number(r.best));
  return out;
}
