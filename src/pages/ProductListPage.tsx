import { useState } from "react";
import { Link, useSearchParams } from "react-router-dom";
import { products, label, categories, productUrl } from "../data/catalog";
import { Cards } from "../components/Shared";
export function ProductListPage() {
  const [params] = useSearchParams(),
    cat = params.get("category") || "all",
    sub = params.get("sub"),
    [sort, set] = useState("New");
  const subs = categories[cat] ?? [];
  const tabs = subs.length
    ? ["all", ...subs]
    : ["all", ...Object.keys(categories).filter((key) => key !== "all")];
  const current = subs.length ? sub || "all" : cat;
  const list = products.filter(
    (p) =>
      (cat === "all" ||
        (cat === "new" && p.fresh) ||
        (cat === "best" && p.best) ||
        p.category === cat) &&
      (!sub || p.sub === sub),
  );
  if (sort === "Name") list.sort((a, b) => a.name.localeCompare(b.name));
  if (sort.includes("Price"))
    list.sort((a, b) => (a.price - b.price) * (sort === "Low Price" ? 1 : -1));
  if (sort === "Best") list.sort((a, b) => Number(b.best) - Number(a.best));
  return (
    <>
      <h1 className="bar-title">{label(cat)}</h1>
      <div className="tabs">
        <nav aria-label="Product categories">
          {tabs.map((v) => (
            <Link
              key={v}
              aria-current={current === v ? "page" : undefined}
              to={
                subs.length
                  ? productUrl(cat, v === "all" ? undefined : v)
                  : productUrl(v)
              }
            >
              {label(v)}
            </Link>
          ))}
        </nav>
        <select
          aria-label="Sort products"
          value={sort}
          onChange={(e) => set(e.target.value)}
        >
          {["New", "Name", "Low Price", "High Price", "Best"].map((x) => (
            <option key={x}>{x}</option>
          ))}
        </select>
      </div>
      <Cards list={list} />
      {!list.length && <p className="wrap">No products in this selection.</p>}
    </>
  );
}
