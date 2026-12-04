import { useState } from "react";
import { Link, useSearchParams } from "react-router-dom";
import { Search } from "lucide-react";
import { products, archives, label } from "../data/catalog";
import { useShop } from "../store";
export function SearchContent({ initial = "" }: { initial?: string }) {
  const [q, set] = useState(initial),
    s = useShop(),
    query = q.trim().toLowerCase(),
    items = products.filter((p) =>
      [p.name, p.category, label(p.sub)]
        .join(" ")
        .toLowerCase()
        .includes(query),
    ),
    looks = archives.filter((a) => a.title.toLowerCase().includes(query));
  return (
    <>
      <h1>Search</h1>
      <label className="search-input">
        <Search size={18} />
        <input
          type="search"
          aria-label="Search products and archives"
          placeholder="Search products and archives"
          value={q}
          onChange={(e) => set(e.target.value)}
        />
      </label>
      <h2>Products</h2>
      {items.map((p) => (
        <Link
          className="result"
          onClick={() => s.open("")}
          to={"/product/" + p.id}
          key={p.id}
        >
          <img src={p.image} alt="" />
          {p.name}
        </Link>
      ))}
      <h2>Archive</h2>
      {looks.map((a) => (
        <Link
          className="result"
          key={a.slug}
          onClick={() => s.open("")}
          to={"/archive/" + a.slug}
        >
          {a.title}
        </Link>
      ))}
      {!items.length && !looks.length && <p>No results for “{q}”.</p>}
    </>
  );
}
export function SearchPage() {
  const [params] = useSearchParams();
  return (
    <div className="wrap">
      <SearchContent initial={params.get("q") || ""} />
    </div>
  );
}
