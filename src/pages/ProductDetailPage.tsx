import { Link, useParams } from "react-router-dom";
import { products, label, productUrl } from "../data/catalog";
import { useShop } from "../store";
export function ProductDetailPage() {
  const { id } = useParams(),
    p = products.find((x) => x.id === id),
    s = useShop();
  if (!p) return <h1 className="wrap">Product unavailable</h1>;
  return (
    <div className="details">
      <div>
        {p.gallery.map((plate, i) => (
          <div
            className={plate.orientation === "landscape" ? "gallery-image landscape" : "gallery-image"}
            key={plate.src}
          >
            <img
              src={plate.src}
              alt={plate.alt}
              loading={i > 0 ? "lazy" : undefined}
              decoding="async"
            />
          </div>
        ))}
      </div>
      <section className="buy">
        <Link className="kicker" to={productUrl(p.category)}>
          {label(p.category)}
        </Link>
        <h1>{p.name}</h1>
        <p>{s.price(p.price)}</p>
        <p className="description">{p.description}</p>
        <button className="solid" onClick={() => s.add(p.id, "", "")}>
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
