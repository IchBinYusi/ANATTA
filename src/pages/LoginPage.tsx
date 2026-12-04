import { useState } from "react";
import { useNavigate } from "react-router-dom";
import { useShop } from "../store";
export function LoginPage() {
  const [handle, set] = useState(""),
    s = useShop(),
    navigate = useNavigate();
  return (
    <div className="wrap">
      <h1>Member login</h1>
      <p>Choose a handle for your demo member session.</p>
      <form
        onSubmit={(e) => {
          e.preventDefault();
          if (handle.trim()) {
            s.setUser(handle.trim());
            navigate("/mypage");
          }
        }}
      >
        <label>
          Member handle
          <input
            required
            maxLength={24}
            pattern=".*\S.*"
            value={handle}
            onChange={(e) => set(e.target.value)}
          />
        </label>
        <button className="solid">LOGIN</button>
      </form>
    </div>
  );
}
