// ADR 0018 D14
/** What a markup snapshot may keep as it is: fixed Meet words, attribute and tag shapes, roles, display values, and its size limits. */
const MARKUP = {
  texts: [...new Set([...SELECTORS.screen.texts, ...SELECTORS.selfLabel.labels, "Please wait until a meeting host brings you into the call"])],
  attribute: /^(aria-[a-z]+|data-[a-z0-9-]+|role|jsname|jscontroller|jsmodel|hidden|tabindex|title|alt|id|type)$/,
  codeAttributes: ["jsname", "jscontroller", "jsmodel"],
  code: /^[A-Za-z0-9_-]{1,12}$/,
  plain: /^(|true|false|-?\d{1,6}(\.\d{1,3})?)$/,
  tag: /^[a-z][a-z0-9-]{0,30}$/,
  classToken: /^[A-Za-z_-][A-Za-z0-9_-]{0,39}$/,
  roles: ["alert", "application", "button", "checkbox", "complementary", "dialog", "grid", "gridcell", "group", "heading", "img", "link", "list", "listitem", "log", "main", "menu", "menuitem", "menuitemcheckbox", "navigation", "none", "option", "presentation", "progressbar", "radio", "region", "row", "status", "switch", "tab", "tablist", "tabpanel", "textbox", "toolbar", "tooltip"],
  displays: ["block", "inline", "inline-block", "flex", "inline-flex", "grid", "inline-grid", "contents", "none", "table", "table-row", "table-cell", "list-item"],
  limits: { nodes: 1500, depth: 24, up: 4, around: 5 },
};
