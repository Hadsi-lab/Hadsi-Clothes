// One small SQLite Durable Object per user: daily usage counts and the
// (encrypted) Google refresh token for staying signed in on the web.

import { DurableObject } from "cloudflare:workers";
import type { Env } from "./env";

export class UserState extends DurableObject<Env> {
  private sql: SqlStorage;

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`CREATE TABLE IF NOT EXISTS counts (day TEXT NOT NULL, kind TEXT NOT NULL, n INTEGER NOT NULL,
      PRIMARY KEY (day, kind))`);
    this.sql.exec("CREATE TABLE IF NOT EXISTS secrets (k TEXT PRIMARY KEY, v TEXT NOT NULL)");
  }

  /** Uses one of today's [limit] requests of [kind]; false once they're used up. */
  take(kind: string, day: string, limit: number): boolean {
    const row = this.sql.exec<{ n: number }>("SELECT n FROM counts WHERE day = ? AND kind = ?", day, kind).toArray()[0];
    const used = row?.n ?? 0;
    if (used >= limit) return false;
    if (!row) this.sql.exec("DELETE FROM counts WHERE day <> ?", day); // forget earlier days
    this.sql.exec(
      "INSERT INTO counts (day, kind, n) VALUES (?, ?, 1) ON CONFLICT (day, kind) DO UPDATE SET n = n + 1",
      day, kind,
    );
    return true;
  }

  /** Gives a request back when the AI service failed, so it doesn't count. */
  refund(kind: string, day: string): void {
    this.sql.exec("UPDATE counts SET n = MAX(n - 1, 0) WHERE day = ? AND kind = ?", day, kind);
  }

  putSecret(k: string, v: string): void {
    this.sql.exec("INSERT INTO secrets (k, v) VALUES (?, ?) ON CONFLICT (k) DO UPDATE SET v = excluded.v", k, v);
  }

  getSecret(k: string): string | null {
    return this.sql.exec<{ v: string }>("SELECT v FROM secrets WHERE k = ?", k).toArray()[0]?.v ?? null;
  }

  deleteSecret(k: string): void {
    this.sql.exec("DELETE FROM secrets WHERE k = ?", k);
  }
}

export const today = () => new Date().toISOString().slice(0, 10);
export const userState = (env: Env, userId: string) => env.USER_STATE.get(env.USER_STATE.idFromName(userId));
