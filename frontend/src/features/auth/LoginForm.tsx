"use client";

import Link from "next/link";
import { useState, type InputHTMLAttributes, type ReactNode } from "react";
import { authApi } from "@/lib/api";
import { hardNavigate } from "@/lib/redirect";
import { useI18n } from "@/lib/i18n/client";
import { useSubmit } from "@/hooks/useSubmit";
import { Button, ButtonLink } from "@/components/ui/Button";
import { Alert } from "@/components/ui/Field";
import { Icon } from "@/components/ui/Icon";
import { afterLogin, normalizeRoleCode } from "@/lib/roleCode";
import { CodeForm } from "./CodeForm";

export function LoginForm({ next }: { next: string }) {
  const { t } = useI18n();
  const { pending, error, run } = useSubmit();
  const [contact, setContact] = useState("");
  const [password, setPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [roleCode, setRoleCode] = useState("");
  // The SA code: the password was right, the one-time code comes next.
  const [challenge, setChallenge] = useState("");

  if (challenge) {
    return (
      <div className="space-y-3">
        <h2 className="text-base font-bold text-brand-900">{t.auth.saCodeTitle}</h2>
        <CodeForm
          contact={contact}
          text={t.auth.saCodeText}
          onBack={() => {
            setChallenge("");
            setPassword("");
          }}
          onConfirm={async (code) => {
            await authApi.confirmLogin({ challenge, code });
            hardNavigate(afterLogin(next, "SA"));
          }}
        />
      </div>
    );
  }

  return (
    <form
      className="space-y-3"
      onSubmit={(e) => {
        e.preventDefault();
        void run(async () => {
          const role_code = normalizeRoleCode(roleCode);
          // Without a code the request is the same as before (existing accounts, mobile app).
          const res = await authApi.login(role_code ? { contact, password, role_code } : { contact, password });
          if (res?.challenge) {
            setChallenge(res.challenge);
            return;
          }
          // Full load: nothing cached for the previous visitor survives.
          hardNavigate(afterLogin(next, role_code));
        });
      }}
    >
      <LoginField
        id="login-contact"
        label={t.auth.loginName}
        placeholder={t.auth.contact}
        value={contact}
        onChange={(e) => setContact(e.target.value)}
        autoComplete="username"
        autoCapitalize="none"
        spellCheck={false}
        required
      />
      <LoginField
        id="login-password"
        label={t.auth.password}
        placeholder="••••••••"
        type={showPassword ? "text" : "password"}
        value={password}
        onChange={(e) => setPassword(e.target.value)}
        autoComplete="current-password"
        autoCapitalize="none"
        spellCheck={false}
        required
      >
        <button
          type="button"
          onClick={() => setShowPassword((v) => !v)}
          aria-label={showPassword ? t.auth.hidePassword : t.auth.showPassword}
          title={showPassword ? t.auth.hidePassword : t.auth.showPassword}
          aria-controls="login-password"
          className="absolute right-1 top-1 grid h-10 w-10 cursor-pointer place-items-center rounded-lg text-ink-500 hover:bg-brand-50 hover:text-brand-800 focus-visible:outline-2 focus-visible:outline-brand-600"
        >
          <Icon name={showPassword ? "eyeOff" : "eye"} className="h-5 w-5" />
        </button>
      </LoginField>
      <div>
        <LoginField
          id="login-role"
          label={t.auth.roleCode}
          placeholder={`${t.auth.roleCodePlaceholder} (${t.auth.optional})`}
          value={roleCode}
          onChange={(e) => setRoleCode(e.target.value.toUpperCase())}
          name="role_code"
          autoComplete="off"
          autoCapitalize="characters"
          spellCheck={false}
          maxLength={8}
          aria-describedby="login-role-hint"
        />
        <p id="login-role-hint" className="mt-1.5 text-[11px] leading-[1.45] text-ink-500">{t.auth.roleCodeHint}</p>
      </div>
      <p className="text-right text-[13px]">
        <Link href="/forgot" className="font-semibold text-brand-700 hover:underline">{t.auth.forgotLink}</Link>
      </p>
      {error ? <Alert>{error}</Alert> : null}
      <Button type="submit" disabled={pending} className="min-h-[52px] w-full cursor-pointer tracking-[.03em]">
        {pending ? t.common.loading : t.auth.loginSubmit}
      </Button>
      <ButtonLink href="/register" variant="secondary" className="min-h-11 w-full ring-inset">{t.auth.registerCompany}</ButtonLink>
    </form>
  );
}

function LoginField({ id, label, children, ...props }: { id: string; label: string; children?: ReactNode } & InputHTMLAttributes<HTMLInputElement>) {
  return (
    <div>
      <label htmlFor={id} className="block text-[13px] font-bold text-brand-900">{label}</label>
      <div className="relative mt-2">
        {/* 16px on touch: iOS zooms the page into smaller inputs. */}
        <input
          {...props}
          id={id}
          className={`h-12 w-full rounded-[10px] border border-ink-200 bg-brand-50/50 pl-4 text-base text-ink-900 placeholder:text-ink-500 focus:border-brand-700 focus:bg-white focus:outline-none focus:ring-2 focus:ring-brand-200 pointer-fine:text-sm ${
            children ? "pr-12" : "pr-4"
          }`}
        />
        {children}
      </div>
    </div>
  );
}
