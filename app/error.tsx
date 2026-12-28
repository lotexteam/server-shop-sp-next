"use client";

import { useEffect } from "react";
import { PageError } from "@/components/common/PageStatus";

export default function RouteError({
  error,
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  useEffect(() => {
    console.error(error);
  }, [error]);

  return <PageError reset={reset} />;
}
