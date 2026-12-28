import type { ReactNode } from "react";
import Link from "next/link";
import { Home, LayoutGrid, Phone, RefreshCw, ServerCrash } from "lucide-react";
import { Button } from "@/components/ui/button";

export function PageStatus({
  illustration,
  title,
  description,
  children,
}: {
  illustration: ReactNode;
  title: string;
  description: string;
  children: ReactNode;
}) {
  return (
    <div className="container-page grid min-h-[60vh] items-center py-6 sm:py-12">
      <section className="surface-card mx-auto grid w-full max-w-5xl overflow-hidden lg:grid-cols-[2fr_3fr]">
        <div className="relative grid min-h-36 place-items-center overflow-hidden bg-[#120c28] sm:min-h-48 lg:min-h-96">
          <picture className="absolute inset-0">
            <source media="(min-width: 1024px)" srcSet="/main-poster.webp" />
            <img src="/main-poster-800.webp" alt="" className="size-full object-cover" />
          </picture>
          <div className="absolute inset-0 bg-hero-overlay" />
          <div className="pop-in relative text-white">{illustration}</div>
        </div>
        <div className="min-w-0 self-center px-5 py-7 sm:p-10 lg:p-12">
          <h1 className="text-h3 sm:text-h2">{title}</h1>
          <p className="mb-6 mt-3 text-body text-muted-foreground">{description}</p>
          {children}
          <nav aria-label="Полезные ссылки" className="mt-5 flex flex-wrap gap-x-5 border-t pt-3">
            <Button variant="link" className="px-0" asChild>
              <Link href="/"><Home aria-hidden />На главную</Link>
            </Button>
            <Button variant="link" className="px-0" asChild>
              <Link href="/catalog"><LayoutGrid aria-hidden />В каталог</Link>
            </Button>
            <Button variant="link" className="px-0" asChild>
              <Link href="/contacts"><Phone aria-hidden />Контакты</Link>
            </Button>
          </nav>
        </div>
      </section>
    </div>
  );
}

export function PageError({ reset }: { reset: () => void }) {
  return (
    <PageStatus
      illustration={<ServerCrash className="size-20 sm:size-28" strokeWidth={1.5} aria-hidden />}
      title="Не удалось открыть страницу"
      description="Попробуйте ещё раз. Если ошибка повторится, свяжитесь с нами."
    >
      <Button variant="gradient" type="button" onClick={reset}>
        <RefreshCw aria-hidden />Попробовать снова
      </Button>
    </PageStatus>
  );
}
