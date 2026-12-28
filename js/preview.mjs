// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { createElement } from "react";
import { clock, nanos } from "./preview-document.mjs";

export { createPreviewDocument } from "./preview-document.mjs";
export { PreviewPanel, PreviewContent, PreviewTiming } from "./preview-panel.mjs";

const readNotified = selection => nanos(selection.notifiedAt);

/** One stable Lean page type per runtime. A new type remounts all its hooks.
 * The owner observes the editor above the widget, even during loading. */
export function Preview({ page: Page, owner, selection, panel, ...props }) {
  return createElement(Page, { owner, selection, readNotified, clock,
    renderPanel: state => createElement(panel, { ...props, state }) });
}
