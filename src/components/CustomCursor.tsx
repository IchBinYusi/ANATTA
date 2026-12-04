import { useEffect, useRef } from "react";

export function CustomCursor() {
  const ref = useRef<HTMLDivElement>(null);
  const primaryRef = useRef<HTMLSpanElement>(null);
  const secondaryRef = useRef<HTMLSpanElement>(null);

  useEffect(() => {
    const mq = window.matchMedia?.("(pointer: fine)");
    const reducedMotion = window.matchMedia?.("(prefers-reduced-motion: reduce)");
    const node = ref.current;
    const secondary = secondaryRef.current;
    if (!mq || !node || !secondary) return;

    let mouseX = 0, mouseY = 0;
    let secX = 0, secY = 0;
    let tracking = false;
    let frame: number | null = null;

    const paint = () => {
      frame = null;
      const targetX = mouseX + (node.classList.contains("hover") ? 14 : 20);
      const targetY = mouseY;
      secX += (targetX - secX) * 0.14;
      secY += (targetY - secY) * 0.14;
      if (reducedMotion?.matches || Math.hypot(targetX - secX, targetY - secY) < 0.15) {
        secX = targetX;
        secY = targetY;
      } else {
        frame = requestAnimationFrame(paint);
      }
      node.style.transform = `translate3d(${mouseX}px,${mouseY}px,0)`;
      node.style.opacity = "1";
      secondary.style.transform = `translate3d(${secX - mouseX}px,${secY - mouseY}px,0)`;
    };
    const schedule = () => {
      if (tracking && frame === null) frame = requestAnimationFrame(paint);
    };
    const hide = () => {
      if (frame !== null) cancelAnimationFrame(frame);
      frame = null;
      tracking = false;
      node.style.opacity = "0";
      node.classList.remove("pressed", "hover");
    };
    const move = (event: PointerEvent) => {
      if (!mq.matches) return;
      mouseX = event.clientX;
      mouseY = event.clientY;
      if (!tracking) {
        secX = mouseX + 20;
        secY = mouseY;
        tracking = true;
      }
      schedule();
    };
    const hover = (event: PointerEvent) => {
      const interactive = event.target instanceof Element && !!event.target.closest(
        'a,button,select,input,summary,[role="button"],.product-card,.archive-card,.menu-trigger',
      );
      if (mq.matches && node.classList.contains("hover") !== interactive) {
        node.classList.toggle("hover", interactive);
        schedule();
      }
    };
    const press = () => node.classList.toggle("pressed", mq.matches);
    const release = () => node.classList.remove("pressed");
    const sync = () => {
      document.documentElement.classList.toggle("custom-pointer", !!mq.matches);
      hide();
    };

    sync();
    mq.addEventListener("change", sync);
    document.addEventListener("pointermove", move);
    document.addEventListener("pointerover", hover);
    document.addEventListener("pointerleave", hide);
    document.addEventListener("pointerdown", press);
    document.addEventListener("pointerup", release);
    document.addEventListener("pointercancel", release);
    return () => {
      hide();
      mq.removeEventListener("change", sync);
      document.documentElement.classList.remove("custom-pointer");
      document.removeEventListener("pointermove", move);
      document.removeEventListener("pointerover", hover);
      document.removeEventListener("pointerleave", hide);
      document.removeEventListener("pointerdown", press);
      document.removeEventListener("pointerup", release);
      document.removeEventListener("pointercancel", release);
    };
  }, []);

  return (
    <div ref={ref} className="cursor" aria-hidden="true">
      <span ref={primaryRef} className="cursor-orb cursor-orb--primary" />
      <span ref={secondaryRef} className="cursor-orb cursor-orb--secondary" />
    </div>
  );
}
