// The product name lives here so a rename is one change (plus the app itself).
export const BRAND = 'Flowlet';

// Every download and source link reads from here.
export const REPO = 'BahauddinChishte/flowlet';

export const links = {
  // Download buttons go to /download/, which starts the file and shows the one-time install steps.
  download: `${import.meta.env.BASE_URL.replace(/\/?$/, '/')}download/`,
  // Always the newest release's disk image (the asset must be named Flowlet.dmg).
  dmg: `https://github.com/${REPO}/releases/latest/download/Flowlet.dmg`,
  releases: `https://github.com/${REPO}/releases`,
  source: `https://github.com/${REPO}`,
  issues: `https://github.com/${REPO}/issues`,
  contribute: `https://github.com/${REPO}/blob/main/CONTRIBUTING.md`,
  // Set once GitHub Sponsors (or Buy Me a Coffee / Ko-fi) is set up.
  sponsor: `https://github.com/sponsors/${REPO.split('/')[0]}`,
};
