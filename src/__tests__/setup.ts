import "@testing-library/jest-dom/vitest";
import { vi } from "vitest";
window.scrollTo = vi.fn();
Object.defineProperty(window, "matchMedia", {
  value: () => ({
    matches: true,
    addEventListener: vi.fn(),
    removeEventListener: vi.fn(),
  }),
});
const entries = new Map<string, string>();
vi.stubGlobal("localStorage", {
  getItem: (k: string) => entries.get(k) ?? null,
  setItem: (k: string, v: string) => entries.set(k, String(v)),
  clear: () => entries.clear(),
});
