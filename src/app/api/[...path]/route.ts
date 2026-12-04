import type { NextRequest } from "next/server";
import { apiFallbackResponse } from "@/lib/api/principal";

// JSON-only fallback for every unmatched /api/* request (never HTML).
// Static routes added later take precedence over this catch-all.
// Reading `request` makes these handlers request-time.
const handler = (request: NextRequest) => apiFallbackResponse(request);

export const GET = handler;
export const POST = handler;
export const PUT = handler;
export const PATCH = handler;
export const DELETE = handler;
