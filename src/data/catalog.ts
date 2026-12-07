export const categories: Record<string, string[]> = {
  new: [],
  all: [],
  outwear: ["coat", "down-jacket"],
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

const collarFront: LookbookPlate = {
  src: "/images/lookbook/detail-01-light-collar-front.jpg",
  alt: "Front close-up of the open floral collar",
  orientation: "portrait",
};
const floralShoulder: LookbookPlate = {
  src: "/images/lookbook/detail-03-light-floral-shoulder.jpg",
  alt: "Floral jacquard trim across the back shoulder",
  orientation: "portrait",
};
const pantsDrape: LookbookPlate = {
  src: "/images/lookbook/detail-05-light-pants-drape.jpg",
  alt: "Sculpted trouser drape and side cutout above the boots",
  orientation: "portrait",
};
const sharedProductViews = selectPlates(11, 12, 13, 10, 5, 8);

export const products = [
  {
    id: "collar-coat",
    name: "Convertible Collar Jacket",
    category: "outwear",
    sub: "coat",
    price: 520000,
    description: "The neckline shifts with the way you fold the collar and fasten the front. Each styling brings a different line into focus.",
    image: collarFront.src,
    detail: impermanceLookbook[10].src,
    gallery: [...sharedProductViews, impermanceLookbook[5], collarFront, floralShoulder],
    sizes: ["S", "M", "L"],
    fresh: true,
    best: true,
  },
  {
    id: "draped-pants",
    name: "Straight-Leg Trousers",
    category: "bottoms",
    sub: "pants",
    price: 260000,
    description: "A wide leg gives the silhouette a sense of ease. Paired with the Form Shift Jacket, its generous proportions balance the sculptural lines of the collar.",
    image: impermanceLookbook[4].src,
    detail: pantsDrape.src,
    gallery: [...sharedProductViews, pantsDrape],
    sizes: ["S", "M", "L"],
    fresh: true,
    best: true,
  },
];
export type Product = (typeof products)[number];

const archiveCoverPlate: LookbookPlate = {
  src: "/images/archive-bg.jpg",
  alt: "ANATTA 26 WINTER impermance artwork",
  orientation: "landscape",
};

const archiveRows: [string, string, string, number, LookbookPlate[]][] = [
  ["26", "WINTER", "impermance", 7, [archiveCoverPlate, ...impermanceLookbook]],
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
