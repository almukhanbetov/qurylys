"use client";

import { useEffect, useRef, useState } from "react";
import { ApiError, linksApi } from "@/lib/api";
import { format } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { formatDate } from "@/lib/format";
import { legalLink } from "@/lib/legal";
import { hardNavigate } from "@/lib/redirect";
import type { LinkInfo } from "@/types/api";
import { Button, ButtonLink } from "@/components/ui/Button";
import { Alert, Field } from "@/components/ui/Field";
import { Consent } from "@/features/registration/fields";

type State =
  | { kind: "checking" }
  | { kind: "invalid"; reason: "noToken" | "invalid" | "error" }
  | { kind: "ready"; token: string; info: LinkInfo }
  | { kind: "done"; text: string; login: boolean };

/** Base64url of 32 bytes, as the server issues it. */
const TOKEN = /^[A-Za-z0-9_-]{43}$/;

/**
 * The page of every link the SA sends (migration 00022). The token is read
 * from the fragment, which never reaches a server, then removed from the
 * address bar; it is sent only in the body of POST requests. The page puts
 * it in the AuthCard (a server component).
 */
export function ActivateView() {
  const { t } = useI18n();
  const v = t.manage.activate;
  const [state, setState] = useState<State>({ kind: "checking" });

  // Read once: the effect runs twice in development, after the address is cleaned.
  const tokenRef = useRef<string | null>(null);

  useEffect(() => {
    if (tokenRef.current === null) {
      tokenRef.current = window.location.hash.slice(1);
      window.history.replaceState(null, "", window.location.pathname);
    }
    const token = tokenRef.current;
    let active = true;
    const settle = (s: State) => {
      if (active) setState(s);
    };
    const check = TOKEN.test(token) ? linksApi.inspect(token) : Promise.reject(new Error("no token"));
    check.then(
      (info) => settle({ kind: "ready", token, info }),
      (err) => settle({ kind: "invalid", reason: !TOKEN.test(token) ? "noToken" : err instanceof ApiError && err.code === "link_invalid" ? "invalid" : "error" }),
    );
    return () => {
      active = false;
    };
  }, []);

  const title = state.kind === "ready" && state.info.purpose !== "activate"
    ? state.info.purpose === "reset_password" ? v.resetTitle : v.emailTitle
    : v.title;

  return (
    <div className="space-y-4">
      <h2 className="text-lg font-bold text-ink-900">{title}</h2>
      {state.kind === "checking" ? (
        <p className="text-sm text-ink-600" role="status">{v.checking}</p>
      ) : state.kind === "invalid" ? (
        <div className="space-y-4">
          <Alert>{state.reason === "noToken" ? v.noToken : state.reason === "invalid" ? v.invalid : t.common.errorText}</Alert>
          <ButtonLink href="/login" className="w-full">{v.toLogin}</ButtonLink>
        </div>
      ) : state.kind === "done" ? (
        <div className="space-y-4">
          <Alert tone="success">{state.text}</Alert>
          {state.login ? <ButtonLink href="/login" className="w-full">{v.toLogin}</ButtonLink> : null}
        </div>
      ) : (
        <LinkForm token={state.token} info={state.info} onDone={(text, login) => setState({ kind: "done", text, login })} />
      )}
    </div>
  );
}

function LinkForm({ token, info, onDone }: { token: string; info: LinkInfo; onDone: (text: string, login: boolean) => void }) {
  const { t, locale } = useI18n();
  const v = t.manage.activate;
  const r = t.registration;
  const [password, setPassword] = useState("");
  const [consents, setConsents] = useState({ personal_data: false, terms: false });
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const activate = info.purpose === "activate";

  async function submit() {
    if (pending) return;
    setPending(true);
    setError(null);
    try {
      if (activate) {
        await linksApi.use({ token, password, consents });
        // The session cookie is set: the cabinet opens with a full load.
        hardNavigate("/account");
        return;
      }
      if (info.purpose === "reset_password") {
        await linksApi.use({ token, password });
        onDone(t.auth.resetDone, true);
      } else {
        await linksApi.use({ token });
        onDone(v.emailDone, true);
      }
    } catch (err) {
      const code = err instanceof ApiError ? err.code : "";
      if (code === "account_exists") {
        onDone(v.accountExists, true);
        return;
      }
      const messages: Record<string, string> = t.errors;
      setError(code === "link_invalid" ? v.invalid : messages[code] ?? t.common.errorText);
    } finally {
      setPending(false);
    }
  }

  return (
    <form
      className="space-y-4"
      onSubmit={(e) => {
        e.preventDefault();
        void submit();
      }}
    >
      {activate ? (
        <div className="space-y-1 text-sm text-ink-700">
          <p>{format(v.hello, { name: info.full_name ?? "", email: info.email })}</p>
          {info.company_name ? (
            <p>{format(v.company, { company: info.company_name, role: info.company_role ? t.manage.roles[info.company_role] : "" })}</p>
          ) : null}
        </div>
      ) : (
        <p className="text-sm text-ink-700">
          {format(info.purpose === "reset_password" ? v.resetText : v.emailText, { email: info.email })}
        </p>
      )}
      <p className="text-xs text-ink-500">{format(v.until, { date: formatDate(info.expires_at, locale) })}</p>
      {info.purpose === "change_email" ? null : (
        <Field
          label={activate ? t.auth.password : t.auth.newPassword}
          hint={t.auth.passwordHint}
          type="password"
          value={password}
          onChange={(e) => setPassword(e.target.value)}
          autoComplete="new-password"
          minLength={10}
          maxLength={128}
          required
        />
      )}
      {activate ? (
        <div className="space-y-3">
          <Consent id="consentData" checked={consents.personal_data} onChange={(x) => setConsents((c) => ({ ...c, personal_data: x }))}
            label={r.consentData} link={r.privacyLink} target={legalLink("privacy", locale)} soon={r.soon} />
          <Consent id="consentTerms" checked={consents.terms} onChange={(x) => setConsents((c) => ({ ...c, terms: x }))}
            label={r.consentTerms} link={r.termsLink} target={legalLink("terms", locale)} soon={r.soon} />
        </div>
      ) : null}
      {error ? <Alert>{error}</Alert> : null}
      <Button type="submit" className="w-full"
        disabled={pending || (info.purpose !== "change_email" && password.length < 10) || (activate && !(consents.personal_data && consents.terms))}>
        {pending ? t.common.loading : activate ? v.submit : info.purpose === "reset_password" ? v.resetSubmit : v.emailSubmit}
      </Button>
    </form>
  );
}
