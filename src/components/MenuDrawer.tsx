import { useState } from "react";
import { Link } from "react-router-dom";
import { ChevronRight, ChevronLeft } from "lucide-react";
import { Mark, Panel } from "./Shared";
import { categories, label, productUrl } from "../data/catalog";
import { useShop } from "../store";
export function MenuDrawer() {
  const [depth, setDepth] = useState(0),
    [category, setCategory] = useState("tops"),
    s = useShop();
  const link = (text: string, url: string) => (
    <Link key={text} to={url} onClick={() => s.open("")}>
      {text}
    </Link>
  );
  const forward = (text: string, go: () => void) => (
    <button key={text} onClick={go}>
      {text}
      <ChevronRight />
    </button>
  );
  const back = (text: string) => (
    <button className="back" onClick={() => setDepth(depth - 1)}>
      <ChevronLeft />
      {text}
    </button>
  );
  return (
    <Panel name="menu" left>
      <div className="menu-window">
        <div
          className="menu-track"
          style={{ transform: "translateX(-" + depth * 100 + "%)" }}
        >
          <section inert={depth !== 0}>
            <Link to="/impermance" onClick={() => s.open("")}>
              <Mark />
            </Link>
            {link("BEST ITEM", productUrl("best"))}
            {forward("PRODUCT", () => setDepth(1))}
            {["archive", "brand", "notice"].map((x) => link(label(x), "/" + x))}
            <div className="secondary">
              <button onClick={() => s.open("search")}>search</button>
              {link("Register / Login", s.user ? "/mypage" : "/login")}
            </div>
          </section>
          <section inert={depth !== 1}>
            {back("PRODUCT")}
            {Object.entries(categories).map(([key, subs]) =>
              subs.length
                ? forward(label(key), () => {
                    setCategory(key);
                    setDepth(2);
                  })
                : link(label(key), productUrl(key)),
            )}
          </section>
          <section inert={depth !== 2}>
            {back(label(category))}
            {link("ALL", productUrl(category))}
            {categories[category].map((v) =>
              link(label(v), productUrl(category, v)),
            )}
          </section>
        </div>
      </div>
    </Panel>
  );
}
