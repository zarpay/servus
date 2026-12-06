// The documentation is published once per maintained line of Servus. Each
// line is built from its own branch, by .github/workflows/yard-docs.yml, into
// its own directory of the same GitHub Pages site.
//
// The workflow passes DOCS_VERSION to the build. Unset, as in local
// development, it builds the latest release.

export const ORIGIN = 'https://zarpay.github.io';
export const ROOT = '/servus/';

export interface DocsVersion {
  /** Shown in the version menu. */
  label: string;
  /** Directory under ROOT that this version is published to. */
  dir: string;
  /** Banner shown on every page, for versions other than the latest release. */
  notice?: string;
}

export const versions: Record<string, DocsVersion> = {
  current: { label: 'Latest release', dir: '' },
  next: {
    label: '2.0 preview',
    dir: 'next/',
    notice: 'These are the docs for Servus 2.0, which is not released yet.',
  },
  v1: {
    label: '1.x',
    dir: 'v1/',
    notice: 'These are the docs for Servus 1.x.',
  },
};

// The versions that are live, in the order the menu lists them. Add `v1` when
// the 1.x branch is created at the 2.0 release, and drop `next` then.
export const published = ['current', 'next'];

export const versionKey = process.env.DOCS_VERSION ?? 'current';

if (!versions[versionKey]) {
  throw new Error(`Unknown DOCS_VERSION "${versionKey}". Known: ${Object.keys(versions).join(', ')}`);
}

export const version = versions[versionKey];
export const base = `${ROOT}${version.dir}`;
export const urlFor = (key: string) => `${ORIGIN}${ROOT}${versions[key].dir}`;
