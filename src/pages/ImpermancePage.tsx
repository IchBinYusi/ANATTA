import { ImpermanceStatement } from "../components/ImpermanceStatement";
import { Cards, Mark } from "../components/Shared";
import { impermanceLookbook, products } from "../data/catalog";
export function ImpermancePage() {
  return (
    <>
      <div className="editorial-heading">
        <small className="kicker">26 WINTER COLLECTION</small>
        <h1>
          <Mark />
        </h1>
        <ImpermanceStatement />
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
