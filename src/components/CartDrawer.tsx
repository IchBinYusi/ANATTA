import { Link } from "react-router-dom";
import { Panel } from "./Shared";
import { Bag } from "../pages/CartPage";
import { useShop } from "../store";
export function CartDrawer() {
  const { open } = useShop();
  return (
    <Panel name="cart">
      <Bag />
      <Link className="solid" to="/cart" onClick={() => open("")}>
        VIEW BAG
      </Link>
    </Panel>
  );
}
