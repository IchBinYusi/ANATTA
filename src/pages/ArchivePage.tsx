import { useState } from "react";
import { Link } from "react-router-dom";
import { archives } from "../data/catalog";
export function ArchivePage() {
  const [year, set] = useState("ALL");
  return (
    <div className="archive-stage">
      <img
        className="archive-bg"
        src="/images/archive-bg.jpg"
        alt=""
        aria-hidden="true"
        fetchPriority="high"
      />
      <h1 className="bar-title">ARCHIVE</h1>
      <div className="tabs">
        {["ALL", "26"].map((v) => (
          <button key={v} aria-pressed={v === year} onClick={() => set(v)}>
            {v}
          </button>
        ))}
      </div>
      <div className="archive-grid">
        {archives
          .filter((a) => year === "ALL" || a.year === year)
          .map((a) => (
            <article className="archive-card" key={a.slug}>
              <Link to={"/archive/" + a.slug}>
                <img src={a.image} alt={a.name} />
              </Link>
              <div>
                {a.title}
                <Link to={"/archive/" + a.slug}>Read More</Link>
              </div>
            </article>
          ))}
      </div>
    </div>
  );
}
