import { useShop } from "../store";

export function ImpermanceStatement() {
  const { lang } = useShop();
  return lang === "KR" ? (
    <>
      <p>
        ANATTA가 추구하는 무상과 공의 철학을 가장 직접적으로 표현한다.
        <br />
        피어나고 시들어가는 연꽃의 변화 과정과 꽃잎이 불규칙하게 겹쳐지는 구조를 의복의 실루엣과 패턴, 디테일로 재해석한다.
      </p>
      <p>일상적인 의류 아이템을 기반으로 유기적인 곡선과 비대칭 구조를 재해석했다. 연꽃의 형태에서 영감을 받은 곡선 절개와 오프닝 디테일, 구조적인 볼륨을 활용하여 절제된 아방가르드 감성과 실용적인 착용성의 균형을 표현한다.</p>
    </>
  ) : (
    <>
      <p>The most direct expression of ANATTA’s philosophy of impermanence and emptiness. The cycle of a lotus blooming and fading, along with the irregular layering of its petals, is reinterpreted through garment silhouettes, patterns, and details.</p>
      <p>Built on everyday wardrobe pieces, organic curves and asymmetric structures are reworked. Curved cutouts, opening details, and sculptural volume inspired by the lotus balance restrained avant-garde sensibility with practical wearability.</p>
    </>
  );
}
