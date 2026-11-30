/* UI-only localisation. Never translate form values, uploaded files or exports. */
(() => {
  'use strict';
  const catalog = globalThis.MiellUiCatalog || {};
  const languages = ['sk', 'en', 'hu'], key = 'miell_language';
  let language = 'sk';
  try { const saved = localStorage.getItem(key); if (languages.includes(saved)) language = saved; } catch {}
  const normalise = value => String(value).replace(/\s+/g, ' ').trim();
  const aliases = new Map(), templates = [];
  const escapeRegex = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  for (const [source, values] of Object.entries(catalog)) {
    if (!aliases.has(normalise(source))) aliases.set(normalise(source), values);
    for (const value of values) if (!aliases.has(normalise(value))) aliases.set(normalise(value), values);
    if (/\{\d+\}/.test(source)) {
      const keys = [...source.matchAll(/\{(\d+)\}/g)].map(m => +m[1]);
      templates.push({ re: new RegExp('^' + source.split(/\{\d+\}/).map(escapeRegex).join('(.+?)') + '$'), keys, values });
    }
  }
  templates.sort((a,b) => b.re.source.length - a.re.source.length);
  function translate(value, depth = 0) {
    if (value == null) return '';
    const original = String(value), source = normalise(original), index = languages.indexOf(language);
    const entry = aliases.get(source);
    if (entry) return entry[index];
    if (depth > 3 || !source) return original;
    for (const {re, keys, values} of templates) {
      const match = source.match(re);
      if (match) return values[index].replace(/\{(\d+)\}/g, (_, n) => match[keys.indexOf(+n) + 1]);
    }
    // Existing screens have bilingual labels. Match a known label, never words
    // inside an arbitrary name, note or job description.
    const prefix = source.match(/^([+＋←✓⚠]\s*|\d+[.)]\s*)(.+)$/);
    if (prefix) return prefix[1] + translate(prefix[2], depth + 1);
    const bilingual = source.split(' / ');
    if (bilingual.length === 2) {
      const found = aliases.get(bilingual[0]) || aliases.get(bilingual[1]);
      if (found) return found[index];
    }
    const punctuation = source.match(/^(.+?)([:?.])$/);
    if (punctuation && aliases.has(punctuation[1])) return translate(punctuation[1], depth + 1) + punctuation[2];
    if (original.includes('\n')) return original.split('\n').map(s => translate(s, depth + 1)).join('\n');
    return original;
  }
  const nodes = new WeakMap(), attributes = new WeakMap();
  const ignored = 'script,style,textarea,code,pre,[translate="no"],[data-i18n-ignore],.analytics-chart,.miell-language,#userBadge,#userName,#attendanceUser,#chooserUser,.employee-result-name,.employee-result-number';
  // These selectors contain database identifiers or user-written names.
  const dataOptions = '#rJob option:not([value=""]),#rPart option:not([value=""]),#recordEmployee option:not([value=""]),#jobLocation option:not([value=""]),#jobManager option:not([value=""]),#workLocation option:not([value=""]),#workShift option:not([value=""]),#fLocation option:not([value=""]),#employeeLocationFilter option:not([value=""]),#aLocation option:not([value=""]),#aUser option:not([value=""]),#presenceLocation option:not([value=""])';
  function text(node) {
    if (!node.parentElement || node.parentElement.closest(ignored) || node.parentElement.matches(dataOptions)) return;
    const previous = nodes.get(node), current = node.nodeValue;
    const source = previous && current === previous.output ? previous.source : current;
    const translated = translate(source);
    // Preserve surrounding spacing so adjacent inline labels remain readable.
    const output = translated === source ? source : (source.match(/^\s*/)[0] + translated.trim() + source.match(/\s*$/)[0]);
    if (node.parentElement.tagName === 'OPTION' && !node.parentElement.hasAttribute('value')) {
      node.parentElement.value = source.trim();
    }
    nodes.set(node, {source, output});
    if (current !== output) node.nodeValue = output;
  }
  function attr(element) {
    if (element.closest(ignored)) return;
    let remembered = attributes.get(element);
    if (!remembered) attributes.set(element, remembered = {});
    for (const name of ['placeholder', 'title', 'aria-label', 'alt']) {
      if (!element.hasAttribute(name)) continue;
      const current = element.getAttribute(name), old = remembered[name];
      const source = old && old.output === current ? old.source : current;
      const output = translate(source);
      remembered[name] = {source, output};
      if (current !== output) element.setAttribute(name, output);
    }
  }
  function walk(root) {
    if (root.nodeType === 3) { text(root); return; }
    if (root.nodeType !== 1 && root.nodeType !== 9) return;
    if (root.nodeType === 1) { if (root.closest(ignored)) return; attr(root); }
    for (const child of root.childNodes) walk(child);
  }
  function picker() {
    const label = document.createElement('label'); label.className = 'miell-language'; label.translate = false;
    const caption = document.createElement('span'); caption.textContent = '🌐'; caption.setAttribute('aria-hidden', 'true');
    const select = document.createElement('select');
    for (const [code, name] of [['sk','SK · Slovenčina'],['en','EN · English'],['hu','HU · Magyar']]) {
      const option = document.createElement('option'); option.value = code; option.textContent = name; select.append(option);
    }
    select.value = language; select.setAttribute('aria-label', translate('Jazyk'));
    select.addEventListener('change', () => setLanguage(select.value));
    label.append(caption, select); return label;
  }
  function refreshPickers() {
    document.querySelectorAll('.miell-topbar,.topbar,#loginPanel,#loginCard,#loginScreen .login-card').forEach(host => {
      if (!host.querySelector('.miell-language')) host.append(picker());
    });
    document.querySelectorAll('.miell-language select').forEach(select => { select.value = language; select.setAttribute('aria-label', translate('Jazyk')); });
  }
  let observer;
  function apply(root = document.documentElement) {
    observer?.disconnect();
    walk(root); document.documentElement.lang = language; refreshPickers();
    document.querySelectorAll('#todayLabel,.miell-today').forEach(e => { e.textContent = new Date().toLocaleDateString(MiellI18n.locale,{weekday:'long',year:'numeric',month:'long',day:'numeric'}); });
    observer?.observe(document.documentElement, {subtree:true, childList:true, characterData:true, attributes:true, attributeFilter:['placeholder','title','aria-label','alt']});
  }
  function setLanguage(value, notify = true) {
    if (!languages.includes(value)) return;
    language = value;
    try { localStorage.setItem(key, value); } catch {}
    apply();
    window.dispatchEvent(new CustomEvent('miell:language', {detail:value}));
    if (notify) window.MiellLanguage?.postMessage(value);
  }
  globalThis.MiellI18n = {t:translate, setLanguage, apply, get language(){return language;}, get locale(){return {sk:'sk-SK',en:'en-GB',hu:'hu-HU'}[language];}};
  // Native dialogs are outside the DOM.
  for (const name of ['alert','confirm','prompt']) {
    const native = window[name].bind(window);
    window[name] = (message, ...rest) => native(translate(message), ...rest);
  }
  window.addEventListener('storage', e => { if (e.key === key && languages.includes(e.newValue)) setLanguage(e.newValue, false); });
  function start() {
    observer = new MutationObserver(records => {
      observer.disconnect();
      for (const record of records) {
        if (record.type === 'childList') record.addedNodes.forEach(walk);
        else if (record.type === 'characterData') text(record.target);
        else attr(record.target);
      }
      refreshPickers();
      observer.observe(document.documentElement, {subtree:true, childList:true, characterData:true, attributes:true, attributeFilter:['placeholder','title','aria-label','alt']});
    });
    apply();
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
})();
