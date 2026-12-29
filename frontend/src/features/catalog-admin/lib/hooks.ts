"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { errorMessage } from "./api";

export interface Loaded<T> {
  data: T | undefined;
  error: string | undefined;
  loading: boolean;
  reload: () => void;
}

/**
 * Загружает данные асинхронной функцией и перезагружает при изменении deps. Устаревшие ответы
 * отбрасываются; прежние данные видны, пока идёт новая загрузка. «Загрузка» вычисляется: последний
 * ответ относится к другому набору deps.
 */
export function useLoad<T>(fn: () => Promise<T>, deps: unknown[]): Loaded<T> {
  const [tick, setTick] = useState(0);
  const key = JSON.stringify([...deps, tick]);
  const [settled, setSettled] = useState<{ key: string; data: T | undefined; error: string | undefined }>();
  const fnRef = useRef(fn);
  useEffect(() => {
    fnRef.current = fn;
  });

  useEffect(() => {
    let live = true;
    fnRef
      .current()
      .then((data) => {
        if (live) setSettled({ key, data, error: undefined });
      })
      .catch((e) => {
        if (live) setSettled((s) => ({ key, data: s?.data, error: errorMessage(e) }));
      });
    return () => {
      live = false;
    };
  }, [key]);

  const reload = useCallback(() => setTick((t) => t + 1), []);
  const loading = settled?.key !== key;
  return { data: settled?.data, error: loading ? undefined : settled?.error, loading, reload };
}

/** Значение с задержкой (для поиска при вводе). */
export function useDebounced<T>(v: T, ms = 300): T {
  const [d, setD] = useState(v);
  useEffect(() => {
    const t = setTimeout(() => setD(v), ms);
    return () => clearTimeout(t);
  }, [v, ms]);
  return d;
}
