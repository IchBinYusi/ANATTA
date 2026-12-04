import { useState } from "react";
import { Link, useLocation } from "react-router-dom";
import { Globe, Menu, Search, ShoppingBag, UserRound } from "lucide-react";
import { brand } from "../data/brand";
import { useShop } from "../store";
export function Header() {
  const home = useLocation().pathname === "/",
    s = useShop(),
    [locale, setLocale] = useState(false);
  return (
    <header className={home ? "on-hero" : ""}>
      <div className="cluster">
        <button
          aria-label="Open menu"
          className="menu-trigger"
          onClick={() => s.open("menu")}
        >
          <Menu size={28} strokeWidth={1.6} />
        </button>
        <Link
          className="logo"
          style={{ color: home ? brand.heroLogo : brand.innerLogo }}
          to="/"
        >
          <img
            className="header-wordmark"
            src={home ? brand.heroWordmark : brand.innerWordmark}
            alt={brand.name}
          />
        </Link>
      </div>
      <nav className="utilities">
        <button
          aria-label="Currency and language"
          aria-expanded={locale}
          onClick={() => setLocale(!locale)}
        >
          <Globe />
        </button>
        {locale && (
          <div className="locale">
            {["KRW", "USD", "KR", "EN"].map((v) => (
              <button
                aria-pressed={v === s.currency || v === s.lang}
                key={v}
                onClick={() => {
                  if (v.length === 3) s.setCurrency(v);
                  else s.setLang(v);
                  setLocale(false);
                }}
              >
                {v}
              </button>
            ))}
          </div>
        )}
        <Link to={s.user ? "/mypage" : "/login"}>{s.user || "LOGIN"}</Link>
        <Link aria-label="MYPAGE" to="/mypage">
          <UserRound />
          <span>MYPAGE</span>
        </Link>
        <button aria-label="SEARCH" onClick={() => s.open("search")}>
          <Search />
          <span>SEARCH</span>
        </button>
        <button aria-label={"CART " + s.count} onClick={() => s.open("cart")}>
          <ShoppingBag />
          <span>CART</span> ({s.count})
        </button>
      </nav>
    </header>
  );
}
