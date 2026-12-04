import { useState } from "react";
import { Link, useParams } from "react-router-dom";
import { products, label, productUrl } from "../data/catalog";
import { useShop } from "../store";
export function ProductDetailPage() {
  const { id } = useParams(),
    p = products.find((x) => x.id === id),
    s = useShop(),
    [size, setSize] = useState(""),
    [color, setColor] = useState("Charcoal"),
    [error, setError] = useState(false);
  if (!p) return <h1 className="wrap">Product unavailable</h1>;
  const gallery =
    p.id === "collar-coat"
      ? [p.image, p.detail, "/images/hero-02.jpg"]
      : [p.image, p.detail];
  return (
    <div className="details">
      <div>
        {gallery.map((src, i) => (
          <div className={"gallery-image shot-" + i} key={i}>
            <img src={src} alt={p.name + (i ? " detail" : "")} />
          </div>
        ))}
      </div>
      <section className="buy">
        <Link className="kicker" to={productUrl(p.category)}>
          {label(p.category)}
        </Link>
        <h1>{p.name}</h1>
        <p>{s.price(p.price)}</p>
        <p className="description">
          {s.lang === "KR"
            ? "간결한 선과 섬세한 질감으로 완성한 아나타의 실루엣."
            : "An ANATTA silhouette shaped by quiet lines and tactile surfaces."}
        </p>
        <p>COLOR — {color}</p>
        <div className="options">
          {["Charcoal", "Taupe"].map((c, i) => (
            <button
              key={c}
              aria-label={c}
              aria-pressed={color === c}
              className="swatch"
              style={{ background: i ? "#786b61" : "#201c1a" }}
              onClick={() => setColor(c)}
            />
          ))}
        </div>
        <p>SIZE</p>
        <div className="options">
          {p.sizes.map((x) => (
            <button
              key={x}
              aria-pressed={x === size}
              onClick={() => {
                setSize(x);
                setError(false);
              }}
            >
              {x}
            </button>
          ))}
        </div>
        {error && <p role="alert">Please select a size.</p>}
        <button
          className="solid"
          onClick={() => (size ? s.add(p.id, size, color) : setError(true))}
        >
          ADD TO BAG
        </button>
        <details>
          <summary>Fabric & Care</summary>
          <p>Follow the sewn-in care label. Store away from direct sunlight.</p>
        </details>
        <details>
          <summary>Sizing</summary>
          <p>
            {p.sizes.join(" / ")} ·{" "}
            {p.category === "acc"
              ? "Single size accessory."
              : "Choose your usual size for the intended fit."}
          </p>
        </details>
      </section>
    </div>
  );
}
