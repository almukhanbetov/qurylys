import { execFileSync } from "node:child_process";

/**
 * Clears the sign-in and code limits of the stand's test accounts before a run
 * (decision 8 of SA stage 3), so repeated runs do not hit them. Runs only when
 * VISUAL_DATABASE_URL is set, and only against the local test stand: the URL,
 * the database marker and the restricted role must all match, otherwise the run
 * stops. The API limits themselves are not changed.
 */
const DATABASE = "qurylys_visual";
const HOST = "127.0.0.1";
const ROLE = "qurylys_visual_cleaner";
/** Set by the stand build (docs/testing/visual.md): COMMENT ON DATABASE qurylys_visual. */
const MARKER = "qurylys-visual-stand: local visual tests only";
const CONTACTS = [
  "sa-test@visual.test",
  "sa-target@visual.test",
  "cabinet-owner@visual.test",
  "cabinet-employee@visual.test",
];
const IPS = ["127.0.0.1", "::1"];

function keys(): string[] {
  const out: string[] = [];
  for (const ip of IPS) {
    out.push(`send:ip:${ip}`, `code:ip:${ip}`, `login:ip:${ip}`, `link:ip:${ip}`);
    for (const c of CONTACTS) out.push(`login:pair:${ip}:${c}`);
  }
  for (const c of CONTACTS) out.push(`send:contact:${c}`, `send:day:${c}`, `login:contact:${c}`);
  return out;
}

function stop(reason: string): never {
  throw new Error(`VISUAL_DATABASE_URL: ${reason}. Limits are not cleared; the run stops (docs/testing/visual.md).`);
}

export default function globalSetup() {
  const raw = process.env.VISUAL_DATABASE_URL;
  if (!raw) return;
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    stop("not a URL");
  }
  if (url.protocol !== "postgres:" && url.protocol !== "postgresql:") stop("not a PostgreSQL URL");
  if (url.hostname !== HOST) stop(`host must be ${HOST}`);
  if (url.pathname !== `/${DATABASE}`) stop(`database must be ${DATABASE}`);
  if (decodeURIComponent(url.username) !== ROLE) stop(`role must be ${ROLE}`);
  if (url.search && url.search !== "?sslmode=disable") stop("unexpected parameters");

  // Every check runs again in the database; any failure aborts before the DELETE.
  const list = keys()
    .map((k) => `encode(sha256(convert_to(${quote(k)}, 'UTF8')), 'hex')`)
    .join(",\n  ");
  const sql = `
DO $$
DECLARE r pg_roles;
BEGIN
  IF current_database() <> ${quote(DATABASE)} THEN RAISE EXCEPTION 'not the stand database'; END IF;
  IF current_user <> ${quote(ROLE)} THEN RAISE EXCEPTION 'not the stand cleaner role'; END IF;
  SELECT * INTO r FROM pg_roles WHERE rolname = current_user;
  IF r.rolsuper OR r.rolcreaterole OR r.rolcreatedb OR r.rolbypassrls THEN RAISE EXCEPTION 'the cleaner role has too many rights'; END IF;
  IF has_table_privilege('users', 'SELECT') OR has_table_privilege('rate_limits', 'INSERT') OR has_table_privilege('rate_limits', 'UPDATE') THEN
    RAISE EXCEPTION 'the cleaner role is not the restricted one';
  END IF;
  IF coalesce(shobj_description((SELECT oid FROM pg_database WHERE datname = current_database()), 'pg_database'), '') <> ${quote(MARKER)} THEN
    RAISE EXCEPTION 'the database has no test-stand marker';
  END IF;
END $$;
DELETE FROM rate_limits WHERE key IN (
  ${list}
);
`;
  // The password goes to psql in its environment, not on the command line.
  const password = decodeURIComponent(url.password);
  url.password = "";
  try {
    execFileSync("psql", ["-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", url.toString()], {
      input: sql,
      stdio: ["pipe", "ignore", "pipe"],
      timeout: 15_000,
      env: { ...process.env, PGPASSWORD: password, PGCONNECT_TIMEOUT: "5" },
    });
  } catch (e) {
    const stderr = (e as { stderr?: Buffer }).stderr?.toString() ?? "";
    // psql prints the server message, never the URL or the password.
    stop(stderr.replace(/postgres(ql)?:\/\/\S+/g, "<url>").trim() || "psql failed");
  }
}

function quote(s: string): string {
  return `'${s.replace(/'/g, "''")}'`;
}
