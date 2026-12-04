export const categories: Record<string, string[]> = {
  new: [],
  all: [],
  outwear: ["down-jacket"],
  tops: ["t-shirts", "knits-sweaters", "shirts-blouses", "sleeveless"],
  bottoms: ["pants", "skirts"],
  dress: [],
  acc: ["shoes", "bags", "accessories"],
};
export function label(key: string) {
  return (
    {
      best: "BEST ITEM",
      "knits-sweaters": "KNITS & SWEATERS",
      "shirts-blouses": "SHIRTS & BLOUSES",
      "t-shirts": "T-SHIRTS",
    }[key] ?? key.replaceAll("-", " ").toUpperCase()
  );
}
export const productUrl = (category: string, sub?: string) =>
  "/product?category=" + category + (sub ? "&sub=" + sub : "");
const plate = (id: string) => "/images/plates/" + id + ".svg";
const rows: [string, string, string, string, number][] = [
  ["collar-coat", "Tapestry Collar Coat", "outwear", "coat", 199000],
  ["down", "Volume Down Jacket", "outwear", "down-jacket", 278000],
  ["tee", "Contour Long Tee", "tops", "t-shirts", 68000],
  ["knit", "Ribbed Wool Sweater", "tops", "knits-sweaters", 148000],
  ["shirt", "Folded Poplin Shirt", "tops", "shirts-blouses", 129000],
  ["tank", "Bias Rib Tank", "tops", "sleeveless", 59000],
  ["pants", "Double Pleat Trousers", "bottoms", "pants", 158000],
  ["skirt", "Asymmetric Wool Skirt", "bottoms", "skirts", 138000],
  ["dress", "Column Slip Dress", "dress", "dress", 188000],
  ["shoes", "Soft Square Mule", "acc", "shoes", 219000],
  ["bag", "Fold Shoulder Bag", "acc", "bags", 168000],
  ["scarf", "Brushed Wool Scarf", "acc", "accessories", 78000],
  ["jacket", "Soft Shoulder Jacket", "outwear", "coat", 228000],
  ["wrap", "Wrap Jersey Dress", "dress", "dress", 174000],
];
export const products = rows.map(([id, name, category, sub, price], i) => ({
  id,
  name,
  category,
  sub,
  price,
  image: i === 0 ? "/images/hero-01.jpg" : plate(id),
  detail: i === 0 ? "/images/prod-collar-detail.jpg" : plate(id),
  sizes: category === "acc" ? ["FREE"] : ["S", "M", "L"],
  fresh: i < 6,
  best: [0, 3, 8, 10].includes(i),
}));
export type Product = (typeof products)[number];
export const archives = [
  ["26", "WINTER", "impermance", "/images/archive-01.jpg"],
  ["26", "FALL", "Anatta Shadow", plate("jacket")],
  ["26", "SS", "Raw Taupe", plate("tank")],
  ["25", "WINTER", "Silent Fold", plate("knit")],
  ["25", "FALL", "Charcoal Study", plate("wrap")],
  ["24", "ARCHIVE", "Monolith", plate("dress")],
].map(([year, season, name, image]) => ({
  year,
  season,
  name,
  image,
  slug: name.toLowerCase().replaceAll(" ", "-"),
  title: year + " " + season + " [" + name + "]",
}));
