import type { ReactNode } from "react";

/** Content area of the SA cabinet: wide screens use the width, lines stay readable. */
export function SAContent({ children }: { children: ReactNode }) {
  return (
    <main className="min-w-0 flex-1 px-4 py-5 sm:px-6 lg:px-8 lg:py-6">
      <div className="mx-auto w-full max-w-[1600px] space-y-4">{children}</div>
    </main>
  );
}
