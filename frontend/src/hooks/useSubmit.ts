"use client";

import { useState } from "react";
import { ApiError } from "@/lib/api";
import type { Problems } from "@/lib/characteristics";
import { useI18n } from "@/lib/i18n/client";

/** Runs a mutation with pending state and a translated error; `overrides` word some codes for the page. */
export function useSubmit(overrides?: Record<string, string>) {
  const { t } = useI18n();
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // Characteristics the server refused (error.fields).
  const [fields, setFields] = useState<Problems>({});

  async function run(action: () => Promise<unknown>): Promise<boolean> {
    setPending(true);
    setError(null);
    setFields({});
    try {
      await action();
      return true;
    } catch (err) {
      const code = err instanceof ApiError ? err.code : "";
      if (err instanceof ApiError) setFields(Object.fromEntries(err.fields.map((f) => [f.code, f.reason])) as Problems);
      const messages: Record<string, string> = t.errors;
      setError(overrides?.[code] ?? messages[code] ?? t.common.errorText);
      return false;
    } finally {
      setPending(false);
    }
  }

  return { pending, error, fields, run };
}
