"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { Search } from "lucide-react";
import { PageStatus } from "@/components/common/PageStatus";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";

/**
 * Кастомная 404: навигация + поиск по каталогу.
 * SEO-аудит 2026-11-20 (technical-404-page) просил именно такой набор, а не
 * пустую страницу с одной ссылкой «на главную».
 */
export function NotFoundPage({ status = 404 }: { status?: 404 | 410 }) {
  const router = useRouter();
  const [q, setQ] = useState("");

  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    const query = q.trim();
    router.push(query ? `/catalog?q=${encodeURIComponent(query)}` : "/catalog");
  };

  return (
    <PageStatus
      illustration={
        <p className="text-gradient-on-dark text-8xl font-extrabold leading-none tracking-tight lg:text-[9rem]">{status}</p>
      }
      title={status === 410 ? "Страница удалена" : "Страница не найдена"}
      description={status === 410
        ? "Эта страница больше недоступна. Найдите оборудование в каталоге по названию, модели или артикулу."
        : "Проверьте адрес или найдите оборудование в каталоге по названию, модели или артикулу."}
    >
      <form onSubmit={submit} role="search" action="/catalog" method="get" className="flex flex-col gap-2 sm:flex-row" aria-label="Поиск по каталогу">
        <label htmlFor="notfound-search" className="sr-only">
          Поиск по каталогу
        </label>
        <Input
          id="notfound-search"
          name="q"
          type="search"
          value={q}
          onChange={(e) => setQ(e.target.value)}
          placeholder="Модель, артикул"
          autoComplete="off"
        />
        <Button type="submit" variant="gradient" className="h-11 shrink-0">
          <Search className="size-4" aria-hidden /> Найти
        </Button>
      </form>
    </PageStatus>
  );
}
