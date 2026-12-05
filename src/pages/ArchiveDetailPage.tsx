import { useShop } from "../store";
import { Link, useParams } from "react-router-dom";
import { archives, products } from "../data/catalog";
import { Cards } from "../components/Shared";
export function ArchiveDetailPage() {
  const { lang } = useShop();
  const { slug } = useParams(),
    a = archives.find((x) => x.slug === slug);
  if (!a) return <h1 className="wrap">Lookbook unavailable</h1>;
  const index = archives.indexOf(a),
    featured = products.slice(index * 2, index * 2 + 3);
  return (
    <>
      <div className="editorial-heading">
        <Link className="kicker" to="/archive">
          ← ARCHIVE
        </Link>
        <h1>{a.title}</h1>
        <p>
          {lang === "KR"
            ? "빛이 스쳐 간 자리, 옷의 윤곽만이 조용히 남는다."
            : "Where the light has passed, the outline of a garment quietly remains."}
        </p>
      </div>
      <div className="sequence">
        {a.plates.map((plate, i) => (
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
      <h2 className="section-heading">Featured pieces</h2>
      <Cards list={featured} />
    </>
  );
}
