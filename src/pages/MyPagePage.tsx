import { Link } from "react-router-dom";
import { useShop } from "../store";
export function MyPagePage() {
  const s = useShop();
  return (
    <div className="wrap">
      <h1>My page</h1>
      {s.user ? (
        <>
          <p>
            {s.lang === "KR"
              ? s.user + " 님, 환영합니다."
              : "Welcome, " + s.user + "."}
          </p>
          <button className="text-link" onClick={() => s.setUser("")}>
            Log out
          </button>
        </>
      ) : (
        <Link className="text-link" to="/login">
          Register / Login
        </Link>
      )}
      <p>
        <Link to="/cart">Shopping bag ({s.count}) →</Link>
      </p>
    </div>
  );
}
