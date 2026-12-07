import {
  cleanup,
  fireEvent,
  render,
  screen,
  within,
} from "@testing-library/react";
import { MemoryRouter } from "react-router-dom";
import { afterEach, expect, it, vi } from "vitest";
import { brand } from "../data/brand";
import App from "../App";
import { categories, impermanceLookbook, label, productUrl } from "../data/catalog";
import { readdirSync, readFileSync } from "node:fs";
const css = readFileSync("src/styles/site.css", "utf8");
function start(path = "/") {
  return render(
    <MemoryRouter initialEntries={[path]}>
      <App />
    </MemoryRouter>,
  );
}
const btn = (name: string) => screen.getByRole("button", { name });
afterEach(() => {
  cleanup();
  localStorage.clear();
});
it("declares a favicon for each color scheme in index.html", () => {
  const html = readFileSync("index.html", "utf8");
  const { head } = new DOMParser().parseFromString(html, "text/html");
  const light = head.querySelector('link[rel="icon"][media="(prefers-color-scheme: light)"]');
  const dark = head.querySelector('link[rel="icon"][media="(prefers-color-scheme: dark)"]');
  expect(light?.getAttribute("href")).toBe("/images/logo-secondary-dark.png");
  expect(dark?.getAttribute("href")).toBe("/images/logo-secondary-warm.png");
});
it.each([
  [true, "/images/logo-secondary-warm.png", "/images/logo-secondary-dark.png"],
  [false, "/images/logo-secondary-dark.png", "/images/logo-secondary-warm.png"],
] as const)("syncs the favicon when dark mode starts as %s and then changes", (matches, initial, next) => {
  const mq = Object.assign(new EventTarget(), { matches });
  const removeListener = vi.spyOn(mq, "removeEventListener");
  const original = window.matchMedia;
  vi.stubGlobal("matchMedia", (query: string) =>
    query === "(prefers-color-scheme: dark)" ? mq : original(query),
  );
  try {
    const view = start();
    const icon = document.head.querySelector('link[rel="icon"][data-dynamic-favicon="true"]');
    expect(icon).toHaveAttribute("href", initial);
    mq.matches = !matches;
    mq.dispatchEvent(new Event("change"));
    expect(icon).toHaveAttribute("href", next);
    view.unmount();
    expect(removeListener).toHaveBeenCalledWith("change", expect.any(Function));
  } finally {
    vi.stubGlobal("matchMedia", original);
  }
});
it("places the hero logo next to the menu and provides all header utilities", () => {
  start();
  const header = within(screen.getByRole("banner")),
    menu = header.getByLabelText("Open menu"),
    logo = header.getByRole("link", { name: "ANATTA" });
  expect(within(logo).getByRole("img")).toHaveAttribute("src", "/images/logo-primary-warm.png");
  expect(menu.nextElementSibling).toBe(logo);
  expect(logo).toHaveStyle({ color: "#e8e1d7" });
  for (const name of ["LOGIN", "MYPAGE"])
    expect(header.getByRole("link", { name })).toBeVisible();
  for (const name of ["SEARCH", "CART 0"])
    expect(header.getByRole("button", { name })).toBeVisible();
  expect(screen.getByRole("img", { name: "impermance" })).toHaveAttribute(
    "src",
    "/images/hero-01.jpg",
  );
  for (const copy of ["26 WINTER COLLECTION", "impermance", "SHOP COLLECTION"])
    expect(screen.queryByText(copy, { exact: true })).not.toBeInTheDocument();
  expect(screen.queryByRole("button", { name: /slide/i })).not.toBeInTheDocument();
});
it("groups the footer links alongside the primary wordmark and studio details", () => {
  start();
  const element = screen.getByRole("contentinfo");
  const footer = within(element);
  const logo = footer.getByRole("link", { name: "ANATTA" });
  expect(logo).toHaveAttribute("href", "/");
  expect(element.querySelectorAll("img")).toHaveLength(1);
  expect(within(logo).getByRole("img")).toHaveAttribute("src", "/images/logo-primary-dark.png");
  for (const text of ["ANATTA STUDIO", "BUSINESS NUMBER. 504-12-84920",
    "ADD. 대구광역시 중구 동성로 2길 42, 2F (ANATTA STUDIO)",
    "010 - 7295 - 9024 / anatta@naver.com", "© ANATTA. All Rights Reserved."]) {
    expect(footer.getByText(text)).toBeVisible();
  }
  const columns = {
    ANATTA: { About: "/brand", EDITORIAL: "/impermance", ARCHIVE: "/archive", STOCKIST: "/notice", CONTACT: "/notice" },
    INFO: { "REFUND POLICY": "/notice", "PRIVACY POLICY": "/notice", "TERMS OF SERVICE": "/notice" },
    CONNECT: { INSTAGRAM: "https://www.instagram.com" },
  };
  for (const [name, links] of Object.entries(columns)) {
    const column = within(footer.getByRole("navigation", { name }));
    expect(column.getByRole("heading", { name })).toBeVisible();
    for (const [label, href] of Object.entries(links)) {
      expect(column.getByRole("link", { name: label })).toHaveAttribute("href", href);
    }
  }
});
it("renders the four editorial rows in order", () => {
  const { container } = start();
  const hero = container.querySelector(".hero")!;
  const featured = screen.getByRole("region", { name: "Featured pieces" });
  const campaign = screen.getByRole("link", { name: "26 WINTER [impermance]" });
  const editorial = screen.getByRole("region", { name: "Editorial study" });

  expect(hero.querySelector("img")).toHaveAttribute("src", "/images/hero-01.jpg");
  expect(hero.nextElementSibling).toBe(featured);
  expect(featured.nextElementSibling).toBe(campaign);
  expect(campaign.nextElementSibling).toBe(editorial);
  expect(screen.queryByRole("link", { name: "ANATTA (아낫따) · Brand philosophy" })).not.toBeInTheDocument();
  expect(campaign).toHaveClass("campaign-band");
  expect(campaign).toHaveAttribute("href", "/archive/impermance");
  expect(campaign.querySelector("img")).toHaveAttribute("src", "/images/archive-01.jpg");

  for (const [row, pieces] of [
    [featured, [
      ["Convertible Collar Jacket", "/product/collar-coat", "lookbook-06-dark-back-detail.jpg"],
      ["Straight-Leg Trousers", "/product/draped-pants", "detail-06-dark-back-patch.jpg"],
    ]],
    [editorial, [
      ["26 WINTER COLLECTION", "/impermance", "lookbook-14-dark-downward-gaze.jpg"],
      ["26 WINTER [impermance] lookbook", "/archive/impermance", "lookbook-07-dark-motion-blur.jpg"],
    ]],
  ] as const) {
    expect(row).toHaveClass("home-pair");
    const links = within(row).getAllByRole("link");
    expect(links).toHaveLength(2);
    pieces.forEach(([name, href, file], i) => {
      expect(links[i]).toHaveAccessibleName(name);
      expect(links[i]).toHaveAttribute("href", href);
      expect(links[i].querySelector("img")).toHaveAttribute("src", "/images/lookbook/" + file);
    });
  }
});
it.each([false, true])("tracks the dual-circle cursor with reduced motion set to %s", (reduce) => {
  const original = window.matchMedia;
  vi.stubGlobal("matchMedia", (query: string) =>
    query === "(prefers-reduced-motion: reduce)" ? { matches: reduce } : original(query),
  );
  vi.useFakeTimers();
  try {
    const view = start();
    const cursor = view.container.querySelector(".cursor")!;
    const secondary = cursor.querySelector(".cursor-orb--secondary");
    expect(cursor.querySelector(".cursor-orb--primary")).toBeInTheDocument();
    expect(secondary).toBeInTheDocument();
    expect(cursor.querySelector("img")).toBeNull();
    expect(css).toMatch(/\.cursor\s*\{[^}]*mix-blend-mode:\s*difference/);
    expect(css).toMatch(/\.cursor-orb--primary\s*\{/);
    expect(css).toMatch(/\.cursor-orb--secondary\s*\{/);
    expect(document.documentElement).toHaveClass("custom-pointer");

    fireEvent.pointerMove(document.body, { clientX: 32, clientY: 40 });
    vi.advanceTimersToNextFrame();
    expect(cursor).toHaveStyle({ transform: "translate3d(32px,40px,0)", opacity: "1" });
    expect(secondary).toHaveStyle({ transform: "translate3d(20px,0px,0)" });

    fireEvent.pointerMove(document.body, { clientX: 82, clientY: 40 });
    vi.advanceTimersToNextFrame();
    expect(cursor).toHaveStyle({ transform: "translate3d(82px,40px,0)" });
    expect(secondary).toHaveStyle({ transform: `translate3d(${reduce ? 20 : -23}px,0px,0)` });
    vi.advanceTimersByTime(1000);
    expect(secondary).toHaveStyle({ transform: "translate3d(20px,0px,0)" });
    expect(vi.getTimerCount()).toBe(0);

    fireEvent.pointerOver(btn("Open menu"));
    expect(cursor).toHaveClass("hover");
    vi.advanceTimersByTime(1000);
    expect(secondary).toHaveStyle({ transform: "translate3d(14px,0px,0)" });
    fireEvent.pointerDown(btn("Open menu"));
    expect(cursor).toHaveClass("pressed");
    fireEvent.pointerUp(btn("Open menu"));
    expect(cursor).not.toHaveClass("pressed");
    fireEvent.pointerOver(document.body);
    expect(cursor).not.toHaveClass("hover");
    fireEvent.pointerLeave(document);
    expect(cursor).toHaveStyle({ opacity: "0" });
    expect(vi.getTimerCount()).toBe(0);
    fireEvent.pointerMove(document.body, { clientX: 250, clientY: 80 });
    vi.advanceTimersToNextFrame();
    expect(secondary).toHaveStyle({ transform: "translate3d(20px,0px,0)" });

    view.unmount();
    expect(document.documentElement).not.toHaveClass("custom-pointer");
  } finally {
    vi.useRealTimers();
    vi.stubGlobal("matchMedia", original);
  }
});
it("registers both Garet weights and the collection typeface from local files", () => {
  const tokens = readFileSync("src/styles/tokens.css", "utf8");
  const faces = tokens.match(/@font-face\s*\{[^}]+\}/g) ?? [];
  for (const [family, weight, file, format] of [
    ["Garet", "400", "garet-book.woff2", "woff2"],
    ["Garet", "800", "garet-heavy.woff2", "woff2"],
    ["Relationship of Melodrame", "400", "relationship-of-melodrame.ttf", "truetype"],
  ]) {
    const face = faces.find((block) => block.includes(`url("/fonts/${file}") format("${format}")`));
    expect(face).toContain(`font-family: "${family}";`);
    expect(face).toContain(`font-weight: ${weight};`);
    expect(face).toContain("font-style: normal;");
    expect(face).toContain("font-display: swap;");
  }
});
it("renders the collection mark and the drawer utilities", () => {
  start();
  fireEvent.click(btn("Open menu"));
  const panel = screen.getByRole("dialog", { name: "menu" });
  const mark = within(panel).getByText("impermance", { exact: true });
  expect(brand.impermanceFont).toBe('"Relationship of Melodrame", "Courier Prime", serif');
  expect(mark).toHaveStyle({
    fontFamily: brand.impermanceFont,
    fontStyle: "normal",
    fontWeight: "400",
    letterSpacing: "0.01em",
  });
  expect(panel.querySelector(".secondary")).toHaveTextContent(
    "searchRegister / Login",
  );
  expect(css.replace(/\s/g, "")).toContain(
    "background:var(--color-drawer-black)",
  );
  expect(
    within(panel).getByRole("link", { name: "Register / Login" }),
  ).toHaveAttribute("href", "/login");
  fireEvent.click(within(panel).getByRole("button", { name: "search" }));
  expect(screen.getByRole("dialog", { name: "search" })).toBeVisible();
});
it("styles the drawer mark, utilities and chevrons across input modes", () => {
  expect(css).toMatch(/\.menu-track \.mark\s*\{[^}]*color:\s*#d61515/);
  expect(css).toMatch(/\.secondary\s*\{[^}]*font-family:\s*var\(--font-base\)/);
  expect(css).toMatch(/button:not\(\.back\) svg\s*\{\s*opacity: 0;/);
  expect(css).toMatch(/button:not\(\.back\):hover svg,\s*\.menu-track section > button:not\(\.back\):focus-visible svg\s*\{\s*opacity: 1;/);
  expect(css).toMatch(/@media \(hover: none\)\s*\{[^}]*button:not\(\.back\) svg\s*\{\s*opacity: 0.85;/);
  expect(css).toMatch(/\.menu-track \.back svg\s*\{\s*opacity: 1;/);
});
it("slides through each product branch and restores the parent menu on back", () => {
  start();
  fireEvent.click(btn("Open menu"));
  const panel = screen.getByRole("dialog");
  const active = () =>
    within(panel.querySelector("section:not([inert])") as HTMLElement);
  fireEvent.click(active().getByRole("button", { name: "PRODUCT" }));
  expect(panel.querySelector(".menu-track")).toHaveStyle({
    transform: "translateX(-100%)",
  });
  expect(
    Array.from(
      panel.querySelectorAll("section:not([inert])>*"),
      (el) => el.textContent,
    ),
  ).toEqual(["PRODUCT", ...Object.keys(categories).map(label)]);
  for (const [cat, subs] of Object.entries(categories)) {
    if (!subs.length) {
      expect(active().getByRole("link", { name: label(cat) })).toHaveAttribute(
        "href",
        productUrl(cat),
      );
      continue;
    }
    fireEvent.click(active().getByRole("button", { name: label(cat) }));
    expect(panel.querySelector(".menu-track")).toHaveStyle({
      transform: "translateX(-200%)",
    });
    for (const sub of subs)
      expect(active().getByRole("link", { name: label(sub) })).toHaveAttribute(
        "href",
        productUrl(cat, sub),
      );
    fireEvent.click(active().getByRole("button", { name: label(cat) }));
  }
  fireEvent.click(active().getByRole("button", { name: "PRODUCT" }));
  expect(active().getByRole("link", { name: "BEST ITEM" })).toHaveAttribute(
    "href",
    productUrl("best"),
  );
});
it.each(["all", "new", "best", "dress"])("shows top-level navigation on %s", (cat) => {
  start(productUrl(cat));
  const nav = within(screen.getByRole("navigation", { name: "Product categories" }));
  const links = nav.getAllByRole("link");
  expect(links.map((link) => link.textContent)).toEqual([
    "ALL", "NEW", "OUTWEAR", "TOPS", "BOTTOMS", "DRESS", "ACC",
  ]);
  for (const link of links) {
    const category = link.textContent!.toLowerCase();
    expect(link).toHaveAttribute("href", productUrl(category));
    expect(link.getAttribute("aria-current")).toBe(category === cat ? "page" : null);
  }
});
it("filters the borderless catalog via category tabs and sorts within a category", () => {
  const view = start(productUrl("all"));
  const expectCoat = () => {
    const cards = view.container.querySelectorAll(".product-card");
    expect(cards).toHaveLength(1);
    expect(cards[0]).toHaveTextContent("Convertible Collar Jacket");
  };
  expect(view.container.querySelectorAll(".product-card")).toHaveLength(2);
  fireEvent.click(screen.getByRole("link", { name: "OUTWEAR" }));
  fireEvent.change(screen.getByRole("combobox"), { target: { value: "Low Price" } });
  expectCoat();
  view.unmount();
  const bottoms = start(productUrl("all"));
  fireEvent.click(screen.getByRole("link", { name: "BOTTOMS" }));
  const trousers = bottoms.container.querySelectorAll(".product-card");
  expect(trousers).toHaveLength(1);
  expect(trousers[0]).toHaveTextContent("Straight-Leg Trousers");
  bottoms.unmount();
  const tops = start(productUrl("all"));
  fireEvent.click(screen.getByRole("link", { name: "TOPS" }));
  const nav = within(screen.getByRole("navigation", { name: "Product categories" }));
  expect(nav.getAllByRole("link").map((link) => link.textContent)).toEqual(
    ["all", ...categories.tops].map(label),
  );
  expect(screen.getByRole("heading", { name: "TOPS" })).toBeVisible();
  expect(tops.container.querySelectorAll(".product-card")).toHaveLength(0);
  expect(screen.getByText("No products in this selection.")).toBeVisible();
  expect(css.replace(/\s/g, "")).toMatch(
    /\.product-grid,\.archive-grid\{display:grid;grid-template-columns:repeat\(3,minmax\(0,1fr\)\);gap:0;?\}/,
  );
});
it("filters bracketed lookbooks by year and opens their editorial sequence", () => {
  const { container } = start("/archive");
  expect(container.querySelector(".archive-bg")).not.toBeInTheDocument();
  const tabs = container.querySelectorAll(".tabs button");
  expect(btn("ALL")).toHaveAttribute("aria-pressed", "true");
  expect(Array.from(tabs, (button) => button.textContent)).toEqual(["ALL", "26"]);
  expect(screen.getByRole("link", { name: "Read More" })).toBeVisible();
  fireEvent.click(btn("26"));
  expect(btn("26")).toHaveAttribute("aria-pressed", "true");
  expect(screen.getByText("26 WINTER [impermance]")).toBeVisible();
  fireEvent.click(screen.getByRole("link", { name: "Read More" }));
  expect(
    screen.getByRole("heading", { name: "26 WINTER [impermance]" }),
  ).toBeVisible();
  expect(
    screen.getByRole("heading", { name: "Featured pieces" }),
  ).toBeVisible();
  expect(screen.getByText("Convertible Collar Jacket")).toBeVisible();
});
it.each(["collar-coat", "draped-pants"])("shows %s without color or size selectors", (id) => {
  start(`/product/${id}`);
  const product = within(screen.getByRole("main"));
  expect(product.getByRole("button", { name: "ADD TO BAG" })).toBeVisible();
  expect(product.queryByText(/^COLOR\b/)).not.toBeInTheDocument();
  expect(product.queryByText("SIZE")).not.toBeInTheDocument();
  for (const name of ["Charcoal", "Taupe", "S", "M", "L"]) {
    expect(product.queryByRole("button", { name })).not.toBeInTheDocument();
  }
});
it("adds directly to the bag, changes quantity, persists and removes the item", () => {
  const v = start("/product/collar-coat");
  fireEvent.click(btn("ADD TO BAG"));
  const bag = within(screen.getByRole("dialog", { name: "cart" }));
  const item = bag.getByRole("article");
  expect(within(item).getByText("Convertible Collar Jacket")).toBeVisible();
  expect(item.textContent).not.toContain(" / ");
  expect(bag.getByText("Subtotal")).toHaveTextContent("520,000원");
  fireEvent.click(btn("Increase quantity"));
  expect(screen.getByText("Subtotal")).toHaveTextContent("1,040,000원");
  v.unmount();
  start("/cart");
  expect(btn("CART 2")).toBeVisible();
  fireEvent.click(btn("Decrease quantity"));
  expect(btn("CART 1")).toBeVisible();
  fireEvent.click(btn("Remove"));
  expect(screen.getByText("Your bag is empty.")).toBeVisible();
});
it("finds products and lookbooks as the search query changes", () => {
  start("/search");
  const input = screen.getByRole("searchbox");
  fireEvent.change(input, { target: { value: "convertible" } });
  expect(
    screen.getByRole("link", { name: "Convertible Collar Jacket" }),
  ).toBeVisible();
  fireEvent.change(input, { target: { value: "impermance" } });
  expect(screen.queryByText("Convertible Collar Jacket")).toBeNull();
  fireEvent.click(
    screen.getByRole("link", { name: "26 WINTER [impermance]" }),
  );
  expect(
    screen.getByRole("heading", { name: "26 WINTER [impermance]" }),
  ).toBeVisible();
});
it("retains member and currency preferences after remount", () => {
  const v = start("/login");
  fireEvent.click(btn("Currency and language"));
  fireEvent.click(btn("USD"));
  fireEvent.change(screen.getByLabelText("Member handle"), {
    target: { value: "studio" },
  });
  fireEvent.click(btn("LOGIN"));
  expect(screen.getByText("studio 님, 환영합니다.")).toBeVisible();
  v.unmount();
  start("/product/collar-coat");
  expect(screen.getByText("$387")).toBeVisible();
  expect(screen.getByRole("link", { name: "studio" })).toBeVisible();
});

it("updates editorial language and preserves the selection across visits", () => {
  const v = start("/brand");
  expect(screen.getByRole("heading", { name: "ANATTA (아낫따)" })).toBeVisible();
  expect(screen.getByText("ANATTA : 팔리어로 무아(無我). an(아니다) + attā(자아) = 고정된 자아는 없다")).toBeVisible();
  expect(screen.getByText("브랜드 철학 전체를 이름 하나로 압축하고자 함. 브랜드 이름을 옷으로 번역하면, 같은 옷이지만 매번 다른 모습이 된다는 의미를 가질 수 있음.")).toBeVisible();
  for (const name of ["Primary", "Secondary"]) {
    const figure = screen.getByText(name + " Logo").closest("figure")!;
    expect(within(figure).getByRole("img")).toHaveAttribute("src", "/images/logo-" + name.toLowerCase() + "-dark.png");
  }
  fireEvent.click(btn("Deep Taupe"));
  expect(screen.getByText("Deep Taupe · #786b61")).toBeVisible();
  fireEvent.click(btn("Currency and language"));
  fireEvent.click(btn("EN"));
  expect(screen.getByText("ANATTA (Pāli for non-self): an (not) + attā (self) — there is no fixed self. Translated into garments, the same piece takes on a different silhouette and expression each time it is worn.")).toBeVisible();
  expect(document.documentElement.lang).toBe("en");
  v.unmount();
  start("/notice");
  expect(screen.getByText("How do I choose a size?")).toBeVisible();
});

it.each(["/archive/impermance", "/impermance"])("renders both collection paragraphs in each language on %s", (route) => {
  const { container } = start(route);
  const paragraphs = () => Array.from(container.querySelectorAll(".editorial-heading p"));
  expect(paragraphs().map((p) => p.textContent)).toEqual([
    "ANATTA가 추구하는 무상과 공의 철학을 가장 직접적으로 표현한다.피어나고 시들어가는 연꽃의 변화 과정과 꽃잎이 불규칙하게 겹쳐지는 구조를 의복의 실루엣과 패턴, 디테일로 재해석한다.",
    "일상적인 의류 아이템을 기반으로 유기적인 곡선과 비대칭 구조를 재해석했다. 연꽃의 형태에서 영감을 받은 곡선 절개와 오프닝 디테일, 구조적인 볼륨을 활용하여 절제된 아방가르드 감성과 실용적인 착용성의 균형을 표현한다.",
  ]);
  expect(paragraphs()[0].querySelector("br")).toBeInTheDocument();
  fireEvent.click(btn("Currency and language"));
  fireEvent.click(btn("EN"));
  expect(paragraphs().map((p) => p.textContent)).toEqual([
    "The most direct expression of ANATTA’s philosophy of impermanence and emptiness. The cycle of a lotus blooming and fading, along with the irregular layering of its petals, is reinterpreted through garment silhouettes, patterns, and details.",
    "Built on everyday wardrobe pieces, organic curves and asymmetric structures are reworked. Curved cutouts, opening details, and sculptural volume inspired by the lotus balance restrained avant-garde sensibility with practical wearability.",
  ]);
});

const finalPlates = readdirSync("public/images/lookbook")
  .filter((file) => /^lookbook-\d{2}-.+\.jpg$/.test(file))
  .sort()
  .map((file) => "/images/lookbook/" + file);

it("renders the archive artwork before all 13 lookbook plates", () => {
  const { container } = start("/archive/impermance");
  const images = Array.from(container.querySelectorAll(".sequence img"));
  expect(images).toHaveLength(14);
  expect(images.map((img) => img.getAttribute("src"))).toEqual([
    "/images/archive-bg.jpg",
    ...finalPlates.slice(0, 13),
  ]);
  expect(images[0]).toHaveClass("wide");
  expect(images[0]).toHaveAttribute("alt", "ANATTA 26 WINTER impermance artwork");
  expect(images[0].getAttribute("loading")).toBeNull();
  expect(images[0]).toHaveAttribute("decoding", "async");
  images.slice(1).forEach((img, i) => {
    expect(img).toHaveAttribute("alt", impermanceLookbook[i].alt);
    expect(img.classList.contains("wide")).toBe(i < 2);
    expect(img).toHaveAttribute("loading", "lazy");
    expect(img).toHaveAttribute("decoding", "async");
  });
});

it("keeps the standalone impermance sequence unchanged", () => {
  const { container } = start("/impermance");
  const images = Array.from(container.querySelectorAll(".sequence img"));
  const count = 9;
  expect(images).toHaveLength(count);
  expect(images.map((img) => img.getAttribute("src"))).toEqual(finalPlates.slice(0, count));
  images.forEach((img, i) => {
    expect(img).toHaveAttribute("alt", impermanceLookbook[i].alt);
    expect(img.classList.contains("wide")).toBe(i < 2);
    expect(img.getAttribute("loading")).toBe(i === 0 ? null : "lazy");
    expect(img).toHaveAttribute("decoding", "async");
  });
});

const sharedViews = [
  "lookbook-11-light-three-quarter.jpg",
  "lookbook-12-light-profile.jpg",
  "lookbook-13-light-back.jpg",
  "lookbook-10-light-front-open.jpg",
  "lookbook-05-dark-side-pose.jpg",
  "lookbook-08-dark-three-quarter.jpg",
];

it.each([
  {
    name: "Convertible Collar Jacket",
    price: "KRW 520,000원",
    description: "The neckline shifts with the way you fold the collar and fasten the front. Each styling brings a different line into focus.",
    thumbnail: "detail-01-light-collar-front.jpg",
    hover: "lookbook-11-light-three-quarter.jpg",
    gallery: [...sharedViews, "lookbook-06-dark-back-detail.jpg", "detail-01-light-collar-front.jpg", "detail-03-light-floral-shoulder.jpg"],
  },
  {
    name: "Straight-Leg Trousers",
    price: "KRW 260,000원",
    description: "A wide leg gives the silhouette a sense of ease. Paired with the Form Shift Jacket, its generous proportions balance the sculptural lines of the collar.",
    thumbnail: "lookbook-05-dark-side-pose.jpg",
    hover: "detail-05-light-pants-drape.jpg",
    gallery: [...sharedViews, "detail-05-light-pants-drape.jpg"],
  },
])("opens the ordered gallery from the $name card", ({ name, price, description, thumbnail, hover, gallery }) => {
  const { container } = start(productUrl("all"));
  const image = screen.getByRole("img", { name });
  const card = image.closest("a")!;
  expect(image).toHaveAttribute("src", "/images/lookbook/" + thumbnail);
  expect(card.querySelector(".alternate")).toHaveAttribute("src", "/images/lookbook/" + hover);
  fireEvent.click(card);
  expect(screen.getByRole("heading", { name })).toBeVisible();
  expect(screen.getByText(price)).toBeVisible();
  expect(screen.getByText(description)).toBeVisible();
  const images = container.querySelectorAll(".gallery-image img");
  expect(images).toHaveLength(gallery.length);
  images.forEach((img, i) => {
    expect(img).toHaveAttribute("src", "/images/lookbook/" + gallery[i]);
    expect(img.getAttribute("alt")).toBeTruthy();
    expect(img.closest(".gallery-image")).not.toHaveClass("landscape");
    expect(img.getAttribute("loading")).toBe(i === 0 ? null : "lazy");
    expect(img).toHaveAttribute("decoding", "async");
  });
});
