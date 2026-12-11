"use client";

import { useEffect, useId, useRef, type ReactNode } from "react";
import { Icon } from "./Icon";

/**
 * Modal dialog on the native <dialog>: the browser traps focus, closes on Esc
 * and makes the page behind it inert. Rendered only while open.
 */
export function Dialog({
  title,
  closeLabel,
  onClose,
  children,
  footer,
}: {
  title: string;
  closeLabel: string;
  onClose: () => void;
  children: ReactNode;
  footer?: ReactNode;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  useEffect(() => {
    const d = ref.current;
    if (d && !d.open) d.showModal();
    return () => d?.close();
  }, []);

  return (
    <dialog
      ref={ref}
      aria-labelledby={titleId}
      onCancel={(e) => {
        e.preventDefault();
        onClose();
      }}
      className="m-auto max-h-[calc(100dvh-2rem)] w-[calc(100vw-2rem)] max-w-3xl overflow-hidden rounded-2xl border border-ink-200 bg-white p-0 text-ink-900 shadow-xl backdrop:bg-ink-900/40"
    >
      <div className="flex max-h-[calc(100dvh-2rem)] flex-col">
        <header className="flex items-center justify-between gap-3 border-b border-ink-100 px-4 py-3 sm:px-6">
          <h2 id={titleId} className="text-lg font-bold wrap-anywhere">{title}</h2>
          <button
            type="button"
            onClick={onClose}
            aria-label={closeLabel}
            className="inline-flex size-11 shrink-0 items-center justify-center rounded-xl text-ink-600 hover:bg-ink-50 focus-visible:outline-2 focus-visible:outline-brand-600"
          >
            <Icon name="close" className="size-5" />
          </button>
        </header>
        <div className="overflow-y-auto px-4 py-4 sm:px-6">{children}</div>
        {footer ? <footer className="border-t border-ink-100 px-4 py-3 sm:px-6">{footer}</footer> : null}
      </div>
    </dialog>
  );
}
