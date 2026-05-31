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
