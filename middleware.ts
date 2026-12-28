import { NextResponse } from "next/server";
import type { NextRequest } from "next/server";
import { applySecurityHeaders } from "@/lib/security-headers";

type SeoDocumentResponse = {
  data?: {
    kind?: string;
    http_status?: number;
    redirect_to?: string | null;
  } | null;
};

const SEO_PATH = /^\/(product|catalog|blog)\/[^/]+(?:\/[^/]*)?$/;
const LEGACY_PRODUCTS_PATH = /^\/(?:[^/]+\/)+products(?:\/[^/]+)?\/?$/;

async function fetchSeoDocument(request: NextRequest): Promise<SeoDocumentResponse["data"]> {
  const apiBase = (process.env.API_BASE_URL || process.env.NEXT_PUBLIC_API_BASE_URL || "").replace(/\/$/, "");
  if (!apiBase) return null;

  const path = request.nextUrl.pathname + request.nextUrl.search;
  const url = `${apiBase}/seo/document?path=${encodeURIComponent(path)}`;
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 2000);

  try {
    const response = await fetch(url, {
      headers: {
        Accept: "application/json",
        "X-Seo-Site": request.nextUrl.origin,
      },
      cache: "no-store",
      signal: controller.signal,
    });
    // Как и в seo-server, учитываем подтверждённый документ об удалении.
    if (!response.ok && response.status !== 404 && response.status !== 410) return null;
    const payload = (await response.json()) as SeoDocumentResponse;
    if (payload.data?.kind === "not_found" && [404, 410].includes(response.status)) {
      return { ...payload.data, http_status: response.status };
    }
    return payload.data ?? null;
  } catch {
    return null;
  } finally {
    clearTimeout(timeout);
  }
}

export async function middleware(request: NextRequest) {
  const { pathname } = request.nextUrl;

  // GEO: Markdown-представление главной. Аудит 2026-11-20
  // (geo-markdown-response) просил отдавать Markdown на `Accept: text/markdown`
  // либо публиковать /index.md. Контент собирает бэкенд, витрина только
  // маршрутизирует запрос на тот же route handler, что и /index.md.
  const accept = request.headers.get("accept") || "";
  if ((pathname === "/" || pathname === "/index.md") && accept.includes("text/markdown")) {
    const url = request.nextUrl.clone();
    url.pathname = "/index-md";
    return NextResponse.rewrite(url);
  }

  const isSeoPath = SEO_PATH.test(pathname);
  const isLegacyProductsPath = LEGACY_PRODUCTS_PATH.test(pathname);
  const isLegacyCategoryQuery = pathname === "/catalog" && request.nextUrl.searchParams.has("category");
  const document = isSeoPath || isLegacyProductsPath || isLegacyCategoryQuery
    ? await fetchSeoDocument(request)
    : null;

  if (document?.redirect_to) {
    const status = Number(document.http_status);
    if ([301, 302, 303, 307, 308].includes(status)) {
      try {
        const parsed = new URL(document.redirect_to, request.nextUrl.origin);
        const target = new URL(`${parsed.pathname}${parsed.search}${parsed.hash}`, request.nextUrl.origin);
        return NextResponse.redirect(target, status);
      } catch {
        // Invalid redirect targets fall through to the normal page handling.
      }
    }
  }

  const isStatusPage = pathname === "/404" || pathname === "/410";
  if (isStatusPage || document?.kind === "gone" || (isSeoPath && document?.kind === "not_found")) {
    const status = pathname === "/410" || document?.kind === "gone" || document?.http_status === 410 ? 410 : 404;
    const init = {
      status,
      headers: applySecurityHeaders(new Headers({
        "X-Robots-Tag": "noindex, follow",
        "Cache-Control": "no-store",
      })),
    };
    // Сохраняем исходный URL и HTTP-статус, а разметку и поиск отдаёт сама витрина.
    return isStatusPage
      ? NextResponse.next(init)
      : NextResponse.rewrite(new URL(`/${status}`, request.url), init);
  }

  if (pathname === "/") {
    const hasCookie = request.cookies.size > 0;
    const response = NextResponse.next();

    if (!hasCookie) {
      response.headers.set(
        "Cache-Control",
        "public, s-maxage=300, stale-while-revalidate=600, max-age=60",
      );
    } else {
      response.headers.set("Cache-Control", "private, no-cache, must-revalidate");
    }

    return response;
  }

  return NextResponse.next();
}

export const config = {
  matcher: [
    "/",
    "/404",
    "/410",
    "/product/:path*",
    "/catalog/:path*",
    "/blog/:path*",
    "/:legacyPath*/products/:productPath*",
  ],
};
