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
