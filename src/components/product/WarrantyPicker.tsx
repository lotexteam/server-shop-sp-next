"use client";

import { Info, ShieldCheck } from "lucide-react";
import { cn, formatPrice } from "@/lib/utils";
import type { WarrantyOption } from "@/lib/api";

export function WarrantyNotes({
  notes,
  className,
}: {
  notes?: (string | null | undefined)[];
  className?: string;
}) {
  if (!notes?.length) return null;
  const unique = [...new Set(notes.map((note) => note?.trim()).filter(Boolean))];
  if (!unique.length) return null;

  return (
    <span className={cn("mt-1.5 flex items-start gap-1.5 text-caption text-muted-foreground", className)}>
      <Info aria-hidden="true" className="mt-0.5 size-3.5 shrink-0 text-primary" />
      <span className="min-w-0 whitespace-pre-line break-words">{unique.join("\n")}</span>
    </span>
  );
}

type Props = {
  options: WarrantyOption[];
  exclusionNotes?: string[];
  loading?: boolean;
  selectedTermId: string | null;
  onSelect: (opt: WarrantyOption | null) => void;
  className?: string;
};

export function WarrantyPicker({
  options,
  exclusionNotes = [],
  loading,
  selectedTermId,
  onSelect,
  className,
}: Props) {
  if (!loading && options.length === 0) return null;

  const paid = options.filter((o) => o.isPaid);
  const base = options.filter((o) => !o.isPaid);
  const selected = options.find((o) => o.termId === selectedTermId) ?? base[0] ?? paid[0];
  // Exclusions belong to the package, even when only paid quotes carry notes.
  const quoteNotes = options
    .filter((o) => o.packageId === selected?.packageId)
    .flatMap((o) => (o.notes.length ? o.notes : o.excludes.map((e) => e.note)));

  return (
    <div className={cn("rounded-lg border border-border bg-card p-4", className)}>
      <p className="flex items-center gap-2 text-body-sm font-semibold">
        <ShieldCheck className="size-4 text-primary" />
        Гарантия
      </p>
      {loading && options.length === 0 ? (
        <p className="mt-2 text-caption text-muted-foreground">Считаем варианты…</p>
      ) : (
        <ul className="mt-3 space-y-2">
          {base.map((opt) => {
            const active = selectedTermId === opt.termId;
            return (
              <li key={opt.termId}>
                <button
                  type="button"
                  onClick={() => onSelect(opt)}
                  className={cn(
                    "flex w-full items-start gap-3 rounded-md border px-3 py-2.5 text-left transition-colors",
                    active
                      ? "border-primary bg-primary/5"
                      : "border-border hover:bg-secondary/60",
                  )}
                >
                  <span
                    className={cn(
                      "mt-0.5 flex size-4 shrink-0 items-center justify-center rounded-full border-2",
                      active ? "border-primary bg-primary" : "border-border",
                    )}
                  />
                  <span className="min-w-0 flex-1">
                    <span className="block text-body-sm font-medium">{opt.name}</span>
                    <span className="text-caption text-muted-foreground">
                      {opt.months ? `${opt.months} мес. · включена` : "Базовая · включена"}
                    </span>
                  </span>
                  <span className="text-body-sm font-semibold text-muted-foreground">0 ₽</span>
                </button>
              </li>
            );
          })}
          {paid.map((opt) => {
            const active = selectedTermId === opt.termId;
            const extra =
              opt.markupPercent != null
                ? `+${Math.round(opt.markupPercent)}%`
                : null;
            return (
              <li key={opt.termId}>
                <button
                  type="button"
                  onClick={() => onSelect(opt)}
                  className={cn(
                    "flex w-full items-start gap-3 rounded-md border px-3 py-2.5 text-left transition-colors",
                    active
                      ? "border-primary bg-primary/5"
                      : "border-border hover:bg-secondary/60",
                  )}
                >
                  <span
                    className={cn(
                      "mt-0.5 flex size-4 shrink-0 items-center justify-center rounded-full border-2",
                      active ? "border-primary bg-primary" : "border-border",
                    )}
                  />
                  <span className="min-w-0 flex-1">
                    <span className="block text-body-sm font-medium">{opt.name}</span>
                    <span className="text-caption text-muted-foreground">
                      {[
                        opt.months ? `${opt.months} мес.` : null,
                        extra,
                        opt.coverageBase
                          ? `база ${formatPrice(opt.coverageBase)}`
                          : null,
                      ]
                        .filter(Boolean)
                        .join(" · ")}
                    </span>
                  </span>
                  <span className="shrink-0 text-body-sm font-semibold tabular-nums">
                    +{formatPrice(opt.price)}
                  </span>
                </button>
              </li>
            );
          })}
        </ul>
      )}
      <div aria-live="polite">
        <WarrantyNotes notes={[...exclusionNotes, ...quoteNotes]} />
      </div>
    </div>
  );
}

export function toCartWarranty(opt: WarrantyOption | null) {
  if (!opt || !opt.isPaid || opt.price <= 0 || !opt.snapshot) return undefined;
  return {
    termId: opt.termId,
    packageId: opt.packageId,
    name: opt.lineName || opt.name,
    price: opt.price,
    months: opt.months,
    isPaid: true as const,
    snapshot: opt.snapshot,
    serviceProductId: opt.serviceProductId,
  };
}
