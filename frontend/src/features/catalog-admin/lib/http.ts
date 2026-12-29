// The small part of the axios interface the catalog admin (taken from KASPIGOODS)
// uses, over fetch and the QURYLYS API conventions: answers come as {data},
// errors as {error: {code, message}}, state-changing requests carry the CSRF
// header and the session is the HttpOnly cookie. No extra dependency.

export type Params = Record<string, unknown>;

export interface RequestConfig {
  method?: "get" | "post" | "put" | "patch" | "delete";
  url?: string;
  data?: unknown;
  params?: Params;
  timeout?: number;
  responseType?: "json" | "blob";
  signal?: AbortSignal;
}

export interface Response<T> {
  data: T;
  status: number;
}

/** A failed request, shaped like AxiosError: response is absent for network errors. */
export class HttpError extends Error {
  constructor(
    message: string,
    public readonly config: RequestConfig,
    public readonly response?: { status: number; data: unknown },
    public readonly code?: string,
  ) {
    super(message);
    this.name = "HttpError";
  }
}

function query(params: Params | undefined): string {
  if (!params) return "";
  const p = new URLSearchParams();
  for (const [k, v] of Object.entries(params)) {
    if (v === undefined || v === null) continue;
    if (Array.isArray(v)) v.forEach((x) => p.append(k, String(x)));
    else p.append(k, String(v));
  }
  const s = p.toString();
  return s ? `?${s}` : "";
}

/** QURYLYS error {error: {code, message}} -> the KASPIGOODS body {error: code, message}. */
function errorBody(body: unknown): unknown {
  const e = (body as { error?: unknown } | null)?.error;
  if (e && typeof e === "object") {
    const { code, message, fields } = e as { code?: string; message?: string; fields?: unknown };
    return { error: code, message, fields };
  }
  return body;
}

export function createClient(opts: { baseURL: string; timeout: number }) {
  const before: ((cfg: RequestConfig) => RequestConfig)[] = [];
  const onError: ((e: HttpError) => Promise<unknown> | void)[] = [];

  async function send<T>(cfg: RequestConfig): Promise<Response<T>> {
    const c = before.reduce((acc, fn) => fn(acc), cfg);
    const method = (c.method ?? "get").toUpperCase();
    const headers: Record<string, string> = { Accept: "application/json" };
    if (method !== "GET") headers["X-Qurylys-Csrf"] = "1";
    const form = c.data instanceof FormData;
    if (c.data !== undefined && !form) headers["Content-Type"] = "application/json";
    const timeout = AbortSignal.timeout(c.timeout ?? opts.timeout);
    const signal = c.signal ? AbortSignal.any([c.signal, timeout]) : timeout;
    let res: globalThis.Response;
    try {
      res = await fetch(opts.baseURL + c.url + query(c.params), {
        method,
        headers,
        body: c.data === undefined ? undefined : form ? (c.data as FormData) : JSON.stringify(c.data),
        credentials: "include",
        cache: "no-store",
        signal,
      });
    } catch (err) {
      if (c.signal?.aborted) throw err;
      const timedOut = timeout.aborted;
      throw new HttpError(timedOut ? "timeout" : "network error", c, undefined, timedOut ? "ECONNABORTED" : "ERR_NETWORK");
    }
    if (res.ok && c.responseType === "blob") return { data: (await res.blob()) as T, status: res.status };
    const body: unknown = res.status === 204 ? null : await res.json().catch(() => null);
    if (!res.ok) throw new HttpError(`HTTP ${res.status}`, c, { status: res.status, data: errorBody(body) });
    const data = body && typeof body === "object" && "data" in body ? (body as { data: T }).data : (body as T);
    return { data, status: res.status };
  }

  async function request<T>(cfg: RequestConfig): Promise<Response<T>> {
    try {
      return await send<T>(cfg);
    } catch (e) {
      if (e instanceof HttpError) {
        for (const fn of onError) {
          const retried = await fn(e);
          if (retried !== undefined) return retried as Response<T>;
        }
      }
      throw e;
    }
  }

  type Opts = Omit<RequestConfig, "method" | "url" | "data">;
  return {
    request,
    get: <T>(url: string, o: Opts = {}) => request<T>({ ...o, method: "get", url }),
    delete: <T>(url: string, o: Opts = {}) => request<T>({ ...o, method: "delete", url }),
    post: <T>(url: string, data?: unknown, o: Opts = {}) => request<T>({ ...o, method: "post", url, data }),
    put: <T>(url: string, data?: unknown, o: Opts = {}) => request<T>({ ...o, method: "put", url, data }),
    patch: <T>(url: string, data?: unknown, o: Opts = {}) => request<T>({ ...o, method: "patch", url, data }),
    /** Runs before each request (adds parameters). */
    beforeRequest: (fn: (cfg: RequestConfig) => RequestConfig) => before.push(fn),
    /** Runs on each failed request; a returned value replaces the error. */
    afterError: (fn: (e: HttpError) => Promise<unknown> | void) => onError.push(fn),
  };
}
