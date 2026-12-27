// Общие функции портала ioainet: page-hash и метаданные сборки.
// Используются сборщиком и тестом, чтобы формулы не разошлись.
import crypto from 'node:crypto';

export const PAGE_HASH_TOKEN = '__page_hash__';
export const BUILD_AT_TOKEN = '__build_at__';

export function sha256(text) {
  return crypto.createHash('sha256').update(text, 'utf8').digest('hex');
}

/**
 * HTML без собственных метаданных сборки — вход для page-hash.
 * Исключены: сам хеш, версия, коммит и время сборки. Хеш зависит только от
 * содержимого страницы (sha256, 8 hex).
 */
export function canonicalPage(text, meta) {
  let s = String(text);
  s = s.replace(/<meta name="page-hash" content="[^"]*">/g,
    `<meta name="page-hash" content="${PAGE_HASH_TOKEN}">`);
  s = s.replace(/<span id="page-hash">[^<]*<\/span>/g,
    `<span id="page-hash">${PAGE_HASH_TOKEN}</span>`);
  s = s.replace(/<meta name="build-version" content="[^"]*">/g,
    '<meta name="build-version" content="__build_version__">');
  s = s.replace(/<meta name="build-commit" content="[^"]*">/g,
    '<meta name="build-commit" content="__build_commit__">');
  if (meta && meta.version) s = s.split('v' + meta.version).join(PAGE_HASH_TOKEN);
  if (meta && meta.commit && /^[0-9a-f]{7,40}$/.test(meta.commit)) {
    const re = new RegExp(`(?<![0-9a-f])${meta.commit}(?![0-9a-f])`, 'g');
    s = s.replace(re, PAGE_HASH_TOKEN);
  }
  s = s.replace(/\d{4}-\d{2}-\d{2} \d{2}:\d{2} MSK/g, BUILD_AT_TOKEN);
  return s;
}

export function pageHash(text, meta) {
  return sha256(canonicalPage(text, meta)).slice(0, 8);
}

export function extractPageMeta(text) {
  const pick = (re) => { const m = text.match(re); return m ? m[1] : null; };
  return {
    hash: pick(/<meta name="page-hash" content="([^"]+)">/),
    version: pick(/<meta name="build-version" content="([^"]+)">/),
    commit: pick(/<meta name="build-commit" content="([^"]+)">/),
    at: pick(/собрано (\d{4}-\d{2}-\d{2} \d{2}:\d{2} MSK)/),
    footHash: pick(/<span id="page-hash">([^<]*)<\/span>/),
  };
}

export function escapeHtml(s) {
  return String(s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}
