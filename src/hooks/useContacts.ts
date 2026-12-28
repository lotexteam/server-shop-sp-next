"use client";

import { useEffect, useState } from "react";
import { fetchContacts, type ShopContacts } from "@/lib/api";

let cache: ShopContacts | null = null;
let inflight: Promise<ShopContacts> | null = null;

export async function loadContacts(force = false): Promise<ShopContacts> {
  if (!force && cache) return cache;
  if (inflight) return inflight;
  inflight = fetchContacts()
    .then((c) => {
      cache = c;
      return c;
    })
    .finally(() => {
      inflight = null;
    });
  return inflight;
}

export function useContacts({ refresh = false } = {}) {
  const [contacts, setContacts] = useState<ShopContacts | null>(refresh ? null : cache);
  const [loading, setLoading] = useState(refresh || !cache);

  useEffect(() => {
    let cancelled = false;
    void loadContacts(refresh).then((c) => {
      if (!cancelled) {
        setContacts(c);
        setLoading(false);
      }
    });
    return () => {
      cancelled = true;
    };
  }, [refresh]);

  return { contacts, loading };
}
