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
