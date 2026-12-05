import { Link } from "react-router-dom";
import { ArrowUpRight } from "lucide-react";
import { brand } from "../data/brand";
import { label, productUrl } from "../data/catalog";

const categoryPhotos = [
  { category: "outwear", image: "/images/lookbook/lookbook-03-dark-front-pockets.jpg" },
  { category: "tops", image: "/images/lookbook/lookbook-10-light-front-open.jpg" },
  { category: "dress", image: "/images/lookbook/lookbook-04-dark-power-pose.jpg" },
];

export function HomePage() {
  return (
    <>
      <section className="hero">
        <img src="/images/hero-01.jpg" alt="impermance" fetchPriority="high" />
        <div className="hero-shade" />
      </section>
      <section className="category-photos" aria-label="Shop by category">
        {categoryPhotos.map(({ category, image }) => (
          <Link key={category} aria-label={label(category)} to={productUrl(category)}>
            <img src={image} alt="" loading="lazy" decoding="async" />
          </Link>
        ))}
      </section>
      <Link className="campaign-band" aria-label="26 WINTER [impermance]" to="/archive/impermance">
        <img
          src="/images/archive-01.jpg"
          alt="26 WINTER impermance editorial portrait"
          loading="lazy"
          decoding="async"
        />
      </Link>
      <Link className="brand-band" to="/brand">
        <img src={brand.secondaryDark} alt="" />
        <span>ANATTA (아낫따) · Brand philosophy</span>
        <ArrowUpRight />
      </Link>
    </>
  );
}
