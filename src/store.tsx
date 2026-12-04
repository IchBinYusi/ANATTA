import {
  createContext,
  useContext,
  useEffect,
  useState,
  type ReactNode,
} from "react";
import { products } from "./data/catalog";
type Item = { id: string; size: string; color: string; qty: number };
function useSaved<T>(key: string, initial: T) {
  const [value, set] = useState<T>(() => {
    try {
      return (
        JSON.parse(localStorage.getItem("anatta." + key) ?? "null") ?? initial
      );
    } catch {
      return initial;
    }
  });
  useEffect(() => {
    try {
      localStorage.setItem("anatta." + key, JSON.stringify(value));
    } catch {
      /* Storage may be unavailable in private browsing. */
    }
  }, [key, value]);
  return [value, set] as const;
}
function useShopState() {
  const [items, setItems] = useSaved<Item[]>("bag", []),
    [currency, setCurrency] = useSaved("currency", "KRW"),
    [lang, setLang] = useSaved("lang", "KR"),
    [user, setUser] = useSaved("member", "");
  const [overlay, open] = useState<"" | "menu" | "cart" | "search">("");
  const price = (n: number) =>
    currency === "USD"
      ? "$" + Math.round(n / 1345).toLocaleString("en-US")
      : "KRW " + n.toLocaleString("ko-KR") + "원";
  function add(id: string, size: string, color: string) {
    setItems((old) => {
      const match = (i: Item) =>
        i.id === id && i.size === size && i.color === color;
      return old.some(match)
        ? old.map((i) => (match(i) ? { ...i, qty: i.qty + 1 } : i))
        : [...old, { id, size, color, qty: 1 }];
    });
    open("cart");
  }
  function quantity(index: number, delta: number) {
    setItems((old) =>
      old
        .map((i, n) => (n === index ? { ...i, qty: i.qty + delta } : i))
        .filter((i) => i.qty > 0),
    );
  }
  const total = items.reduce(
    (sum, i) => sum + (products.find((p) => p.id === i.id)?.price ?? 0) * i.qty,
    0,
  );
  return {
    items,
    currency,
    setCurrency,
    lang,
    setLang,
    user,
    setUser,
    overlay,
    open,
    price,
    add,
    quantity,
    total,
    count: items.reduce((n, i) => n + i.qty, 0),
  };
}
const Context = createContext<ReturnType<typeof useShopState> | null>(null);
export function ShopProvider({ children }: { children: ReactNode }) {
  return <Context.Provider value={useShopState()}>{children}</Context.Provider>;
}
export function useShop() {
  const shop = useContext(Context);
  if (!shop) throw Error("Missing shop provider");
  return shop;
}
