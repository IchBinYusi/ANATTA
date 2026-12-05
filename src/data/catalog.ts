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
export type LookbookPlate = {
  src: string;
  alt: string;
  orientation: "landscape" | "portrait";
};

export const impermanceLookbook: LookbookPlate[] = [
  {
    src: "/images/lookbook/lookbook-01-collar-closeup.jpg",
    alt: "Close-up of a floral high collar with a brown patch",
    orientation: "landscape",
  },
  {
    src: "/images/lookbook/lookbook-02-editorial-gaze.jpg",
    alt: "Model shielding one eye above a floral collar",
    orientation: "landscape",
  },
  {
    src: "/images/lookbook/lookbook-03-dark-front-pockets.jpg",
    alt: "Front view of the coat with hands in pockets",
    orientation: "portrait",
  },
  {
    src: "/images/lookbook/lookbook-04-dark-power-pose.jpg",
    alt: "Wide-legged stance in trousers and buckled boots",
    orientation: "portrait",
  },
  {
    src: "/images/lookbook/lookbook-05-dark-side-pose.jpg",
    alt: "Side view with a hand on the hip above the trouser cutout",
    orientation: "portrait",
  },
  {
    src: "/images/lookbook/lookbook-06-dark-back-detail.jpg",
    alt: "Back flap and floral pocket seen in profile",
    orientation: "portrait",
  },
  {
    src: "/images/lookbook/lookbook-07-dark-motion-blur.jpg",
    alt: "Silhouette blurred in motion against a dark backdrop",
    orientation: "portrait",
  },
  {
    src: "/images/lookbook/lookbook-08-dark-three-quarter.jpg",
    alt: "Three-quarter view of the jacket in the dark studio",
    orientation: "portrait",
  },
  {
    src: "/images/lookbook/lookbook-09-dark-front-standing.jpg",
    alt: "Standing front view with the floral collar raised",
    orientation: "portrait",
  },
  {
    src: "/images/lookbook/lookbook-10-light-front-open.jpg",
    alt: "Full-length front view with the jacquard collar open",
    orientation: "portrait",
  },
  {
    src: "/images/lookbook/lookbook-11-light-three-quarter.jpg",
    alt: "Three-quarter view with the high collar closed",
    orientation: "portrait",
  },
  {
    src: "/images/lookbook/lookbook-12-light-profile.jpg",
    alt: "Left profile showing the sculpted trouser drape",
    orientation: "portrait",
  },
  {
    src: "/images/lookbook/lookbook-13-light-back.jpg",
    alt: "Rear three-quarter view showing the back slit and trouser cutout",
    orientation: "portrait",
  },
];

const selectPlates = (...numbers: number[]) =>
  numbers.map((number) => impermanceLookbook[number - 1]);

const galleryNumbers: Partial<Record<string, number[]>> = {
  "collar-coat": [3, 10, 11, 12, 13, 1, 6],
  pants: [4, 5, 12, 13],
  jacket: [8, 9, 6, 1],
  down: [11, 12, 13],
  scarf: [1, 2],
};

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
export const products = rows.map(([id, name, category, sub, price], i) => {
  const numbers = galleryNumbers[id];
  const gallery = numbers ? selectPlates(...numbers).map(({ src }) => src) : [plate(id), plate(id)];
  return {
    id,
    name,
    category,
    sub,
    price,
    image: gallery[0],
    detail: gallery[1],
    gallery,
    sizes: category === "acc" ? ["FREE"] : ["S", "M", "L"],
    fresh: i < 6,
    best: [0, 3, 8, 10].includes(i),
  };
});
export type Product = (typeof products)[number];

const archiveRows: [string, string, string, number, LookbookPlate[]][] = [
  ["26", "WINTER", "impermance", 7, impermanceLookbook],
  ["26", "FALL", "Anatta Shadow", 4, selectPlates(4, 7, 9)],
  ["26", "SS", "Raw Taupe", 10, selectPlates(10, 11, 1)],
  ["25", "WINTER", "Silent Fold", 5, selectPlates(5, 6, 13)],
  ["25", "FALL", "Charcoal Study", 8, selectPlates(8, 3, 2)],
  ["24", "ARCHIVE", "Monolith", 12, selectPlates(12, 13, 11)],
];
export const archives = archiveRows.map(([year, season, name, cover, plates]) => ({
  year,
  season,
  name,
  image: impermanceLookbook[cover - 1].src,
  plates,
  slug: name.toLowerCase().replaceAll(" ", "-"),
  title: year + " " + season + " [" + name + "]",
}));
