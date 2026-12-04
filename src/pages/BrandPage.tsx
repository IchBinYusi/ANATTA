import { useShop } from "../store";
import { useState } from "react";
import { brand, palette } from "../data/brand";
const colors = [
  ["Warm Ivory", palette.warmIvory],
  ["Warm Grey", palette.warmGrey],
  ["Deep Taupe", palette.deepTaupe],
  ["Charcoal Grey", palette.charcoalGrey],
  ["Charcoal Black", palette.charcoalBlack],
];
export function BrandPage() {
  const { lang } = useShop();
  const [active, set] = useState(0);
  return (
    <div className="wrap">
      <small className="kicker">BRAND</small>
      <h1>ANATTA (아낫따)</h1>
      <p lang="ko">ANATTA : 팔리어로 무아(無我). an(아니다) + attā(자아) = 고정된 자아는 없다</p>
      <p>
        {lang === "EN"
          ? "ANATTA (Pāli for non-self): an (not) + attā (self) — there is no fixed self. Translated into garments, the same piece takes on a different silhouette and expression each time it is worn."
          : "브랜드 철학 전체를 이름 하나로 압축하고자 함. 브랜드 이름을 옷으로 번역하면, 같은 옷이지만 매번 다른 모습이 된다는 의미를 가질 수 있음."}
      </p>
      <div className="brand-logos">
        <figure>
          <img src={brand.innerWordmark} alt="ANATTA" />
          <figcaption>Primary Logo</figcaption>
        </figure>
        <figure>
          <img src={brand.secondaryDark} alt="ANATTA" />
          <figcaption>Secondary Logo</figcaption>
        </figure>
      </div>
      <h2>[ANATTA Color]</h2>
      <div className="palette">
        {colors.map(([name, hex], i) => (
          <button
            aria-label={name}
            aria-pressed={i === active}
            key={hex}
            style={{ background: hex }}
            onClick={() => set(i)}
          />
        ))}
      </div>
      <p aria-live="polite">{colors[active].join(" · ")}</p>
    </div>
  );
}
