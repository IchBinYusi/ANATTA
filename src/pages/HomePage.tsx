import { Link } from "react-router-dom";
import { ArrowUpRight } from "lucide-react";
import { brand } from "../data/brand";

export function HomePage() {
  return (
    <>
      <section className="hero">
        <img src="/images/hero-01.jpg" alt="impermance" fetchPriority="high" />
        <div className="hero-shade" />
      </section>
      <section className="home-pair" aria-label="Featured pieces">
        <Link to="/product/collar-coat" aria-label="Convertible Collar Jacket">
          <img src="/images/lookbook/lookbook-06-dark-back-detail.jpg" alt="" loading="lazy" decoding="async" />
        </Link>
        <Link to="/product/draped-pants" aria-label="Straight-Leg Trousers">
          <img src="/images/lookbook/detail-06-dark-back-patch.jpg" alt="" loading="lazy" decoding="async" />
        </Link>
      </section>
      <Link className="campaign-band" aria-label="26 WINTER [impermance]" to="/archive/impermance">
        <img
          src="/images/archive-01.jpg"
          alt="26 WINTER impermance collar portrait"
          loading="lazy"
          decoding="async"
        />
      </Link>
      <section className="home-pair" aria-label="Editorial study">
        <Link to="/impermance" aria-label="26 WINTER COLLECTION">
          <img src="/images/lookbook/lookbook-14-dark-downward-gaze.jpg" alt="" loading="lazy" decoding="async" />
        </Link>
        <Link to="/archive/impermance" aria-label="26 WINTER [impermance] lookbook">
          <img src="/images/lookbook/lookbook-07-dark-motion-blur.jpg" alt="" loading="lazy" decoding="async" />
        </Link>
      </section>
      <Link className="brand-band" to="/brand">
        <img src={brand.secondaryDark} alt="" />
        <span>ANATTA (아낫따) · Brand philosophy</span>
        <ArrowUpRight />
      </Link>
    </>
  );
}
