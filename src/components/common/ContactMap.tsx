"use client";

import { useEffect, useRef } from "react";
import { setHtmlWithScripts } from "@/lib/injectHtml";
import dynamic from "next/dynamic";
import type { ShopContacts } from "@/lib/api";
import type { ContactsMapLibreProps } from "./ContactsMapLibre";

const ContactsMapLibre = dynamic(() => import("./ContactsMapLibre"), {
  ssr: false,
  loading: () => <div className="h-full w-full animate-pulse bg-muted" />,
});

type MapSettings =
  | { provider: "maplibre"; point: ContactsMapLibreProps }
  | { provider: "widget"; html: string }
  | { provider: "iframe"; src: string };

export function contactMapSettings(contacts: ShopContacts | null): MapSettings | null {
  if (!contacts) return null;
  if (contacts.mapProvider === "maplibre") {
    const { lat, lng, zoom, title, style, styleUrl } = contacts.maplibre;
    if (lat == null || lng == null || !Number.isFinite(lat) || !Number.isFinite(lng)
      || Math.abs(lat) > 90 || Math.abs(lng) > 180) return null;
    return { provider: "maplibre", point: { lat, lng, zoom: zoom ?? 15, title, style, styleUrl } };
  }

  const embed = contacts.mapEmbed?.trim();
  if (!embed || typeof document === "undefined") return null;

  // Разбираем код из CMS в неактивном шаблоне.
  const template = document.createElement("template");
  template.innerHTML = embed;
  const widget = template.content.querySelector("iframe[src], script[src]");
  // Совместимость с ранее настроенными JS-виджетами из доверенной CMS.
  if (!widget && template.content.querySelector("script")) return { provider: "widget", html: embed };
  const src = widget?.getAttribute("src")?.trim() || embed;
  if (!/^https:\/\//i.test(src)) return null;
  try {
    const url = new URL(src);
    if (url.username || url.password) return null;
    // Конструктор Яндекса выдаёт и iframe, и JS. Оба открывают одну карту по um.
    if (url.hostname === "api-maps.yandex.ru" && url.pathname.startsWith("/services/constructor/")) {
      if (!url.searchParams.get("um")) return null;
      url.hostname = "yandex.ru";
      url.pathname = "/map-widget/v1/";
      url.searchParams.set("source", "constructor");
    } else if (widget?.tagName === "SCRIPT") {
      return { provider: "widget", html: embed };
    }
    return { provider: "iframe", src: url.href };
  } catch {
    return null;
  }
}

function CmsWidget({ html }: { html: string }) {
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (ref.current) setHtmlWithScripts(ref.current, html);
  }, [html]);
  return <div className="h-full w-full [&_iframe]:h-full [&_iframe]:w-full" ref={ref} />;
}

export function ContactMap({ settings }: { settings: MapSettings }) {
  if (settings.provider === "widget") return <CmsWidget html={settings.html} />;
  if (settings.provider === "maplibre") {
    return <ContactsMapLibre {...settings.point} className="h-full min-h-0" />;
  }
  return (
    <iframe
      src={settings.src}
      title="Расположение офиса"
      className="block h-full w-full border-0"
      loading="lazy"
      allowFullScreen
    />
  );
}
