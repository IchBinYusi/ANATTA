import { useShop } from "../store";
import { Cards, Mark } from "../components/Shared";
import { impermanceLookbook, products } from "../data/catalog";
export function ImpermancePage() {
  const { lang } = useShop();
  return (
    <>
      <div className="editorial-heading">
        <small className="kicker">26 WINTER COLLECTION</small>
        <h1>
          <Mark />
        </h1>
        <p>
          {lang === "KR"
            ? "머무르지 않는 형태를 위한 겨울 컬렉션."
            : "A winter collection for forms that never stay still."}
        </p>
      </div>
      <div className="sequence">
        {impermanceLookbook.slice(0, 9).map((plate, i) => (
          <img
            key={plate.src}
            src={plate.src}
            alt={plate.alt}
            className={plate.orientation === "landscape" ? "wide" : undefined}
            loading={i > 0 ? "lazy" : undefined}
            decoding="async"
          />
        ))}
      </div>
      <h2 className="section-heading">Capsule collection</h2>
      <Cards list={products.filter((p) => p.best)} />
    </>
  );
}
