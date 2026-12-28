import { NotFoundPage } from "@/views/NotFoundPage";

export const dynamic = "force-dynamic";

export const metadata = {
  title: { absolute: "Страница удалена — SERVER-PRICE" },
  alternates: null,
};

export default function GonePage() {
  return <NotFoundPage status={410} />;
}
