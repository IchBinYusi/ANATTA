import { useEffect } from "react";
import { Routes, Route, Link, useLocation } from "react-router-dom";
import { brand } from "./data/brand";
import { Header } from "./components/Header";
import { CustomCursor } from "./components/CustomCursor";
import { CartDrawer } from "./components/CartDrawer";
import { MenuDrawer } from "./components/MenuDrawer";
import { SearchOverlay } from "./components/SearchOverlay";
import { HomePage } from "./pages/HomePage";
import { ProductListPage } from "./pages/ProductListPage";
import { ProductDetailPage } from "./pages/ProductDetailPage";
import { ArchivePage } from "./pages/ArchivePage";
import { ArchiveDetailPage } from "./pages/ArchiveDetailPage";
import { BrandPage } from "./pages/BrandPage";
import { NoticePage } from "./pages/NoticePage";
import { CartPage } from "./pages/CartPage";
import { MyPagePage } from "./pages/MyPagePage";
import { LoginPage } from "./pages/LoginPage";
import { SearchPage } from "./pages/SearchPage";
import { ImpermancePage } from "./pages/ImpermancePage";
import { ShopProvider, useShop } from "./store";
function Storefront() {
  const location = useLocation(),
    { open, overlay, lang } = useShop();
  useEffect(() => {
    open("");
    window.scrollTo(0, 0);
  }, [location.key, open]);
  useEffect(() => {
    document.documentElement.lang = lang.toLowerCase() === "kr" ? "ko" : "en";
  }, [lang]);
  useEffect(() => {
    const mq = window.matchMedia?.("(prefers-color-scheme: dark)");
    if (!mq) return;

    const icon =
      document.head.querySelector<HTMLLinkElement>('link[rel="icon"][data-dynamic-favicon="true"]') ??
      document.createElement("link");
    icon.rel = "icon";
    icon.type = "image/png";
    icon.dataset.dynamicFavicon = "true";

    const sync = () => {
      icon.href = mq.matches ? brand.secondaryWarm : brand.secondaryDark;
    };
    sync();
    document.head.append(icon);
    mq.addEventListener("change", sync);
    return () => {
      mq.removeEventListener("change", sync);
      icon.remove();
    };
  }, []);
  return (
    <>
      <Header />
      <main className={location.pathname === "/" ? "" : "inner"}>
        <Routes>
          <Route path="/" element={<HomePage />} />
          <Route path="/impermance" element={<ImpermancePage />} />
          <Route path="/product" element={<ProductListPage />} />
          <Route
            path="/product/:id"
            element={<ProductDetailPage key={location.pathname} />}
          />
          <Route path="/archive" element={<ArchivePage />} />
          <Route path="/archive/:slug" element={<ArchiveDetailPage />} />
          <Route path="/brand" element={<BrandPage />} />
          <Route path="/notice" element={<NoticePage />} />
          <Route path="/search" element={<SearchPage />} />
          <Route path="/cart" element={<CartPage />} />
          <Route path="/login" element={<LoginPage />} />
          <Route path="/mypage" element={<MyPagePage />} />
          <Route
            path="*"
            element={
              <div className="wrap">
                <h1>Page unavailable</h1>
                <Link to="/">Return home</Link>
              </div>
            }
          />
        </Routes>
      </main>
      <footer>
        <div className="footer-info">
          <Link className="footer-logo" to="/">
            <img src={brand.innerWordmark} alt="ANATTA" />
          </Link>
          <p>ANATTA STUDIO</p>
          <p>BUSINESS NUMBER. 504-12-84920</p>
          <p>ADD. 대구광역시 중구 동성로 2길 42, 2F (ANATTA STUDIO)</p>
          <p>010 - 7295 - 9024 / anatta@naver.com</p>
          <p className="footer-copy">© ANATTA. All Rights Reserved.</p>
        </div>
        <div className="footer-links">
          <nav aria-labelledby="footer-anatta">
            <h2 id="footer-anatta">ANATTA</h2>
            <Link to="/brand">About</Link>
            <Link to="/impermance">EDITORIAL</Link>
            <Link to="/archive">ARCHIVE</Link>
            <Link to="/notice">STOCKIST</Link>
            <Link to="/notice">CONTACT</Link>
          </nav>
          <nav aria-labelledby="footer-info">
            <h2 id="footer-info">INFO</h2>
            <Link to="/notice">REFUND POLICY</Link>
            <Link to="/notice">PRIVACY POLICY</Link>
            <Link to="/notice">TERMS OF SERVICE</Link>
          </nav>
          <nav aria-labelledby="footer-connect">
            <h2 id="footer-connect">CONNECT</h2>
            <a href="https://www.instagram.com" target="_blank" rel="noreferrer">INSTAGRAM</a>
          </nav>
        </div>
      </footer>
      {overlay === "menu" && <MenuDrawer />}
      {overlay === "search" && <SearchOverlay />}
      {overlay === "cart" && <CartDrawer />}
      <CustomCursor />
    </>
  );
}
export default function App() {
  return (
    <ShopProvider>
      <Storefront />
    </ShopProvider>
  );
}
