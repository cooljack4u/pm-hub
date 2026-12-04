import type { NextRequest } from "next/server";
import { apiFallbackResponse } from "@/lib/api/principal";

// JSON-only fallback for /mcp and /mcp/*. INT-06a deletes this file when it
// adds src/app/mcp/route.ts (the two conflict on /mcp).
const handler = (request: NextRequest) => apiFallbackResponse(request);

export const GET = handler;
export const POST = handler;
export const DELETE = handler;
