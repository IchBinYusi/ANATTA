import { useShop } from "../store";
export function NoticePage() {
  const { lang } = useShop();
  return (
    <div className="wrap">
      <h1>Studio notice</h1>
      <h2>26 Winter collection</h2>
      <p>
        {lang === "KR"
          ? "겨울 컬렉션과 에디토리얼을 온라인 스튜디오에서 만나보세요."
          : "Discover the winter collection and editorial at our online studio."}
      </p>
      <h2>Stockists</h2>
      <p>ANATTA Online Studio · Seoul, Korea</p>
      <h2>Q&A</h2>
      <details>
        <summary>
          {lang === "KR"
            ? "사이즈는 어떻게 선택하나요?"
            : "How do I choose a size?"}
        </summary>
        <p>
          {lang === "KR"
            ? "제품 상세 페이지의 Sizing 항목에서 확인해 주세요."
            : "Open Sizing on the product page to see the available options."}
        </p>
      </details>
      <details>
        <summary>
          {lang === "KR"
            ? "장바구니는 어디에 저장되나요?"
            : "Where is my bag saved?"}
        </summary>
        <p>
          {lang === "KR"
            ? "선택한 상품은 현재 브라우저에 저장됩니다."
            : "Your selections are saved in this browser."}
        </p>
      </details>
    </div>
  );
}
