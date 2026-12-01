import type { Lang } from "./render/base"
import { icon } from "./site"

/** 页面模板可额外绑定报告导出按钮，命令按钮直接从 data-copy 取值。 */
export function copyScript(lang: Lang, extraBindings = ""): string {
  return `(function () {
  const checkIcon = ${JSON.stringify(icon("check", 16))};
  const copied = ${JSON.stringify(lang === "zh" ? "已复制" : "Copied")};
  const failed = ${JSON.stringify(lang === "zh" ? "复制失败" : "Copy failed")};

  async function copyText(text) {
    if (window.isSecureContext && navigator.clipboard) {
      try {
        await navigator.clipboard.writeText(text);
        return true;
      } catch {
        // 浏览器拒绝写入时继续尝试选区复制。
      }
    }
    const previousFocus = document.activeElement;
    const area = document.createElement("textarea");
    area.value = text;
    area.readOnly = true;
    area.style.cssText = "position:fixed;opacity:0";
    document.body.appendChild(area);
    try {
      area.select();
      return document.execCommand("copy");
    } finally {
      area.remove();
      if (previousFocus) previousFocus.focus({ preventScroll: true });
    }
  }

  function bindCopy(selector, readText) {
    document.querySelectorAll(selector).forEach(function (btn) {
      const label = btn.querySelector(".label");
      const originalLabel = label ? label.textContent : btn.getAttribute("aria-label");
      const originalIcon = btn.querySelector(".icon").outerHTML;
      let timer;

      function show(labelText, iconHtml) {
        if (label) label.textContent = labelText;
        else btn.setAttribute("aria-label", labelText);
        btn.querySelector(".icon").outerHTML = iconHtml;
      }
      btn.addEventListener("click", async function () {
        let ok = false;
        try { ok = await copyText(readText(btn)); } catch { /* 旧接口也可能被禁用 */ }
        clearTimeout(timer);
        btn.classList.toggle("done", ok);
        show(ok ? copied : failed, ok ? checkIcon : originalIcon);
        timer = setTimeout(function () {
          btn.classList.remove("done");
          show(originalLabel, originalIcon);
        }, 1600);
      });
    });
  }

  bindCopy("[data-copy]", function (btn) { return btn.dataset.copy; });
  ${extraBindings}
})();`
}

export function tabScript(resetScroll: boolean): string {
  return `(function () {
  const tabs = Array.from(document.querySelectorAll('[role="tab"]'));
  function select(tab, focus) {
    tabs.forEach(function (item) {
      const on = item === tab;
      item.setAttribute("aria-selected", on ? "true" : "false");
      item.tabIndex = on ? 0 : -1;
      const panel = document.getElementById(item.getAttribute("aria-controls"));
      panel.hidden = !on;
      ${resetScroll ? "if (on) panel.scrollTop = 0;" : ""}
    });
    if (focus) tab.focus();
  }
  const offsets = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 };
  tabs.forEach(function (tab, i) {
    tab.addEventListener("click", function () { select(tab, false); });
    tab.addEventListener("keydown", function (e) {
      const step = offsets[e.key];
      if (!step) return;
      e.preventDefault();
      select(tabs[(i + step + tabs.length) % tabs.length], true);
    });
  });
})();`
}
