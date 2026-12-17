/**
 * Curated translation list (sourced from the Bolls API catalogue). Public-domain
 * versions are surfaced first and used as the default so the app ships clean;
 * the rest are available via the picker.
 */

export type Translation = {
  short: string;
  name: string;
  publicDomain: boolean;
};

export const DEFAULT_TRANSLATION = 'WEB';

export const TRANSLATIONS: Translation[] = [
  { short: 'WEB', name: 'World English Bible', publicDomain: true },
  { short: 'KJV', name: 'King James Version', publicDomain: true },
  { short: 'ASV', name: 'American Standard Version (1901)', publicDomain: true },
  { short: 'YLT', name: "Young's Literal Translation", publicDomain: true },
  { short: 'GNV', name: 'Geneva Bible (1599)', publicDomain: true },
  { short: 'DRB', name: 'Douay-Rheims Bible', publicDomain: true },
  { short: 'BSB', name: 'Berean Standard Bible', publicDomain: true },
  { short: 'LSV', name: 'Literal Standard Version', publicDomain: true },
  // Widely-used modern versions (served by Bolls; licensing belongs to publishers).
  { short: 'ESV', name: 'English Standard Version', publicDomain: false },
  { short: 'NLT', name: 'New Living Translation', publicDomain: false },
  { short: 'NASB', name: 'New American Standard Bible', publicDomain: false },
  { short: 'CSB17', name: 'Christian Standard Bible', publicDomain: false },
  { short: 'AMP', name: 'Amplified Bible', publicDomain: false },
  { short: 'MSG', name: 'The Message', publicDomain: false },
];

/**
 * Translations the app used to offer, and what their readers move to. The NIV
 * went in December 2026: bolls.life was made to withdraw it, and serves a
 * notice about that in place of every verse.
 */
export const RETIRED: Record<string, string> = { NIV: 'BSB' };

const BY_SHORT = new Map(TRANSLATIONS.map((t) => [t.short, t]));

export function translationName(short: string): string {
  return BY_SHORT.get(short)?.name ?? short;
}

/**
 * The few translations worth listing for someone: what they're reading and
 * comparing, then the ones they chose lately, then whichever they've read most
 * (chapters stay saved once opened). `keep` lists one however far down it falls.
 */
export function shortlist(
  settings: { translation: string; compareTranslation: string | null; recentTranslations?: string[] },
  savedChapters: Record<string, number>,
  keep: (short: string) => boolean,
): string[] {
  const mostRead = Object.keys(savedChapters).sort((a, b) => savedChapters[b] - savedChapters[a]);
  const used = [settings.translation, settings.compareTranslation, ...(settings.recentTranslations ?? []), ...mostRead];
  return [...new Set(used)]
    .filter((t): t is string => !!t && BY_SHORT.has(t))
    .filter((t, i) => i < 4 || keep(t));
}
