import { ImpermanceStatement } from "../components/ImpermanceStatement";
import { Link, useParams } from "react-router-dom";
import { archives, products } from "../data/catalog";
import { Cards } from "../components/Shared";
export function ArchiveDetailPage() {
  const { slug } = useParams(),
    a = archives.find((x) => x.slug === slug);
  if (!a) return <h1 className="wrap">Lookbook unavailable</h1>;
  const featured = products;
  return (
    <>
      <div className="editorial-heading">
        <Link className="kicker" to="/archive">
          ← ARCHIVE
        </Link>
        <h1>{a.title}</h1>
        <ImpermanceStatement />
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
