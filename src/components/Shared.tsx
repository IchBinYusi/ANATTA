import { useEffect, useRef, type ReactNode } from "react";
import { Link } from "react-router-dom";
import { X } from "lucide-react";
import { brand } from "../data/brand";
import type { Product } from "../data/catalog";
import { useShop } from "../store";
export function Mark() {
  return (
    <span
      className="mark"
      style={{
        fontFamily: brand.impermanceFont,
        fontStyle: "normal",
        fontWeight: 400,
        letterSpacing: "0.01em",
      }}
    >
      impermance
    </span>
  );
}
export function Cards({ list }: { list: Product[] }) {
  const { price } = useShop();
  return (
    <div className="product-grid">
      {list.map((p) => (
        <Link className="product-card" key={p.id} to={"/product/" + p.id}>
          <div className="photo">
            <img loading="lazy" src={p.image} alt={p.name} />
            {p.image !== p.detail && (
              <img className="alternate" src={p.detail} alt="" />
            )}
          </div>
          <div className="caption">
            {p.name}
            <small>{price(p.price)}</small>
          </div>
        </Link>
      ))}
    </div>
  );
}
export function Panel({
  name,
  children,
  left = false,
}: {
  name: string;
  children: ReactNode;
  left?: boolean;
}) {
  const { open } = useShop(),
    ref = useRef<HTMLElement>(null);
  useEffect(() => {
    const prior = document.activeElement as HTMLElement,
      overflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    ref.current?.querySelector("button")?.focus();
    function keys(e: KeyboardEvent) {
      if (e.key === "Escape") open("");
      if (e.key === "Tab") {
        const nodes = Array.from(
          ref.current?.querySelectorAll<HTMLElement>(
            "button,a[href],input,select",
          ) ?? [],
        ).filter((n) => !n.closest("[inert]"));
        const first = nodes[0],
          last = nodes.at(-1);
        if (e.shiftKey && document.activeElement === first) {
          e.preventDefault();
          last?.focus();
        } else if (!e.shiftKey && document.activeElement === last) {
          e.preventDefault();
          first?.focus();
        }
      }
    }
    document.addEventListener("keydown", keys);
    return () => {
      document.body.style.overflow = overflow;
      document.removeEventListener("keydown", keys);
      prior?.focus();
    };
  }, [open]);
  return (
    <div className="backdrop" onClick={() => open("")}>
      <aside
        ref={ref}
        role="dialog"
        aria-modal="true"
        aria-label={name}
        className={"panel " + (left ? "left" : "right")}
        onClick={(e) => e.stopPropagation()}
      >
        <button
          className="close"
          aria-label={"Close " + name}
          onClick={() => open("")}
        >
          <X />
        </button>
        {children}
      </aside>
    </div>
  );
}
