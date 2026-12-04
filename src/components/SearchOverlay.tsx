import { Panel } from "./Shared";
import { SearchContent } from "../pages/SearchPage";
export function SearchOverlay() {
  return (
    <Panel name="search">
      <SearchContent />
    </Panel>
  );
}
