import { AsyncLocalStorage } from 'node:async_hooks';

export type MochiLang = 'zh' | 'en';

const langStorage = new AsyncLocalStorage<MochiLang>();

export function normalizeLang(raw?: unknown): MochiLang {
  if (typeof raw === 'string' && raw.toLowerCase().startsWith('en')) {
    return 'en';
  }
  return 'zh';
}

export function runWithLang<T>(lang: MochiLang, fn: () => T): T {
  return langStorage.run(lang, fn);
}

export function getLang(): MochiLang {
  return langStorage.getStore() ?? normalizeLang(process.env.MOCHI_LANG);
}

export function t(zh: string, en: string): string {
  return getLang() === 'en' ? en : zh;
}
