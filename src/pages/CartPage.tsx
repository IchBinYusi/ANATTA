import { Link } from "react-router-dom";
import { useShop } from "../store";
import { products } from "../data/catalog";
export function Bag() {
  const s = useShop();
  return (
    <>
      <h1>
        Shopping bag <sup>({s.count})</sup>
      </h1>
      {s.items.map((item, i) => {
        const p = products.find((x) => x.id === item.id);
        if (!p) return null;
        const variant = [item.color, item.size].filter(Boolean).join(" / ");
        return (
          <article
            className="bag-item"
            key={[item.id, item.color, item.size].join(":")}
          >
            <Link to={"/product/" + p.id} onClick={() => s.open("")}>
              <img src={p.image} alt={p.name} />
            </Link>
            <div>
              <strong>{p.name}</strong>
              {variant && <p>{variant}</p>}
              <div className="quantity">
                <button
                  aria-label="Decrease quantity"
                  onClick={() => s.quantity(i, -1)}
                >
                  −
                </button>
                {item.qty}
                <button
                  aria-label="Increase quantity"
                  onClick={() => s.quantity(i, 1)}
                >
                  +
                </button>
              </div>
              <small>{s.price(p.price * item.qty)}</small>
              <button
                className="remove"
                onClick={() => s.quantity(i, -item.qty)}
              >
                Remove
              </button>
            </div>
          </article>
        );
      })}
      {s.count ? (
        <p className="total">
          Subtotal <b>{s.price(s.total)}</b>
        </p>
      ) : (
        <p>Your bag is empty.</p>
      )}
      <Link
        className="text-link"
        to="/product?category=all"
        onClick={() => s.open("")}
      >
        Continue shopping ↗
      </Link>
    </>
  );
}
export function CartPage() {
  return (
    <div className="wrap">
      <Bag />
    </div>
  );
}
