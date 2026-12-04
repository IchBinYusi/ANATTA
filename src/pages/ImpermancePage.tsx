import { useShop } from "../store";
import { Cards, Mark } from "../components/Shared";
import { products } from "../data/catalog";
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
        <img src="/images/hero-01.jpg" alt="Winter campaign portrait" />
        <img src="/images/hero-02.jpg" alt="Woven tapestry detail" />
      </div>
      <h2 className="section-heading">Capsule collection</h2>
      <Cards list={products.filter((p) => p.best)} />
    </>
  );
}
