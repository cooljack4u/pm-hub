import { AsyncLocalStorage } from "node:async_hooks";

// Next's node runtime provides a global AsyncLocalStorage; vitest does not. Without it,
// next/server's fake ALS rejects asynchronously (e.g. on the revoked-refresh proxy path).
(globalThis as unknown as Record<string, unknown>).AsyncLocalStorage =
  AsyncLocalStorage;
